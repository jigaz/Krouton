import Foundation
import OpticalCore

// MARK: - Saving a Title as One File

/// Extract Video Disc. A title gets its name only when all of it was read and saved; until then
/// it is written beside it, and is removed on Stop or an error. Nothing is ever replaced.
extension OpticalDiscVolumeScanner {
    /// Why a title wasn't saved. The messages are for the user.
    enum ExtractionError: Error, LocalizedError, Sendable, Equatable {
        case incomplete(written: Int64, expected: Int64)
        case damaged
        case diskFull
        case ffmpeg(String)

        var errorDescription: String? {
            switch self {
            case .incomplete, .damaged:
                return "The disc couldn't be read to the end of the title, so the title wasn't saved. Clean the disc and try again."
            case .diskFull:
                return "The disk is full, so the title wasn't saved."
            case .ffmpeg(let message):
                return message
            }
        }
    }

    /// ffmpeg, if installed (Homebrew puts it in /opt/homebrew/bin or /usr/local/bin).
    public static func locateFFmpeg() -> URL? {
        DVDVideoIFORelinker.locateFFmpegExecutable()
    }

    /// Where the titles of one disc go, by title ID: a folder in `root` named after the volume,
    /// or "… 2", "… 3" when a folder already has one of these files. Many discs are called
    /// DVD_VIDEO, so an earlier file can well be another disc's.
    public static func outputURLs(titles: [String: [URL]], asMKV: Bool, volumeLabel: String, in root: URL) -> [String: URL] {
        let label = volumeLabel.replacingOccurrences(of: "/", with: "_").trimmingCharacters(in: .whitespacesAndNewlines)
        let volume = ["", ".", ".."].contains(label) ? "Video Disc" : label
        let names = titles.reduce(into: [String: String]()) { names, title in
            if asMKV {
                names[title.key] = "\(volume) \(title.key).mkv"
            } else {
                let ext = title.value.first?.pathExtension.lowercased() == "m2ts" ? "m2ts" : "mpg"
                names[title.key] = "\(volume.replacingOccurrences(of: " ", with: "_"))_\(title.key).\(ext)"
            }
        }
        var number = 1
        while true {
            // Not `FreeFileName.numbered`, which takes the end of "Vol. 2" for an extension.
            let folder = root.appendingPathComponent(number == 1 ? volume : "\(volume) \(number)", isDirectory: true)
            var isFolder: ObjCBool = false
            let isUsable = !FreeFileName.isTaken(folder.path)
                || (FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder) && isFolder.boolValue)
            let urls = names.mapValues { folder.appendingPathComponent($0) }
            if isUsable, !urls.values.contains(where: { FreeFileName.isTaken($0.path) }) { return urls }
            number += 1
        }
    }

    /// Joins a title's VOB or M2TS segments into one file, byte for byte. Returns the file saved
    /// (`outputURL`, or a numbered name when that was taken meanwhile) and its size.
    public static func extractTitleSegments(
        _ segments: [URL],
        to outputURL: URL,
        shouldCancel: () -> Bool,
        onProgress: (Double) -> Void
    ) throws -> (outputURL: URL, bytesWritten: Int64) {
        try saveReplacingNothing(outputURL) { staged in
            try Data().write(to: staged, options: .withoutOverwriting)
            let outHandle = try FileHandle(forWritingTo: staged)
            defer { try? outHandle.close() }

            let totalBytes = segments.reduce(Int64(0)) { $0 + fileSize($1) }
            var written: Int64 = 0
            let chunkSize = 1024 * 1024

            for segment in segments {
                let inHandle = try FileHandle(forReadingFrom: segment)
                defer { try? inHandle.close() }
                // Read once, front to back: keep the disc's gigabytes out of the file cache, where
                // they would push out memory the rest of the Mac is using.
                _ = fcntl(inHandle.fileDescriptor, F_NOCACHE, 1)
                while true {
                    if shouldCancel() { throw CancellationError() }
                    // Each chunk's buffer is freed before the next is read, also on threads with no
                    // autorelease pool of their own.
                    let count: Int = try autoreleasepool {
                        guard let chunk = try inHandle.read(upToCount: chunkSize), !chunk.isEmpty else { return 0 }
                        try outHandle.write(contentsOf: chunk)
                        return chunk.count
                    }
                    guard count > 0 else { break }
                    written += Int64(count)
                    onProgress(min(1.0, Double(written) / Double(max(1, totalBytes))))
                }
            }
            guard written > 0, written >= totalBytes else {
                throw ExtractionError.incomplete(written: written, expected: totalBytes)
            }
            try outHandle.close()
        }
    }

    /// Joins a title's VOB (or M2TS) segments into one Matroska file without re-encoding: the
    /// main video, every audio track and every subtitle track, copied as they are. Discs with copy
    /// protection give unplayable output; Krouton doesn't remove it. Returns what
    /// `extractTitleSegments` does; `shouldCancel` stops ffmpeg within a moment.
    public static func remuxTitleToMKV(
        segments: [URL], outputURL: URL, ffmpegURL: URL, shouldCancel: () -> Bool
    ) throws -> (outputURL: URL, bytesWritten: Int64) {
        try saveReplacingNothing(outputURL) { staged in
            // ffmpeg's messages go to a file, not a pipe: a damaged disc can give more of them than
            // a pipe holds, and ffmpeg would wait for a reader.
            let messages = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonRemux_\(UUID().uuidString).log")
            try Data().write(to: messages)
            defer { try? FileManager.default.removeItem(at: messages) }
            let messageHandle = try FileHandle(forWritingTo: messages)
            defer { try? messageHandle.close() }

            let process = Process()
            process.executableURL = ffmpegURL
            process.qualityOfService = .userInitiated
            process.arguments = [
                "-y", "-hide_banner", "-loglevel", "error", "-nostdin",
                "-fflags", "+genpts",
                "-i", "concat:" + segments.map(\.path).joined(separator: "|"),
                "-map", "0:v:0", "-map", "0:a?", "-map", "0:s?",
                "-c", "copy",
                staged.path,
            ]
            process.standardOutput = FileHandle.nullDevice
            process.standardError = messageHandle
            try process.run()
            try wait(for: process, shouldCancel: shouldCancel)

            let text = String(decoding: (try? Data(contentsOf: messages)) ?? Data(), as: UTF8.self)
            if let problem = remuxProblem(status: process.terminationStatus, messages: text) { throw problem }
            guard fileSize(staged) > 0 else { throw ExtractionError.ffmpeg("ffmpeg saved nothing for this title.") }
        }
    }

    /// What went wrong in an ffmpeg remux, or nil when the file is complete. The exit status isn't
    /// enough: after a read error ffmpeg closes the file it has so far and exits with 0. Nor are
    /// the messages: on a full disk they can't be saved either, and only the status tells (the
    /// low byte of ffmpeg's AVERROR(ENOSPC), and of AVERROR(EIO)).
    static func remuxProblem(status: Int32, messages: String) -> ExtractionError? {
        if status == (-ENOSPC & 0xFF) || messages.contains("No space left on device") { return .diskFull }
        if status == (-EIO & 0xFF) || messages.contains("Input/output error") || messages.contains("Error during demuxing") { return .damaged }
        guard status != 0 else { return nil }
        let text = messages.trimmingCharacters(in: .whitespacesAndNewlines)
        return .ffmpeg(text.isEmpty ? "ffmpeg couldn't remux the title (status \(status))." : String(text.suffix(300)))
    }

    // MARK: - Shared Steps

    /// Runs `write` on a file beside `outputURL` and moves it into place when that succeeds.
    private static func saveReplacingNothing(
        _ outputURL: URL, write: (URL) throws -> Void
    ) throws -> (outputURL: URL, bytesWritten: Int64) {
        try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let output = try OutputFileReplacement.begin(replacing: [outputURL])
        defer { output.discard() }
        try write(output.stagedURL(for: outputURL))
        let saved = try output.commitReplacingNothing().first ?? outputURL
        return (saved, fileSize(saved))
    }

    /// Waits until `process` ends. When `shouldCancel` says so, ends it (SIGTERM, and SIGKILL
    /// 3 seconds later) and throws `CancellationError`.
    private static func wait(for process: Process, shouldCancel: () -> Bool) throws {
        var canceledAt: Date?
        while process.isRunning {
            if let since = canceledAt {
                if Date().timeIntervalSince(since) > 3 { kill(process.processIdentifier, SIGKILL) }
            } else if shouldCancel() {
                canceledAt = Date()
                process.terminate()
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        process.waitUntilExit()
        if canceledAt != nil || shouldCancel() { throw CancellationError() }
    }

    private static func fileSize(_ url: URL) -> Int64 {
        // A new URL each time: a URL keeps the size it was first asked for.
        Int64((try? URL(fileURLWithPath: url.path).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }
}
