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
@testable import RescueKit

/// What the rescue policy does with a bad sector.
final class RescuePolicyTests: XCTestCase {
    func testBadSectorRescueDecision() {
        let retry = RescuePolicy.evaluateSectorRescue(
            lba: 12_000,
            c2ErrorCount: 4,
            retryAttempt: 1,
            maxRetries: 5,
            fastSkipStepLBA: 16
        )
        XCTAssertEqual(retry.action, .downshiftRetry2xCLV)

        let clean = RescuePolicy.evaluateSectorRescue(lba: 12_001, c2ErrorCount: 0, retryAttempt: 0)
        XCTAssertEqual(clean.action, .readCleanFullSpeed)
    }
}
