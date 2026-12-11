import Foundation

// MARK: - Layout

extension AudioProject {
    /// Integer frame layout for the cue sheet and the burn stream, plus anything
    /// that had to be adjusted or that blocks burning. `layout` is nil when a
    /// track has not been analyzed yet.
    public func layout(capacityFrames: Int64? = nil) -> (layout: [AudioTrackLayout]?, issues: [AudioProjectIssue]) {
        var issues: [AudioProjectIssue] = []
        if tracks.isEmpty { return (nil, [.noTracks]) }
        if tracks.count > Self.maximumTracks { issues.append(.tooManyTracks(tracks.count)) }

        let missing = tracks.filter { $0.frameCount == nil }
        if !missing.isEmpty { return (nil, issues + missing.map { .notAnalyzed(trackID: $0.id) }) }

        var result: [AudioTrackLayout] = []
        var audioStart: Int64 = 0
        for (i, track) in tracks.enumerated() {
            let frames = track.frameCount ?? 0
            var index00: Int64?
            var index01 = audioStart
            var overlap: Int64 = 0
            if i > 0 {
                let previous = tracks[i - 1]
                let previousFrames = previous.frameCount ?? 0
                let previousEnd = result[i - 1].audioStart + previousFrames
                let transition = previous.transitionToNext
                if transition.isCrossfading {
                    // Neither track may give up more than half its length to one fade.
                    let requested = transition.overlapRedBookFrames
                    overlap = max(0, min(requested, previousFrames / 2, frames / 2))
                    if overlap != requested {
                        issues.append(.overlapTrimmed(trackID: previous.id, requested: requested, used: overlap))
                    }
                    audioStart = previousEnd - overlap
                    index01 = audioStart + Int64((Double(overlap) * transition.index01Ratio).rounded())
                } else {
                    let gap = transition.pregapRedBookFrames
                    audioStart = previousEnd + gap
                    index00 = gap > 0 ? previousEnd : nil
                    index01 = audioStart
                }
            }
            result.append(AudioTrackLayout(trackID: track.id, number: i + 1, audioStart: audioStart,
                                           index00: index00, index01: index01, overlapWithPrevious: overlap))
        }

        // Red Book's 4-second minimum holds for the track as the disc cuts it: from its INDEX 01
        // to the next track's INDEX 00 (or INDEX 01), or to the end. A crossfade on either side
        // hands part of the file to the neighbor, so a long enough file can still be too short.
        for (i, track) in tracks.enumerated() {
            let frames = track.frameCount ?? 0
            let cutEnd = i + 1 < result.count
                ? (result[i + 1].index00 ?? result[i + 1].index01)
                : result[i].audioStart + frames
            let cut = min(frames, cutEnd - result[i].index01)
            if cut < Self.minimumTrackFrames { issues.append(.trackTooShort(trackID: track.id, frames: cut)) }
        }

        if let last = result.last, let capacityFrames {
            let total = last.audioStart + (tracks.last?.frameCount ?? 0)
            if total > capacityFrames { issues.append(.exceedsCapacity(frames: total, capacity: capacityFrames)) }
        }
        return (result, issues)
    }

    /// Total program length in frames, or nil while any track is unanalyzed.
    public var totalFrames: Int64? {
        guard let layout = layout().layout, let last = layout.last, let frames = tracks.last?.frameCount else { return nil }
        return last.audioStart + frames
    }
}
