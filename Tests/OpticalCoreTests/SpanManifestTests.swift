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

/// Volume labels of the discs in a spanned set.
final class SpanManifestTests: XCTestCase {
    func testSpanManifestVolumeLabelSuffixes() {
        let longTitle = "THE_COMPLETE_LIVE_RECORDINGS_AT_OAKLAND_AUDITORIUM_1976"
        let d1 = SpanManifest.volumeLabel(base: longTitle, discIndex: 1, discCount: 3, limit: 32)
        let d2 = SpanManifest.volumeLabel(base: longTitle, discIndex: 2, discCount: 3, limit: 32)
        XCTAssertEqual(d1.count, 32)
        XCTAssertNotEqual(d1, d2)
        XCTAssertTrue(d1.hasSuffix("_D01"))
        XCTAssertTrue(d2.hasSuffix("_D02"))
    }

    /// A letter with an accent keeps its letter in the label: "Café" gives CAFE, not CAF.
    func testAccentedLettersAreFoldedIntoTheLabel() {
        XCTAssertEqual(SpanManifest.volumeLabel(base: "Café", discIndex: 1, discCount: 1), "CAFE")
        XCTAssertEqual(SpanManifest.volumeLabel(base: "Sigur Rós", discIndex: 1, discCount: 1), "SIGUR_ROS")
    }
}
