#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import VideoKit

// MARK: - Which Engine Encodes, and With What

/// The software arguments stay byte for byte what they were; the media engine is chosen only
/// for 720p with room on the disc (1080p and 1080i stay on x264); and, where ffmpeg and a media engine are both
/// present, its stream is one the AVCHD files can be written from.
final class AVCHDEncodeTests: XCTestCase {
    private let source = URL(fileURLWithPath: "/in.mov")
    private let output = URL(fileURLWithPath: "/out.m2ts")

    func testSoftwareArgumentsAreUnchanged() {
        let expected = [
            "-y", "-hide_banner", "-nostdin", "-loglevel", "error", "-progress", "pipe:1", "-nostats",
            "-i", "/in.mov",
            "-map", "0:v:0", "-map", "0:a:0?", "-sn", "-dn",
            "-vf", "scale=1920:1080:force_original_aspect_ratio=decrease,pad=1920:1080:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=25,format=yuv420p",
            "-c:v", "libx264", "-preset", "medium", "-profile:v", "high",
            "-b:v", "15000k", "-x264-params",
            "bluray-compat=1:level=4.1:keyint=25:min-keyint=1:slices=4:aud=1:nal-hrd=vbr:vbv-maxrate=18000:vbv-bufsize=15000"
                + ":b-pyramid=strict:open-gop=0:fake-interlaced=1:pic-struct=1",
            "-c:a", "ac3", "-b:a", "448k", "-ar", "48000",
            "-af", "aformat=channel_layouts=stereo|5.1|mono",
            "-f", "mpegts", "-mpegts_m2ts_mode", "1",
            "/out.m2ts",
        ]
        XCTAssertEqual(AVCHDAuthoring.encodeArguments(source: source, output: output, format: .pal, videoKbps: 15_000), expected)
        XCTAssertEqual(AVCHDAuthoring.encodeArguments(source: source, output: output, format: .pal, videoKbps: 15_000, plan: .software),
                       expected)
    }

    func testHardwareArguments() {
        let plan = AVCHDAuthoring.EncodePlan(hardwareEncode: true, hardwareDecode: true)
        let arguments = AVCHDAuthoring.encodeArguments(source: source, output: output, format: .hd60, videoKbps: 18_000, plan: plan)
        let decode = arguments.firstIndex(of: "-hwaccel") ?? .max
        let input = arguments.firstIndex(of: "-i") ?? 0
        XCTAssertTrue(decode < input, "-hwaccel must come before the input")
        for pair in [["-c:v", "h264_videotoolbox"], ["-allow_sw", "0"], ["-level:v", "41"], ["-g", "60"],
                     ["-maxrate", "18000k"], ["-bsf:v", "h264_metadata=aud=insert"]] {
            XCTAssertTrue(zip(arguments, arguments.dropFirst()).contains { [$0, $1] == pair }, "\(pair)")
        }
        XCTAssertFalse(arguments.contains("libx264"))
        XCTAssertEqual(arguments.last, "/out.m2ts")
    }

    func testEncodePlan() {
        let full = AVCHDAuthoring.maxVideoKbps
        XCTAssertTrue(AVCHDAuthoring.encodePlan(format: .hd50, videoKbps: full, hardwareEncoder: true, hardwareDecoder: true).hardwareEncode)
        XCTAssertTrue(AVCHDAuthoring.encodePlan(format: .hd60, videoKbps: full, hardwareEncoder: true, hardwareDecoder: false).hardwareEncode)
        // 1080i needs x264's fake-interlaced flags.
        XCTAssertFalse(AVCHDAuthoring.encodePlan(format: .ntsc, videoKbps: full, hardwareEncoder: true, hardwareDecoder: true).hardwareEncode)
        XCTAssertFalse(AVCHDAuthoring.encodePlan(format: .pal, videoKbps: full, hardwareEncoder: true, hardwareDecoder: true).hardwareEncode)
        // A full disc: every bit counts, so x264.
        XCTAssertFalse(AVCHDAuthoring.encodePlan(format: .hd60, videoKbps: 9_000, hardwareEncoder: true, hardwareDecoder: true).hardwareEncode)
        XCTAssertEqual(AVCHDAuthoring.encodePlan(format: .hd60, videoKbps: full, hardwareEncoder: false, hardwareDecoder: false), .software)
        XCTAssertTrue(AVCHDAuthoring.encodePlan(format: .pal, videoKbps: 9_000, hardwareEncoder: false, hardwareDecoder: true).hardwareDecode)
    }

    /// 1080p at every frame rate stays on x264 (four slices and HRD, as Blu-ray asks) until a
    /// hardware-encoded 1080p disc is confirmed in a real player, even with room on the disc and
    /// a media engine; the source is still decoded in hardware.
    func testProgressive1080PicksX264() {
        let full = AVCHDAuthoring.maxVideoKbps
        for format in [BDMVVideoFormat.film, .cinema] {
            XCTAssertFalse(format.interlaced)
            XCTAssertFalse(AVCHDAuthoring.mediaEngineEncodes(format), "\(format.framesPerSecond)")
            let plan = AVCHDAuthoring.encodePlan(format: format, videoKbps: full, hardwareEncoder: true, hardwareDecoder: true)
            XCTAssertFalse(plan.hardwareEncode, "\(format.framesPerSecond)")
            XCTAssertTrue(plan.hardwareDecode)
            let arguments = AVCHDAuthoring.encodeArguments(source: source, output: output, format: format, videoKbps: full, plan: plan)
            XCTAssertTrue(arguments.contains("libx264"))
            XCTAssertFalse(arguments.contains("h264_videotoolbox"))
            XCTAssertTrue(arguments.contains { $0.contains("slices=4") && $0.contains("nal-hrd=vbr") })
        }
        XCTAssertTrue(AVCHDAuthoring.mediaEngineEncodes(.hd50))
        XCTAssertTrue(AVCHDAuthoring.mediaEngineEncodes(.hd60))
    }

    // MARK: - With ffmpeg

    private func makeClip(_ ffmpeg: URL, in folder: URL, size: String = "1920x1080", rate: String = "24000/1001",
                          name: String = "film.mp4") throws -> URL {
        let clip = folder.appendingPathComponent(name)
        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = ["-y", "-nostdin", "-hide_banner", "-loglevel", "error",
                             "-f", "lavfi", "-i", "testsrc2=size=\(size):rate=\(rate)",
                             "-f", "lavfi", "-i", "sine=frequency=440:sample_rate=48000",
                             "-t", "3", "-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", clip.path]
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0)
        return clip
    }

    /// The media engine's stream on a 720p59.94 clip, the only formats it encodes (skipped
    /// without ffmpeg or a hardware encoder; most CI runners are virtual machines without one):
    /// High profile at level 4.1, access-unit delimiters, and a key frame every second that the
    /// analyzer finds.
    func testMediaEngineStreamIsBlurayShaped() throws {
        guard let ffmpeg = DVDVideoIFORelinker.locateFFmpegExecutable() else { throw XCTSkip("ffmpeg isn't installed") }
        guard VideoHardware.hasH264Encoder else { throw XCTSkip("this Mac has no hardware H.264 encoder") }
        let folder = try DVDShrinkFixtures.temporaryFolder("AVCHDMediaEngine")
        defer { try? FileManager.default.removeItem(at: folder) }
        let clip = try makeClip(ffmpeg, in: folder, size: "1280x720", rate: "60000/1001", name: "hd60.mp4")
        let stream = folder.appendingPathComponent("00000.m2ts")
        let plan = AVCHDAuthoring.EncodePlan(hardwareEncode: true, hardwareDecode: VideoHardware.hasH264Decoder)
        try AVCHDAuthoring.encode(
            ffmpeg: ffmpeg,
            arguments: AVCHDAuthoring.encodeArguments(source: clip, output: stream, format: .hd60, videoKbps: 18_000, plan: plan),
            duration: 3, file: clip.lastPathComponent, isCancelled: { false }) { _ in }

        let analysis = try M2TSAnalyzer.analyze(url: stream)
        XCTAssertEqual(analysis.videoCoding, 0x1B)
        XCTAssertGreaterThanOrEqual(analysis.entryPoints.count, 3)
        let bytes = [UInt8](try Data(contentsOf: stream))
        // NAL types by their low five bits: VideoToolbox writes nal_ref_idc 1 (0x27 for an SPS).
        let sps = try XCTUnwrap(Self.findNAL(type: 7, in: bytes), "a sequence parameter set")
        XCTAssertEqual(bytes[sps + 4], 100, "High profile")
        XCTAssertEqual(bytes[sps + 6], 41, "level 4.1")
        XCTAssertNotNil(Self.findNAL(type: 9, in: bytes), "access-unit delimiters")
    }

    /// The whole pipeline on a short 23.976 clip, which x264 encodes on every Mac.
    func testAuthorsAProgressiveClip() throws {
        guard let ffmpeg = DVDVideoIFORelinker.locateFFmpegExecutable() else { throw XCTSkip("ffmpeg isn't installed") }
        let folder = try DVDShrinkFixtures.temporaryFolder("AVCHDProgressive")
        defer { try? FileManager.default.removeItem(at: folder) }
        let clip = try makeClip(ffmpeg, in: folder)
        let disc = try AVCHDAuthoring.author(sources: [clip], into: folder.appendingPathComponent("disc"), capacityBytes: 4_700_000_000)
        XCTAssertEqual(disc.clips.count, 1)
        XCTAssertEqual(disc.clips.first?.format, .film)
        XCTAssertGreaterThan(disc.clips.first?.analysis.entryPoints.count ?? 0, 1)
    }

    /// The whole pipeline on a short 720p59.94 clip: the media engine where the Mac has one
    /// (falling back to x264 if it can't open), x264 elsewhere.
    func testAuthorsA720pClip() throws {
        guard let ffmpeg = DVDVideoIFORelinker.locateFFmpegExecutable() else { throw XCTSkip("ffmpeg isn't installed") }
        let folder = try DVDShrinkFixtures.temporaryFolder("AVCHD720p")
        defer { try? FileManager.default.removeItem(at: folder) }
        let clip = try makeClip(ffmpeg, in: folder, size: "1280x720", rate: "60000/1001", name: "hd60.mp4")
        let disc = try AVCHDAuthoring.author(sources: [clip], into: folder.appendingPathComponent("disc"), capacityBytes: 4_700_000_000)
        XCTAssertEqual(disc.clips.count, 1)
        XCTAssertEqual(disc.clips.first?.format, .hd60)
        XCTAssertGreaterThan(disc.clips.first?.analysis.entryPoints.count ?? 0, 1)
    }

    /// Where the first NAL unit of `type` starts (at its 00 00 01 start code).
    private static func findNAL(type: UInt8, in bytes: [UInt8]) -> Int? {
        guard bytes.count > 7 else { return nil }
        for i in 0..<(bytes.count - 7) where bytes[i] == 0 && bytes[i + 1] == 0 && bytes[i + 2] == 1
            && bytes[i + 3] & 0x80 == 0 && bytes[i + 3] & 0x1F == type {
            return i
        }
        return nil
    }
}
