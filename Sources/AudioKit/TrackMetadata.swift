import AVFoundation
import Foundation

// MARK: - Honest Track Data
//
// Track metadata that comes from the file or the user, never made up: ISRCs are
// checked, never invented; every field says where it came from (`MetadataSource`);
// an unknown performer stays nil, so no CD-Text field is written; file names give
// only a conservative suggestion (`FilenameTitleGuess`). Loudness and clipping are
// in LoudnessMeter.swift, waveform data in its own file next to it.
//
// Not wired up yet: `mergeMetadata` has no caller in the app.

// MARK: - Provenance

/// Where a metadata value came from.
public enum MetadataSource: String, Codable, Sendable {
    /// Typed in Krouton; always wins.
    case userEntered
    /// ID3, iTunes or BWF metadata in the file.
    case embeddedTag
    /// An imported .cue sheet.
    case cueSheet
    /// MusicBrainz or similar, by disc ID.
    case discLookup
    /// Parsed from the file name; show it as a suggestion.
    case filenameGuess
}

/// A value and where it came from.
public struct Sourced<Value: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    /// The value.
    public var value: Value
    /// Where it came from.
    public var source: MetadataSource
    public init(_ value: Value, _ source: MetadataSource) {
        self.value = value
        self.source = source
    }
}

/// Everything optional. An absent field is written nowhere: no CD-TEXT pack,
/// no cue line, no subcode.
public struct TrackMetadata: Codable, Sendable, Equatable {
    /// The title, if known.
    public var title: Sourced<String>?
    /// The performer, if known.
    public var performer: Sourced<String>?
    /// The ISRC, if known.
    public var isrc: Sourced<ISRC>?
    public init(title: Sourced<String>? = nil, performer: Sourced<String>? = nil, isrc: Sourced<ISRC>? = nil) {
        self.title = title
        self.performer = performer
        self.isrc = isrc
    }
}

// MARK: - ISRC

/// ISO 3901: 2 letters (country) + 3 alphanumerics (registrant) + 2 digits (year)
/// + 5 digits (designation). Krouton can check the shape. It cannot issue one:
/// codes come from the rights holder's registrant allocation.
public struct ISRC: Codable, Sendable, Equatable, CustomStringConvertible {
    /// 12 characters, no hyphens.
    public let code: String

    /// Accepts the code with or without spaces and hyphens; nil when its shape is wrong.
    public init?(_ raw: String) {
        let compact = raw.uppercased().filter { !$0.isWhitespace && $0 != "-" }
        guard compact.range(of: #"^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$"#, options: .regularExpression) != nil else { return nil }
        code = compact
    }

    /// The code with hyphens, as US-KRO-26-00001.
    public var description: String {
        let c = Array(code)
        return "\(String(c[0..<2]))-\(String(c[2..<5]))-\(String(c[5..<7]))-\(String(c[7..<12]))"
    }
}

// MARK: - Filename guess (a suggestion, labelled as one)

/// Suggests a title and performer from a file name.
public enum FilenameTitleGuess {
    /// Only tokens that are unambiguous export clutter, and only at the END of the
    /// name. "Final Countdown", "Radio Edit" and "Demo Tape" survive.
    private static let trailingClutter: Set<String> = [
        "final", "master", "mastered", "bounce", "v1", "v2", "v3", "v4", "v5",
        "1644", "2444", "2448", "2496", "44k", "48k", "96k",
    ]

    /// Strips a leading track number and trailing export words, splits "Artist - Title", and
    /// fixes the case only of names that are all one case. Never guesses an ISRC.
    public static func guess(from url: URL) -> TrackMetadata {
        var name = url.deletingPathExtension().lastPathComponent
        if !name.contains(" ") { name = name.replacingOccurrences(of: "_", with: " ") }
        // Leading track number: "03 ", "03. ", "03 - ", "03) "
        name = name.replacingOccurrences(of: #"^\s*\d{1,3}\s*[-.)]?\s+"#, with: "", options: .regularExpression)

        var performer: String?
        if let separator = name.range(of: " - ") {
            let left = name[..<separator.lowerBound].trimmingCharacters(in: .whitespaces)
            let right = name[separator.upperBound...].trimmingCharacters(in: .whitespaces)
            if !left.isEmpty, !right.isEmpty {
                performer = left
                name = right
            }
        }

        var words = name.split(separator: " ").map(String.init)
        while words.count > 1, let last = words.last, trailingClutter.contains(last.lowercased()) {
            words.removeLast()
        }
        // Keep the user's capitalisation. Only fix names that are entirely one case.
        var title = words.joined(separator: " ")
        if title == title.lowercased() || title == title.uppercased() { title = title.capitalized }

        return TrackMetadata(
            title: title.isEmpty ? nil : Sourced(title, .filenameGuess),
            performer: performer.map { Sourced($0, .filenameGuess) },
            isrc: nil // never guessed
        )
    }
}

/// Merge order: later sources only fill gaps left by earlier ones.
func mergeMetadata(_ candidates: TrackMetadata...) -> TrackMetadata {
    var merged = TrackMetadata()
    for candidate in candidates {
        merged.title = merged.title ?? candidate.title
        merged.performer = merged.performer ?? candidate.performer
        merged.isrc = merged.isrc ?? candidate.isrc
    }
    return merged
}
// Meant to be called with the user's edits, then the file's tags, then the file name guess.
