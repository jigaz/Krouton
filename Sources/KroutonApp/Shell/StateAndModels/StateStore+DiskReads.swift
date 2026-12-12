import DriveKit
import Foundation
import OpticalCore

// MARK: - StateStore — Reading the Disk Off the Main Actor

/// Small helpers for main-actor code that has to read or move files: the work runs in a
/// detached task and only `Sendable` values come back, which the caller applies on the main
/// actor in its own order. The same pattern as `addStagedURLs` and the session restore.
extension StateStore {
    /// Reads a file or folder as a staged entry. A folder is walked, so this can take a while.
    nonisolated static func inspectedOffMain(_ url: URL) async -> StagedFileEntry {
        await Task.detached(priority: .userInitiated) {
            DriveController.inspectFileOrFolder(url: url)
        }.value
    }

    /// Reads each file or folder that exists, in order, as a staged entry; the rest are left out.
    nonisolated static func inspectedOffMain(existing urls: [URL]) async -> [StagedFileEntry] {
        await Task.detached(priority: .userInitiated) {
            urls.filter { FileManager.default.fileExists(atPath: $0.path) }
                .map { DriveController.inspectFileOrFolder(url: $0) }
        }.value
    }

    /// The items of `folder` in name order, each read as a staged entry; with `visibleOnly`,
    /// those whose names don't start with a dot.
    nonisolated static func inspectedChildrenOffMain(of folder: URL, visibleOnly: Bool = false) async -> [StagedFileEntry] {
        await Task.detached(priority: .userInitiated) {
            let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
                .filter { !visibleOnly || !$0.hasPrefix(".") }
                .sorted()
            return names.map { DriveController.inspectFileOrFolder(url: folder.appendingPathComponent($0)) }
        }.value
    }

    /// The size of a file, read off the main actor; 0 when it can't be read.
    nonisolated static func fileSizeOffMain(_ url: URL) async -> Int64 {
        await Task.detached(priority: .userInitiated) {
            (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? 0
        }.value
    }

    /// `ensureScratchSpace(for:)` with the volume's free space read off the main actor.
    nonisolated static func ensureScratchSpaceOffMain(for bytes: Int64) async throws {
        try await Task.detached(priority: .userInitiated) {
            try StateStore.ensureScratchSpace(for: bytes)
        }.value
    }

    /// Deletes a temporary file or folder (a built image, a staged copy) in a detached task, so
    /// removing many gigabytes never holds up the main actor. Nothing waits for it: every
    /// temporary folder has a name of its own, so nothing reads or writes it afterwards.
    nonisolated static func removeTemporaryItem(_ url: URL?) {
        guard let url else { return }
        Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: url) }
    }

    /// Moves the finished file `source` to `output`. It goes beside `output` first (a copy when
    /// it is on another volume), then replaces a regular file there in one move: what was at
    /// `output` stays if this fails, and a folder there is refused and left alone.
    nonisolated static func replaceItem(at output: URL, with source: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            let replacement = try OutputFileReplacement.begin(replacing: [output])
            do {
                try FileManager.default.moveItem(at: source, to: replacement.stagedURL(for: output))
                _ = try replacement.commit()
            } catch {
                replacement.discard()
                throw error
            }
        }.value
    }
}
