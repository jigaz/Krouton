import CoreGraphics
import Foundation
import ImageIO
import OpticalCore

// MARK: - Cover Artwork

/// Cover artwork for a `.coverArtwork` background: the picture decoded once into 8-bit RGBA
/// (as `PlanetSource` keeps a panorama), drawn to fill the disc where its placement says.
/// Decoding is slow, so it happens off the main actor (`decode(_:)`); a render is cached.
public final class LabelArtwork: Sendable {
    /// The picture and where it sits, as saved in the project.
    public let placement: LabelArtworkPlacement
    /// The decoded width in pixels.
    public let width: Int
    /// The decoded height in pixels.
    public let height: Int
    let pixels: [UInt8]
    /// Changes with every decode, for render caches and undo.
    public let identity = UUID()

    /// Decodes `placement.pngData`, at most `maxPixel` on its longer side; nil when it isn't a
    /// picture ImageIO reads.
    public init?(placement: LabelArtworkPlacement, maxPixel: Int = 2_048) {
        guard let source = CGImageSourceCreateWithData(placement.pngData as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              image.width > 0, image.height > 0 else { return nil }
        let w = image.width, h = image.height
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = buffer.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: LabelGeometry.sRGBColorSpace,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        self.placement = placement
        width = w
        height = h
        pixels = buffer
    }

    /// Decodes on the global executor, not the caller's actor.
    public static func decode(_ placement: LabelArtworkPlacement) async -> LabelArtwork? {
        LabelArtwork(placement: placement)
    }

    // MARK: - Rendering

    struct RenderKey: Hashable, Sendable {
        // periphery:ignore - part of the artwork render cache key, compared whole.
        let identity: UUID
        let pixels: Int
        // periphery:ignore - part of the artwork render cache key, compared whole.
        let adjustments: BackgroundAdjustments
    }

    /// The last couple of renders: the canvas's, and the one before a zoom.
    static let cache = LabelRenderCache<RenderKey>(maxEntries: 2, maxBytes: 24 << 20)

    private func key(pixels: Int, adjustments: BackgroundAdjustments) -> RenderKey {
        RenderKey(identity: identity, pixels: max(16, min(8_192, pixels)), adjustments: adjustments)
    }

    /// The render `render(pixels:adjustments:)` would return, if it is cached.
    public func cachedRender(pixels: Int, adjustments: BackgroundAdjustments) -> CGImage? {
        Self.cache.image(for: key(pixels: pixels, adjustments: adjustments))
    }

    /// The disc as a square `pixels` wide: the artwork scaled to fill it, moved and scaled as
    /// placed, with the background adjustments applied.
    public func render(pixels: Int, adjustments: BackgroundAdjustments) -> CGImage? {
        let renderKey = key(pixels: pixels, adjustments: adjustments)
        if let hit = Self.cache.image(for: renderKey) { return hit }
        let n = renderKey.pixels
        guard let image = makeImage(),
              let ctx = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: LabelGeometry.sRGBColorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: Self.fillRect(imageWidth: width, imageHeight: height, side: Double(n), placement: placement))
        guard let drawn = ctx.makeImage() else { return nil }
        let adjusted = LabelGeometry.applyAdjustments(to: drawn, adjustments)
        Self.cache.insert(adjusted, for: renderKey)
        return adjusted
    }

    /// Where the picture goes in a square `side` wide: scaled to fill it, times `scale`,
    /// centered, then moved by the offset (fractions of `side`; positive y is up, as Core
    /// Graphics and Vision count).
    static func fillRect(imageWidth: Int, imageHeight: Int, side: Double, placement: LabelArtworkPlacement) -> CGRect {
        let fill = max(side / Double(max(1, imageWidth)), side / Double(max(1, imageHeight))) * max(0.1, placement.scale)
        let w = Double(imageWidth) * fill, h = Double(imageHeight) * fill
        return CGRect(x: (side - w) / 2 + placement.offsetX * side, y: (side - h) / 2 + placement.offsetY * side,
                      width: w, height: h)
    }

    private func makeImage() -> CGImage? {
        guard let provider = CGDataProvider(data: Data(pixels) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: LabelGeometry.sRGBColorSpace,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
