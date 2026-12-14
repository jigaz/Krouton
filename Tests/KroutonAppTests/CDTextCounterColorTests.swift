import AudioKit
import Foundation
import SwiftUI
import XCTest
@testable import KroutonApp

// MARK: - An Over-Full CD-Text Count Is Red Wherever It Shows

final class CDTextCounterColorTests: XCTestCase {
    /// 99 tracks with 60-character titles and artists need far more than 255 packs: the cue
    /// inspector colors that count red, as the deck footer does, not green.
    func testAnOverFullCountIsRed() throws {
        let long = String(repeating: "A", count: 60)
        var project = AudioProject()
        _ = project.append((1...99).map { URL(fileURLWithPath: String(format: "/tmp/t%02d.wav", $0)) })
        for track in project.tracks {
            project.update(track.id) {
                $0.title = long
                $0.performer = long
                $0.frameCount = 3_000
                $0.transitionToNext = TrackTransitionSpec(overlapSeconds: 0, pregapSeconds: 0)
            }
        }
        let usage = try XCTUnwrap(project.fullestCDTextUsage())
        XCTAssertTrue(usage.isOver)
        XCTAssertEqual(usage.level.counterColor, Color.red)
    }

    func testAFittingCountIsGreen() throws {
        var project = AudioProject(albumTitle: "X")
        _ = project.append([URL(fileURLWithPath: "/tmp/a.wav")])
        project.update(project.tracks[0].id) { $0.title = "AB"; $0.frameCount = 3_000 }
        XCTAssertEqual(try XCTUnwrap(project.fullestCDTextUsage()).level.counterColor, Color.green)
    }
}
