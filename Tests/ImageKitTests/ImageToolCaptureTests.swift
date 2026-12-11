#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import ImageKit

/// A tool that prints more than a pipe holds must not stall: both pipes drain while it runs.
final class ImageToolCaptureTests: XCTestCase {
    func testLargeStandardOutputIsCollected() throws {
        let run = try ImageToolProcess.runCapturing(
            executableURL: URL(fileURLWithPath: "/usr/bin/head"), arguments: ["-c", "300000", "/dev/zero"],
            captureStandardOutput: true)
        XCTAssertEqual(run.status, 0)
        XCTAssertEqual(run.standardOutput.count, 300_000)
    }

    func testLargeStandardErrorIsCollected() throws {
        // Thousands of missing paths: ls reports each on stderr, far past 64 KB.
        let paths = (0..<4000).map { "/nonexistent-krouton-\($0)-\(UUID().uuidString)" }
        let run = try ImageToolProcess.runCapturing(executableURL: URL(fileURLWithPath: "/bin/ls"), arguments: paths)
        XCTAssertNotEqual(run.status, 0)
        XCTAssertGreaterThan(run.standardError.count, 64 << 10)
        XCTAssertTrue(run.errorText.contains("nonexistent-krouton-3999"))
    }
}
