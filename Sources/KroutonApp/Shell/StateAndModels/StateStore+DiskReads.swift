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

    /// Moves `source` to `output`, replacing what was there.
    nonisolated static func replaceItem(at output: URL, with source: URL) async throws {
        try await Task.detached(priority: .userInitiated) {
            try? FileManager.default.removeItem(at: output)
            try FileManager.default.moveItem(at: source, to: output)
        }.value
    }
}
