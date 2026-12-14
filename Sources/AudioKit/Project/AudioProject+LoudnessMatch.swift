import Foundation

// MARK: - Loudness Matches Follow Their Pair

extension AudioProject {
    /// Turns off the loudness match on every transition whose next track is not the one it had in
    /// `before`. A match is measured for one pair of tracks (the outgoing tail and the incoming
    /// head); after a move, a removal or an addition it would raise a different track by up to
    /// 6 dB, with headroom worked out for the old one.
    public mutating func clearLoudnessMatches(whereNextTrackChangedSince before: AudioProject) {
        var previousNext: [UUID: UUID] = [:]
        for (track, next) in zip(before.tracks, before.tracks.dropFirst()) { previousNext[track.id] = next.id }
        let current = tracks
        for (i, track) in current.enumerated() where track.transitionToNext.gainMatchOffsetDB != nil {
            let next = i + 1 < current.count ? current[i + 1].id : nil
            guard next != previousNext[track.id] else { continue }
            update(track.id) { $0.transitionToNext.gainMatchOffsetDB = nil }
        }
    }
}
