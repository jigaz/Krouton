import CoreGraphics
import Foundation
import ImageIO

// MARK: - Panorama Source

/// A panorama decoded once into 8-bit RGBA, at most `maxWidth` wide (previews use a smaller
/// copy than prints, so dragging a slider stays quick).
public final class PlanetSource: Sendable {
    /// The decoded width in pixels.
    public let width: Int
    /// The decoded height in pixels.
    public let height: Int
    let pixels: [UInt8]
    /// Changes with every decode, for render caches.
    public let identity = UUID()

    /// Decodes `cgImage` scaled down to at most `maxWidth`; nil when it can't be drawn.
    public init?(cgImage: CGImage, maxWidth: Int) {
        let scale = min(1.0, Double(maxWidth) / Double(max(1, cgImage.width)))
        let w = max(2, Int((Double(cgImage.width) * scale).rounded()))
        let h = max(2, Int((Double(cgImage.height) * scale).rounded()))
        var buffer = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = buffer.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(data: raw.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: LabelGeometry.sRGBColorSpace,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        width = w
        height = h
        pixels = buffer
    }

    /// Reads a photo from disk (any format ImageIO opens), oriented as it was shot, at most
    /// `maxPixel` on its longer side.
    public static func loadImage(at url: URL, maxPixel: Int = 16_384) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Bilinear sample; x wraps round the panorama, y stops at the top and bottom rows.
    @inline(__always)
    func sample(x: Double, y: Double, into out: inout (Double, Double, Double)) {
        let fx = x - 0.5, fy = min(Double(height - 1), max(0, y - 0.5))
        let x0f = fx.rounded(.down), y0 = Int(fy.rounded(.down))
        let tx = fx - x0f, ty = fy - Double(y0)
        var x0 = Int(x0f) % width
        if x0 < 0 { x0 += width }
        let x1 = (x0 + 1) % width, y1 = min(height - 1, y0 + 1)
        pixels.withUnsafeBufferPointer { p in
            let a = (y0 * width + x0) * 4, b = (y0 * width + x1) * 4
            let c = (y1 * width + x0) * 4, d = (y1 * width + x1) * 4
            let w00 = (1 - tx) * (1 - ty), w10 = tx * (1 - ty), w01 = (1 - tx) * ty, w11 = tx * ty
            out.0 += Double(p[a]) * w00 + Double(p[b]) * w10 + Double(p[c]) * w01 + Double(p[d]) * w11
            out.1 += Double(p[a + 1]) * w00 + Double(p[b + 1]) * w10 + Double(p[c + 1]) * w01 + Double(p[d + 1]) * w11
            out.2 += Double(p[a + 2]) * w00 + Double(p[b + 2]) * w10 + Double(p[c + 2]) * w01 + Double(p[d + 2]) * w11
        }
    }
}
