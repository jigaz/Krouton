import Foundation

// MARK: - Saving an Output File Without Deleting What Was There

/// The rule every writer of a file the user names follows:
///
/// - A path that is a folder, or has no file name, is refused before any work.
/// - The new file is written beside its final name, in a hidden staging folder of this run in
///   the same folder (so moving it into place is a rename on the same volume), under its final
///   name: a .cue written there names its .bin as it will be called.
/// - Only when it is complete is it moved into place (`commit()`). An existing regular file is
///   replaced by that move, never removed first; a folder in the way is refused and left alone.
/// - On failure or Abort, `discard()` removes the staging folder and nothing else.
///
/// Use: `let output = try OutputFileReplacement.begin(replacing: [cue, bin])`, write to
/// `output.stagedURL(for:)`, then `try output.commit()`; on any error, `output.discard()`.
/// A file a tool names itself (hdiutil adding ".cdr" or ".dmg") is moved into place too.
public struct OutputFileReplacement: Sendable, Equatable {
    /// The folder the outputs go in.
    public let folder: URL
    /// This run's hidden staging folder inside `folder`.
    public let stagingFolder: URL

    /// Why an output can't be written. The message is for the user.
    struct Refusal: Error, LocalizedError, Sendable, Equatable {
        let message: String
        var errorDescription: String? { message }
    }

    // MARK: - Writing Beside the Final Name

    /// Checks `outputs` (files of one folder, as a .cue and its .bin) and creates this run's
    /// staging folder beside them. Throws, creating nothing, when an output is a folder or has
    /// no file name, when the outputs are in different folders, or when the folder doesn't exist.
    public static func begin(replacing outputs: [URL]) throws -> OutputFileReplacement {
        guard let first = outputs.first else { throw Refusal(message: "There is no file to write.") }
        for output in outputs {
            if let message = refusal(forOutputPath: output.path, defaultExtension: output.pathExtension) {
                throw Refusal(message: message)
            }
        }
        let folder = first.deletingLastPathComponent().standardizedFileURL
        guard outputs.allSatisfy({ $0.deletingLastPathComponent().standardizedFileURL == folder }) else {
            throw Refusal(message: "The files of one image must be saved in one folder.")
        }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isFolder), isFolder.boolValue else {
            throw Refusal(message: "The folder \(folder.path) doesn't exist: choose a folder that does, or create it first.")
        }
        let staging = folder.appendingPathComponent(".krouton-partial-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: false)
        return OutputFileReplacement(folder: folder, stagingFolder: staging)
    }

    /// Where to write `output` while it is being built: its own name, in the staging folder.
    public func stagedURL(for output: URL) -> URL {
        stagingFolder.appendingPathComponent(output.lastPathComponent)
    }

    /// Moves every file in the staging folder into `folder` under the same name, a .cue last so
    /// it never names a .bin that isn't there yet, then removes the staging folder. Returns the
    /// files placed. If a move fails, the files already placed stay and the error is thrown;
    /// call `discard()` for the rest.
    @discardableResult
    public func commit() throws -> [URL] {
        let names = try FileManager.default.contentsOfDirectory(atPath: stagingFolder.path)
            .sorted { lhs, rhs in
                let lhsCue = lhs.lowercased().hasSuffix(".cue"), rhsCue = rhs.lowercased().hasSuffix(".cue")
                return lhsCue == rhsCue ? lhs < rhs : rhsCue
            }
        var placed: [URL] = []
        for name in names {
            let target = folder.appendingPathComponent(name)
            try Self.place(stagingFolder.appendingPathComponent(name), at: target)
            placed.append(target)
        }
        try? FileManager.default.removeItem(at: stagingFolder)
        return placed
    }

    /// Removes the staging folder and what was written in it: nothing outside it is touched.
    public func discard() {
        try? FileManager.default.removeItem(at: stagingFolder)
    }

    /// Moves the finished file `finished` to `output`: a rename when nothing is there, else a
    /// replacement of the regular file there, which is never removed first. A folder at `output`
    /// is refused and left alone. For writers that already build beside the final name.
    public static func place(_ finished: URL, at output: URL) throws {
        let fm = FileManager.default
        var isFolder: ObjCBool = false
        if fm.fileExists(atPath: output.path, isDirectory: &isFolder) {
            if isFolder.boolValue {
                throw Refusal(message: refusal(forOutputPath: output.path, defaultExtension: output.pathExtension)
                    ?? "\(output.path) is a folder.")
            }
            _ = try fm.replaceItemAt(output, withItemAt: finished)
        } else {
            try fm.moveItem(at: finished, to: output)
        }
    }

    // MARK: - Paths That Can't Be an Output File

    /// Why `path` ("~" for the home folder) can't name an output file, in one sentence that says
    /// what to type, or nil when it can. `defaultExtension` ("iso", "cue") goes in the example.
    /// Only the file system is read: nothing is created or removed.
    public static func refusal(forOutputPath path: String, defaultExtension: String) -> String? {
        let typed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let ext = defaultExtension.isEmpty ? "iso" : defaultExtension
        guard !typed.isEmpty else {
            return "Type the path of the image file, such as ~/Desktop/Backup.\(ext)."
        }
        var shown = typed
        while shown.count > 1, shown.hasSuffix("/") { shown.removeLast() }
        let example = shown == "/" ? "/Backup.\(ext)" : "\(shown)/Backup.\(ext)"
        let folderMessage = "\(shown) is a folder: type a file name after it, such as \(example)."
        if typed.hasSuffix("/") { return folderMessage }
        let expanded = NSString(string: typed).expandingTildeInPath
        let name = (expanded as NSString).lastPathComponent
        if name.isEmpty || name == "." || name == ".." { return folderMessage }
        var isFolder: ObjCBool = false
        if FileManager.default.fileExists(atPath: expanded, isDirectory: &isFolder), isFolder.boolValue {
            return folderMessage
        }
        return nil
    }
}
