import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - A Loudness Match Goes With Its Pair

@MainActor
final class LoudnessMatchReorderTests: XCTestCase {
    /// A,B,C with a match on A; moving B down leaves A followed by C, with no match, and Undo
    /// brings both the order and the match back.
    func testMovingTheIncomingTrackTurnsTheMatchOff() throws {
        var project = AudioProject()
        let added = project.append(["a", "b", "c"].map { URL(fileURLWithPath: "/tmp/krouton-match-\($0).wav") })
        project.update(added[0].id) {
            $0.transitionToNext = TrackTransitionSpec(overlapSeconds: 4, gainMatchOffsetDB: 6)
        }
        let controller = AudioProjectController(project: project, persist: { _ in })
        let undo = UndoManager()
        undo.groupsByEvent = false
        controller.undoManager = undo

        undo.beginUndoGrouping()
        controller.move([added[1].id], by: 1)
        undo.endUndoGrouping()
        XCTAssertEqual(controller.project.tracks.map(\.id), [added[0].id, added[2].id, added[1].id])
        XCTAssertNil(controller.transition(after: added[0].id).gainMatchOffsetDB)
        XCTAssertEqual(controller.transition(after: added[0].id).effectiveIncomingTrimDB, 0)

        undo.undo()
        XCTAssertEqual(controller.project.tracks.map(\.id), added.map(\.id))
        XCTAssertEqual(controller.transition(after: added[0].id).gainMatchOffsetDB, 6)
    }
}
