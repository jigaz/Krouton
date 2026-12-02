import Foundation

// MARK: - Car-Safe MP3 Disc Options

/// What the MP3 CD workspace's switches do to the files before they are burned.
public struct CarAudioOptions: Sendable, Equatable, Codable {
    /// How the files are encoded. The raw values are saved.
    public enum Profile: String, Sendable, Equatable, Codable, CaseIterable {
        /// 320 kbps constant bit rate: the form MP3 head units play most reliably.
        case cbr320
        /// 192 kbps constant bit rate: about 1.7 times as much music per disc.
        case cbr192
        /// LAME VBR quality 6 (about 115 kbps): the most music per disc.
        case vbrLong
        /// The files as they are, renamed and listed but not converted.
        case passthrough
    }

    /// The encoding.
    public var profile: Profile = .cbr320
    /// "001 - Title.mp3", so head units that sort by name play the disc in order.
    public var zeroPadNumbers = true
    /// Writes `PLAYLIST.M3U` at the root.
    public var generateM3U = true
    /// ID3v2.3 with an ID3v1 tag too; off writes ID3v2.4 (ffmpeg's default).
    public var enforceID3v23 = true
    /// Leaves out embedded cover art, which some head units choke on.
    public var stripArtwork = true
    /// Encodes in joint stereo.
    public var forceJointStereo = true
    /// LAME's 19 kHz low-pass, which spends the bits where they are heard.
    public var lowPass19kHz = true

    public init() {}

    /// True unless the files are copied as they are.
    public var needsFFmpeg: Bool { profile != .passthrough }
}

/// Why the MP3 disc couldn't be prepared. The descriptions are for the user.
public enum CarAudioError: Error, LocalizedError, Sendable, Equatable {
    case ffmpegMissing
    case noAudio
    case conversionFailed(String)

    public var errorDescription: String? {
        switch self {
        case .ffmpegMissing:
            return "Converting to MP3 needs ffmpeg (Homebrew: brew install ffmpeg). Or choose 16-Bit FLAC / WAV Direct to burn the files as they are. Nothing was written."
        case .noAudio:
            return "None of the staged files is audio Krouton can put on an MP3 disc. Nothing was written."
        case .conversionFailed(let file):
            return "ffmpeg couldn't convert \(file). Nothing was written."
        }
    }
}

// MARK: - Car-Safe MP3 Disc Preparer

/// Builds the folder that goes on a car MP3 disc: every audio file from the deck (folders
/// opened, in deck order, then by name), converted with ffmpeg's LAME encoder or copied as it
/// is, renamed in play order, with an `.m3u` at the root. Nothing hidden is carried over, so no
/// `.DS_Store` or `._` AppleDouble files reach the disc.
///
/// Programmer's notes: ffmpeg runs once per file with an explicit argument array (no shell).
/// `-map 0:a:0` keeps only the first audio stream, which is how cover art is dropped; with art
/// kept, the picture stream is copied as an attached picture. Names are cut to 60 characters
/// and stripped of the characters Joliet refuses, so the data-disc writer never renames them.
/// Metadata from the shared Audio CD project for one MP3 CD track.
public struct CarAudioTrackMetadata: Sendable, Equatable {
    public var title: String?
    public var artist: String?
    public var album: String?
    public var albumArtist: String?

    public init(title: String? = nil, artist: String? = nil, album: String? = nil, albumArtist: String? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.albumArtist = albumArtist
    }

    var trimmedTitle: String? {
        guard let t = title?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }

    var trimmedArtist: String? {
        guard let a = artist?.trimmingCharacters(in: .whitespacesAndNewlines), !a.isEmpty else { return nil }
        return a
    }

    var trimmedAlbum: String? {
        guard let al = album?.trimmingCharacters(in: .whitespacesAndNewlines), !al.isEmpty else { return nil }
        return al
    }

    var trimmedAlbumArtist: String? {
        guard let aa = albumArtist?.trimmingCharacters(in: .whitespacesAndNewlines), !aa.isEmpty else { return nil }
        return aa
    }
}

public enum CarAudioDiscPreparer {
    static let audioExtensions: Set<String> = ["mp3", "flac", "m4a", "wav", "aiff", "aif", "ogg", "aac", "wma", "opus", "alac", "caf"]

    /// The audio files a deck stands for, in burn order.
    public static func audioFiles(in sources: [URL]) -> [URL] {
        let fm = FileManager.default
        var result: [URL] = []
        for source in sources {
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: source.path, isDirectory: &isDir) else { continue }
            if isDir.boolValue {
                let walker = fm.enumerator(at: source, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
                var found: [URL] = []
                while let next = walker?.nextObject() as? URL {
                    if audioExtensions.contains(next.pathExtension.lowercased()) { found.append(next) }
                }
                result += found.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
            } else if audioExtensions.contains(source.pathExtension.lowercased()), !source.lastPathComponent.hasPrefix(".") {
                result.append(source)
            }
        }
        return result
    }

    /// The file name a track gets on the disc, using an edited track title when provided.
    public static func discName(
        for source: URL,
        index: Int,
        options: CarAudioOptions,
        trackTitle: String? = nil
    ) -> String {
        let forbidden = CharacterSet(charactersIn: "*/:;?\\\"<>|")
        let custom = trackTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBase = (custom?.isEmpty == false) ? custom! : source.deletingPathExtension().lastPathComponent
        let base = rawBase.components(separatedBy: forbidden).joined(separator: "_")
        let ext = options.profile == .passthrough ? source.pathExtension.lowercased() : "mp3"
        let stem = options.zeroPadNumbers ? String(format: "%03d - %@", index + 1, base) : base
        return String(stem.prefix(60)) + "." + ext
    }

    /// `name`, or `name` with " (2)", " (3)"… before the extension when a track already took it, so
    /// two tracks with the same title never overwrite each other. Compared without case, as the
    /// disc's file systems do.
    static func uniqueName(_ name: String, taken: inout Set<String>) -> String {
        let ext = (name as NSString).pathExtension
        let stem = (name as NSString).deletingPathExtension
        var candidate = name
        var number = 2
        while taken.contains(candidate.lowercased()) {
            let suffix = " (\(number))"
            candidate = String(stem.prefix(max(1, 60 - suffix.count))) + suffix + (ext.isEmpty ? "" : "." + ext)
            number += 1
        }
        taken.insert(candidate.lowercased())
        return candidate
    }

    /// The ffmpeg arguments that convert one file.
    public static func ffmpegArguments(
        input: URL,
        output: URL,
        options: CarAudioOptions,
        metadata: CarAudioTrackMetadata? = nil
    ) -> [String] {
        var args = ["-nostdin", "-hide_banner", "-loglevel", "error", "-y", "-i", input.path, "-map", "0:a:0"]
        if !options.stripArtwork {
            args += ["-map", "0:v?", "-c:v", "copy", "-disposition:v", "attached_pic"]
        }
        args += ["-map_metadata", "0"]
        if let meta = metadata {
            if let t = meta.trimmedTitle { args += ["-metadata", "title=\(t)"] }
            if let art = meta.trimmedArtist ?? meta.trimmedAlbumArtist { args += ["-metadata", "artist=\(art)"] }
            if let alb = meta.trimmedAlbum { args += ["-metadata", "album=\(alb)"] }
            if let aa = meta.trimmedAlbumArtist { args += ["-metadata", "album_artist=\(aa)"] }
        }
        args += ["-c:a", "libmp3lame", "-ar", "44100"]
        switch options.profile {
        case .cbr320: args += ["-b:a", "320k"]
        case .cbr192: args += ["-b:a", "192k"]
        case .vbrLong, .passthrough: args += ["-q:a", "6"]
        }
        if options.forceJointStereo { args += ["-joint_stereo", "1"] }
        if options.lowPass19kHz { args += ["-cutoff", "19000"] }
        if options.stripArtwork { args += ["-metadata", "lyrics=", "-metadata", "UNSYNCEDLYRICS="] }
        args += options.enforceID3v23 ? ["-id3v2_version", "3", "-write_id3v1", "1"] : ["-id3v2_version", "4"]
        return args + [output.path]
    }

    /// Writes the disc's folder into `directory` and returns it. Runs ffmpeg once per file, so
    /// call it off the main actor.
    /// - Parameters:
    ///   - runTool: runs ffmpeg (its executable and arguments) and returns its exit status. The
    ///     app passes one that Abort can stop (ImageKit's `ImageToolProcess`).
    ///   - isCancelled: checked before each file.
    /// - Throws: `CancellationError` when `isCancelled` says so, or what `runTool` throws; the
    ///   file being written is deleted first, and the caller removes `directory`.
    public static func prepare(
        sources: [URL],
        options: CarAudioOptions,
        into directory: URL,
        ffmpeg: URL?,
        trackMetadata: [URL: [CarAudioTrackMetadata]] = [:],
        runTool: (_ executable: URL, _ arguments: [String]) throws -> Int32 = CarAudioDiscPreparer.runFFmpeg,
        isCancelled: () -> Bool = { false },
        progress: (Double) -> Void = { _ in }
    ) throws -> URL {
        let files = audioFiles(in: sources)
        guard !files.isEmpty else { throw CarAudioError.noAudio }
        if options.needsFFmpeg, ffmpeg == nil { throw CarAudioError.ffmpegMissing }
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        var names: [String] = []
        var taken: Set<String> = []
        var seen: [URL: Int] = [:]
        for (index, file) in files.enumerated() {
            if isCancelled() { throw CancellationError() }
            // Matched by file, not position: a missing or non-audio source is skipped above, and
            // must not shift titles onto the tracks after it. A file added twice takes its
            // entries in order.
            let key = file.standardizedFileURL
            let occurrence = seen[key, default: 0]
            seen[key] = occurrence + 1
            let meta = trackMetadata[key].flatMap { occurrence < $0.count ? $0[occurrence] : nil }
            let name = uniqueName(
                discName(for: file, index: index, options: options, trackTitle: meta?.trimmedTitle), taken: &taken)
            let output = directory.appendingPathComponent(name)
            if fm.fileExists(atPath: output.path) { try fm.removeItem(at: output) }
            if let ffmpeg, options.needsFFmpeg {
                let status: Int32
                do {
                    status = try runTool(ffmpeg, ffmpegArguments(input: file, output: output, options: options, metadata: meta))
                } catch {
                    try? fm.removeItem(at: output)
                    throw error
                }
                guard status == 0, fm.fileExists(atPath: output.path) else {
                    throw CarAudioError.conversionFailed(file.lastPathComponent)
                }
            } else {
                try fm.copyItem(at: file, to: output)
            }
            names.append(name)
            progress(Double(index + 1) / Double(files.count))
        }
        if options.generateM3U {
            let playlist = "#EXTM3U\r\n" + names.joined(separator: "\r\n") + "\r\n"
            try Data(playlist.utf8).write(to: directory.appendingPathComponent("PLAYLIST.M3U"))
        }
        return directory
    }

    /// Runs ffmpeg with an explicit executable and argument array (no shell), output discarded,
    /// and returns its exit status. It can't be stopped part-way; the app passes its own.
    public static func runFFmpeg(_ executable: URL, _ arguments: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus
    }
}
