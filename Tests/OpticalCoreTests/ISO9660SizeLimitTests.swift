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

/// The largest single extent an ISO 9660 file can have.
final class ISO9660SizeLimitTests: XCTestCase {
    private func entry(bytes: Int64) -> StagedFileEntry {
        StagedFileEntry(url: URL(fileURLWithPath: "/tmp/big.bin"), name: "big.bin", isDirectory: false,
                               byteSize: bytes, itemCount: 1, posixPermissions: "rw-r--r--", modifiedDate: Date())
    }

    func testOneExtentHoldsUpToTwoToTheThirtySecondMinusOneBytes() {
        XCTAssertFalse(entry(bytes: 4_294_967_294).exceedsISO9660FourGiBLimit)
        XCTAssertFalse(entry(bytes: 4_294_967_295).exceedsISO9660FourGiBLimit)
        XCTAssertTrue(entry(bytes: 4_294_967_296).exceedsISO9660FourGiBLimit)
    }
}
