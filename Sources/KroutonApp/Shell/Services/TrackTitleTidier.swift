import AudioKit
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - CD-Text Track Titles from File Names

/// Turns the file names that untagged tracks fall back to ("01 - Artist - song_name.flac") into
/// CD-Text titles ("song name") and the album's artist, when a person presses Tidy Titles in the
/// Audio CD editor. The clean-up is plain rules and works on every Mac. With Apple Intelligence
/// on (Settings › Labels & Printers), the on-device model then fixes the capitalization of titles
/// that have none ("the long and winding road" becomes "The Long and Winding Road"); an answer
/// that adds, drops or changes a word is thrown away. One undo step reverts the lot.
@MainActor
enum TrackTitleTidier {
    struct Proposal: Equatable, Sendable {
        var titles: [String]
        /// The part every name starts with ("Artist - …"), or empty.
        var performer: String
        /// A second shared part ("Artist - Album - …"), or empty.
        var album: String
    }

    /// The model session for one press of Tidy Titles; closed again when the press is done.
    static let slot = IntelligenceSessionSlot(instructions: """
        You fix the capitalization of song titles. Keep every word, its spelling and the order. \
        Don't add, remove or translate words.
        """)
    /// Titles per request: about 20 titles and their answers stay well inside the model's
    /// 4,096-token context; more go to a new session (Apple's TN3193).
    static let modelBatchSize = 20

    // MARK: - Which Tracks

    /// A title a person would retype: empty (CD-Text then uses the file name), the file name
    /// itself, or one with underscores.
    static func needsTidying(title: String, fileStem: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed == fileStem || trimmed.contains("_")
    }

    static func candidates(in controller: AudioProjectController) -> [AudioTrack] {
        controller.project.tracks.filter { track in
            // A track still being read may yet get its title from its tags.
            if case .pending? = controller.analysis[track.id] { return false }
            return !track.userEdited.contains(.title)
                && needsTidying(title: track.title, fileStem: track.source.deletingPathExtension().lastPathComponent)
        }
    }

    // MARK: - Rules

    /// The titles, artist and album that a set of file names (without extensions) spell out.
    static func tidy(fileStems: [String]) -> Proposal {
        var names = stripTrackNumbers(fileStems.map(spaced))
        let performer = commonLeadingPart(names)
        var album = ""
        if !performer.isEmpty {
            names = stripTrackNumbers(names.map(droppingLeadingPart))
            album = commonLeadingPart(names)
            if !album.isEmpty { names = stripTrackNumbers(names.map(droppingLeadingPart)) }
        }
        let titles = zip(names, fileStems).map { name, stem in
            let title = trimSeparators(name)
            return title.isEmpty ? trimSeparators(spaced(stem)) : title
        }
        return Proposal(titles: titles, performer: performer, album: album)
    }

    /// Underscores become spaces, and runs of spaces one.
    static func spaced(_ name: String) -> String {
        name.replacingOccurrences(of: "_", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Drops a leading track number: "01 - ", "1. ", "03) " always; "07 " only when every name
    /// has one, so "99 Luftballons" on its own keeps its number. A number whose dot or dash is
    /// followed by a digit ("1-800…", "99.9 FM") is part of the title.
    static func stripTrackNumbers(_ names: [String]) -> [String] {
        let punctuated = #"^\d{1,3}\s*[.)\-]\s*(?=\D)"#
        let spaceOnly = #"^\d{1,3}\s+"#
        let everyNameNumbered = names.count >= 2
            && names.allSatisfy { $0.range(of: #"^\d{1,3}[\s.)\-]"#, options: .regularExpression) != nil }
        return names.map { name in
            let match = name.range(of: punctuated, options: .regularExpression)
                ?? (everyNameNumbered ? name.range(of: spaceOnly, options: .regularExpression) : nil)
            guard let match else { return name }
            let rest = String(name[match.upperBound...])
            return rest.isEmpty ? name : rest
        }
    }

    /// The part before the first " - " when every name (at least two) has the same one, and it
    /// isn't just a number such as a year.
    static func commonLeadingPart(_ names: [String]) -> String {
        guard names.count >= 2 else { return "" }
        let heads = names.map { name -> String? in
            guard let dash = name.range(of: " - ") else { return nil }
            return String(name[..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        guard let first = heads[0], !first.isEmpty, !first.allSatisfy(\.isNumber),
              heads.allSatisfy({ $0?.caseInsensitiveCompare(first) == .orderedSame }) else { return "" }
        return first
    }

    static func droppingLeadingPart(_ name: String) -> String {
        guard let dash = name.range(of: " - ") else { return name }
        return String(name[dash.upperBound...])
    }

    static func trimSeparators(_ name: String) -> String {
        name.trimmingCharacters(in: CharacterSet(charactersIn: "-_").union(.whitespacesAndNewlines))
    }

    // MARK: - Capitalization by the Model

    /// A title with letters but no capitals at all. All-caps titles ("ABBA", "HUMBLE.") are left
    /// as they are.
    static func needsCapitalizing(_ title: String) -> Bool {
        let letters = title.filter(\.isLetter)
        return letters.count >= 2 && !letters.contains(where: \.isUppercase)
    }

    /// The words of a title, ignoring case, accents and punctuation.
    static func words(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
    }

    /// The model's titles where they keep exactly the words of the originals; the originals
    /// wherever they don't, or when the model answered with a different number of titles.
    static func accepted(_ answers: [String], for originals: [String]) -> [String] {
        guard answers.count == originals.count else { return originals }
        return zip(answers, originals).map { answer, original in
            let candidate = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            return !words(candidate).isEmpty && words(candidate) == words(original) ? candidate : original
        }
    }

    static func prompt(_ titles: [String]) -> String {
        "Fix the capitalization of these \(titles.count) song titles. Answer with \(titles.count) titles, in this order.\n"
            + titles.map { "- " + $0 }.joined(separator: "\n")
    }

    /// `titles` with the model's capitalization where it's on, available and needed; otherwise
    /// `titles` unchanged, without loading the model.
    static func capitalized(_ titles: [String]) async -> [String] {
        let needing = titles.indices.filter { needsCapitalizing(titles[$0]) }
        guard !needing.isEmpty, LabelSuggester.isEnabled, IntelligenceSessionSlot.isModelAvailable else { return titles }
        var result = titles
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            slot.open(prewarm: false)
            defer { slot.close() }
            for start in stride(from: 0, to: needing.count, by: modelBatchSize) {
                let batch = Array(needing[start..<min(start + modelBatchSize, needing.count)])
                let originals = batch.map { titles[$0] }
                guard let answers = try? await ask(originals) else { continue }
                for (index, title) in zip(batch, accepted(answers, for: originals)) { result[index] = title }
            }
        }
        #endif
        return result
    }

    #if canImport(FoundationModels)
    @available(macOS 26, *)
    private static func ask(_ titles: [String]) async throws -> [String] {
        let session = slot.takeSession()
        return try await session.respond(to: prompt(titles), generating: TrackTitlesAnswer.self,
                                         options: GenerationOptions(sampling: .greedy)).content.titles
    }
    #endif

    // MARK: - Applying

    /// Tidies the titles of the tracks that still show a file name, and fills in the album's
    /// artist and title when they're empty and every name shares them. One undo step. Returns
    /// how many track titles changed.
    @discardableResult
    static func tidyTitles(in controller: AudioProjectController) async -> Int {
        let tracks = candidates(in: controller)
        guard !tracks.isEmpty else { return 0 }
        let proposal = tidy(fileStems: tracks.map { $0.source.deletingPathExtension().lastPathComponent })
        let titles = await capitalized(proposal.titles)
        var changed = 0
        controller.edit("Tidy Track Titles") { project in
            for (track, title) in zip(tracks, titles) {
                let clean = AudioProject.sanitizeCDTextField(title)
                // The person may have typed a title while the model was answering.
                guard !clean.isEmpty, let current = project.track(track.id),
                      !current.userEdited.contains(.title), current.title != clean else { continue }
                project.update(track.id) {
                    $0.title = clean
                    $0.userEdited.insert(.title)
                }
                changed += 1
            }
            if project.albumPerformer.isEmpty, !proposal.performer.isEmpty {
                project.albumPerformer = AudioProject.sanitizeCDTextField(proposal.performer)
            }
            if project.albumTitle.isEmpty, !proposal.album.isEmpty {
                project.albumTitle = AudioProject.sanitizeCDTextField(proposal.album)
            }
        }
        return changed
    }
}

#if canImport(FoundationModels)
@available(macOS 26, *)
@Generable
struct TrackTitlesAnswer {
    @Guide(description: "The same titles in the same order, with only their capitalization changed")
    var titles: [String]
}
#endif
