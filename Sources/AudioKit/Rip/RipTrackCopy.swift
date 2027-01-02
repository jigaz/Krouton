import Foundation

// MARK: - Why a Track Wasn't Saved

/// Why a track of an audio CD wasn't saved. The messages are for the user.
public enum AudioRipError: Error, LocalizedError, Sendable, Equatable {
    /// Stop was chosen.
    case canceled
    /// Another disc is in the drive than the one whose tracks were listed.
    case discChanged
    case cannotOpen(track: Int, status: Int32)
    case cannotCreate(file: String, status: Int32)
    case readFailed(track: Int, status: Int32)
    case writeFailed(track: Int, status: Int32)
    /// The saved file doesn't hold what was read from the disc.
    case damagedFile(track: Int)
    /// The disc gave fewer samples than the track has.
    case incomplete(track: Int, frames: Int64, expected: Int64)

    /// The file couldn't be written, rather than the disc read.
    public var isAboutSaving: Bool {
        switch self {
        case .cannotCreate, .writeFailed, .damagedFile: return true
        case .canceled, .discChanged, .cannotOpen, .readFailed, .incomplete: return false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .canceled:
            return "Canceled"
        case .discChanged:
            return "Another disc is in the drive now. Scan it, then rip again."
        case .cannotOpen(let track, let status):
            return "Track \(track) couldn't be opened (error \(status))."
        case .cannotCreate(let file, let status):
            return "\(file) couldn't be created (error \(status))."
        case .readFailed(let track, let status):
            return "Track \(track) couldn't be read to its end (error \(status)). Clean the disc and try again."
        case .writeFailed(let track, let status):
            return "Track \(track) couldn't be saved (error \(status)). The disk it is saved on may be full."
        case .damagedFile(let track):
            return "Track \(track) couldn't be saved whole. The disk it is saved on may be full."
        case .incomplete(let track, let frames, let expected):
            let percent = expected > 0 ? Int(Double(frames) / Double(expected) * 100) : 0
            return "Only \(percent)% of track \(track) could be read. Clean the disc and try again."
        }
    }
}

// MARK: - Copying All of a Track

/// The loop that copies a track, chunk by chunk. It ends in one of two ways: every frame was
/// read and written, or it throws. A read or write that fails is never taken for the end.
enum RipTrackCopy {
    /// Copies `expected` sample frames. `read` is asked for a number of frames and returns how
    /// many it got (0 at the end of the file); `write` writes the frames just read. `onProgress`
    /// gets the frames copied so far.
    static func run(
        track: Int,
        expected: Int64,
        framesPerChunk: Int64,
        shouldCancel: () -> Bool,
        read: (Int64) throws -> Int64,
        write: (Int64) throws -> Void,
        onProgress: (Int64) -> Void
    ) throws {
        var copied: Int64 = 0
        while copied < expected {
            if shouldCancel() { throw AudioRipError.canceled }
            let count = try read(min(framesPerChunk, expected - copied))
            guard count > 0 else { break }
            try write(count)
            copied += count
            onProgress(copied)
        }
        guard expected > 0, copied == expected else {
            throw AudioRipError.incomplete(track: track, frames: copied, expected: expected)
        }
    }
}
