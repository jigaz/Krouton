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

/// CD Extra: the second session's overhead and whether audio and data fit.
final class CDExtraLayoutTests: XCTestCase {
    func testCDExtraLayoutCountsTheSecondSession() {
        XCTAssertEqual(CDExtraLayout.sessionOverheadFrames, 13_650)
        // 70 minutes of audio and 50 MB of data fit an 80-minute blank; 79 minutes and 50 MB don't.
        XCTAssertTrue(CDExtraLayout.overflowMessage(audioFrames: 70 * 60 * 75, dataBytes: 50_000_000, capacityFrames: 360_000) == nil)
        XCTAssertFalse(CDExtraLayout.overflowMessage(audioFrames: 79 * 60 * 75, dataBytes: 50_000_000, capacityFrames: 360_000) == nil)
        XCTAssertEqual(CDExtraLayout.dataSectors(forBytes: 0), 512)
    }
}
