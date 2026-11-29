#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import OpticalCore
@testable import VideoKit

/// Abort while an MP3 CD's folder is built: the file being converted is deleted, and no
/// further file starts. ffmpeg is never run; `runTool` stands in for it.
final class CarAudioCancelTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("CarAudioCancel_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for name in ["a.wav", "b.wav"] {
            try Data("RIFF".utf8).write(to: folder.appendingPathComponent(name))
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private var sources: [URL] { ["a.wav", "b.wav"].map { folder.appendingPathComponent($0) } }

    func testAStoppedConversionDeletesItsPartialFile() throws {
        var options = CarAudioOptions()
        options.profile = .cbr192
        let disc = folder.appendingPathComponent("Disc", isDirectory: true)
        var runs = 0
        XCTAssertThrowsError(try CarAudioDiscPreparer.prepare(
            sources: sources, options: options, into: disc, ffmpeg: URL(fileURLWithPath: "/usr/bin/true"),
            runTool: { _, arguments in
                runs += 1
                // What ffmpeg had written when Abort stopped it.
                try Data("partial".utf8).write(to: URL(fileURLWithPath: arguments.last ?? ""))
                throw CancellationError()
            })) {
            XCTAssertTrue($0 is CancellationError)
        }
        XCTAssertEqual(runs, 1, "no further file starts")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: disc.path), [])
    }

    func testCancelledBeforeAFileStopsTheCopies() throws {
        var options = CarAudioOptions()
        options.profile = .passthrough
        let disc = folder.appendingPathComponent("Disc", isDirectory: true)
        XCTAssertThrowsError(try CarAudioDiscPreparer.prepare(
            sources: sources, options: options, into: disc, ffmpeg: nil, isCancelled: { true })) {
            XCTAssertTrue($0 is CancellationError)
        }
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: disc.path)) ?? [], [])
    }
}
