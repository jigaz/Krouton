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

final class PersistenceTests: XCTestCase {
    func testRunLockCrashDetectionLifecycle() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("PersistTest_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }

        do {
            // Scoped so the first instance's lock is released (its deinit closes the fd), as when
            // the app quits, before the next launch acquires it.
            let first = try RunLock.acquire(in: dir)
            XCTAssertEqual(first.verdict, .clean)
            first.lock?.markCleanExit()
        }

        let second = try RunLock.acquire(in: dir)
        XCTAssertEqual(second.verdict, .clean)
        second.lock?.markCleanExit()
    }
}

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

final class FileReferenceCacheTests: XCTestCase {
    func testReferencesAreMadeOnceAndForgottenWhenUnstaged() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("RefCache_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("a.txt")
        try Data("a".utf8).write(to: file)
        let other = folder.appendingPathComponent("b.txt")

        let cache = FileReferenceCache()
        let first = await cache.references(for: [file, other])
        XCTAssertEqual(first.count, 2)
        XCTAssertEqual(first[0].lastKnownPath, file.path)
        XCTAssertTrue(first[0].bookmark != nil)

        // Gone from disk, the file keeps the reference made while it was there: no new bookmark.
        try FileManager.default.removeItem(at: file)
        let second = await cache.references(for: [other, file])
        XCTAssertEqual(second[1], first[0])
        XCTAssertEqual(second[0], first[1])

        // Unstaged, then staged again: a new reference, which can't bookmark a missing file.
        _ = await cache.references(for: [other])
        let third = await cache.references(for: [file])
        XCTAssertTrue(third[0].bookmark == nil)
    }
}
