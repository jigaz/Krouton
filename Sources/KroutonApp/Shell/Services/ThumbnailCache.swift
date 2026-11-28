import CoreGraphics
import Foundation
import ImageIO

// MARK: - Thumbnail Cache

/// Downsampled previews of files on disk, shared by every view that shows one (the Finder
/// stage's icons, list, gallery and background picture). A preview is decoded once, off the main
/// actor, by ImageIO at the size it's drawn (`kCGImageSourceThumbnailMaxPixelSize`), instead of
/// decoding the whole picture in a view's `body` each time it's drawn: a 24-megapixel photo is
/// about 96 MB decoded, its 128-pixel icon 64 KB. The cache is an `NSCache` with a cost limit,
/// and `MemoryPressureRelief` empties it when macOS asks for memory back.
@MainActor
final class ThumbnailCache {
    static let shared = ThumbnailCache()

    /// What a preview is cached under: the file and the longest side asked for, in pixels.
    struct Key: Hashable, Sendable {
        let path: String
        let maxPixelSize: Int

        init(url: URL, maxPixelSize: Int) {
            self.path = url.path
            self.maxPixelSize = maxPixelSize
        }

        fileprivate var cacheName: NSString { "\(maxPixelSize)|\(path)" as NSString }
    }

    /// A cached preview; `image` is nil for a file ImageIO can't read, so it isn't tried again.
    private final class Entry {
        let image: CGImage?
        init(_ image: CGImage?) { self.image = image }
    }

    private let cache = NSCache<NSString, Entry>()

    /// `costLimit` is in bytes of decoded pixels.
    init(costLimit: Int = 48 * 1_048_576, countLimit: Int = 800) {
        cache.totalCostLimit = costLimit
        cache.countLimit = countLimit
    }

    /// The preview if it's already decoded; reads nothing from disk.
    func cached(_ key: Key) -> CGImage? {
        cache.object(forKey: key.cacheName)?.image
    }

    /// The preview of `url` at most `maxPixelSize` on its longer side, decoded off the main
    /// actor the first time; nil when the file isn't a picture ImageIO opens.
    func thumbnail(for url: URL, maxPixelSize: Int) async -> CGImage? {
        let key = Key(url: url, maxPixelSize: maxPixelSize)
        if let entry = cache.object(forKey: key.cacheName) { return entry.image }
        let bitmap = await Self.decode(url, maxPixelSize: maxPixelSize)
        // A cancelled load (the cell scrolled away) caches nothing, so it's tried again later.
        guard !Task.isCancelled else { return nil }
        let image = bitmap?.makeImage()
        cache.setObject(Entry(image), forKey: key.cacheName, cost: bitmap?.pixels.count ?? 64)
        return image
    }

    /// Pixels for a preview drawn `points` wide on a Retina screen, rounded up to 64 so nearby
    /// sizes (an icon-size slider) share a cache entry.
    nonisolated static func pixelSize(forPoints points: CGFloat) -> Int {
        max(64, Int((points * 2 / 64).rounded(.up)) * 64)
    }

    /// Drops every preview (memory pressure, or Storage & Reset).
    func removeAll() {
        cache.removeAllObjects()
    }

    // MARK: - Decoding

    /// Runs on the global executor (nonisolated async), not the main actor. ImageIO decodes
    /// straight to the thumbnail's size (a JPEG decoder skips to 1/2, 1/4 or 1/8 scale) and,
    /// with `kCGImageSourceShouldCache` off, keeps no full-size copy of its own.
    nonisolated static func decode(_ url: URL, maxPixelSize: Int) async -> ThumbnailBitmap? {
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize),
        ]
        guard let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = thumbnail.width, height = thumbnail.height
        guard width > 0, height > 0 else { return nil }
        var pixels = Data(count: width * height * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { raw in
            guard let context = CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            context.draw(thumbnail, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? ThumbnailBitmap(width: width, height: height, pixels: pixels) : nil
    }
}

// MARK: - Decoded Pixels

/// Decoded pixels that can cross from the decoding task to the main actor.
struct ThumbnailBitmap: Sendable {
    let width: Int
    let height: Int
    let pixels: Data

    func makeImage() -> CGImage? {
        guard let provider = CGDataProvider(data: pixels as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

