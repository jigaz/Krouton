import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import KroutonApp

// MARK: - Test Pictures

/// Writes a `width` × `height` PNG to a temporary file.
private func writePNG(width: Int, height: Int) throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent("krouton-test-\(UUID().uuidString).png")
    let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
    let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(srgbRed: 0.2, green: 0.5, blue: 0.8, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    let image = try XCTUnwrap(context.makeImage())
    let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    XCTAssertTrue(CGImageDestinationFinalize(destination))
    return url
}

// MARK: - Thumbnails

final class ThumbnailCacheTests: XCTestCase {
    @MainActor func testAThumbnailIsDecodedAtTheAskedSizeAndCached() async throws {
        let url = try writePNG(width: 1_200, height: 600)
        defer { try? FileManager.default.removeItem(at: url) }
        let cache = ThumbnailCache()
        let key = ThumbnailCache.Key(url: url, maxPixelSize: 128)
        XCTAssertNil(cache.cached(key))
        let decoded = await cache.thumbnail(for: url, maxPixelSize: 128)
        let image = try XCTUnwrap(decoded)
        XCTAssertEqual(max(image.width, image.height), 128)
        XCTAssertEqual(image.width, 2 * image.height)
        XCTAssertNotNil(cache.cached(key))
        cache.removeAll()
        XCTAssertNil(cache.cached(key))
    }

    @MainActor func testAFileThatIsNotAPictureGivesNoThumbnail() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("krouton-test-\(UUID().uuidString).iso")
        try Data(repeating: 0, count: 4_096).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }
        let image = await ThumbnailCache().thumbnail(for: url, maxPixelSize: 128)
        XCTAssertNil(image)
    }

    func testPixelSizesAreBucketed() {
        XCTAssertEqual(ThumbnailCache.pixelSize(forPoints: 15), 64)
        XCTAssertEqual(ThumbnailCache.pixelSize(forPoints: 84), 192)
        XCTAssertEqual(ThumbnailCache.pixelSize(forPoints: 96), 192)
    }
}

// MARK: - Planet Photo Decode Size

final class PlanetDecodeSizeTests: XCTestCase {
    func testAPanoramaIsDecodedAtThePreviewWidth() throws {
        let url = try writePNG(width: 800, height: 400)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(StateStore.planetDecodeMaxPixel(url, width: 200), 200)
        let source = try XCTUnwrap(StateStore.decodePlanet(url, width: 200))
        XCTAssertEqual(source.width, 200)
        XCTAssertEqual(source.height, 100)
    }

    func testAPortraitPhotoAsksForItsLongerSide() throws {
        let url = try writePNG(width: 100, height: 400)
        defer { try? FileManager.default.removeItem(at: url) }
        XCTAssertEqual(StateStore.planetDecodeMaxPixel(url, width: 50), 200)
    }

    func testAnUnreadableFileFallsBackToFullSize() {
        XCTAssertEqual(StateStore.planetDecodeMaxPixel(URL(fileURLWithPath: "/nonexistent.jpg"), width: 2_400), 16_384)
    }
}
