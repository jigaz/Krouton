import Foundation
import XCTest
@testable import VideoKit

/// Extract Video Disc: a title is saved whole or not at all, and no earlier file is replaced.
final class TitleExtractionTests: XCTestCase {
    private var root: URL!
    private var output: URL { root.appendingPathComponent("DVD_VIDEO/DVD_VIDEO TITLE_01.mkv") }
    private var segments: [URL] { ["1.VOB", "2.VOB"].map { root.appendingPathComponent($0) } }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("TitleExtraction_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data(repeating: 1, count: 3_000_000).write(to: segments[0])
        try Data(repeating: 2, count: 1_000_001).write(to: segments[1])
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func put(_ text: String, at url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func saved() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: output.deletingLastPathComponent().path)) ?? []).sorted()
    }

    // MARK: - Names

    func testAnotherDiscWithTheSameLabelGetsItsOwnFolder() throws {
        func paths(_ ids: [String], asMKV: Bool, label: String = "DVD VIDEO") -> [String: String] {
            OpticalDiscVolumeScanner.outputURLs(
                titles: Dictionary(uniqueKeysWithValues: ids.map { ($0, segments) }), asMKV: asMKV, volumeLabel: label, in: root)
                .mapValues { String($0.path.dropFirst(root.path.count + 1)) }
        }
        XCTAssertEqual(paths(["T1"], asMKV: false), ["T1": "DVD VIDEO/DVD_VIDEO_T1.mpg"])
        XCTAssertEqual(paths(["T1"], asMKV: true), ["T1": "DVD VIDEO/DVD VIDEO T1.mkv"])
        try put("first disc", at: root.appendingPathComponent("DVD VIDEO/DVD VIDEO T1.mkv"))
        XCTAssertEqual(paths(["T1", "T2"], asMKV: true),
                       ["T1": "DVD VIDEO 2/DVD VIDEO T1.mkv", "T2": "DVD VIDEO 2/DVD VIDEO T2.mkv"], "one disc's titles stay together")
        XCTAssertEqual(paths(["T2"], asMKV: true), ["T2": "DVD VIDEO/DVD VIDEO T2.mkv"], "another title joins the first")
        XCTAssertEqual(paths(["T1"], asMKV: true, label: ".."), ["T1": "Video Disc/Video Disc T1.mkv"])
        try put("a file", at: root.appendingPathComponent("FILM"))
        XCTAssertEqual(paths(["T1"], asMKV: true, label: "FILM"), ["T1": "FILM 2/FILM T1.mkv"])
    }

    // MARK: - Joining Segments

    private func join(_ parts: [URL], shouldCancel: () -> Bool = { false }) throws -> (outputURL: URL, bytesWritten: Int64) {
        try OpticalDiscVolumeScanner.extractTitleSegments(parts, to: output, shouldCancel: shouldCancel, onProgress: { _ in })
    }

    func testSegmentsAreJoined() throws {
        let result = try join(segments)
        XCTAssertEqual(result.bytesWritten, 4_000_001)
        XCTAssertEqual(try Data(contentsOf: result.outputURL), try Data(contentsOf: segments[0]) + Data(contentsOf: segments[1]))
        XCTAssertEqual(saved(), [output.lastPathComponent])
    }

    func testStopLeavesNoPartOfATitle() {
        var checks = 0
        XCTAssertThrowsError(try join(segments, shouldCancel: { checks += 1; return checks > 2 })) {
            XCTAssertTrue($0 is CancellationError)
        }
        XCTAssertEqual(saved(), [])
    }

    func testASegmentThatCantBeReadLeavesTheEarlierFile() throws {
        try put("earlier", at: output)
        XCTAssertThrowsError(try join(segments + [root.appendingPathComponent("3.VOB")]))
        XCTAssertEqual(saved(), [output.lastPathComponent])
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "earlier")
    }

    func testANameTakenMeanwhileIsntReplaced() throws {
        try put("earlier", at: output)
        XCTAssertEqual(try join(segments).outputURL.lastPathComponent, "DVD_VIDEO TITLE_01 2.mkv")
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "earlier")
    }

    func testATitleWithNothingInItIsAnError() throws {
        try Data().write(to: segments[0])
        XCTAssertThrowsError(try join([segments[0]]))
        XCTAssertEqual(saved(), [])
    }

    // MARK: - ffmpeg

    /// Runs the remux with a script in ffmpeg's place. Its last argument is the output file.
    private func remux(_ script: String, shouldCancel: () -> Bool = { false }) throws -> (outputURL: URL, bytesWritten: Int64) {
        let tool = root.appendingPathComponent("ffmpeg")
        try Data("#!/bin/sh\nfor out; do :; done\n\(script)\n".utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tool.path)
        return try OpticalDiscVolumeScanner.remuxTitleToMKV(
            segments: segments, outputURL: output, ffmpegURL: tool, shouldCancel: shouldCancel)
    }

    func testARemuxedTitleIsMovedIntoPlace() throws {
        XCTAssertEqual(try remux("printf film > \"$out\"").bytesWritten, 4)
        XCTAssertEqual(saved(), [output.lastPathComponent])
    }

    /// What ffmpeg 6 prints, and exits with, when a read fails: the file so far looks finished.
    func testAReadErrorFFmpegExitsZeroAfterIsStillAnError() throws {
        try put("earlier", at: output)
        XCTAssertThrowsError(try remux("""
        printf film > "$out"
        echo '[in#0/mpeg @ 0x1] Error during demuxing: Input/output error' >&2
        exit 0
        """)) { XCTAssertEqual($0 as? OpticalDiscVolumeScanner.ExtractionError, .damaged) }
        XCTAssertEqual(saved(), [output.lastPathComponent])
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), "earlier")
    }

    func testFFmpegsOwnErrorIsShown() {
        XCTAssertThrowsError(try remux("echo 'Unknown stream' >&2; exit 1")) {
            XCTAssertEqual($0.localizedDescription, "Unknown stream")
        }
        XCTAssertThrowsError(try remux("echo 'av_write: No space left on device' >&2; exit 1")) {
            XCTAssertEqual($0 as? OpticalDiscVolumeScanner.ExtractionError, .diskFull)
        }
        // A full disk leaves no room for the message, only ffmpeg's exit status.
        XCTAssertThrowsError(try remux("exit 228")) {
            XCTAssertEqual($0 as? OpticalDiscVolumeScanner.ExtractionError, .diskFull)
        }
        XCTAssertEqual(saved(), [])
    }

    func testStopEndsFFmpegAndLeavesNothing() {
        let start = Date()
        XCTAssertThrowsError(try remux("printf part > \"$out\"; exec sleep 60", shouldCancel: { Date().timeIntervalSince(start) > 0.3 })) {
            XCTAssertTrue($0 is CancellationError)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
        XCTAssertEqual(saved(), [])
    }
}
