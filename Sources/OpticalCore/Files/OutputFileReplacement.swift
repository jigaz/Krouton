import Foundation

// MARK: - Saving an Output File Without Deleting What Was There

/// The rule every writer of a file the user names follows: a path that is a folder, or has no
/// file name, is refused before any work, so nothing is ever written over a folder or removes one.
public enum OutputFileReplacement {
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
