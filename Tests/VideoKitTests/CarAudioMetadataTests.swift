import Foundation
@testable import VideoKit
import XCTest

final class CarAudioMetadataTests: XCTestCase {
    func testDiscNameUsesEditedTrackTitleAndSanitizesCharacters() {
        let source = URL(fileURLWithPath: "/tmp/01_raw_file.flac")
        var opts = CarAudioOptions()
        opts.profile = .vbrLong
        opts.zeroPadNumbers = true

        let named = CarAudioDiscPreparer.discName(
            for: source, index: 2, options: opts, trackTitle: "Track: A/B*C?"
        )
        XCTAssertEqual(named, "003 - Track_ A_B_C_.mp3")

        let fallback = CarAudioDiscPreparer.discName(for: source, index: 2, options: opts, trackTitle: "  ")
        XCTAssertEqual(fallback, "003 - 01_raw_file.mp3")
    }

    func testFFmpegArgumentsIncludeEditedMetadataTags() {
        let input = URL(fileURLWithPath: "/tmp/in.flac")
        let output = URL(fileURLWithPath: "/tmp/out.mp3")
        var opts = CarAudioOptions()
        opts.profile = .cbr192
        opts.enforceID3v23 = true
        let meta = CarAudioTrackMetadata(
            title: "Highway Star",
            artist: "Deep Purple",
            album: "Machine Head",
            albumArtist: "Deep Purple"
        )

        let args = CarAudioDiscPreparer.ffmpegArguments(input: input, output: output, options: opts, metadata: meta)
        XCTAssertTrue(args.contains("title=Highway Star"))
        XCTAssertTrue(args.contains("artist=Deep Purple"))
        XCTAssertTrue(args.contains("album=Machine Head"))
        XCTAssertTrue(args.contains("album_artist=Deep Purple"))
        XCTAssertTrue(args.contains("192k"))
    }

    func testTitlesFollowTheirFilesWhenASourceIsSkipped() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = dir.appendingPathComponent("a.mp3"), second = dir.appendingPathComponent("b.mp3")
        try Data([1]).write(to: first)
        try Data([2]).write(to: second)
        let missing = dir.appendingPathComponent("gone.mp3")
        var opts = CarAudioOptions()
        opts.profile = .passthrough
        opts.zeroPadNumbers = false
        opts.generateM3U = false

        let out = try CarAudioDiscPreparer.prepare(
            sources: [first, missing, second], options: opts, into: dir.appendingPathComponent("Disc"), ffmpeg: nil,
            trackMetadata: [
                first.standardizedFileURL: [CarAudioTrackMetadata(title: "Ay")],
                missing.standardizedFileURL: [CarAudioTrackMetadata(title: "Gone")],
                second.standardizedFileURL: [CarAudioTrackMetadata(title: "Bee")],
            ])
        let names = try FileManager.default.contentsOfDirectory(atPath: out.path).sorted()
        XCTAssertEqual(names, ["Ay.mp3", "Bee.mp3"])
    }

    func testTracksWithTheSameTitleKeepSeparateFiles() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let first = dir.appendingPathComponent("a.mp3"), second = dir.appendingPathComponent("b.mp3")
        try Data([1]).write(to: first)
        try Data([2]).write(to: second)
        var opts = CarAudioOptions()
        opts.profile = .passthrough
        opts.zeroPadNumbers = false
        opts.generateM3U = false

        let out = try CarAudioDiscPreparer.prepare(
            sources: [first, second], options: opts, into: dir.appendingPathComponent("Disc"), ffmpeg: nil,
            trackMetadata: [
                first.standardizedFileURL: [CarAudioTrackMetadata(title: "Intro")],
                second.standardizedFileURL: [CarAudioTrackMetadata(title: "intro")],
            ])
        let names = try FileManager.default.contentsOfDirectory(atPath: out.path).sorted()
        XCTAssertEqual(names, ["Intro.mp3", "intro (2).mp3"])
    }
}
