#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import ImageKit

/// Abort reaches the tools that run outside a burn's image build: `runCapturing` (hdiutil
/// convert and attach), `convertDiskImageWithHdiutil`'s partial output and par2's recovery files.
/// None needs hdiutil or par2: a canceled token stops the tool before it starts, and
/// `/bin/sleep` stands in for a tool that runs long.
final class ImageToolAbortTests: XCTestCase {
    private static let sleepURL = URL(fileURLWithPath: "/bin/sleep")

    private func makeFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ToolAbort_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    func testCancelingACapturedRunStopsTheTool() async throws {
        let token = ImageBuildCancellation()
        let started = Date()
        let run = Task.detached {
            try ImageToolProcess.runCapturing(executableURL: Self.sleepURL, arguments: ["30"], cancellation: token)
        }
        let deadline = Date().addingTimeInterval(10)
        while token.runningProcessIdentifier == nil, Date() < deadline {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertNotNil(token.runningProcessIdentifier, "the tool never started")
        token.cancel()
        do {
            _ = try await run.value
            XCTFail("A canceled tool must throw CancellationError")
        } catch is CancellationError {}
        XCTAssertLessThan(Date().timeIntervalSince(started), 15)
        XCTAssertNil(token.runningProcessIdentifier)
    }

    func testACapturedRunCanceledBeforeStartNeverRuns() {
        let token = ImageBuildCancellation()
        token.cancel()
        XCTAssertThrowsError(try ImageToolProcess.runCapturing(
            executableURL: Self.sleepURL, arguments: ["30"], cancellation: token)) {
            XCTAssertTrue($0 is CancellationError)
        }
    }

    func testACapturedRunWithoutATokenStillReturnsItsStatus() throws {
        let run = try ImageToolProcess.runCapturing(executableURL: Self.sleepURL, arguments: ["0"])
        XCTAssertEqual(run.status, 0)
    }

    func testAStoppedConversionLeavesNothingBehindAndTouchesNothingElse() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let source = folder.appendingPathComponent("in.dmg")
        let output = folder.appendingPathComponent("out.iso")
        try Data("dmg".utf8).write(to: source)
        // A file someone left beside the target, under the name hdiutil gives an .iso target.
        // The conversion works in a folder of its own, so this file is not its to remove.
        let bystander = URL(fileURLWithPath: output.path + ".cdr")
        try Data("not ours".utf8).write(to: bystander)
        let token = ImageBuildCancellation()
        token.cancel()
        XCTAssertThrowsError(try DiscImageInspector.convertDiskImageWithHdiutil(
            sourceURL: source, outputURL: output, cancellation: token)) {
            XCTAssertTrue($0 is CancellationError)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.path))
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
        XCTAssertEqual(left, ["in.dmg", "out.iso.cdr"], "no partial image and no working folder stay behind")
        XCTAssertEqual(try Data(contentsOf: bystander), Data("not ours".utf8))
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.path), "the source is never touched")
    }

    func testAStoppedMountThrowsCancellation() {
        let token = ImageBuildCancellation()
        token.cancel()
        XCTAssertThrowsError(try DiscImageInspector.mountDiskImageInFinder(
            url: URL(fileURLWithPath: "/nonexistent.iso"), cancellation: token)) {
            XCTAssertTrue($0 is CancellationError)
        }
    }

    func testStoppedRecoveryFilesAreDeleted() throws {
        let folder = try makeFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let payload = folder.appendingPathComponent("photo.jpg")
        try Data("keep".utf8).write(to: payload)
        for name in ["KROUTON_RECOVERY.par2", "KROUTON_RECOVERY.vol00+10.par2"] {
            try Data("partial".utf8).write(to: folder.appendingPathComponent(name))
        }
        let token = ImageBuildCancellation()
        token.cancel()
        // Any executable will do: a canceled token stops it before it starts.
        XCTAssertThrowsError(try ParityRecoveryWriter.addRecovery(
            to: folder, percent: 10, par2: Self.sleepURL, cancellation: token)) {
            XCTAssertTrue($0 is CancellationError)
        }
        let left = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertEqual(left, ["photo.jpg"])
    }
}
