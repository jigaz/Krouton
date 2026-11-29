import CoreGraphics
import Foundation

// MARK: - Text Read from a Photo

/// One line of text that Vision read from a photo of a disc case, and where it was. `box` is
/// normalized to the photo (0…1 on both axes) with the origin at the bottom left, as Vision's
/// observations give it, so a larger `y` is higher in the photo.
struct RecognizedTextLine: Equatable, Sendable {
    var text: String
    var box: CGRect

    init(_ text: String, box: CGRect) {
        self.text = text
        self.box = box
    }

    /// A line whose top-left corner is `x` from the photo's left edge and `top` from its top
    /// edge; how tests lay out a back cover, since a track list reads top down.
    // periphery:ignore - used by tests.
    init(_ text: String, x: Double, top: Double, width: Double, height: Double = 0.03) {
        self.init(text, box: CGRect(x: x, y: 1 - top - height, width: width, height: height))
    }
}

/// What a photographed case or back cover says: the album, its artist and the tracks in order.
struct CaseTrackList: Equatable, Sendable {
    struct Entry: Equatable, Sendable {
        /// The number printed before the title, if there was one.
        var number: Int? = nil
        var title: String
        /// The track's own artist on an "Artist – Title" line, or empty.
        var performer: String = ""
        /// The length printed with the title ("3:42"), in seconds.
        var seconds: Int? = nil
    }

    var albumTitle = ""
    var albumPerformer = ""
    var entries: [Entry] = []
}

// MARK: - Parser

/// Turns the lines Vision read from a photographed case into a `CaseTrackList`. Handles numbered
/// lines ("1.", "01", "1)"), lengths ("3:42") wherever they're printed on the line, numbers and
/// lengths that Vision read as separate pieces, lists set in two or more columns (ordered with
/// the lines' boxes), "Artist – Title" lines, and the small print around a track list.
enum CaseTrackListParser {
    /// What one line says once its number and length are taken off.
    struct Reading: Equatable, Sendable {
        var number: Int?
        var body: String
        var seconds: Int?
        var isTrackLike: Bool { number != nil || seconds != nil }
    }

    static func parse(_ recognized: [RecognizedTextLine]) -> CaseTrackList {
        let cleaned = recognized.compactMap { line -> RecognizedTextLine? in
            let text = collapsed(line.text)
            return text.isEmpty ? nil : RecognizedTextLine(text, box: line.box)
        }
        let lines = mergedRowFragments(cleaned)
        let bareNumbers = allowsBareNumbers(lines.map(\.text).filter { !isNoise($0, line: $0) })
        let kept = lines.map { ($0, read($0.text, bareNumbers: bareNumbers)) }
            .filter { !isNoise($0.1.body, line: $0.0.text) }

        // A list with numbers or lengths: those lines are the tracks, and what's printed above
        // them may be the album. A list with neither: every line is a track, except large type
        // at the top.
        var tracks = kept.filter { $0.1.isTrackLike }
        var header: [(RecognizedTextLine, Reading)] = []
        if tracks.count >= 2 {
            let top = tracks.map { $0.0.box.maxY }.max() ?? 1
            header = kept.filter { !$0.1.isTrackLike && $0.0.box.midY > top }
        } else {
            let ordered = readingOrder(kept.map { $0.0.box }).map { kept[$0] }
            let heights = ordered.map { $0.0.box.height }.sorted()
            let median = heights.isEmpty ? 0 : heights[heights.count / 2]
            let headerCount = ordered.prefix(2).prefix(while: { $0.0.box.height >= median * 1.3 }).count
            header = Array(ordered.prefix(headerCount))
            tracks = Array(ordered.dropFirst(headerCount))
        }
        tracks = readingOrder(tracks.map { $0.0.box }).map { tracks[$0] }

        var entries = tracks.compactMap { item -> CaseTrackList.Entry? in
            let reading = item.1
            let title = cleanedTitle(reading.body)
            return title.isEmpty ? nil : CaseTrackList.Entry(number: reading.number, title: title, seconds: reading.seconds)
        }
        // Printed numbers order a list better than its layout, unless they repeat (two discs).
        let numbers = entries.compactMap(\.number)
        if numbers.count == entries.count, Set(numbers).count == numbers.count {
            entries.sort { ($0.number ?? 0) < ($1.number ?? 0) }
        }
        let sharedPerformer = splitArtists(&entries)
        let album = albumAndArtist(header.map { $0.0 }, sharedPerformer: sharedPerformer)
        return CaseTrackList(albumTitle: album.title, albumPerformer: album.performer, entries: entries)
    }

    // MARK: - One Line

    /// The number, title and length on one line. A number followed only by a space ("07 Song")
    /// counts when `bareNumbers` says most lines are numbered, so "99 Luftballons" on its own
    /// keeps its number. A number whose dot or dash is followed by a digit ("1-800…", "99.9 FM")
    /// is part of the title.
    static func read(_ text: String, bareNumbers: Bool) -> Reading {
        var body = text
        var seconds: Int?
        // ICU reads "[:" in a set as the start of a [:property:], so the colon goes last.
        let lengths = matches(#"(?<![\d:])[(\[]?(\d{1,2})['’′:](\d{2})(?:['’′:](\d{2}))?["”″]?[)\]]?(?![\d:])"#, in: body)
        if let length = lengths.last, let value = lengthSeconds(length, in: body), let range = Range(length.range, in: body) {
            seconds = value
            body.replaceSubrange(range, with: " ")
        }
        var number: Int?
        let punctuated = #"^\s*(\d{1,2})\s*[.):\-–—]\s*(?=\D)"#
        let bare = #"^\s*(\d{1,2})\s+(?=\D)"#
        if let match = matches(punctuated, in: body).first ?? (bareNumbers ? matches(bare, in: body).first : nil),
           let digits = Range(match.range(at: 1), in: body), let value = Int(body[digits]), (1...99).contains(value),
           let whole = Range(match.range, in: body) {
            number = value
            body.removeSubrange(whole)
        }
        return Reading(number: number, body: trimmedLeaders(body), seconds: seconds)
    }

    /// True when most lines start with a number, so "07 Song" is read as track 7.
    static func allowsBareNumbers(_ texts: [String]) -> Bool {
        let numbered = texts.filter { $0.range(of: #"^\d{1,2}[\s.):\-–—]+\D"#, options: .regularExpression) != nil }.count
        return numbered >= 3 || (numbered >= 2 && numbered * 2 >= texts.count)
    }

    private static func lengthSeconds(_ match: NSTextCheckingResult, in text: String) -> Int? {
        func group(_ index: Int) -> Int? {
            Range(match.range(at: index), in: text).flatMap { Int(text[$0]) }
        }
        guard let first = group(1), let second = group(2), second < 60 else { return nil }
        if let third = group(3) {
            return third < 60 && first < 2 ? first * 3_600 + second * 60 + third : nil
        }
        return first * 60 + second
    }

    // MARK: - Small Print

    /// Phrases that mark copyright notices, credits and packaging text rather than tracks.
    static let noisePhrases = [
        "all rights reserved", "unauthori", "copyright", "www.", "http", ".com", "manufactured",
        "distributed by", "marketed by", "under licen", "licensed to", "compact disc", "digital audio",
        "total time", "total playing time", "running time", "printed in", "is a trademark",
    ]
    /// Whole lines that say what kind of list or disc it is.
    static let noiseLines: Set<String> = [
        "stereo", "mono", "tracks", "tracklist", "track list", "tracklisting", "track listing", "contents",
        "side a", "side b", "side one", "side two", "disc 1", "disc 2", "disc one", "disc two",
        "cd 1", "cd 2", "cd1", "cd2", "ddd", "add", "aad", "dolby", "bonus track", "bonus tracks",
    ]

    /// Copyright lines, credits, catalogue numbers, bar codes, paragraphs and stray marks.
    static func isNoise(_ body: String, line: String) -> Bool {
        let letters = body.filter(\.isLetter).count
        guard letters >= 2, body.count <= 90 else { return true }
        let lower = line.lowercased()
        if lower.contains("©") || lower.contains("℗")
            || lower.range(of: #"^(\([pc]\)|[pc])\s*(19|20)\d{2}\b"#, options: .regularExpression) != nil
            || lower.range(of: #"\bmade in (the )?(eu|e\.u\.|usa|u\.s\.a\.|uk|japan|germany|china|canada|france|holland)\b"#,
                           options: .regularExpression) != nil
            || noisePhrases.contains(where: { lower.contains($0) }) {
            return true
        }
        let bare = body.lowercased().trimmingCharacters(in: CharacterSet.punctuationCharacters.union(.whitespaces))
        if noiseLines.contains(bare) { return true }
        // "CDP 7 46440 2", "0 77774 64402 6"
        let digits = body.filter(\.isNumber).count
        let printed = body.filter { !$0.isWhitespace }.count
        return digits >= 5 && digits * 2 > printed
    }

    // MARK: - Pieces Read Apart

    /// Vision reads a number or a length printed far from its title as a line of its own. A
    /// lone number joins the nearest line to its right on the same row; a lone length joins the
    /// nearest line to its left.
    static func mergedRowFragments(_ input: [RecognizedTextLine]) -> [RecognizedTextLine] {
        var lines = input
        var index = 0
        while index < lines.count {
            if isNumberOnly(lines[index].text), let target = nearest(to: index, in: lines, rightward: true) {
                lines[target] = joined(lines[index], lines[target])
                lines.remove(at: index)
            } else {
                index += 1
            }
        }
        index = 0
        while index < lines.count {
            if isLengthOnly(lines[index].text), let target = nearest(to: index, in: lines, rightward: false) {
                lines[target] = joined(lines[target], lines[index])
                lines.remove(at: index)
            } else {
                index += 1
            }
        }
        return lines
    }

    static func isNumberOnly(_ text: String) -> Bool {
        text.range(of: #"^\d{1,2}[.)]?$"#, options: .regularExpression) != nil
    }

    static func isLengthOnly(_ text: String) -> Bool {
        let reading = read(text, bareNumbers: false)
        return reading.seconds != nil && reading.number == nil && reading.body.filter(\.isLetter).isEmpty
    }

    /// True when two boxes overlap by at least half the height of the smaller one.
    static func sameRow(_ a: CGRect, _ b: CGRect) -> Bool {
        let overlap = min(a.maxY, b.maxY) - max(a.minY, b.minY)
        return overlap > 0 && overlap >= 0.5 * min(a.height, b.height)
    }

    private static func nearest(to index: Int, in lines: [RecognizedTextLine], rightward: Bool) -> Int? {
        let box = lines[index].box
        let slack: CGFloat = 0.01
        let candidates = lines.indices.filter { other in
            guard other != index, sameRow(box, lines[other].box) else { return false }
            let text = lines[other].text
            if rightward {
                return !isNumberOnly(text) && lines[other].box.minX >= box.maxX - slack
            }
            return !isLengthOnly(text) && lines[other].box.maxX <= box.minX + slack
        }
        return rightward
            ? candidates.min { lines[$0].box.minX < lines[$1].box.minX }
            : candidates.max { lines[$0].box.maxX < lines[$1].box.maxX }
    }

    private static func joined(_ left: RecognizedTextLine, _ right: RecognizedTextLine) -> RecognizedTextLine {
        RecognizedTextLine(left.text + " " + right.text, box: left.box.union(right.box))
    }

    // MARK: - Columns

    /// The order to read boxes in: column by column, left to right, each top down. Lines narrower
    /// than half the photo form the columns (lines whose spans overlap share one, so a centred
    /// list is one column); a wide line joins the one column it overlaps, or, when it spans
    /// several (a title across the top), is read before or after them by its height.
    static func readingOrder(_ boxes: [CGRect]) -> [Int] {
        struct Column {
            var minX: CGFloat
            var maxX: CGFloat
            var members: [Int]
        }
        let narrow = boxes.indices.filter { boxes[$0].width < 0.5 }.sorted { boxes[$0].minX < boxes[$1].minX }
        var columns: [Column] = []
        for index in narrow {
            if let last = columns.last, boxes[index].minX < last.maxX - 0.005 {
                columns[columns.count - 1].maxX = max(last.maxX, boxes[index].maxX)
                columns[columns.count - 1].members.append(index)
            } else {
                columns.append(Column(minX: boxes[index].minX, maxX: boxes[index].maxX, members: [index]))
            }
        }
        var spanning: [Int] = []
        for index in boxes.indices where boxes[index].width >= 0.5 {
            let overlapping = columns.indices.filter { columns[$0].minX < boxes[index].maxX && boxes[index].minX < columns[$0].maxX }
            if overlapping.count == 1 {
                columns[overlapping[0]].members.append(index)
            } else {
                spanning.append(index)
            }
        }
        let topDown: (Int, Int) -> Bool = { boxes[$0].midY > boxes[$1].midY }
        let top = columns.flatMap(\.members).map { boxes[$0].maxY }.max() ?? 0
        let above = spanning.filter { boxes[$0].midY > top }.sorted(by: topDown)
        let below = spanning.filter { boxes[$0].midY <= top }.sorted(by: topDown)
        return above + columns.flatMap { $0.members.sorted(by: topDown) } + below
    }

    // MARK: - Artists and the Album

    /// When most tracks read "Artist – Title", splits them. If every track names the same
    /// artist, that is the album's artist (returned) and the tracks keep none of their own.
    static func splitArtists(_ entries: inout [CaseTrackList.Entry]) -> String {
        let separator = #"\s+[–—-]\s+|\s+/\s+"#
        let split = entries.map { entry -> (String, String)? in
            guard let range = entry.title.range(of: separator, options: .regularExpression) else { return nil }
            let performer = trimmedLeaders(String(entry.title[..<range.lowerBound]))
            let title = trimmedLeaders(String(entry.title[range.upperBound...]))
            return performer.isEmpty || title.isEmpty ? nil : (performer, title)
        }
        let found = split.compactMap { $0 }
        guard entries.count >= 2, found.count * 5 >= entries.count * 3 else { return "" }
        let first = found[0].0
        let shared = found.count == entries.count
            && found.allSatisfy { $0.0.caseInsensitiveCompare(first) == .orderedSame }
        for index in entries.indices {
            guard let pair = split[index] else { continue }
            entries[index].title = pair.1
            entries[index].performer = shared ? "" : pair.0
        }
        return shared ? first : ""
    }

    /// The album's title and artist from the lines printed above the tracks: the two largest,
    /// top first. One line reading "Artist – Album" is split; otherwise the upper line is taken
    /// as the artist and the lower as the title, and a lone line as the title.
    static func albumAndArtist(_ header: [RecognizedTextLine], sharedPerformer: String) -> (title: String, performer: String) {
        let largest = header.sorted { $0.box.height > $1.box.height }.prefix(2).sorted { $0.box.midY > $1.box.midY }
        var texts = largest.map { cleanedTitle($0.text) }.filter { !$0.isEmpty }
        if !sharedPerformer.isEmpty {
            texts.removeAll { $0.caseInsensitiveCompare(sharedPerformer) == .orderedSame }
            return (texts.first ?? "", sharedPerformer)
        }
        if texts.count == 1, let range = texts[0].range(of: #"\s+[–—-]\s+|:\s+"#, options: .regularExpression) {
            return (trimmedLeaders(String(texts[0][range.upperBound...])), trimmedLeaders(String(texts[0][..<range.lowerBound])))
        }
        switch texts.count {
        case 0: return ("", "")
        case 1: return (texts[0], "")
        default: return (texts[1], texts[0])
        }
    }

    // MARK: - Text Clean-Up

    /// Runs of spaces become one.
    static func collapsed(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Without dot leaders, dashes, bullets and spaces at either end ("Song ........", "– Song").
    static func trimmedLeaders(_ text: String) -> String {
        collapsed(text.replacingOccurrences(of: #"^[\s.·…_\-–—|•*]+|[\s.·…_\-–—|•*]+$"#, with: "", options: .regularExpression))
    }

    /// A title without its leaders and the quotation marks around it.
    static func cleanedTitle(_ text: String) -> String {
        let trimmed = trimmedLeaders(text)
        return trimmedLeaders(trimmed.replacingOccurrences(of: #"^["“”„]+|["“”„]+$"#, with: "", options: .regularExpression))
    }

    private static func matches(_ pattern: String, in text: String) -> [NSTextCheckingResult] {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
    }
}
