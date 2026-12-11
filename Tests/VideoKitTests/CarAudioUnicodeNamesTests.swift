import Foundation
@testable import VideoKit
import XCTest

// MARK: - MP3 CD Names And Tags Keep Their Letters

final class CarAudioUnicodeNamesTests: XCTestCase {
    func testDiscNameKeepsLettersOutsideAscii() {
        let source = URL(fileURLWithPath: "/tmp/01_raw_file.flac")
        var opts = CarAudioOptions()
        opts.profile = .vbrLong
        opts.zeroPadNumbers = true
        let named = CarAudioDiscPreparer.discName(for: source, index: 0, options: opts, trackTitle: "日本の歌 Ágætis")
        XCTAssertEqual(named, "001 - 日本の歌 Ágætis.mp3")
    }

    func testTheTitleTagKeepsLettersOutsideAscii() {
        var opts = CarAudioOptions()
        opts.profile = .cbr192
        let meta = CarAudioTrackMetadata(title: "日本の歌", artist: "Sigur Rós", album: nil, albumArtist: nil)
        let args = CarAudioDiscPreparer.ffmpegArguments(
            input: URL(fileURLWithPath: "/tmp/in.flac"), output: URL(fileURLWithPath: "/tmp/out.mp3"),
            options: opts, metadata: meta)
        XCTAssertTrue(args.contains("title=日本の歌"))
        XCTAssertTrue(args.contains("artist=Sigur Rós"))
    }
}
