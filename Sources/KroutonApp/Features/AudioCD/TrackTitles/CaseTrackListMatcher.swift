import AudioKit
import Foundation

// MARK: - What the Review Sheet Shows

/// The titles a photographed track list proposes for an Audio CD project, one row per project
/// track, as the review sheet shows and edits them. Nothing is applied until the person confirms.
struct CasePhotoProposal: Identifiable, Equatable, Sendable {
    struct Row: Identifiable, Equatable, Sendable {
        /// The project track's id.
        let id: UUID
        /// The track's place in the project, from 1.
        let number: Int
        let currentTitle: String
        var title: String
        var performer: String
        let trackSeconds: Int?
        let recognizedSeconds: Int?
        /// True when the person typed the current title: it's replaced only if they tick the row.
        let currentIsTyped: Bool
        var isIncluded: Bool

        /// True when the photo's length for this title is within 2 seconds of the track's.
        var lengthsAgree: Bool { CaseTrackListMatcher.isClose(trackSeconds, recognizedSeconds) }
    }

    let id = UUID()
    var albumTitle: String
    var includesAlbumTitle: Bool
    var albumPerformer: String
    var includesAlbumPerformer: Bool
    var rows: [Row]
    /// How many tracks were read from the photo.
    let recognizedTrackCount: Int

    var showsPerformers: Bool { rows.contains { !$0.performer.isEmpty } }
}

// MARK: - Matching Tracks

/// Pairs the tracks read from a photo with the project's tracks: by order, and by length where
/// both have one and they're within 2 seconds, so a missing or extra track on either side doesn't
/// shift every title after it.
enum CaseTrackListMatcher {
    static let toleranceSeconds = 2

    static func isClose(_ a: Int?, _ b: Int?) -> Bool {
        guard let a, let b else { return false }
        return abs(a - b) <= toleranceSeconds
    }

    /// The track's length in whole seconds, from the full analysis or the quick probe.
    static func seconds(of track: AudioTrack) -> Int? {
        (track.frameCount ?? track.probedFrameCount).map { Int((Double($0) / 75).rounded()) }
    }

    /// For each project track, in order, the index of the recognized entry that names it, or nil.
    /// Tracks whose lengths agree are pinned first (the longest run in order); the tracks between
    /// two pins take the entries between them by position. Before the first pin they're counted
    /// back from it, so an extra line at the top doesn't shift the rest. Where the two sides of a
    /// gap differ in size, a pair whose lengths are both known and disagree is left out.
    static func match(trackSeconds: [Int?], entrySeconds: [Int?]) -> [Int?] {
        let trackCount = trackSeconds.count, entryCount = entrySeconds.count
        var result = [Int?](repeating: nil, count: trackCount)
        guard trackCount > 0, entryCount > 0 else { return result }
        let anchors = lengthAnchors(trackSeconds, entrySeconds)
        var previous = (track: -1, entry: -1)
        for anchor in anchors + [(track: trackCount, entry: entryCount)] {
            let tracks = Array((previous.track + 1)..<anchor.track)
            let entries = Array((previous.entry + 1)..<anchor.entry)
            let countsBack = previous.track < 0 && anchor.track < trackCount
            let pairs = min(tracks.count, entries.count)
            for offset in 0..<pairs {
                let track = countsBack ? tracks[tracks.count - pairs + offset] : tracks[offset]
                let entry = countsBack ? entries[entries.count - pairs + offset] : entries[offset]
                let disagree = trackSeconds[track] != nil && entrySeconds[entry] != nil
                    && !isClose(trackSeconds[track], entrySeconds[entry])
                if tracks.count != entries.count && disagree { continue }
                result[track] = entry
            }
            if anchor.track < trackCount { result[anchor.track] = anchor.entry }
            previous = anchor
        }
        return result
    }

    /// The most track–entry pairs, in order on both sides, whose lengths agree.
    static func lengthAnchors(_ tracks: [Int?], _ entries: [Int?]) -> [(track: Int, entry: Int)] {
        let trackCount = tracks.count, entryCount = entries.count
        var best = [[Int]](repeating: [Int](repeating: 0, count: entryCount + 1), count: trackCount + 1)
        for track in stride(from: trackCount - 1, through: 0, by: -1) {
            for entry in stride(from: entryCount - 1, through: 0, by: -1) {
                var value = max(best[track + 1][entry], best[track][entry + 1])
                if isClose(tracks[track], entries[entry]) { value = max(value, best[track + 1][entry + 1] + 1) }
                best[track][entry] = value
            }
        }
        var anchors: [(track: Int, entry: Int)] = []
        var track = 0, entry = 0
        while track < trackCount, entry < entryCount {
            if isClose(tracks[track], entries[entry]), best[track][entry] == best[track + 1][entry + 1] + 1 {
                anchors.append((track: track, entry: entry))
                track += 1
                entry += 1
            } else if best[track + 1][entry] >= best[track][entry + 1] {
                track += 1
            } else {
                entry += 1
            }
        }
        return anchors
    }

    // MARK: - Proposal

    /// The review sheet's starting point. A row is ticked when it has a new title and the
    /// current one wasn't typed by the person; the album fields are ticked when they're empty.
    static func proposal(for list: CaseTrackList, tracks: [AudioTrack], albumTitle: String,
                         albumPerformer: String) -> CasePhotoProposal {
        let trackSeconds = tracks.map(seconds(of:))
        let matches = match(trackSeconds: trackSeconds, entrySeconds: list.entries.map(\.seconds))
        let rows = tracks.indices.map { index -> CasePhotoProposal.Row in
            let track = tracks[index]
            let entry = matches[index].map { list.entries[$0] }
            let title = AudioProject.sanitizeCDTextField(entry?.title ?? "")
            let typed = track.userEdited.contains(.title) && !track.title.isEmpty
            return CasePhotoProposal.Row(
                id: track.id, number: index + 1, currentTitle: track.title, title: title,
                performer: AudioProject.sanitizeCDTextField(entry?.performer ?? ""),
                trackSeconds: trackSeconds[index], recognizedSeconds: entry?.seconds,
                currentIsTyped: typed, isIncluded: !typed && !title.isEmpty && title != track.title)
        }
        let readTitle = AudioProject.sanitizeCDTextField(list.albumTitle)
        let readPerformer = AudioProject.sanitizeCDTextField(list.albumPerformer)
        return CasePhotoProposal(
            albumTitle: readTitle.isEmpty ? albumTitle : readTitle,
            includesAlbumTitle: albumTitle.isEmpty && !readTitle.isEmpty,
            albumPerformer: readPerformer.isEmpty ? albumPerformer : readPerformer,
            includesAlbumPerformer: albumPerformer.isEmpty && !readPerformer.isEmpty,
            rows: rows, recognizedTrackCount: list.entries.count)
    }

    // MARK: - Applying

    /// Writes the ticked rows and album fields into the project as one undo step. A track's own
    /// artist is filled only where the person hasn't typed one. Returns how many titles changed.
    @MainActor
    @discardableResult
    static func apply(_ proposal: CasePhotoProposal, to controller: AudioProjectController) -> Int {
        var changed = 0
        controller.edit("Read Track List from Photo") { project in
            if proposal.includesAlbumTitle {
                let title = AudioProject.sanitizeCDTextField(proposal.albumTitle)
                if !title.isEmpty { project.albumTitle = title }
            }
            if proposal.includesAlbumPerformer {
                let performer = AudioProject.sanitizeCDTextField(proposal.albumPerformer)
                if !performer.isEmpty { project.albumPerformer = performer }
            }
            let albumPerformer = project.albumPerformer
            for row in proposal.rows where row.isIncluded {
                let title = AudioProject.sanitizeCDTextField(row.title)
                let performer = AudioProject.sanitizeCDTextField(row.performer)
                guard !title.isEmpty, project.track(row.id) != nil else { continue }
                project.update(row.id) { track in
                    if track.title != title {
                        track.title = title
                        changed += 1
                    }
                    track.userEdited.insert(.title)
                    if !performer.isEmpty, !track.userEdited.contains(.performer),
                       performer.caseInsensitiveCompare(albumPerformer) != .orderedSame {
                        track.performer = performer
                        // Typed, so the file's tags applied again don't replace it.
                        track.userEdited.insert(.performer)
                    }
                }
            }
        }
        return changed
    }
}
