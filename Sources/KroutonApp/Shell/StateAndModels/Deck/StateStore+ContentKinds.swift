import AudioKit
import Foundation
import OpticalCore

// MARK: - StateStore — One Deck per Kind of Content

/// The content follows you between formats of one kind (`ContentKind`), and each kind keeps its
/// own deck: switching Audio CD to MP3 CD keeps the track list, switching to Hybrid Data shows
/// the data files, and switching back finds both as you left them. `stagedFiles` is always the
/// deck of the kind on screen (`activeContentKind`); the others wait in `otherKindFiles`.
///
/// What stays with each format is not moved: the gaps, CD-TEXT, ISRC and crossfades are in the
/// audio project and apply only where the format uses them; file-system options, recovery data,
/// disc size, burn speed and the disc split are settings of the format. The disc title, the
/// destination queue (copies and burners) and the label design are single values for every
/// format, as they always were.
@MainActor
extension StateStore {
    // MARK: - Switching Kinds

    /// Called when the chosen task changes. Only a burn format has a kind: a Copy, Depot or
    /// Label task leaves the deck as it is.
    func switchContentKind(toTaskID taskID: String) {
        guard let kind = FormatID(rawValue: taskID)?.contentKind else { return }
        if kind == activeContentKind {
            // Audio CD, CD-Extra and MP3 CD share the audio project, which the Audio CD editor
            // may have changed since the deck was last read.
            if kind == .audio { syncAudioDeckWithProject() }
            return
        }
        activateContentKind(kind)
    }

    /// Puts `kind`'s deck on `stagedFiles` and keeps the one it replaces.
    func activateContentKind(_ kind: ContentKind) {
        guard kind != activeContentKind else { return }
        otherKindFiles[activeContentKind] = stagedFiles.isEmpty ? nil : stagedFiles
        stagedFiles = otherKindFiles.removeValue(forKey: kind) ?? []
        activeContentKind = kind
        if kind == .audio { syncAudioDeckWithProject() }
    }

    /// The disc image currently staged in the Burn Image slot, regardless of which deck is open.
    var stagedImageDeckEntry: StagedFileEntry? {
        if activeContentKind == .single(.imageBurn) {
            return stagedFiles.first
        }
        return otherKindFiles[.single(.imageBurn)]?.first
    }

    /// Clears only the Burn Image slot and Depot's staged mark, leaving every other deck (such as
    /// the Audio CD project or a data disc) untouched.
    func clearStagedImageDeck() {
        if activeContentKind == .single(.imageBurn) {
            stagedFiles.removeAll()
        } else {
            otherKindFiles.removeValue(forKey: .single(.imageBurn))
        }
        self.stagedDepotItemID = nil
    }

    /// Every file on any deck, for what must not be deleted while it is in use.
    var allDeckURLs: [URL] {
        stagedFiles.map(\.url)
            + otherKindFiles.values.flatMap { $0.map(\.url) }
            + audioController.project.tracks.map(\.source)
    }

    // MARK: - The Audio Deck Follows the Audio Project

    /// Makes the audio deck the audio project's tracks, in the project's order: the project is the
    /// one track list for Audio CD, CD-Extra and MP3 CD, and MP3 CD reads its files from it. Files
    /// already on the deck keep their entries; new ones are read off the main actor, after any
    /// files still being added.
    func syncAudioDeckWithProject() {
        let previous = stagingTask
        stagingTask = Task { @MainActor [weak self] in
            if let previous { await previous.value }
            guard let self, self.activeContentKind == .audio else { return }
            let sources = self.audioController.project.tracks.map(\.source)
            var known: [URL: StagedFileEntry] = [:]
            for entry in self.stagedFiles where known[entry.url.standardizedFileURL] == nil {
                known[entry.url.standardizedFileURL] = entry
            }
            let missing = sources.filter { known[$0.standardizedFileURL] == nil }
            let read = missing.isEmpty ? [] : await StateStore.inspectedOffMain(existing: missing)
            // The task may have changed while the files were read.
            guard self.activeContentKind == .audio else { return }
            for entry in read { known[entry.url.standardizedFileURL] = entry }
            let ordered = sources.compactMap { known[$0.standardizedFileURL] }
            if ordered != self.stagedFiles { self.stagedFiles = ordered }
        }
    }

    /// `deck` in the order of the audio project's tracks, which is the order of the MP3 CD. Files
    /// that aren't tracks follow, in their own order; with no tracks the deck is as it is.
    nonisolated static func orderedLikeProject(_ deck: [StagedFileEntry], sources: [URL]) -> [StagedFileEntry] {
        guard !sources.isEmpty else { return deck }
        var rank: [URL: Int] = [:]
        for (index, source) in sources.enumerated() where rank[source.standardizedFileURL] == nil {
            rank[source.standardizedFileURL] = index
        }
        let tracks = deck.filter { rank[$0.url.standardizedFileURL] != nil }
            .sorted { (rank[$0.url.standardizedFileURL] ?? 0) < (rank[$1.url.standardizedFileURL] ?? 0) }
        let others = deck.filter { rank[$0.url.standardizedFileURL] == nil }
        return tracks + others
    }

    /// Takes the tracks out of the audio project that `entry` is the file of.
    func removeAudioTracks(of entry: StagedFileEntry) {
        let target = entry.url.standardizedFileURL
        let ids = Set(audioController.project.tracks.filter { $0.source.standardizedFileURL == target }.map(\.id))
        if !ids.isEmpty { audioController.removeTracks(ids) }
    }

    // MARK: - From the Audio List to a Data Disc

    /// Data workspace › Add Tracks from Audio CD: adds the audio list's files to the data disc as
    /// ordinary files. The audio list is not changed.
    @discardableResult
    func addAudioTracksToDataDeck() -> Task<Void, Never> {
        addStagedURLs(audioController.project.tracks.map(\.source))
    }

    // MARK: - Saving the Other Decks

    /// The decks that aren't on screen, as `storageKey` and files, in a fixed order. The audio
    /// deck isn't saved: it is rebuilt from the audio project, which is.
    var otherDecksForSaving: [(key: String, files: [StagedFileEntry])] {
        otherKindFiles
            .filter { $0.key != .audio && !$0.value.isEmpty }
            .map { (key: $0.key.storageKey, files: $0.value) }
            .sorted { $0.key < $1.key }
    }

    /// Puts saved decks back as the decks that aren't on screen. A kind Krouton doesn't know, and
    /// the kind on screen, are left out; so is the audio deck unless `includeAudio` (a project
    /// saves it, a session rebuilds it from the audio project).
    func restoreOtherDecks(_ decks: [String: [StagedFileEntry]], includeAudio: Bool = false) {
        var restored: [ContentKind: [StagedFileEntry]] = [:]
        for (key, files) in decks where !files.isEmpty {
            guard let kind = ContentKind(storageKey: key), kind != activeContentKind else { continue }
            if kind == .audio && !includeAudio { continue }
            restored[kind] = files
        }
        otherKindFiles = restored
    }

    /// Where saved decks go when they are put back. The deck on screen was saved as `savedKind`;
    /// when the selected format is now of another kind (BD-R SL, BD-R DL and BDXL were video
    /// formats and are data formats now), that deck waits as its own kind and the selected kind's
    /// own saved deck, if any, comes onto the screen. With no saved kind, or the same one, nothing moves.
    nonisolated static func placeSavedDecks(
        main: [StagedFileEntry], savedKind: ContentKind?, activeKind: ContentKind,
        others: [String: [StagedFileEntry]]
    ) -> (active: [StagedFileEntry], others: [String: [StagedFileEntry]]) {
        guard let savedKind, savedKind != activeKind else { return (main, others) }
        var decks = others
        decks[savedKind.storageKey] = main
        let own = decks.removeValue(forKey: activeKind.storageKey) ?? []
        return (own, decks)
    }
}
