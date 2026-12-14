import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Undo Keeps What the Analysis Measured

@MainActor
final class UndoKeepsAnalysisTests: XCTestCase {
    /// A 16-bit stereo 44.1 kHz WAV of a quiet 440 Hz tone, `seconds` long.
    private func writeWAV(to url: URL, seconds: Int) throws {
        let frames = 44_100 * seconds
        var samples = [Int16](repeating: 0, count: frames * 2)
        for i in 0..<frames {
            let value = Int16(sin(2 * Double.pi * 440 * Double(i) / 44_100) * 8_000)
            samples[2 * i] = value
            samples[2 * i + 1] = value
        }
        var data = Data()
        func text(_ s: String) { data.append(contentsOf: Array(s.utf8)) }
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        let dataBytes = UInt32(frames * 4)
        text("RIFF"); u32(36 + dataBytes); text("WAVE")
        text("fmt "); u32(16); u16(1); u16(2); u32(44_100); u32(44_100 * 4); u16(4); u16(16)
        text("data"); u32(dataBytes)
        for sample in samples { u16(UInt16(bitPattern: sample)) }
        try data.write(to: url)
    }

    /// Type the album title while a track is analyzed, let the analysis finish, then Undo: the
    /// title goes back, the track keeps its length, and the project can be laid out.
    func testUndoAfterTheAnalysisFinishesKeepsTheTrackLength() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("UndoKeepsAnalysis_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let tone = folder.appendingPathComponent("tone.wav")
        try writeWAV(to: tone, seconds: 5)
        var project = AudioProject()
        let added = project.append([tone])
        let id = try XCTUnwrap(added.first?.id)
        let controller = AudioProjectController(project: project, service: AudioAnalysisService(), persist: { _ in })
        let undo = UndoManager()
        undo.groupsByEvent = false
        controller.undoManager = undo

        // Still on the main actor, so the analysis hasn't written anything yet.
        XCTAssertNil(controller.project.track(id)?.frameCount)
        undo.beginUndoGrouping()
        controller.edit("Edit Album Title") { $0.albumTitle = "Night Drive" }
        undo.endUndoGrouping()

        let deadline = Date().addingTimeInterval(20)
        while controller.readyAnalysis(id) == nil, Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let length = try XCTUnwrap(controller.project.track(id)?.frameCount)
        XCTAssertEqual(length, 375)

        undo.undo()
        XCTAssertEqual(controller.project.albumTitle, "")
        XCTAssertEqual(controller.project.track(id)?.frameCount, length)
        XCTAssertNotNil(controller.project.layout().layout)

        undo.redo()
        XCTAssertEqual(controller.project.albumTitle, "Night Drive")
        XCTAssertEqual(controller.project.track(id)?.frameCount, length)
    }
}
