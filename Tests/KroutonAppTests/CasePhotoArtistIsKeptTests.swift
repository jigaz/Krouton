import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - An Artist Read from the Case Photo Is Kept

@MainActor
final class CasePhotoArtistIsKeptTests: XCTestCase {
    /// Read Track List from Photo sets a track's own artist; the file's tags, applied again on
    /// every Undo and Redo (and at launch), must not put the tagged artist back over it.
    func testTheArtistReadFromThePhotoIsNotReplacedByTheTags() throws {
        var project = AudioProject()
        let added = project.append([URL(fileURLWithPath: "/tmp/CasePhotoArtistIsKept-missing.wav")])
        let id = try XCTUnwrap(added.first?.id)
        let controller = AudioProjectController(project: project, service: AudioAnalysisService(), persist: { _ in })
        let row = CasePhotoProposal.Row(
            id: id, number: 1, currentTitle: "", title: "Hoppipolla", performer: "Photo Artist",
            trackSeconds: nil, recognizedSeconds: nil, currentIsTyped: false, isIncluded: true)
        let proposal = CasePhotoProposal(
            albumTitle: "", includesAlbumTitle: false, albumPerformer: "", includesAlbumPerformer: false,
            rows: [row], recognizedTrackCount: 1)

        CaseTrackListMatcher.apply(proposal, to: controller)
        var track = try XCTUnwrap(controller.project.track(id))
        XCTAssertEqual(track.performer, "Photo Artist")
        XCTAssertTrue(track.userEdited.contains(.performer))

        track.applyScanned(title: "Tagged Title", performer: "Tagged Artist", isrc: nil)
        XCTAssertEqual(track.title, "Hoppipolla")
        XCTAssertEqual(track.performer, "Photo Artist")
    }
}
