import Foundation

// MARK: - Names Nothing Has Yet

/// Names for new files that must not replace what is already there: the name asked for when it
/// is free, else the same name with a number, as Finder numbers copies ("Backup 2.iso").
public enum FreeFileName {
    /// `path` for number 1; for the rest, `path` with the number before its extension.
    public static func numbered(_ path: String, _ number: Int) -> String {
        guard number > 1 else { return path }
        let whole = NSString(string: path)
        let stem = "\(whole.deletingPathExtension) \(number)"
        return whole.pathExtension.isEmpty ? stem : "\(stem).\(whole.pathExtension)"
    }

    /// Which number `name` is of `first`: 1 for the name itself, 2 for "Backup 2.iso" of
    /// "Backup.iso", or nil when it is another name. Case is ignored, as most Mac volumes do:
    /// open the file by `numbered(_:_:)` to know that it is there.
    public static func number(of name: String, in first: String) -> Int? {
        if name.caseInsensitiveCompare(first) == .orderedSame { return 1 }
        let digits = name.dropFirst(NSString(string: first).deletingPathExtension.count + 1).prefix(while: \.isNumber)
        guard let number = Int(digits), number > 1,
              numbered(first, number).caseInsensitiveCompare(name) == .orderedSame else { return nil }
        return number
    }

    /// The first of `path`, "… 2", "… 3"… that isn't taken. `isTaken` answers for everything
    /// that would be written under a name, such as a .cue's .bin.
    public static func first(for path: String, isTaken: (String) -> Bool = { Self.isTaken($0) }) -> String {
        var number = 1
        while isTaken(numbered(path, number)) { number += 1 }
        return numbered(path, number)
    }

    /// Whether something is at `path` ("~" for the home folder): a file, a folder, or a link,
    /// even one whose target is missing.
    public static func isTaken(_ path: String) -> Bool {
        let expanded = NSString(string: path).expandingTildeInPath
        return (try? FileManager.default.attributesOfItem(atPath: expanded)) != nil
    }
}
