#if canImport(XCTest)
import XCTest
#endif
@testable import AudioKit
import Foundation
import OpticalCore

// MARK: - The CD-Text Counter

final class CDTextUsageTests: XCTestCase {
    /// `count` tracks of 40 seconds each, which still fit one disc at 99 tracks.
    private func makeProject(tracks count: Int, title: String = "", performer: String = "") -> AudioProject {
        var project = AudioProject(albumTitle: "", albumPerformer: "")
        _ = project.append((1...count).map { URL(fileURLWithPath: String(format: "/tmp/t%02d.wav", $0)) })
        for track in project.tracks {
            project.update(track.id) {
                $0.title = title
                $0.performer = performer
                $0.frameCount = 3_000
                $0.transitionToNext = TrackTransitionSpec(overlapSeconds: 0, pregapSeconds: 0)
            }
        }
        return project
    }

    func testASmallDiscCountsItsPacksPlusThreeSizePacks() throws {
        var project = AudioProject(albumTitle: "X", albumPerformer: "")
        _ = project.append([URL(fileURLWithPath: "/tmp/a.wav")])
        project.update(project.tracks[0].id) { $0.title = "AB"; $0.frameCount = 3_000 }
        // "X" NUL "AB" NUL is 5 bytes: one title pack. Plus the three size packs.
        let usage = try XCTUnwrap(project.fullestCDTextUsage())
        XCTAssertEqual(usage.packs, 4)
        XCTAssertFalse(usage.isOver)
        XCTAssertEqual(usage.overBy, 0)
    }

    func testAnOverflowingBlockReportsHowManyPacksItNeeds() throws {
        let long = String(repeating: "A", count: 60)
        let project = makeProject(tracks: 99, title: long, performer: long)
        XCTAssertEqual(project.discPlan().discs.count, 1)
        let usage = try XCTUnwrap(project.fullestCDTextUsage(), "An overflow must not read as no CD-Text")
        XCTAssertGreaterThan(usage.packs, 255)
        XCTAssertTrue(usage.isOver)
        XCTAssertEqual(usage.overBy, usage.packs - 255)
    }

    func testISRCAndUPCCodesAreNotCounted() throws {
        var plain = makeProject(tracks: 20, title: "Song", performer: "Band")
        let before = try XCTUnwrap(plain.fullestCDTextUsage())
        for track in plain.tracks { plain.update(track.id) { _ = $0.setISRC("USKRO2600001") } }
        plain.upc = "0123456789012"
        XCTAssertEqual(try XCTUnwrap(plain.fullestCDTextUsage()).packs, before.packs)
    }

    func testEachDiscOfASplitProjectIsCountedOnItsOwn() throws {
        // 16 five-minute tracks: two 80-minute discs, 15 tracks and 1.
        var project = AudioProject(albumTitle: "Fillmore", albumPerformer: "The Kroutons")
        _ = project.append((1...16).map { URL(fileURLWithPath: String(format: "/tmp/trk_%02d.wav", $0)) })
        for i in 0..<16 {
            project.update(project.tracks[i].id) {
                $0.title = String(format: "Song %02d", i + 1)
                $0.frameCount = i == 15 ? 30_000 : 22_500
                $0.transitionToNext = TrackTransitionSpec(overlapSeconds: 0, pregapSeconds: 2)
            }
        }
        let perDisc = project.cdTextUsageByDisc()
        XCTAssertEqual(perDisc.count, 2)
        let first = try XCTUnwrap(project.project(forDisc: 1)?.cdTextUsage())
        let second = try XCTUnwrap(project.project(forDisc: 2)?.cdTextUsage())
        XCTAssertEqual(perDisc, [first, second])
        XCTAssertGreaterThan(first.packs, second.packs)
        XCTAssertEqual(project.fullestCDTextUsage(), first)
    }

    func testCharactersLatin1LacksAreCountedAsFolded() throws {
        var project = AudioProject(albumTitle: "", albumPerformer: "")
        _ = project.append([URL(fileURLWithPath: "/tmp/a.wav")])
        project.update(project.tracks[0].id) { $0.title = "Ágætis 日本"; $0.frameCount = 3_000 }
        // "Á", "æ" are Latin-1; the Japanese characters are not.
        XCTAssertEqual(try XCTUnwrap(project.fullestCDTextUsage()).foldedFields, 1)
    }

    func testNoCDTextWhenItIsSwitchedOff() {
        var project = makeProject(tracks: 3, title: "Song", performer: "Band")
        project.writeCDText = false
        XCTAssertNil(project.fullestCDTextUsage())
        XCTAssertTrue(project.cdTextUsageByDisc().isEmpty)
    }
}
