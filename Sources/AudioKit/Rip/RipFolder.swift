import Foundation
import OpticalCore

// MARK: - The Folder One Disc Is Ripped Into

/// The folder an audio CD's tracks go in, and its Album.cue and Extraction.log.
///
/// One folder holds one disc. Ripping the same disc again uses its folder, and a track that is
/// ripped again replaces the earlier one once it is complete; another disc whose album has the
/// same name ("Greatest Hits", or a CD without a name) gets "Greatest Hits 2". The disc is known
/// by its MusicBrainz disc ID, kept on the folder in an extended attribute, and read from the
/// Album.cue or Extraction.log in folders made before that. A folder with files in it and no
/// known disc is left alone.
public struct RipFolder: Sendable, Equatable {
    /// The folder. It exists.
    public let url: URL
    let discID: String

    static let cueName = "Album.cue"
    static let logName = "Extraction.log"
    private static let discIDAttribute = "app.krouton.rip-disc-id"

    /// The folder for the disc `discID` in `root`, named after `album`; created if needed.
    public static func open(forDisc discID: String, album: String, in root: URL) throws -> RipFolder {
        let name = folderName(album)
        // This disc's own folder first: it can be "Hits 2" while "Hits" has been moved away.
        let url = existing(name, in: root).first { recordedDiscID(of: $0) == discID }
            ?? firstFree(name, in: root)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        setDiscID(discID, on: url)
        return RipFolder(url: url, discID: discID)
    }

    /// "Hits", "Hits 2"…: not `FreeFileName.numbered`, which takes the end of "Vol. 2" for an extension.
    private static func numbered(_ name: String, _ number: Int) -> String {
        number == 1 ? name : "\(name) \(number)"
    }

    /// The folders in `root` called `name` or `name` with a number, lowest number first.
    private static func existing(_ name: String, in root: URL) -> [URL] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
        let numbers = names.compactMap { found -> Int? in
            if found.caseInsensitiveCompare(name) == .orderedSame { return 1 }
            guard let number = found.split(separator: " ").last.flatMap({ Int($0) }), number > 1,
                  numbered(name, number).caseInsensitiveCompare(found) == .orderedSame else { return nil }
            return number
        }
        return numbers.sorted().map { root.appendingPathComponent(numbered(name, $0), isDirectory: true) }
    }

    private static func firstFree(_ name: String, in root: URL) -> URL {
        var number = 1
        while true {
            let url = root.appendingPathComponent(numbered(name, number), isDirectory: true)
            if isFree(url) { return url }
            number += 1
        }
    }

    static func folderName(_ album: String) -> String {
        let name = album.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        return ["", ".", ".."].contains(name) ? "Audio CD Rip" : name
    }

    /// Nothing is there, or an empty folder.
    private static func isFree(_ url: URL) -> Bool {
        guard FreeFileName.isTaken(url.path) else { return true }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: url.path) else { return false }
        return names.allSatisfy { $0.hasPrefix(".") }
    }

    // MARK: - Which Disc a Folder Holds

    static func recordedDiscID(of folder: URL) -> String? {
        if let id = attributeDiscID(of: folder) { return id }
        if let cue = text(of: folder.appendingPathComponent(cueName)), let id = word(after: "REM DISCID ", in: cue) { return id }
        return text(of: folder.appendingPathComponent(logName)).flatMap { word(after: "DiscID: ", in: $0) }
    }

    private static func word(after marker: String, in text: String) -> String? {
        guard let found = text.range(of: marker) else { return nil }
        let word = text[found.upperBound...].prefix { !$0.isWhitespace }
        return word.isEmpty ? nil : String(word)
    }

    private static func text(of url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }

    /// A volume without extended attributes only loses this: the cue sheet and log still tell.
    private static func setDiscID(_ id: String, on folder: URL) {
        let bytes = Array(id.utf8)
        _ = setxattr(folder.path, discIDAttribute, bytes, bytes.count, 0, 0)
    }

    private static func attributeDiscID(of folder: URL) -> String? {
        var bytes = [UInt8](repeating: 0, count: 128)
        let count = getxattr(folder.path, discIDAttribute, &bytes, bytes.count, 0, 0)
        return count > 0 ? String(bytes: bytes[..<count], encoding: .utf8) : nil
    }

    // MARK: - File Names

    /// The folders and file name a naming pattern's result stands for: "/" separates them.
    static func pathParts(_ stem: String) -> [String] {
        stem.split(separator: "/").map {
            $0.replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty && $0 != "." && $0 != ".." }
    }

    /// `stems` (by track number) with the track number added wherever two tracks of the disc
    /// would get the same file, as two tracks called "Interlude" do under a pattern without the
    /// number: the second would replace the first.
    public static func distinctStems(_ stems: [Int: String]) -> [Int: String] {
        var parts = stems.mapValues(pathParts)
        while true {
            let groups = Dictionary(grouping: parts.keys.filter { parts[$0]?.isEmpty == false }) {
                // As the disk compares names: "Weiß" and "Weiss" are one file.
                (parts[$0] ?? []).joined(separator: "/").folding(options: .caseInsensitive, locale: nil)
            }
            let shared = groups.values.filter { $0.count > 1 }.joined()
            if shared.isEmpty { return parts.mapValues { $0.joined(separator: "/") } }
            for track in shared {
                guard let last = parts[track]?.popLast() else { continue }
                parts[track]?.append(String(format: "%@ %02d", last, track))
            }
        }
    }

    // MARK: - Album.cue and Extraction.log

    /// A track saved in the folder, as the cue sheet lists it.
    public struct SavedTrack: Sendable, Equatable {
        let number: Int
        let title: String
        let file: URL

        public init(number: Int, title: String, file: URL) {
            self.number = number
            self.title = title
            self.file = file
        }
    }

    /// Records a rip: `tracks` take their places in Album.cue beside the tracks ripped before, and
    /// `log` goes at the end of Extraction.log. A file of either name that isn't this disc's is
    /// kept, and the record gets a free name.
    public func record(album: String, performer: String, tracks: [SavedTrack], log: [String]) throws {
        try save(Self.logName) { earlier in
            (earlier.map { $0 + "\n\n" } ?? "") + log.joined(separator: "\n")
        }
        try save(Self.cueName) { earlier in
            mergedCue(earlier: earlier, album: album, performer: performer, tracks: tracks)
        }
    }

    /// Writes `name` with what `contents` makes of the text there now (nil when there is none).
    /// A file that can't be read, or that `contents` gives nil for, isn't ours: the next number
    /// is tried ("Album 2.cue"), which an earlier rip may have made.
    private func save(_ name: String, contents: (String?) -> String?) throws {
        var number = 1
        while true {
            let target = url.appendingPathComponent(FreeFileName.numbered(name, number))
            if !FreeFileName.isTaken(target.path) {
                return try Data((contents(nil) ?? "").utf8).write(to: target, options: .withoutOverwriting)
            }
            if let earlier = Self.text(of: target), let merged = contents(earlier) {
                return try Data(merged.utf8).write(to: target, options: .atomic)
            }
            number += 1
        }
    }

    /// The cue sheet with `tracks` in it, and the tracks of `earlier` that weren't ripped again
    /// and still have their file. Nil when `earlier` isn't a cue sheet Krouton made for this disc.
    func mergedCue(earlier: String?, album: String, performer: String, tracks: [SavedTrack]) -> String? {
        var entries: [Int: [String]] = [:]
        if let earlier {
            guard Self.word(after: "REM DISCID ", in: earlier) == discID, let kept = Self.cueEntries(earlier) else { return nil }
            entries = kept.filter { _, lines in
                guard let file = Self.fileName(inCueLine: lines[0]) else { return true }
                return FreeFileName.isTaken(url.appendingPathComponent(file).path)
            }
        }
        for track in tracks {
            entries[track.number] = [
                "FILE \"\(relativePath(of: track.file))\" WAVE",
                String(format: "  TRACK %02d AUDIO", track.number),
                "    TITLE \"\(Self.quotable(track.title))\"",
                "    INDEX 01 00:00:00",
            ]
        }
        let head = ["REM DISCID \(discID)", "PERFORMER \"\(Self.quotable(performer))\"", "TITLE \"\(Self.quotable(album))\""]
        return (head + entries.sorted { $0.key < $1.key }.flatMap(\.value)).joined(separator: "\n")
    }

    /// Each FILE of a cue sheet with the lines under it, by track number; nil when a file holds
    /// several tracks or none, which Krouton's rips never do.
    static func cueEntries(_ cue: String) -> [Int: [String]]? {
        var blocks: [[String]] = []
        for line in cue.split(whereSeparator: \.isNewline).map(String.init) {
            if line.hasPrefix("FILE ") {
                blocks.append([line])
            } else if !blocks.isEmpty {
                blocks[blocks.count - 1].append(line)
            }
        }
        var entries: [Int: [String]] = [:]
        for block in blocks {
            let numbers = block.compactMap { line -> Int? in
                let words = line.split(separator: " ")
                return words.count > 1 && words[0] == "TRACK" ? Int(words[1]) : nil
            }
            guard numbers.count == 1, entries[numbers[0]] == nil else { return nil }
            entries[numbers[0]] = block
        }
        return entries
    }

    private static func fileName(inCueLine line: String) -> String? {
        guard let first = line.firstIndex(of: "\""), let last = line.lastIndex(of: "\""), first < last else { return nil }
        return String(line[line.index(after: first)..<last])
    }

    /// A cue sheet has no way to write a quotation mark or a line break inside a title.
    private static func quotable(_ text: String) -> String {
        text.replacingOccurrences(of: "\"", with: "'").split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private func relativePath(of file: URL) -> String {
        let prefix = url.path + "/"
        return file.path.hasPrefix(prefix) ? String(file.path.dropFirst(prefix.count)) : file.path
    }
}
