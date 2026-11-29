import AVFoundation
import Foundation

// MARK: - Honest Track Data
//
// Track metadata that comes from the file or the user, never made up: ISRCs are never
// invented (`AudioTrack.setISRC` checks their shape); every field says where it came from
// (`MetadataSource`); an unknown performer stays nil, so no CD-Text field is written; file names give
// only a conservative suggestion (`FilenameTitleGuess`). Loudness and clipping are
// in LoudnessMeter.swift, waveform data in its own file next to it.

// MARK: - Provenance

/// Where a metadata value came from.
enum MetadataSource: String, Codable, Sendable {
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
struct Sourced<Value: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    /// The value.
    var value: Value
    /// Where it came from.
    var source: MetadataSource
    init(_ value: Value, _ source: MetadataSource) {
        self.value = value
        self.source = source
    }
}

/// Everything optional. An absent field is written nowhere: no CD-TEXT pack,
/// no cue line, no subcode.
struct TrackMetadata: Codable, Sendable, Equatable {
    /// The title, if known.
    var title: Sourced<String>?
    /// The performer, if known.
    var performer: Sourced<String>?
    init(title: Sourced<String>? = nil, performer: Sourced<String>? = nil) {
        self.title = title
        self.performer = performer
    }
}

// MARK: - Filename guess (a suggestion, labelled as one)

/// Suggests a title and performer from a file name.
enum FilenameTitleGuess {
    /// Only tokens that are unambiguous export clutter, and only at the END of the
    /// name. "Final Countdown", "Radio Edit" and "Demo Tape" survive.
    private static let trailingClutter: Set<String> = [
        "final", "master", "mastered", "bounce", "v1", "v2", "v3", "v4", "v5",
        "1644", "2444", "2448", "2496", "44k", "48k", "96k",
    ]

    /// Strips a leading track number and trailing export words, splits "Artist - Title", and
    /// fixes the case only of names that are all one case. Never guesses an ISRC.
    static func guess(from url: URL) -> TrackMetadata {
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
// Meant to be called with the user's edits, then the file's tags, then the file name guess.
