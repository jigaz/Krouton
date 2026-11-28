import Foundation

/// One file or folder to copy into the temporary burn stage.
public struct BurnStageItem: Sendable, Equatable {
    /// The file or folder to copy.
    public let source: URL
    /// Its name in the stage, and so on the disc.
    public let name: String

    public init(source: URL, name: String) {
        self.source = source
        self.name = name
    }
}

/// Copies the files of a data burn into a temporary folder, so the burn reads a fixed copy.
public enum BurnFolderStager {
    /// Copies `items` into a new directory at `stageURL`, off the caller's actor.
    /// Returns nil on success, otherwise a message suitable for the burn report.
    /// Cancelling the calling task stops the copy before the next item.
    public static func stage(_ items: [BurnStageItem], into stageURL: URL) async -> String? {
        let worker = Task.detached(priority: .userInitiated) { () -> String? in
            let fm = FileManager.default
            do {
                try fm.createDirectory(at: stageURL, withIntermediateDirectories: true)
                var usedNames = Set<String>()
                for item in items {
                    if Task.isCancelled { return "Staging was cancelled." }
                    // HFS+ and Joliet are case-insensitive, so "a.txt" and "A.TXT" collide on disc.
                    guard usedNames.insert(item.name.lowercased()).inserted else {
                        return "Two staged items are both named \"\(item.name)\". Rename or remove one of them."
                    }
                    try fm.copyItem(at: item.source, to: stageURL.appendingPathComponent(item.name))
                }
                return nil
            } catch {
                return "Could not stage files for burning: \(error.localizedDescription)"
            }
        }
        return await withTaskCancellationHandler {
            await worker.value
        } onCancel: {
            worker.cancel()
        }
    }
}
