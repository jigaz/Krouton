import AudioKit
import Foundation
import Observation

// MARK: - Montage Loudness Model

/// The montage editor's loudness match and clip check for one transition. Both tracks' edges are
/// decoded once off the main actor and kept while the editor shows the same pair; measuring and
/// the peak prediction run off it too. Edits go back through the editor's commit, so they are
/// undoable like every other transition edit.
@MainActor
@Observable
final class MontageLoudnessModel {
    /// True while the edges are decoded or measured for Match Loudness.
    private(set) var isMeasuring = false
    /// Why the last match set nothing, or a note on what it set; already localized.
    private(set) var note: String?
    /// How many dB both sides must come down for the overlap to stop clipping; nil when it doesn't.
    private(set) var clipTrimDB: Double?

    @ObservationIgnored private var edges: CrossfadeLoudnessMatch.Edges?
    @ObservationIgnored private var edgesSources: [URL] = []
    @ObservationIgnored private var loading: Task<CrossfadeLoudnessMatch.Edges, Error>?
    @ObservationIgnored private var loadingSources: [URL] = []

    // MARK: - Decoding

    private func edges(outgoing: URL, incoming: URL) async throws -> CrossfadeLoudnessMatch.Edges {
        let sources = [outgoing, incoming]
        if sources == edgesSources, let edges { return edges }
        if sources == loadingSources, let loading { return try await loading.value }
        let task = Task { try await CrossfadeLoudnessMatch.Edges.decode(outgoing: outgoing, incoming: incoming) }
        loading = task
        loadingSources = sources
        defer {
            if loadingSources == sources {
                loading = nil
                loadingSources = []
            }
        }
        let decoded = try await task.value
        edges = decoded
        edgesSources = sources
        return decoded
    }

    // MARK: - Match Loudness

    /// Measures the transition and returns `spec` with the offset applied, or nil (with `note`
    /// saying why) when there is nothing to apply.
    func match(_ spec: TrackTransitionSpec, outgoing: URL?, incoming: URL?) async -> TrackTransitionSpec? {
        guard let outgoing, let incoming else {
            note = KroutonL10n.tr("Both tracks are needed to match loudness.")
            return nil
        }
        isMeasuring = true
        note = nil
        defer { isMeasuring = false }
        let result: CrossfadeLoudnessMatch.Outcome
        do {
            let decoded = try await edges(outgoing: outgoing, incoming: incoming)
            result = await Task.detached(priority: .userInitiated) {
                CrossfadeLoudnessMatch.measure(decoded, spec: spec)
            }.value
        } catch {
            note = KroutonL10n.tr("Krouton couldn't read the audio of these tracks.")
            return nil
        }
        switch result {
        case .matched(let offsetDB, _, _, let limited):
            note = limited ? KroutonL10n.tr("Limited by the trim range (-12 to +6 dB) or by the incoming track's headroom.") : nil
            var updated = spec
            updated.gainMatchOffsetDB = offsetDB
            return updated
        case .outgoingSilent:
            note = KroutonL10n.tr("The end of the outgoing track is silent: nothing to match.")
        case .incomingSilent:
            note = KroutonL10n.tr("The start of the incoming track is silent: nothing to match.")
        case .tooShort:
            note = KroutonL10n.tr("A track is too short to measure its loudness.")
        }
        return nil
    }

    /// Measures and applies the match to the transition as it is when the measurement returns,
    /// keeping edits made meanwhile. If the crossfade's length changed, the figure was measured
    /// for another overlap, so it measures again (the decoded audio is kept, so that is quick).
    /// `read` gives the transition as it is now, `currentPair` the two tracks' files as they are
    /// now, and `commit` applies the result as one undo step.
    func measureAndApply(
        outgoing: URL?,
        incoming: URL?,
        read: () -> TrackTransitionSpec,
        currentPair: () -> [URL?],
        commit: (TrackTransitionSpec) -> Void
    ) async {
        await measureAndApply(
            pair: [outgoing, incoming],
            read: read,
            currentPair: currentPair,
            commit: commit,
            measure: { await self.match($0, outgoing: outgoing, incoming: incoming) }
        )
    }

    /// The loop behind `measureAndApply(outgoing:incoming:read:currentPair:commit:)`, with the
    /// measurement passed in so a test can drive it. A figure is committed only while the
    /// tracks on either side are still `pair`: one measured for another neighbor would raise
    /// or lower the wrong track. It stops when the transition is no longer a crossfade, and
    /// says so in `note` when the overlap changed during every try.
    func measureAndApply(
        pair: [URL?],
        read: () -> TrackTransitionSpec,
        currentPair: () -> [URL?],
        commit: (TrackTransitionSpec) -> Void,
        measure: @MainActor (TrackTransitionSpec) async -> TrackTransitionSpec?
    ) async {
        var measured = read()
        for _ in 0..<3 {
            guard let updated = await measure(measured) else { return }
            guard currentPair() == pair else {
                note = KroutonL10n.tr("The tracks changed while measuring: nothing was matched.")
                return
            }
            let latest = read()
            // Made a pause or a gapless join meanwhile: there is no overlap left to match.
            guard latest.isCrossfading else { return }
            if let applied = Self.applyingMatch(updated.gainMatchOffsetDB, measuredFor: measured, to: latest) {
                commit(applied)
                return
            }
            measured = latest
        }
        note = KroutonL10n.tr("The crossfade's length kept changing while measuring: nothing was matched.")
    }

    /// `latest` with the match measured for `measured`, or nil when the overlap's length changed
    /// in between and the match must be measured again. Everything else in `latest` (edits made
    /// while measuring) is kept.
    nonisolated static func applyingMatch(
        _ offsetDB: Double?, measuredFor measured: TrackTransitionSpec, to latest: TrackTransitionSpec
    ) -> TrackTransitionSpec? {
        guard latest.overlapRedBookFrames == measured.overlapRedBookFrames else { return nil }
        var applied = latest
        applied.gainMatchOffsetDB = offsetDB
        return applied
    }

    /// Forgets the last note, when matching is turned off.
    func clearNote() {
        note = nil
    }

    // MARK: - Clip Check

    /// Predicts the summed overlap's peak for `spec` and updates `clipTrimDB`. A pair that can't
    /// be decoded shows no warning; the burn reports what it can't read.
    func refreshPeak(_ spec: TrackTransitionSpec, outgoing: URL?, incoming: URL?) async {
        guard spec.isCrossfading, let outgoing, let incoming else {
            clipTrimDB = nil
            return
        }
        guard let decoded = try? await edges(outgoing: outgoing, incoming: incoming) else {
            clipTrimDB = nil
            return
        }
        let peak = await Task.detached(priority: .utility) {
            CrossfadeLoudnessMatch.overlapPeak(decoded, spec: spec)
        }.value
        guard !Task.isCancelled else { return }
        clipTrimDB = CrossfadeLoudnessMatch.clipTrimDB(peak: peak)
    }
}
