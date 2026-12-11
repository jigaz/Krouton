import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

/// Matching a recognized track list to the disc's tracks by order and length.
final class CaseTrackListMatcherTests: XCTestCase {
    func testWithoutLengthsTracksArePairedByOrder() {
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [200, 180, 240], entrySeconds: [nil, nil, nil]), [0, 1, 2])
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [nil, nil], entrySeconds: [10, 20, 30]), [0, 1])
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [], entrySeconds: [10]), [])
    }

    func testAnExtraLineOnThePhotoIsSkippedByLength() {
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [200, 180, 240], entrySeconds: [200, 999, 181, 240]), [0, 2, 3])
        // An extra line at the top: the tracks count back from the first length that agrees.
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [200, 180, 240], entrySeconds: [100, 201, 181, 239]), [1, 2, 3])
    }

    func testATrackMissingFromThePhotoGetsNothing() {
        XCTAssertEqual(CaseTrackListMatcher.match(trackSeconds: [200, 180, 240, 100], entrySeconds: [180, 240, 100]), [nil, 0, 1, 2])
    }

    func testLengthsWithinTwoSecondsAgree() {
        XCTAssertTrue(CaseTrackListMatcher.isClose(200, 202))
        XCTAssertFalse(CaseTrackListMatcher.isClose(200, 203))
        XCTAssertFalse(CaseTrackListMatcher.isClose(nil, 200))
    }

    func testProposalLeavesTypedTitlesUnticked() {
        var typed = AudioTrack(source: URL(fileURLWithPath: "/tmp/b.wav"), title: "My Own Name",
                               frameCount: 181 * 75, transitionToNext: TrackTransitionSpec())
        typed.userEdited.insert(.title)
        let tracks = [
            AudioTrack(source: URL(fileURLWithPath: "/tmp/a.wav"), title: "a", frameCount: 200 * 75,
                       transitionToNext: TrackTransitionSpec()),
            typed,
        ]
        let list = CaseTrackList(albumTitle: "Album", albumPerformer: "Artist", entries: [
            CaseTrackList.Entry(number: 1, title: "First", seconds: 201),
            CaseTrackList.Entry(number: 2, title: "Second", seconds: 180),
        ])
        let proposal = CaseTrackListMatcher.proposal(for: list, tracks: tracks, albumTitle: "", albumPerformer: "Typed")
        XCTAssertEqual(proposal.rows.map(\.title), ["First", "Second"])
        XCTAssertEqual(proposal.rows.map(\.isIncluded), [true, false])
        XCTAssertEqual(proposal.rows.map(\.lengthsAgree), [true, true])
        XCTAssertTrue(proposal.includesAlbumTitle)
        XCTAssertFalse(proposal.includesAlbumPerformer)
        XCTAssertEqual(proposal.recognizedTrackCount, 2)
    }
}
