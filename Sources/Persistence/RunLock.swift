import Foundation
import os

// MARK: - RunLock

/// What a running Krouton writes into `run.lock`, so the next launch can tell how this run ended.
public struct RunMarker: Codable, Sendable, Equatable {
    /// How far the run got.
    public enum Phase: String, Codable, Sendable { case restoring, running }
    /// The process ID of the run.
    public var pid: Int32
    var launchedAt: Date
    /// `.restoring` until the snapshot is applied, then `.running`.
    public var phase: Phase
    /// Unclean exits in a row before this run started (0 after a clean quit).
    var consecutiveUncleanExits: Int
}

/// How the previous run ended, as `RunLock.acquire` found it.
public enum LaunchVerdict: Sendable, Equatable {
    /// Previous run quit normally (or this is the first launch).
    case clean
    /// Previous run ended without erasing its marker: crash, force quit, kill from
    /// Xcode, power loss. These cannot be told apart, so do not call it a "crash".
    case unclean(previous: RunMarker)
    /// Another live Krouton holds the lock. Not an error and not a crash.
    case anotherInstanceRunning
}

/// Detects an unclean exit of the previous run, and a second copy of Krouton, with a `flock`ed
/// file.
public final class RunLock: Sendable {
    private let fd: Int32
    private let markerLock: OSAllocatedUnfairLock<RunMarker>

    /// Call once, as early in launch as possible.
    public static func acquire(in directory: URL) throws -> (lock: RunLock?, verdict: LaunchVerdict) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let path = directory.appendingPathComponent("run.lock").path
        let fd = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0o644)
        guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }

        // Non-blocking exclusive lock. The kernel drops it when the process dies
        // for any reason, so there is never a stale lock to clean up.
        guard flock(fd, LOCK_EX | LOCK_NB) == 0 else {
            close(fd)
            return (nil, .anotherInstanceRunning)
        }

        var previous: RunMarker?
        let size = lseek(fd, 0, SEEK_END)
        if size > 0, size < 4096 {
            var buffer = [UInt8](repeating: 0, count: Int(size))
            if pread(fd, &buffer, buffer.count, 0) == buffer.count {
                previous = try? JSONDecoder().decode(RunMarker.self, from: Data(buffer))
            }
        }

        let fresh = RunMarker(
            pid: getpid(),
            launchedAt: Date(),
            phase: .restoring,
            consecutiveUncleanExits: previous.map { $0.consecutiveUncleanExits + 1 } ?? 0
        )
        let lock = RunLock(fd: fd, marker: fresh)
        lock.markerLock.withLock { marker in lock.writeLocked(marker) }
        return (lock, previous.map { .unclean(previous: $0) } ?? .clean)
    }

    private init(fd: Int32, marker: RunMarker) {
        self.fd = fd
        self.markerLock = OSAllocatedUnfairLock(initialState: marker)
    }

    /// Call after the snapshot has been applied and the UI is up. A run that dies
    /// before this point died *during restore*, which is the crash-loop signal.
    public func markRunning() {
        markerLock.withLock { marker in
            marker.phase = .running
            writeLocked(marker)
        }
    }

    /// Call once the app has been usable for a while (say 30 s) to forgive earlier
    /// unclean exits.
    public func markStable() {
        markerLock.withLock { marker in
            marker.consecutiveUncleanExits = 0
            writeLocked(marker)
        }
    }

    /// Call from your will-terminate hook. Erasing the marker is what makes the
    /// next launch `.clean`.
    public func markCleanExit() {
        markerLock.withLock { _ in
            _ = ftruncate(fd, 0)
            _ = fsync(fd)
        }
    }

    private func writeLocked(_ marker: RunMarker) {
        guard let data = try? JSONEncoder().encode(marker) else { return }
        _ = ftruncate(fd, 0)
        _ = data.withUnsafeBytes { pwrite(fd, $0.baseAddress, $0.count, 0) }
        _ = fsync(fd)
    }

    deinit { close(fd) }
}

// MARK: - What to do at launch

/// What to do with the saved session at launch.
public enum RestoreDecision: Sendable, Equatable {
    /// Don't restore: nothing is saved, the user turned restoring off, or another Krouton is
    /// running.
    case startFresh
    /// Put things back without asking. This is the normal case, including after
    /// most unclean exits: the user wants their work, not a question.
    case restoreSilently
    /// Ask before restoring. Only used to break a crash loop.
    case askFirst(reason: AskReason)

    /// Why to ask instead of restoring silently.
    public enum AskReason: Sendable, Equatable { case diedWhileRestoring, repeatedUncleanExits }
}

/// Decides whether to restore the saved session, from how the last run ended, whether a snapshot
/// exists and the user's setting.
public func restoreDecision(verdict: LaunchVerdict, hasSnapshot: Bool, rememberSession: Bool) -> RestoreDecision {
    guard hasSnapshot, rememberSession else { return .startFresh }
    switch verdict {
    case .clean:
        return .restoreSilently
    case .anotherInstanceRunning:
        return .startFresh
    case .unclean(let previous):
        if previous.phase == .restoring { return .askFirst(reason: .diedWhileRestoring) }
        if previous.consecutiveUncleanExits >= 1 { return .askFirst(reason: .repeatedUncleanExits) }
        return .restoreSilently
    }
}
