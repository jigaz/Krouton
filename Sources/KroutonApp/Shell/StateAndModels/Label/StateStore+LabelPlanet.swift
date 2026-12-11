import ImageIO
import LabelKit
import SwiftUI

// MARK: - Planet Photo

extension StateStore {
    /// Opens a panorama for the planet background. Returns why it couldn't, or nil.
    @MainActor
    @discardableResult
    func loadPlanetPhoto(_ url: URL) -> String? {
        guard let source = Self.decodePlanetPreview(url) else {
            return "Krouton couldn't open \(url.lastPathComponent) as a photo."
        }
        applyPlanetPhoto(source, from: url)
        return nil
    }

    /// The planet preview of the photo at `url`, or nil when it isn't one. Decoding a large
    /// panorama takes a while, so a project being opened calls this off the main actor.
    nonisolated static func decodePlanetPreview(_ url: URL) -> PlanetSource? {
        decodePlanet(url, width: 2_400)
    }

    /// The photo at `url` decoded at about `width` pixels wide. ImageIO scales while it decodes
    /// (a JPEG decoder skips to 1/2, 1/4 or 1/8 size), so a 16k panorama never lands in memory at
    /// full size (16,384 × 8,192 × 4 bytes is 512 MB) only to be shrunk to the preview's width.
    nonisolated static func decodePlanet(_ url: URL, width: Int) -> PlanetSource? {
        PlanetSource.loadImage(at: url, maxPixel: planetDecodeMaxPixel(url, width: width))
            .flatMap { PlanetSource(cgImage: $0, maxWidth: width) }
    }

    /// The longer side to ask ImageIO for so the photo, turned as it was shot, comes out `width`
    /// wide; read from the file's header without decoding it.
    nonisolated static func planetDecodeMaxPixel(_ url: URL, width: Int) -> Int {
        let fullSize = 16_384
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let pixelWidth = properties[kCGImagePropertyPixelWidth] as? Int,
              let pixelHeight = properties[kCGImagePropertyPixelHeight] as? Int,
              pixelWidth > 0, pixelHeight > 0 else { return fullSize }
        // EXIF orientations 5 to 8 turn the picture a quarter, swapping its sides.
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let (shownWidth, shownHeight) = orientation >= 5 ? (pixelHeight, pixelWidth) : (pixelWidth, pixelHeight)
        let longer = Double(max(shownWidth, shownHeight)) * Double(max(1, width)) / Double(shownWidth)
        return min(fullSize, max(1, Int(longer.rounded(.up))))
    }

    /// Shows a decoded planet photo. The Planet tool's small copy is decoded off the main actor
    /// by its view (`FileThumbnailView`), not here.
    @MainActor
    func applyPlanetPhoto(_ source: PlanetSource, from url: URL) {
        self.labelPlanetPhotoURL = url
        self.labelPlanetPreviewSource = source
    }
}
