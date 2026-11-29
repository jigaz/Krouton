import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Moving Tracks From the Keyboard

@MainActor
final class TrackReorderTests: XCTestCase {
    private func controller(_ count: Int) -> AudioProjectController {
        var project = AudioProject()
        _ = project.append((1...count).map { URL(fileURLWithPath: "/tmp/krouton-reorder-\($0).wav") })
        return AudioProjectController(project: project, persist: { _ in })
    }

    private func order(_ c: AudioProjectController) -> [String] {
        c.project.tracks.map { $0.source.lastPathComponent }
    }

    func testSelectedTracksMoveTogetherInOneStep() {
        let c = controller(5)
        let picked = Set([c.project.tracks[1].id, c.project.tracks[3].id])
        c.move(picked, by: -1)
        XCTAssertEqual(order(c).map { $0.filter(\.isNumber) }, ["2", "1", "4", "3", "5"])
        c.move(picked, by: 1)
        XCTAssertEqual(order(c).map { $0.filter(\.isNumber) }, ["1", "2", "3", "4", "5"])
    }

    func testNothingMovesPastTheEnds() {
        let c = controller(3)
        let firstAndSecond = Set(c.project.tracks.prefix(2).map(\.id))
        XCTAssertFalse(c.canMove(firstAndSecond, by: -1))
        c.move(firstAndSecond, by: -1)
        XCTAssertEqual(order(c).map { $0.filter(\.isNumber) }, ["1", "2", "3"])
        XCTAssertTrue(c.canMove(firstAndSecond, by: 1))
        XCTAssertFalse(c.canMove([], by: 1))
    }
}
