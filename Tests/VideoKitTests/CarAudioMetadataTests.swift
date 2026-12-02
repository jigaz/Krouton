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
}
