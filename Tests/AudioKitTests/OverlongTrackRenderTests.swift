#if canImport(XCTest)
import XCTest
#endif
import AudioKit
import Foundation

// MARK: - One Track Longer Than the Disc

/// A single track longer than the disc plans to one disc with an `itemExceedsDisc` issue, so the
/// "more than one CD" check never sees it. The render must refuse it before writing anything.
final class OverlongTrackRenderTests: XCTestCase {
    func testOneTrackLongerThanTheDiscIsRefusedBeforeRendering() {
        var project = AudioProject(albumTitle: "Mix")
        _ = project.append([URL(fileURLWithPath: "/tmp/krouton-overlong-mix.flac")])
        // 80 minutes of audio; an 80-minute CD-R holds 79:57.
        project.update(project.tracks[0].id) { $0.frameCount = 360_000 }
        XCTAssertEqual(project.discPlan().discs.count, 1)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonOverlong_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertThrowsError(try AudioDiscRenderer.render(project: project, into: dir)) { error in
            guard case .blocked? = error as? AudioRenderError else { return XCTFail("expected .blocked, got \(error)") }
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.path), "Nothing is rendered")
    }

    func testATrackThatFitsGetsPastTheCheck() {
        var project = AudioProject(albumTitle: "Mix")
        _ = project.append([URL(fileURLWithPath: "/tmp/krouton-fitting-mix-missing.flac")])
        project.update(project.tracks[0].id) { $0.frameCount = 359_775 }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonFitting_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        // The file doesn't exist, so the render stops at the decode, after every check passed.
        XCTAssertThrowsError(try AudioDiscRenderer.render(project: project, into: dir)) { error in
            guard case .decodeFailed? = error as? AudioRenderError else { return XCTFail("expected .decodeFailed, got \(error)") }
        }
    }
}
