#if canImport(XCTest)
import XCTest
#endif
import AudioKit
import Foundation
import OpticalCore

// MARK: - One Disc of a Split Audio CD

final class AudioDiscProjectTests: XCTestCase {
    /// 15 five-minute tracks and one of 6:40: two 80-minute CDs, 15 tracks and 1.
    private func twoDiscProject() -> AudioProject {
        var project = AudioProject(albumTitle: "Fillmore", albumPerformer: "The Kroutons", upc: "0123456789012")
        _ = project.append((1...16).map { URL(fileURLWithPath: String(format: "/tmp/trk_%02d.wav", $0)) })
        for i in 0..<16 {
            project.update(project.tracks[i].id) {
                $0.title = String(format: "Song %02d", i + 1)
                $0.frameCount = i == 15 ? 30_000 : 22_500
                $0.transitionToNext = TrackTransitionSpec(overlapSeconds: 0, preGapSeconds: 2)
            }
        }
        return project
    }

    func testEachDiscBecomesAOneDiscProjectWithItsOwnTracks() throws {
        let project = twoDiscProject()
        XCTAssertEqual(project.discPlan().discs.count, 2)
        let first = try XCTUnwrap(project.project(forDisc: 1))
        let second = try XCTUnwrap(project.project(forDisc: 2))
        XCTAssertEqual(first.tracks.map(\.title), (1...15).map { String(format: "Song %02d", $0) })
        XCTAssertEqual(second.tracks.map(\.title), ["Song 16"])
        XCTAssertEqual(first.discPlan().discs.count, 1)
        XCTAssertEqual(second.discPlan().discs.count, 1)
        XCTAssertEqual(second.tracks.first?.frameCount, 30_000, "Tracks are kept whole")
    }

    func testADiscCarriesItsOwnTitle() throws {
        var project = twoDiscProject()
        project.setMetadata(DiscVolumeMetadata(discNumber: 2, title: "Fillmore (Encore)", performer: "The Kroutons Live",
                                               upc: ""), forDisc: 2)
        let second = try XCTUnwrap(project.project(forDisc: 2))
        XCTAssertEqual(second.albumTitle, "Fillmore (Encore)")
        XCTAssertEqual(second.albumPerformer, "The Kroutons Live")
        XCTAssertEqual(try XCTUnwrap(project.project(forDisc: 1)).albumTitle, "Fillmore")
    }

    func testAManualBreakDoesNotFollowItsDiscIntoTheProject() throws {
        var project = twoDiscProject()
        let ninth = project.tracks[8].id
        project.update(ninth) { $0.startsNewDisc = true }
        let second = try XCTUnwrap(project.project(forDisc: 2))
        XCTAssertEqual(second.tracks.first?.id, ninth)
        XCTAssertFalse(second.tracks.contains { $0.startsNewDisc })
        XCTAssertEqual(second.discPlan().discs.count, 1)
    }

    func testNoProjectForADiscThePlanDoesNotHave() {
        XCTAssertNil(twoDiscProject().project(forDisc: 3))
    }
}
