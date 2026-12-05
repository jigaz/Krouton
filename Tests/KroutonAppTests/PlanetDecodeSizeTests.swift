import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import KroutonApp

/// At what size a planet image is decoded for the preview.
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
