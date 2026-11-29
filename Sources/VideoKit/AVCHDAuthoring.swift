import Foundation

// MARK: - AVCHD / BD-on-DVD Authoring

/// A finished `BDMV` + `CERTIFICATE` folder, ready to be put on a UDF 2.50 disc.
public struct AVCHDDisc: Sendable, Equatable {
    /// The folder holding `BDMV` and `CERTIFICATE`.
    public let root: URL
    /// The clips, in play order.
    public let clips: [BDMVClip]
    /// The video bitrate the clips were encoded at.
    public let videoKbps: Int
}

/// Why authoring stopped. The descriptions are for the user.
public enum AVCHDError: Error, LocalizedError, Sendable, Equatable {
    case ffmpegMissing
    case noSources
    case tooLong(minutes: Int)
    case encodeFailed(file: String, message: String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .ffmpegMissing:
            return "Making a high-definition disc needs ffmpeg. Install it (for example: brew install ffmpeg) and try again."
        case .noSources:
            return "Add at least one video file first."
        case .tooLong(let minutes):
            return "\(minutes) minutes of high-definition video won't fit this disc at a watchable quality. Use a dual-layer DVD or fewer clips."
        case .encodeFailed(let file, let message):
            return "ffmpeg couldn't convert \(file): \(message)"
        case .cancelled:
            return "Canceled."
        }
    }
}

/// Turns ordinary video files into an AVCHD disc that Blu-ray players with AVCHD support play
/// from a DVD: each file is converted to Blu-ray H.264 + AC-3 in a 192-byte-packet
/// `.m2ts`, then analyzed so the playlist and clip files carry its real times and key frames.
public enum AVCHDAuthoring {
    /// AVCHD on DVD caps the video at 18 Mbit/s.
    public static let maxVideoKbps = 18_000
    static let minVideoKbps = 4_000
    static let audioKbps = 448

    /// Reports progress (0 to 1) and a status line.
    public typealias Progress = @Sendable (_ fraction: Double, _ status: String) -> Void

    /// Builds the disc folder in `root` (which must be empty or not exist yet).
    public static func author(
        sources: [URL],
        into root: URL,
        capacityBytes: Int64,
        progress: Progress = { _, _ in },
        isCancelled: @escaping @Sendable () -> Bool = { false }
    ) throws -> AVCHDDisc {
        guard !sources.isEmpty else { throw AVCHDError.noSources }
        guard let ffmpeg = DVDVideoIFORelinker.locateFFmpegExecutable() else { throw AVCHDError.ffmpegMissing }
        let ffprobe = ffmpeg.deletingLastPathComponent().appendingPathComponent("ffprobe")
        let probes = sources.map { probe($0, ffprobe: ffprobe) }
        let totalSeconds = probes.map(\.duration).reduce(0, +)
        let videoKbps = try fittingBitrate(seconds: totalSeconds, capacityBytes: capacityBytes)

        let fm = FileManager.default
        let bdmv = root.appendingPathComponent("BDMV")
        for dir in ["PLAYLIST", "CLIPINF", "STREAM", "AUXDATA", "BDJO", "JAR", "META", "BACKUP/PLAYLIST", "BACKUP/CLIPINF", "BACKUP/BDJO"] {
            try fm.createDirectory(at: bdmv.appendingPathComponent(dir), withIntermediateDirectories: true)
        }
        try fm.createDirectory(at: root.appendingPathComponent("CERTIFICATE/BACKUP"), withIntermediateDirectories: true)

        // One format for the whole title: players handle a change of frame rate between play
        // items badly, so every clip is converted to the first one's.
        let format = BDMVVideoFormat.nearest(framesPerSecond: probes[0].framesPerSecond)
        var plan = encodePlan(format: format, videoKbps: videoKbps,
                              hardwareEncoder: VideoHardware.hasH264Encoder, hardwareDecoder: VideoHardware.hasH264Decoder)
        var clips: [BDMVClip] = []
        var doneSeconds = 0.0
        for (index, source) in sources.enumerated() {
            let name = String(format: "%05d", index)
            let output = bdmv.appendingPathComponent("STREAM/\(name).m2ts")
            let span = max(probes[index].duration, 1)
            let base = doneSeconds
            // The media engine first when the plan allows it; if ffmpeg can't open it (busy,
            // an older ffmpeg, a virtual machine), x264 converts this clip and the rest, as before.
            while true {
                do {
                    try encode(
                        ffmpeg: ffmpeg,
                        arguments: encodeArguments(source: source, output: output, format: format, videoKbps: videoKbps, plan: plan),
                        duration: span,
                        file: source.lastPathComponent,
                        isCancelled: isCancelled
                    ) { seconds in
                        progress(min(0.99, (base + seconds) / max(totalSeconds, 1)), "Converting \(source.lastPathComponent)")
                    }
                    break
                } catch AVCHDError.encodeFailed(_, _) where plan != .software {
                    plan = .software
                }
            }
            doneSeconds += span
            let analysis = try M2TSAnalyzer.analyze(url: output)
            let rate = UInt32((videoKbps + videoKbps / 10 + audioKbps + 640) * 1000 / 8)
            let clip = BDMVClip(name: name, analysis: analysis, format: format, recordingRate: rate)
            clips.append(clip)
            let info = BDMVWriter.clipInfo(clip)
            try info.write(to: bdmv.appendingPathComponent("CLIPINF/\(name).clpi"))
            try info.write(to: bdmv.appendingPathComponent("BACKUP/CLIPINF/\(name).clpi"))
        }
        let files: [(String, Data)] = [
            ("index.bdmv", BDMVWriter.index(format: clips[0].format)),
            ("MovieObject.bdmv", BDMVWriter.movieObject()),
            ("PLAYLIST/00000.mpls", BDMVWriter.playlist(clips: clips)),
        ]
        for (path, data) in files {
            try data.write(to: bdmv.appendingPathComponent(path))
            try data.write(to: bdmv.appendingPathComponent("BACKUP/\(path)"))
        }
        progress(1, "Disc folder ready")
        return AVCHDDisc(root: root, clips: clips, videoKbps: videoKbps)
    }

    /// The highest video bit rate (up to 18 Mbit/s) at which `seconds` of video fits, leaving
    /// room for audio and the transport stream's packet overhead.
    public static func fittingBitrate(seconds: Double, capacityBytes: Int64) throws -> Int {
        let usable = Double(capacityBytes) * 0.97 * 188 / 192 * 0.94 // file system, packets, muxing
        let kbps = Int(usable * 8 / max(seconds, 1) / 1000) - audioKbps
        guard kbps >= minVideoKbps else { throw AVCHDError.tooLong(minutes: Int((seconds / 60).rounded(.up))) }
        return min(maxVideoKbps, kbps)
    }

    // MARK: - Encoder Choice

    /// Which of the Mac's engines an encode uses.
    struct EncodePlan: Sendable, Equatable {
        /// `h264_videotoolbox` (the media engine) instead of x264.
        var hardwareEncode: Bool
        /// `-hwaccel videotoolbox`: the source is decoded by the media engine where it can be.
        var hardwareDecode: Bool

        /// x264 and software decoding: what every Mac can run.
        static let software = EncodePlan(hardwareEncode: false, hardwareDecode: false)
    }

    /// The media engine encodes only the 720p formats (owner's decision, 2026-11-28). It writes
    /// one slice per picture and no HRD parameters, and Blu-ray asks 1080 lines for four slices
    /// and `nal-hrd`, which x264's `bluray-compat` writes; so 1080p at every frame rate stays on
    /// x264 until a hardware-encoded 1080p disc is confirmed in a real Blu-ray player (1080i
    /// needs x264's "fake interlaced" flags anyway). It is also used only when the clips leave
    /// room on the disc at the 18 Mbit/s ceiling. Then its rate limit (18 Mbit/s in every second)
    /// keeps the size within what was planned whatever its average does, and the bit rate is high
    /// enough that its quality matches x264's. When bits are tight, x264's better quality per bit
    /// wins.
    static func encodePlan(format: BDMVVideoFormat, videoKbps: Int, hardwareEncoder: Bool, hardwareDecoder: Bool) -> EncodePlan {
        EncodePlan(hardwareEncode: hardwareEncoder && mediaEngineEncodes(format) && videoKbps >= maxVideoKbps,
                   hardwareDecode: hardwareDecoder)
    }

    /// The formats the media engine may encode: 720p (50 and 59.94), which are progressive and
    /// outside Blu-ray's slice rule for 1080 lines.
    static func mediaEngineEncodes(_ format: BDMVVideoFormat) -> Bool {
        format.height == 720 && !format.interlaced
    }

    /// The ffmpeg arguments for one clip: x264 in Blu-ray-compatible mode (level 4.1, one-second
    /// GOPs, four slices, access-unit delimiters, VBV within the Blu-ray limits), AC-3 at 448 kbit/s,
    /// scaled and padded to the format's frame size, in a 192-byte-packet transport stream.
    public static func encodeArguments(source: URL, output: URL, format: BDMVVideoFormat, videoKbps: Int) -> [String] {
        encodeArguments(source: source, output: output, format: format, videoKbps: videoKbps, plan: .software)
    }

    /// The same, for `plan`. The media engine gets High profile, level 4.1, one-second closed
    /// GOPs, its peak capped like x264's VBV, and access-unit delimiters added by
    /// `h264_metadata`; `-allow_sw 0` makes ffmpeg fail rather than quietly use Apple's slower
    /// software encoder, so the caller falls back to x264.
    static func encodeArguments(source: URL, output: URL, format: BDMVVideoFormat, videoKbps: Int, plan: EncodePlan) -> [String] {
        let keyint = Int(format.framesPerSecond.rounded())
        let maxrate = min(maxVideoKbps, videoKbps + videoKbps / 4)
        let (w, h) = (format.width, format.height)
        var arguments = ["-y", "-hide_banner", "-nostdin", "-loglevel", "error", "-progress", "pipe:1", "-nostats"]
        if plan.hardwareDecode {
            arguments += ["-hwaccel", "videotoolbox"]
        }
        arguments += [
            "-i", source.path,
            "-map", "0:v:0", "-map", "0:a:0?", "-sn", "-dn",
            "-vf", "scale=\(w):\(h):force_original_aspect_ratio=decrease,pad=\(w):\(h):(ow-iw)/2:(oh-ih)/2,setsar=1,fps=\(format.ffmpegRate),format=yuv420p",
        ]
        if plan.hardwareEncode {
            arguments += [
                "-c:v", "h264_videotoolbox", "-allow_sw", "0", "-profile:v", "high", "-level:v", "41",
                "-b:v", "\(videoKbps)k", "-maxrate", "\(maxrate)k", "-g", "\(keyint)",
                "-bsf:v", "h264_metadata=aud=insert",
            ]
        } else {
            var x264 = "bluray-compat=1:level=4.1:keyint=\(keyint):min-keyint=1:slices=4:aud=1:nal-hrd=vbr"
                + ":vbv-maxrate=\(maxrate):vbv-bufsize=15000:b-pyramid=strict:open-gop=0"
            if format.interlaced {
                x264 += ":fake-interlaced=1:pic-struct=1"
            }
            arguments += [
                "-c:v", "libx264", "-preset", "medium", "-profile:v", "high",
                "-b:v", "\(videoKbps)k", "-x264-params", x264,
            ]
        }
        arguments += [
            "-c:a", "ac3", "-b:a", "\(audioKbps)k", "-ar", "48000",
            "-af", "aformat=channel_layouts=stereo|5.1|mono",
            "-f", "mpegts", "-mpegts_m2ts_mode", "1",
            output.path,
        ]
        return arguments
    }

    // MARK: - ffprobe and ffmpeg

    struct Probe: Equatable {
        var framesPerSecond = 23.976
        var duration = 0.0
    }

    /// Frame rate and duration from ffprobe, if it is installed next to ffmpeg.
    static func probe(_ url: URL, ffprobe: URL) -> Probe {
        var result = Probe()
        guard FileManager.default.isExecutableFile(atPath: ffprobe.path) else { return result }
        let process = Process()
        process.executableURL = ffprobe
        process.qualityOfService = .userInitiated
        process.arguments = ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=r_frame_rate:format=duration",
                             "-of", "default=noprint_wrappers=1", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return result }
        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        for line in text.split(separator: "\n") {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            if parts[0] == "r_frame_rate" {
                let ratio = parts[1].split(separator: "/").compactMap { Double($0) }
                if ratio.count == 2, ratio[1] > 0 { result.framesPerSecond = ratio[0] / ratio[1] }
            } else if parts[0] == "duration", let seconds = Double(parts[1]) {
                result.duration = seconds
            }
        }
        return result
    }

    /// Runs one conversion, reporting seconds done from ffmpeg's `-progress` lines. At
    /// user-initiated QoS, so the encode keeps the performance cores while the user waits.
    static func encode(
        ffmpeg: URL,
        arguments: [String],
        duration: Double,
        file: String,
        isCancelled: @escaping @Sendable () -> Bool,
        progress: (Double) -> Void
    ) throws {
        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = arguments
        process.qualityOfService = .userInitiated
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        let reader = out.fileHandleForReading
        var buffer = ""
        while true {
            if isCancelled() {
                process.terminate()
                process.waitUntilExit()
                throw AVCHDError.cancelled
            }
            let data = reader.availableData
            if data.isEmpty { break }
            buffer += String(decoding: data, as: UTF8.self)
            while let newline = buffer.firstIndex(of: "\n") {
                let line = buffer[..<newline]
                if line.hasPrefix("out_time_us="), let us = Double(line.dropFirst(12)) {
                    progress(min(duration, us / 1_000_000))
                }
                buffer.removeSubrange(...newline)
            }
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let message = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .split(separator: "\n").last.map(String.init) ?? "exit \(process.terminationStatus)"
            throw AVCHDError.encodeFailed(file: file, message: message)
        }
    }
}
