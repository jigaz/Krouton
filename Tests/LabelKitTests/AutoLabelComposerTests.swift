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

/// What Auto-Label composes: the rim text and the track list.
final class AutoLabelComposerTests: XCTestCase {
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
