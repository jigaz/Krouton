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
@testable import Persistence

/// Clearing the burn journal.
final class BurnJournalClearTests: XCTestCase {
    func testClearDeletesTheJournalAndItsSizeGoesToZero() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("BurnJournalClear_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let journal = BurnJournal(directory: folder)
        try await journal.clear()
        try Data("{}\n".utf8).write(to: folder.appendingPathComponent("burn-journal.jsonl"))
        let before = await journal.bytesOnDisk()
        XCTAssertTrue(before > 0)
        try await journal.clear()
        let after = await journal.bytesOnDisk()
        XCTAssertEqual(after, 0)
    }
}
