import AudioToolbox
import Foundation
import XCTest
@testable import AudioKit

/// Rips tracks of a folder laid out as macOS mounts an audio CD (`.TOC.plist` and AIFF files).
final class RipOneTrackTests: XCTestCase {
    private var root: URL!
    private var mount: URL { root.appendingPathComponent("Audio CD", isDirectory: true) }
    private static let frames = 2 * 75 * 588

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("RipOneTrack_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: mount, withIntermediateDirectories: true)
        try insertDisc(starts: [0, 150], leadout: 300)
        for number in 1...2 {
            try Self.aiff(Self.samples(seed: number)).write(to: mount.appendingPathComponent("\(number) Audio Track.aiff"))
        }
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func insertDisc(starts: [Int], leadout: Int) throws {
        let tracks = starts.enumerated().map { ["Point": $0.offset + 1, "Start Block": $0.element] }
        let session: [String: Any] = ["First Track": 1, "Last Track": starts.count, "Leadout Block": leadout, "Track Array": tracks]
        try PropertyListSerialization.data(fromPropertyList: ["Sessions": [session]], format: .xml, options: 0)
            .write(to: mount.appendingPathComponent(".TOC.plist"))
    }

    /// 16-bit stereo samples, little-endian, as rip logs take their CRC-32.
    private static func samples(seed: Int) -> [UInt8] {
        (0..<frames * 4).map { UInt8(truncatingIfNeeded: ($0 * 31 + seed * 7) ^ ($0 >> 9)) }
    }

    private static func aiff(_ samples: [UInt8]) -> Data {
        func big(_ value: Int, _ bytes: Int) -> [UInt8] {
            (0..<bytes).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
        }
        var swapped = samples
        for i in stride(from: 0, to: swapped.count, by: 2) { swapped.swapAt(i, i + 1) }
        var file = Array("FORM".utf8) + big(4 + 26 + 16 + samples.count, 4) + Array("AIFF".utf8)
        file += Array("COMM".utf8) + big(18, 4) + big(2, 2) + big(samples.count / 4, 4) + big(16, 2)
        file += [0x40, 0x0E, 0xAC, 0x44, 0, 0, 0, 0, 0, 0]
        file += Array("SSND".utf8) + big(samples.count + 8, 4) + big(0, 8) + swapped
        return Data(file)
    }

    private func disc() throws -> MountedAudioCDSnapshot {
        try XCTUnwrap(MountedAudioCDReader.audioCD(mountedAt: mount.path))
    }

    private func folder(_ cd: MountedAudioCDSnapshot) throws -> RipFolder {
        try RipFolder.open(forDisc: cd.musicBrainzDiscID, album: "Hits", in: root)
    }

    private func names(in folder: RipFolder) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.url.path).sorted()
    }

    // MARK: - Tests

    func testEveryFormatHoldsTheWholeTrack() throws {
        let cd = try disc()
        let target = try folder(cd)
        let expected = String(format: "%08X", CRC32.checksum(of: Self.samples(seed: 2)))
        for codec in RipCodec.allCases {
            let result = try MountedAudioCDReader.extractSingleTrack(
                track: cd.tracks[1], of: cd, codec: codec, into: target, fileStem: "Artist/02: B")
            XCTAssertEqual(result.crc32Hex, expected, codec.rawValue)
            XCTAssertEqual(result.outputURL, target.url.appendingPathComponent("Artist/02- B.\(codec.fileExtension)"))
            var file: ExtAudioFileRef?
            XCTAssertEqual(ExtAudioFileOpenURL(result.outputURL as CFURL, &file), noErr)
            let opened = try XCTUnwrap(file)
            defer { ExtAudioFileDispose(opened) }
            var length: Int64 = 0
            var size = UInt32(MemoryLayout<Int64>.size)
            XCTAssertEqual(ExtAudioFileGetProperty(opened, kExtAudioFileProperty_FileLengthFrames, &size, &length), noErr)
            XCTAssertEqual(length, Int64(Self.frames), codec.rawValue)
        }
    }

    func testAnEarlierRipIsReplacedOnlyByACompleteOne() throws {
        let cd = try disc()
        let target = try folder(cd)
        let earlier = target.url.appendingPathComponent("01.wav")
        try Data("earlier".utf8).write(to: earlier)

        XCTAssertThrowsError(try MountedAudioCDReader.extractSingleTrack(
            track: cd.tracks[0], of: cd, codec: .wav, into: target, fileStem: "01", shouldCancel: { true })) {
            XCTAssertEqual($0 as? AudioRipError, .canceled)
        }
        XCTAssertEqual(try Data(contentsOf: earlier), Data("earlier".utf8))
        XCTAssertEqual(try names(in: target), ["01.wav"], "nothing unfinished is left")

        _ = try MountedAudioCDReader.extractSingleTrack(track: cd.tracks[0], of: cd, codec: .wav, into: target, fileStem: "01")
        XCTAssertGreaterThanOrEqual(try Data(contentsOf: earlier).count, Self.frames * 4)
        XCTAssertEqual(try names(in: target), ["01.wav"])
    }

    func testATrackThatCantBeOpenedLeavesTheEarlierRip() throws {
        let cd = try disc()
        let target = try folder(cd)
        let earlier = target.url.appendingPathComponent("01.flac")
        try Data("earlier".utf8).write(to: earlier)
        try FileManager.default.removeItem(at: cd.tracks[0].sourceAIFFURL)
        XCTAssertThrowsError(try MountedAudioCDReader.extractSingleTrack(
            track: cd.tracks[0], of: cd, codec: .flac, into: target, fileStem: "01"))
        XCTAssertEqual(try Data(contentsOf: earlier), Data("earlier".utf8))
        XCTAssertEqual(try names(in: target), ["01.flac"])
    }

    func testAnotherDiscAtTheSamePathIsntRippedUnderTheOldNames() throws {
        let cd = try disc()
        let target = try folder(cd)
        try insertDisc(starts: [0, 200], leadout: 400)
        XCTAssertFalse(MountedAudioCDReader.isStillMounted(cd))
        XCTAssertThrowsError(try MountedAudioCDReader.extractSingleTrack(track: cd.tracks[0], of: cd, codec: .aiff, into: target)) {
            XCTAssertEqual($0 as? AudioRipError, .discChanged)
        }
        XCTAssertEqual(try names(in: target), [])
    }
}
