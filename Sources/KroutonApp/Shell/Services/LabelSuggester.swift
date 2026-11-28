import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - Label Text from the On-Device Model

/// Turns what a disc is made from (a volume name like `SUMMER_2026_FINAL`, file names like
/// `01 - track one.flac`, CD-Text) into the title, subtitle and artwork search a label should
/// show, with Apple's on-device model (Foundation Models, macOS 26 and later). Nothing leaves the
/// Mac. Where the model isn't there (an older macOS, Apple Intelligence off, an Intel Mac),
/// Auto-Label works as before.
@MainActor
enum LabelSuggester {
    struct Suggestion: Equatable, Sendable {
        var title: String
        var subtitle: String
        var artworkQuery: String
    }

    /// Settings › Labels & Printers lets you turn this off.
    static var isEnabled: Bool { Defaults.bool(for: .labelSuggestions, default: true) }

    static var isAvailable: Bool { IntelligenceSessionSlot.isModelAvailable }

    /// The label editor's model session: made when the editor opens with a title that Auto Label
    /// would tidy, and let go when the editor closes or memory runs short.
    static let slot = IntelligenceSessionSlot(instructions: """
        You name optical discs for their printed labels. You get the disc's volume name, a \
        performer if one is known, and the names of the files or tracks on it. Use only what \
        these say: never invent an artist, a year or a title that isn't suggested by them.
        """)

    /// Most items in a prompt, characters per item, and characters for all items. At three to
    /// four characters a token, the items stay under about 400 of the model's 4,096 tokens.
    static let maxPromptItems = 24
    static let maxItemCharacters = 80
    static let itemCharacterBudget = 1_400

    // MARK: - Editor Lifetime

    /// The label editor appeared. Loads the model ahead of time only when Auto Label would ask it.
    static func editorDidOpen(currentTitle: String) {
        slot.open(prewarm: isEnabled && needsTidying(currentTitle))
    }

    /// The label editor went away: the model session goes with it.
    static func editorDidClose() {
        slot.close()
    }

    // MARK: - Titles That Need Tidying

    /// Extensions that mark a title as a file name. A list, not a pattern: "Mozart K.525" and
    /// "Vol.III" are real titles.
    static let fileExtensions: Set<String> = [
        "iso", "img", "dmg", "bin", "cue", "toast", "zip", "mp4", "m4v", "mkv", "mov", "avi", "m2ts", "mts",
        "vob", "wav", "aif", "aiff", "flac", "mp3", "m4a", "jpg", "jpeg", "png", "heic", "pdf", "txt",
    ]

    /// A title that reads as a placeholder or a raw file-system name, which a person would retype.
    /// All-caps alone isn't one: "ABBA", "U2", "AC/DC" and "1989" are real titles.
    static func needsTidying(_ title: String) -> Bool {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || ["KROUTON_DISC", "KROUTON_VIDEO", "UNTITLED", "NO NAME"].contains(trimmed.uppercased()) { return true }
        let looksLikeAFileName = trimmed.contains(".") && fileExtensions.contains((trimmed as NSString).pathExtension.lowercased())
        return trimmed.contains("_") || looksLikeAFileName
    }

    // MARK: - Prompt

    /// The item names a prompt carries: in order, each cut to `maxItemCharacters`, empty ones
    /// skipped, until `maxPromptItems` or the character budget is reached.
    static func promptItems(_ names: [String]) -> [String] {
        var items: [String] = []
        var used = 0
        for name in names {
            let item = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(maxItemCharacters))
            guard !item.isEmpty else { continue }
            guard items.count < maxPromptItems, used + item.count <= itemCharacterBudget else { break }
            items.append(item)
            used += item.count
        }
        return items
    }

    static func prompt(volumeName: String, performer: String, itemNames: [String]) -> String {
        let volume = volumeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let artist = performer.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
            Volume name: \(volume.isEmpty ? "(none)" : String(volume.prefix(maxItemCharacters)))
            Performer: \(artist.isEmpty ? "(unknown)" : String(artist.prefix(maxItemCharacters)))
            Items:
            \(promptItems(itemNames).map { "- " + $0 }.joined(separator: "\n"))
            """
    }

    /// The model's answer, trimmed and cut to what a label and the artwork search can hold.
    static func clamped(title: String, subtitle: String, artworkQuery: String) -> Suggestion {
        func clean(_ text: String, _ limit: Int) -> String {
            String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(limit))
        }
        return Suggestion(title: clean(title, 60), subtitle: clean(subtitle, 60), artworkQuery: clean(artworkQuery, 80))
    }

    // MARK: - Asking the Model

    /// Asks the model; nil when it isn't available, is turned off, or can't answer.
    static func suggest(volumeName: String, performer: String, itemNames: [String]) async -> Suggestion? {
        guard isEnabled, isAvailable else { return nil }
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            return try? await ask(prompt(volumeName: volumeName, performer: performer, itemNames: itemNames))
        }
        #endif
        return nil
    }

    #if canImport(FoundationModels)
    @available(macOS 26, *)
    private static func ask(_ prompt: String) async throws -> Suggestion {
        let session = slot.takeSession()
        let answer = try await session.respond(to: prompt, generating: LabelSuggestionAnswer.self,
                                               options: GenerationOptions(sampling: .greedy)).content
        return clamped(title: answer.title, subtitle: answer.subtitle, artworkQuery: answer.artworkQuery)
    }
    #endif
}

#if canImport(FoundationModels)
@available(macOS 26, *)
@Generable
struct LabelSuggestionAnswer {
    @Guide(description: "The disc's title as it should be printed: words, not a file or volume name; no underscores, no file extensions, no track numbers; at most 40 characters")
    var title: String
    @Guide(description: "The performer, artist, show or a short subtitle such as a season or a date, using only words present in the inputs; empty when nothing given names one")
    var subtitle: String
    @Guide(description: "Words to search for the cover art, using only words present in the inputs: album and artist, film, or show and season; empty for personal or data discs")
    var artworkQuery: String
}
#endif
