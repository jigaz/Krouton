#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import ImageKit

/// Abort stops an image tool part-way: SIGTERM, then SIGKILL after the grace period, and the
/// image writers stop when their task is cancelled.
final class ImageToolProcessTests: XCTestCase {
    private static let sleepURL = URL(fileURLWithPath: "/bin/sleep")

    /// Waits until the token has a running process, and returns its ID.
    private func runningPID(of token: ImageBuildCancellation) async throws -> Int32 {
        let deadline = Date().addingTimeInterval(10)
        while Date() < deadline {
            if let pid = token.runningProcessIdentifier { return pid }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTFail("The tool never started")
        return 0
    }

    func testCancelTerminatesASleepingTool() async throws {
        let token = ImageBuildCancellation()
        let started = Date()
        let run = Task {
            try await ImageToolProcess.runInBackground(executableURL: Self.sleepURL, arguments: ["30"], cancellation: token)
        }
        _ = try await runningPID(of: token)
        token.cancel()
        do {
            _ = try await run.value
            XCTFail("A cancelled tool must throw CancellationError")
        } catch is CancellationError {}
        XCTAssertLessThan(Date().timeIntervalSince(started), 15)
        XCTAssertNil(token.runningProcessIdentifier)
    }

    /// A tool that doesn't stop on the first signal (here none is sent: signal 0) is killed
    /// once the grace period is over.
    func testSIGKILLFollowsWhenTheToolDoesNotStop() async throws {
        let token = ImageBuildCancellation(killGrace: 0.5, firstSignal: 0)
        let run = Task {
            try await ImageToolProcess.runInBackground(executableURL: Self.sleepURL, arguments: ["60"], cancellation: token)
        }
        _ = try await runningPID(of: token)
        let cancelledAt = Date()
        token.cancel()
        do {
            _ = try await run.value
            XCTFail("A cancelled tool must throw CancellationError")
        } catch is CancellationError {}
        let waited = Date().timeIntervalSince(cancelledAt)
        XCTAssertGreaterThanOrEqual(waited, 0.4, "the tool must outlive the grace period")
        XCTAssertLessThan(waited, 20)
    }

    func testCancellingTheCallingTaskStopsTheTool() async throws {
        let token = ImageBuildCancellation()
        let run = Task {
            try await ImageToolProcess.runInBackground(executableURL: Self.sleepURL, arguments: ["30"], cancellation: token)
        }
        _ = try await runningPID(of: token)
        run.cancel()
        do {
            _ = try await run.value
            XCTFail("A cancelled tool must throw CancellationError")
        } catch is CancellationError {}
        XCTAssertTrue(token.isCancelled)
    }

    func testCancelledBeforeStartNeverRuns() {
        let token = ImageBuildCancellation()
        token.cancel()
        XCTAssertThrowsError(try ImageToolProcess.run(executableURL: Self.sleepURL, arguments: ["30"], cancellation: token)) {
            XCTAssertTrue($0 is CancellationError)
        }
    }

    func testAToolThatFinishesReturnsItsStatus() throws {
        let status = try ImageToolProcess.run(executableURL: Self.sleepURL, arguments: ["0"], cancellation: ImageBuildCancellation())
        XCTAssertEqual(status, 0)
    }

    // MARK: - Image Writers

    /// A folder with one 3 MiB file, so the writers copy more than one megabyte.
    private func makeTree() throws -> (base: URL, tree: URL) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ToolCancel_\(UUID().uuidString)")
        let tree = base.appendingPathComponent("tree")
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        try Data(repeating: 0x5A, count: 3 << 20).write(to: tree.appendingPathComponent("big.bin"))
        return (base, tree)
    }

    /// Runs `body` in a task that is cancelled before `body` starts.
    private func runCancelled(_ body: @escaping @Sendable () throws -> Void) async -> Error? {
        let task = Task.detached { () async -> Error? in
            while !Task.isCancelled { try? await Task.sleep(nanoseconds: 1_000_000) }
            do { try body(); return nil } catch { return error }
        }
        task.cancel()
        return await task.value
    }

    func testUDFWriterStopsWhenItsTaskIsCancelled() async throws {
        let (base, tree) = try makeTree()
        defer { try? FileManager.default.removeItem(at: base) }
        let output = base.appendingPathComponent("disc.iso")
        let error = await runCancelled {
            _ = try UDFImageWriter.build(folder: tree, output: output, label: "CANCEL")
        }
        XCTAssertTrue(error is CancellationError, "got \(String(describing: error))")
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }

    func testHFSWriterStopsWhenItsTaskIsCancelled() async throws {
        let (base, tree) = try makeTree()
        defer { try? FileManager.default.removeItem(at: base) }
        let output = base.appendingPathComponent("disc.cdr")
        let error = await runCancelled {
            _ = try HFSImageWriter.build(folder: tree, output: output, label: "CANCEL")
        }
        XCTAssertTrue(error is CancellationError, "got \(String(describing: error))")
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
    }
}
