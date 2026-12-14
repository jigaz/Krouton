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

    func testCharactersTheBurnChangesAreCountedAsFolded() throws {
        var project = AudioProject(albumTitle: "", albumPerformer: "")
        _ = project.append([URL(fileURLWithPath: "/tmp/a.wav")])
        project.update(project.tracks[0].id) { $0.title = "Ágætis 日本"; $0.frameCount = 3_000 }
        // One field, and the disc gets it changed.
        XCTAssertEqual(try XCTUnwrap(project.fullestCDTextUsage()).foldedFields, 1)
    }

    /// The counter counts the text the burn sends (`CDTextSanitizer.sanitize` of each field):
    /// "Café" goes onto the disc as "Cafe", so it is folded; each em dash is two characters on
    /// the disc; a field longer than 60 characters is cut.
    func testTheCounterCountsTheTextTheBurnSends() throws {
        var project = AudioProject(albumTitle: "Café", albumPerformer: "Band")
        _ = project.append([URL(fileURLWithPath: "/tmp/a.wav"), URL(fileURLWithPath: "/tmp/b.wav")])
        let dashes = String(repeating: "\u{2014}", count: 30)
        let long = String(repeating: "x", count: 75)
        project.update(project.tracks[0].id) { $0.title = dashes; $0.frameCount = 3_000 }
        project.update(project.tracks[1].id) { $0.title = long; $0.frameCount = 3_000 }

        let usage = try XCTUnwrap(project.cdTextUsage())
        let burned = try CDTextBlockCompiler.compile(CDTextInput(
            album: [.title: CDTextSanitizer.sanitize("Café"), .performer: "Band"],
            tracks: [
                [.title: CDTextSanitizer.sanitize(dashes), .performer: "Band"],
                [.title: CDTextSanitizer.sanitize(long), .performer: "Band"],
            ]))
        XCTAssertEqual(usage.packs, burned.packs.count)
        // The album title, the dashes and the long title change on the way to the disc.
        XCTAssertEqual(usage.foldedFields, 3)
    }

    func testNoCDTextWhenItIsSwitchedOff() {
        var project = makeProject(tracks: 3, title: "Song", performer: "Band")
        project.writeCDText = false
        XCTAssertNil(project.fullestCDTextUsage())
        XCTAssertTrue(project.cdTextUsageByDisc().isEmpty)
    }

    /// The counters' colors follow the level: fits up to 240 packs, nearly full up to 255, over
    /// above.
    func testTheLevelFollowsThePackCount() {
        XCTAssertEqual(CDTextUsage(packs: 240, foldedFields: 0).level, .fits)
        XCTAssertEqual(CDTextUsage(packs: 241, foldedFields: 0).level, .nearlyFull)
        XCTAssertEqual(CDTextUsage(packs: 255, foldedFields: 0).level, .nearlyFull)
        XCTAssertEqual(CDTextUsage(packs: 1_011, foldedFields: 0).level, .over)
    }
}
