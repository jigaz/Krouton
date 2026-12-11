import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import KroutonApp

/// The thumbnail cache.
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
