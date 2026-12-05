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

/// Which burns the journal reports as interrupted, and how it treats torn or odd lines.
final class BurnJournalInterruptedBurnTests: XCTestCase {
    private func makeFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("BurnJournal_\(UUID().uuidString)")
    }

    private func record(_ job: UUID, _ phase: BurnJournalRecord.Phase) -> BurnJournalRecord {
        BurnJournalRecord(jobID: job, phase: phase, deviceName: "ASUS SBW-06D5H-U", mediaDescription: "BD-R",
                          projectTitle: "BACKUP_2026", isRewritable: false)
    }

    func testAStartWithoutAnEndIsInterruptedAndAnEndedBurnIsNot() async throws {
        let folder = makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        // The folder doesn't exist yet: the first append makes it.
        let journal = BurnJournal(directory: folder)
        let finished = UUID(), cutShort = UUID(), aborted = UUID()
        try await journal.append(record(finished, .started))
        try await journal.append(record(finished, .succeeded))
        try await journal.append(record(aborted, .started))
        try await journal.append(record(aborted, .cancelled))
        try await journal.append(record(cutShort, .started))
        let interrupted = await journal.interruptedJobs()
        XCTAssertEqual(interrupted.map(\.jobID), [cutShort])
        XCTAssertEqual(interrupted.first?.deviceName, "ASUS SBW-06D5H-U")
        XCTAssertEqual(interrupted.first?.isRewritable, false)
    }

    func testAcknowledgingABurnStopsItBeingReported() async throws {
        let folder = makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let journal = BurnJournal(directory: folder)
        let first = UUID(), second = UUID()
        try await journal.append(record(first, .started))
        try await journal.append(record(second, .started))
        let both = await journal.interruptedJobs()
        XCTAssertEqual(both.count, 2)
        try await journal.acknowledge(both.filter { $0.jobID == first })
        let left = await journal.interruptedJobs()
        XCTAssertEqual(left.map(\.jobID), [second])
    }

    func testARecordAfterATornLastLineIsNotLost() async throws {
        let folder = makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let journal = BurnJournal(directory: folder)
        let before = UUID(), after = UUID()
        try await journal.append(record(before, .started))
        // Power lost mid-write: half a record with no newline at the end of the file.
        let url = folder.appendingPathComponent("burn-journal.jsonl")
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(#"{"jobID":"0000"#.utf8))
        try handle.close()
        try await journal.append(record(after, .started))
        let interrupted = await journal.interruptedJobs()
        XCTAssertEqual(Set(interrupted.map(\.jobID)), Set([before, after]))
    }

    func testALineInAnotherShapeIsSkipped() async throws {
        let folder = makeFolder()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let job = UUID()
        // No isRewritable: not a record Krouton writes, so it reads like a torn line.
        let line = #"{"jobID":"\#(job.uuidString)","at":"2026-11-27T10:00:00Z","phase":"started","deviceName":"Drive","mediaDescription":"CD-R","projectTitle":"OLD"}"#
        try Data((line + "\n").utf8).write(to: folder.appendingPathComponent("burn-journal.jsonl"))
        let interrupted = await BurnJournal(directory: folder).interruptedJobs()
        XCTAssertTrue(interrupted.isEmpty)
    }
}
