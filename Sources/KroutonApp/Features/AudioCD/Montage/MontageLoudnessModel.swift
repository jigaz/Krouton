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
