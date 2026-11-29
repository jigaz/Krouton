#if canImport(XCTest)
import XCTest
#else
import Foundation
open class XCTestCase { public init() {} }
public func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T) { precondition(a == b) }
public func XCTAssertNotEqual<T: Equatable>(_ a: T, _ b: T) { precondition(a != b) }
public func XCTAssertTrue(_ cond: Bool) { precondition(cond) }
public func XCTAssertFalse(_ cond: Bool) { precondition(!cond) }
public func XCTAssertGreaterThan<T: Comparable>(_ a: T, _ b: T) { precondition(a > b) }
public func XCTAssertGreaterThanOrEqual<T: Comparable>(_ a: T, _ b: T) { precondition(a >= b) }
public func XCTAssertLessThan<T: Comparable>(_ a: T, _ b: T) { precondition(a < b) }
#endif
@testable import OpticalCore
@testable import LabelKit

final class LabelKitTests: XCTestCase {
    func testPolar300DPILayoutAndGlyphArc() {
        XCTAssertEqual(DiscHubGeometry.fullFace120mmHub22mm.canvasPixelDimension(dpi: 300.0), 1417)
        let glyphs = LabelGeometry.computePolarArcGlyphLayout(
            text: "KROUTON",
            centerX: 180.0,
            centerY: 180.0,
            radiusPoints: 130.0
        )
        XCTAssertEqual(glyphs.count, 7)
    }

    func testAutoLabelRimIsTheAlbumAndArtistOnly() async {
        let composed = await AutoLabelComposer.compose(
            albumTitle: "Summer Tapes", albumPerformer: "The Band",
            items: [AutoLabelInputItem(url: nil, title: "One"), AutoLabelInputItem(url: nil, title: "Two")])
        XCTAssertEqual(composed.rimBannerText, "SUMMER TAPES • THE BAND")
        XCTAssertFalse(composed.rimBannerText.contains("KROUTON"))
        XCTAssertEqual(composed.tracklistLines, ["01. One", "02. Two"])
        XCTAssertNil(composed.artwork, "no item has artwork")
        XCTAssertNil(composed.palette, "no colors without artwork")
    }
}
