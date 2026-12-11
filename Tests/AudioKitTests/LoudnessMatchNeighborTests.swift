#if canImport(XCTest)
import XCTest
#endif
import Foundation
import AudioKit

/// A loudness match is measured for one pair of tracks; it goes when the next track changes.
final class LoudnessMatchNeighborTests: XCTestCase {
    private func project() -> AudioProject {
        var project = AudioProject()
        let added = project.append(["a.wav", "b.wav", "c.wav", "d.wav"].map { URL(fileURLWithPath: "/Music/\($0)") })
        for track in added {
            project.update(track.id) {
                $0.transitionToNext = TrackTransitionSpec(overlapSeconds: 4, gainMatchOffsetDB: 6)
            }
        }
        return project
    }

    private func matches(_ project: AudioProject) -> [String: Double?] {
        Dictionary(uniqueKeysWithValues: project.tracks.map {
            ($0.source.lastPathComponent, $0.transitionToNext.gainMatchOffsetDB)
        })
    }

    /// Moving B down: A is now followed by C, B by D and C by B, so their matches go; D's stays.
    func testAMoveClearsTheMatchesOfTracksWithANewNeighbor() {
        let before = project()
        var after = before
        after.move(before.tracks[1].id, by: 1)
        after.clearLoudnessMatches(whereNextTrackChangedSince: before)
        let read = matches(after)
        XCTAssertEqual(read["a.wav"], .some(nil))
        XCTAssertEqual(read["b.wav"], .some(nil))
        XCTAssertEqual(read["c.wav"], .some(nil))
        XCTAssertEqual(read["d.wav"], .some(6))
        XCTAssertEqual(after.tracks.first?.transitionToNext.effectiveIncomingTrimDB, 0)
    }

    /// Removing B: only A, now followed by C, loses its match.
    func testARemovalClearsOnlyThePreviousTracksMatch() {
        let before = project()
        var after = before
        after.remove(before.tracks[1].id)
        after.clearLoudnessMatches(whereNextTrackChangedSince: before)
        let read = matches(after)
        XCTAssertEqual(read["a.wav"], .some(nil))
        XCTAssertEqual(read["c.wav"], .some(6))
        XCTAssertEqual(read["d.wav"], .some(6))
    }

    /// An edit that keeps the order keeps every match.
    func testAnEditThatKeepsTheOrderKeepsEveryMatch() {
        let before = project()
        var after = before
        after.albumTitle = "Night Drive"
        after.clearLoudnessMatches(whereNextTrackChangedSince: before)
        XCTAssertEqual(after.tracks, before.tracks)
    }
}
