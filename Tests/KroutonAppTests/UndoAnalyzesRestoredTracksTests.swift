import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Undo Analyzes a Track Whose Analysis Was Dropped

@MainActor
final class UndoAnalyzesRestoredTracksTests: XCTestCase {
    /// Remove a track while its analysis is still running, then Undo: the track is back, and an
    /// analysis runs for it, so the burn doesn't wait for it until the app is relaunched.
    func testUndoOfARemovalAnalyzesTheTrackAgain() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("UndoAnalyzesRestored_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tone = folder.appendingPathComponent("tone.wav")
        try WAVFixtures.writeTone(to: tone, seconds: 5)
        var project = AudioProject()
        let added = project.append([tone])
        let id = try XCTUnwrap(added.first?.id)
        let controller = AudioProjectController(project: project, service: AudioAnalysisService(), persist: { _ in })
        let undo = UndoManager()
        undo.groupsByEvent = false
        controller.undoManager = undo

        // Still on the main actor, so the analysis started by init hasn't finished.
        XCTAssertNil(controller.readyAnalysis(id))
        undo.beginUndoGrouping()
        controller.remove(id)
        undo.endUndoGrouping()
        XCTAssertNil(controller.project.track(id))

        undo.undo()
        XCTAssertNotNil(controller.project.track(id))
        let deadline = Date().addingTimeInterval(20)
        while controller.readyAnalysis(id) == nil, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertNotNil(controller.readyAnalysis(id))
        XCTAssertEqual(controller.project.track(id)?.frameCount, 375)
    }
}
