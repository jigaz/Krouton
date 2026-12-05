import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import LabelKit
@testable import OpticalCore

/// Cover artwork: decoding, where it's drawn, the background request, and what Auto-Label
/// composes from a picture.
final class LabelArtworkTests: XCTestCase {
    /// A 40 × 20 picture, red on top and blue below, as PNG.
    private static func picturePNG() throws -> Data {
        let ctx = try XCTUnwrap(CGContext(data: nil, width: 40, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        ctx.setFillColor(red: 0, green: 0, blue: 1, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 10))
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 10, width: 40, height: 10))
        let image = try XCTUnwrap(ctx.makeImage())
        let data = NSMutableData()
        let dest = try XCTUnwrap(CGImageDestinationCreateWithData(data, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(dest, image, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return data as Data
    }

    private static func request(_ style: VectorBackgroundStyle, artwork: LabelArtwork?) -> LabelBackgroundRequest {
        LabelBackgroundRequest(
            style: style, seedPattern: .holographicFoil, mirrorRig: .twoMirrorRosette, chamberTumble: 0.35,
            backdropLightness: 0.5, primaryColor: RGBAColor(r: 0.9, g: 0.2, b: 0.4), secondaryColor: RGBAColor(r: 0.1, g: 0.3, b: 0.8),
            angleDegrees: 45, facetCount: 8, adjustments: BackgroundAdjustments(), planet: PlanetSettings(), planetSource: nil,
            hubRatio: 0.15, diameterPoints: 120, isExport: false, artwork: artwork)
    }

    // MARK: - Decoding and Drawing

    func testArtworkDecodesFromItsPNG() throws {
        let artwork = try XCTUnwrap(LabelArtwork(placement: LabelArtworkPlacement(pngData: Self.picturePNG())))
        XCTAssertEqual(artwork.width, 40)
        XCTAssertEqual(artwork.height, 20)
        XCTAssertNil(LabelArtwork(placement: LabelArtworkPlacement(pngData: Data("not a picture".utf8))))
    }

    func testArtworkFillsTheDiscCenteredThenMovesAsPlaced() {
        let centered = LabelArtwork.fillRect(imageWidth: 40, imageHeight: 20, side: 100, placement: LabelArtworkPlacement(pngData: Data()))
        XCTAssertEqual(centered, CGRect(x: -50, y: 0, width: 200, height: 100))
        let moved = LabelArtwork.fillRect(imageWidth: 40, imageHeight: 20, side: 100,
                                          placement: LabelArtworkPlacement(pngData: Data(), offsetY: 0.14, scale: 1.08))
        XCTAssertEqual(moved.width, 216, accuracy: 0.001)
        XCTAssertEqual(moved.height, 108, accuracy: 0.001)
        XCTAssertEqual(moved.midY, 50 + 14, accuracy: 0.001, "moved up by 14% of the disc")
        XCTAssertEqual(moved.midX, 50, accuracy: 0.001)
    }

    func testRenderIsSquareAndCached() throws {
        let artwork = try XCTUnwrap(LabelArtwork(placement: LabelArtworkPlacement(pngData: Self.picturePNG())))
        XCTAssertNil(artwork.cachedRender(pixels: 48, adjustments: BackgroundAdjustments()))
        let image = try XCTUnwrap(artwork.render(pixels: 48, adjustments: BackgroundAdjustments()))
        XCTAssertEqual(image.width, 48)
        XCTAssertEqual(image.height, 48)
        XCTAssertTrue(artwork.cachedRender(pixels: 48, adjustments: BackgroundAdjustments()) === image)
    }

    func testCoverArtworkIsItsOwnBackgroundKind() throws {
        let artwork = try XCTUnwrap(LabelArtwork(placement: LabelArtworkPlacement(pngData: Self.picturePNG())))
        let other = try XCTUnwrap(LabelArtwork(placement: artwork.placement))
        XCTAssertEqual(Self.request(.coverArtwork, artwork: artwork).kind, .artwork)
        XCTAssertNil(Self.request(.coverArtwork, artwork: nil).render(), "no artwork yet")
        XCTAssertNotNil(Self.request(.coverArtwork, artwork: artwork).render())
        XCTAssertEqual(Self.request(.coverArtwork, artwork: artwork), Self.request(.coverArtwork, artwork: artwork))
        XCTAssertNotEqual(Self.request(.coverArtwork, artwork: artwork), Self.request(.coverArtwork, artwork: other),
                          "compared by decode")
    }

    // MARK: - Auto-Label

    func testAutoLabelTakesArtworkAndColorsFromAPicture() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("krouton-artwork-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let picture = folder.appendingPathComponent("front.png")
        try Self.picturePNG().write(to: picture)

        let composed = await AutoLabelComposer.compose(albumTitle: "Summer", albumPerformer: "",
                                                       items: [AutoLabelInputItem(url: picture, title: "Front")])
        let placement = try XCTUnwrap(composed.artwork)
        XCTAssertNotNil(LabelArtwork(placement: placement), "the artwork is kept as a readable PNG")
        let palette = try XCTUnwrap(composed.palette)
        let reds = [palette.primary.r, palette.secondary.r].sorted()
        let blues = [palette.primary.b, palette.secondary.b].sorted()
        XCTAssertGreaterThan(reds[1], 0.8)
        XCTAssertLessThan(reds[0], 0.2)
        XCTAssertGreaterThan(blues[1], 0.8)
        XCTAssertEqual(composed.rimBannerText, "SUMMER")
    }

    func testAutoLabelFindsFolderArtNextToATrack() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("krouton-folder-art-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Self.picturePNG().write(to: folder.appendingPathComponent("cover.png"))
        let track = folder.appendingPathComponent("01 Song.txt")
        try Data("x".utf8).write(to: track)

        let composed = await AutoLabelComposer.compose(albumTitle: "Summer", albumPerformer: "The Band",
                                                       items: [AutoLabelInputItem(url: track, title: "Song", durationSeconds: 205)])
        XCTAssertNotNil(composed.artwork)
        XCTAssertEqual(composed.tracklistLines, ["01. Song (3:25)"])
    }
}
