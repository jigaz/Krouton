#if canImport(XCTest)
import XCTest
#endif
import AudioKit
import Foundation

// MARK: - Red Book's 4-Second Minimum on the Track as Cut

/// The disc cuts each track from its INDEX 01 to the next track's INDEX 00 (or INDEX 01), so a
/// crossfade on either side takes part of the file into the neighbor. The 4-second minimum is
/// checked on that cut, not on the file.
final class TrackCutLengthTests: XCTestCase {
    /// Three tracks: 2 minutes, `middleFrames`, 2 minutes, every join set to `transition`.
    private func project(middleFrames: Int64, transition: TrackTransitionSpec) -> AudioProject {
        var project = AudioProject()
        _ = project.append((1...3).map { URL(fileURLWithPath: "/tmp/krouton-cut-length-\($0).wav") })
        let ids = project.tracks.map(\.id)
        for (i, id) in ids.enumerated() {
            project.update(id) {
                $0.frameCount = i == 1 ? middleFrames : 9_000
                $0.transitionToNext = transition
            }
        }
        return project
    }

    private let crossfade = TrackTransitionSpec(overlapSeconds: 2.5, pregapSeconds: 0)

    func testTwoCrossfadesCutAFourSecondFileToTwoSeconds() {
        // Each 2.5 s fade is trimmed to half the 300-frame file; INDEX 01 sits halfway into each.
        let p = project(middleFrames: 300, transition: crossfade)
        XCTAssertTrue(p.layout().issues.contains(.trackTooShort(trackID: p.tracks[1].id, frames: 150)))
    }

    func testASixSecondInterludeBetweenCrossfadesIsCutBelowFourSeconds() {
        // 450 frames, 188-frame fades with INDEX 01 at 94 frames: 450 - 188 = 262 frames on the disc.
        let p = project(middleFrames: 450, transition: crossfade)
        XCTAssertTrue(p.layout().issues.contains(.trackTooShort(trackID: p.tracks[1].id, frames: 262)))
    }

    func testTheLastTrackIsMeasuredFromItsIndex01() {
        var p = AudioProject()
        _ = p.append([URL(fileURLWithPath: "/tmp/krouton-cut-a.wav"), URL(fileURLWithPath: "/tmp/krouton-cut-b.wav")])
        let ids = p.tracks.map(\.id)
        p.update(ids[0]) {
            $0.frameCount = 9_000
            $0.transitionToNext = TrackTransitionSpec(overlapSeconds: 2.5, pregapSeconds: 0, index01Ratio: 0.85)
        }
        p.update(ids[1]) { $0.frameCount = 400 }
        // INDEX 01 is 160 frames into the 400-frame file: 240 frames are left for the track.
        XCTAssertTrue(p.layout().issues.contains(.trackTooShort(trackID: ids[1], frames: 240)))
    }

    func testGaplessJoinsAndPausesKeepAFourSecondTrack() {
        for transition in [TrackTransitionSpec(overlapSeconds: 0, pregapSeconds: 0),
                           TrackTransitionSpec(overlapSeconds: 0, pregapSeconds: 2)] {
            let issues = project(middleFrames: 300, transition: transition).layout().issues
            XCTAssertFalse(issues.contains { if case .trackTooShort = $0 { return true } else { return false } })
        }
    }

    func testARenderOfATrackCutTooShortIsRefused() {
        let p = project(middleFrames: 300, transition: crossfade)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonCutLength_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertThrowsError(try AudioDiscRenderer.render(project: p, into: dir)) { error in
            guard case .blocked? = error as? AudioRenderError else { return XCTFail("expected .blocked, got \(error)") }
        }
    }
}
