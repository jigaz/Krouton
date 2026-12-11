import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import OpticalCore
import Vision

// MARK: - Auto-Label

/// One staged item Auto-Label works from: its file (for artwork), title, performer and length.
public struct AutoLabelInputItem: Sendable {
    /// The file to look for artwork in, if any.
    public let url: URL?
    /// The item's title, for the track list.
    public let title: String
    /// The item's performer.
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    public let performer: String
    /// Its length in seconds; 0 when unknown.
    public let durationSeconds: Double

    public init(url: URL?, title: String, performer: String = "", durationSeconds: Double = 0) {
        self.url = url
        self.title = title
        self.performer = performer
        self.durationSeconds = durationSeconds
    }
}

/// A label Auto-Label composed: the title and subtitle, the track list, the rim banner, and,
/// when an item has artwork, that artwork framed clear of the hole with a palette taken from it.
/// `AutoLabelStoreAdapter` (in the app) puts all of it on the label.
public struct AutoLabelComposition: Sendable {
    /// The label's title.
    public let titleText: String
    /// The label's subtitle (the performer).
    public let subtitleText: String
    /// The line round the rim: the album, and its artist when there is one.
    public let rimBannerText: String
    /// Up to 16 "01. Title (3:25)" lines.
    public let tracklistLines: [String]
    /// The artwork found, as PNG, and where it sits so its subject clears the hole; nil when
    /// no item had any.
    public let artwork: LabelArtworkPlacement?
    /// The two colors taken from the artwork; nil without artwork.
    public let palette: (primary: RGBAColor, secondary: RGBAColor)?

    public init(titleText: String, subtitleText: String, rimBannerText: String, tracklistLines: [String],
                artwork: LabelArtworkPlacement?, palette: (primary: RGBAColor, secondary: RGBAColor)?) {
        self.titleText = titleText
        self.subtitleText = subtitleText
        self.rimBannerText = rimBannerText
        self.tracklistLines = tracklistLines
        self.artwork = artwork
        self.palette = palette
    }
}

/// Composes a disc label from the staged items.
public enum AutoLabelComposer {
    /// The longest side, in pixels, artwork is kept at: enough for a 1,200 dpi 120 mm print's
    /// middle, and a project file that stays a few megabytes.
    static let artworkMaxPixel = 2_048

    /// Builds the label: the album title (or "KROUTON MASTER DISC"), up to 16 track lines, the
    /// rim banner, and, when an item has artwork, that artwork framed clear of the hole by Vision
    /// with a palette taken from it. Runs off the caller's actor (decoding and Vision are slow).
    public static func compose(
        albumTitle: String,
        albumPerformer: String,
        items: [AutoLabelInputItem]
    ) async -> AutoLabelComposition {
        let trimmedTitle = albumTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTitle = trimmedTitle.isEmpty ? "KROUTON MASTER DISC" : trimmedTitle
        let resolvedArtist = albumPerformer.trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = tracklistLines(items)
        let rim = rimBanner(title: resolvedTitle, artist: resolvedArtist)

        var artwork: LabelArtworkPlacement? = nil
        var palette: (primary: RGBAColor, secondary: RGBAColor)? = nil
        if let image = await firstArtwork(in: items.compactMap(\.url)), let png = encodePNG(image) {
            let placement = placementClearOfHole(for: image)
            artwork = LabelArtworkPlacement(pngData: png, offsetX: Double(placement.offset.width),
                                            offsetY: Double(placement.offset.height), scale: placement.scale)
            palette = averageColorsOfHalves(of: image)
        }
        return AutoLabelComposition(titleText: resolvedTitle, subtitleText: resolvedArtist, rimBannerText: rim,
                                    tracklistLines: lines, artwork: artwork, palette: palette)
    }

    /// "01. Title (3:25)", or "01. Title" when the length isn't known; at most 16.
    static func tracklistLines(_ items: [AutoLabelInputItem]) -> [String] {
        items.enumerated().prefix(16).map { idx, item in
            let clean = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if item.durationSeconds > 0 {
                let mins = Int(item.durationSeconds) / 60
                let secs = Int(item.durationSeconds) % 60
                return String(format: "%02d. %@ (%d:%02d)", idx + 1, clean, mins, secs)
            }
            return String(format: "%02d. %@", idx + 1, clean)
        }
    }

    /// The album and its artist, upper case. The rim is the person's disc: nothing of Krouton's
    /// goes on it.
    static func rimBanner(title: String, artist: String) -> String {
        artist.isEmpty ? title.uppercased() : "\(title.uppercased()) • \(artist.uppercased())"
    }

    // MARK: - Artwork

    /// The first artwork found: an item that is itself a picture, a track's embedded artwork, or
    /// a cover.jpg (or folder.jpg, front.jpg…) next to an item. At most `artworkMaxPixel` on its
    /// longer side, the right way up.
    static func firstArtwork(in urls: [URL]) async -> CGImage? {
        for url in urls {
            let ext = url.pathExtension.lowercased()
            if ["jpg", "jpeg", "png", "heic", "tiff", "webp"].contains(ext),
               let src = CGImageSourceCreateWithURL(url as CFURL, nil), let img = downsampled(src) {
                return img
            }
            if ["mp3", "m4a", "flac", "wav", "aiff", "aif", "mp4", "mov", "m4v"].contains(ext) {
                let asset = AVURLAsset(url: url)
                if let metaList = try? await asset.load(.commonMetadata) {
                    for item in metaList where item.commonKey == .commonKeyArtwork {
                        if let data = try? await item.load(.dataValue),
                           let src = CGImageSourceCreateWithData(data as CFData, nil), let img = downsampled(src) {
                            return img
                        }
                    }
                }
            }
            let dir = url.deletingLastPathComponent()
            for candidate in ["cover.jpg", "cover.png", "folder.jpg", "front.jpg", "artwork.jpg"] {
                let artURL = dir.appendingPathComponent(candidate)
                if FileManager.default.fileExists(atPath: artURL.path),
                   let src = CGImageSourceCreateWithURL(artURL as CFURL, nil), let img = downsampled(src) {
                    return img
                }
            }
        }
        return nil
    }

    private static func downsampled(_ source: CGImageSource) -> CGImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: artworkMaxPixel,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func encodePNG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    // MARK: - Framing and Colors

    /// How far to shift and scale the artwork so its main subject (Vision's attention-based
    /// saliency) doesn't land on the spindle hole: unchanged unless the subject's center is
    /// within 0.16 of the image's side from the image's center, then moved 0.14 up or down and
    /// enlarged by 8%.
    static func placementClearOfHole(for image: CGImage) -> (offset: CGSize, scale: Double) {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        let req = VNGenerateAttentionBasedSaliencyImageRequest()
        try? handler.perform([req])
        guard let obs = req.results?.first,
              let salient = obs.salientObjects?.first else {
            return (.zero, 1.0)
        }
        let box = salient.boundingBox
        let center = CGPoint(x: box.midX, y: box.midY)
        let dx = center.x - 0.5
        let dy = center.y - 0.5
        let distFromCenter = hypot(dx, dy)
        // The subject is over the spindle hole: shift the picture outward a little.
        if distFromCenter < 0.16 {
            let shiftY: CGFloat = dy >= 0 ? 0.14 : -0.14
            return (CGSize(width: 0, height: shiftY), 1.08)
        }
        return (.zero, 1.0)
    }

    /// The average colors of the artwork's top and bottom halves, as the label's two colors.
    static func averageColorsOfHalves(of image: CGImage) -> (primary: RGBAColor, secondary: RGBAColor)? {
        let w = 16, h = 16
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &pixels,
                  width: w,
                  height: h,
                  bitsPerComponent: 8,
                  bytesPerRow: w * 4,
                  space: cs,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            return nil
        }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        var r1 = 0, g1 = 0, b1 = 0, c1 = 0
        var r2 = 0, g2 = 0, b2 = 0, c2 = 0
        for i in 0..<(w * h) {
            let r = Int(pixels[i * 4])
            let g = Int(pixels[i * 4 + 1])
            let b = Int(pixels[i * 4 + 2])
            if i < (w * h) / 2 {
                r1 += r; g1 += g; b1 += b; c1 += 1
            } else {
                r2 += r; g2 += g; b2 += b; c2 += 1
            }
        }
        func color(_ r: Int, _ g: Int, _ b: Int, _ count: Int) -> RGBAColor {
            let n = Double(max(1, count) * 255)
            return RGBAColor(r: Double(r) / n, g: Double(g) / n, b: Double(b) / n)
        }
        return (color(r1, g1, b1, c1), color(r2, g2, b2, c2))
    }
}
