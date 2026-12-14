import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Match Loudness Keeps Edits Made While It Measures

final class LoudnessMatchKeepsEditsTests: XCTestCase {
    /// The user bends the curve and moves INDEX 01 while the match measures: the match lands on
    /// the transition as it is now, and those edits stay.
    func testAMatchKeepsEditsThatLeaveTheOverlapAlone() throws {
        let measured = TrackTransitionSpec(overlapSeconds: 4, curveTension: 0, index01Ratio: 0.5)
        var latest = measured
        latest.curveTension = 0.6
        latest.index01Ratio = 0.3
        latest.fadeInCurve = .linear

        let applied = try XCTUnwrap(MontageLoudnessModel.applyingMatch(2.5, measuredFor: measured, to: latest))
        XCTAssertEqual(applied.gainMatchOffsetDB, 2.5)
        XCTAssertEqual(applied.curveTension, 0.6)
        XCTAssertEqual(applied.index01Ratio, 0.3)
        XCTAssertEqual(applied.fadeInCurve, .linear)
        XCTAssertEqual(applied.overlapSeconds, 4)
    }

    /// A new crossfade length while measuring: the figure was for another overlap, so nothing is
    /// applied and the editor measures again.
    func testANewOverlapIsNotGivenTheOldFigure() {
        let measured = TrackTransitionSpec(overlapSeconds: 4)
        var latest = measured
        latest.overlapSeconds = 9
        XCTAssertNil(MontageLoudnessModel.applyingMatch(2.5, measuredFor: measured, to: latest))
    }
}
