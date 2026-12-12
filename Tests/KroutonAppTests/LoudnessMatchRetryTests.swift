import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Match Loudness Measures Again Only for a Crossfade

@MainActor
final class LoudnessMatchRetryTests: XCTestCase {
    private let pair: [URL?] = [URL(fileURLWithPath: "/tmp/a.wav"), URL(fileURLWithPath: "/tmp/b.wav")]

    private func matched(_ spec: TrackTransitionSpec) -> TrackTransitionSpec {
        var updated = spec
        updated.gainMatchOffsetDB = 3
        return updated
    }

    /// The transition is made a pause while the match measures: there is nothing to match, so
    /// it neither measures again nor stores a match.
    func testATransitionMadeAPauseMeanwhileGetsNoMatch() async {
        let model = MontageLoudnessModel()
        var current = TrackTransitionSpec(overlapSeconds: 4)
        var measurements = 0
        var committed: [TrackTransitionSpec] = []

        await model.measureAndApply(
            pair: pair,
            read: { current },
            currentPair: { self.pair },
            commit: { committed.append($0) },
            measure: { measuring in
                measurements += 1
                current = TrackTransitionSpec(overlapSeconds: 0, pregapSeconds: 2)
                return self.matched(measuring)
            }
        )

        XCTAssertTrue(committed.isEmpty)
        XCTAssertEqual(measurements, 1)
    }

    /// The crossfade's length changes during every measurement (the slider is being dragged):
    /// after three tries nothing is stored, and the note says why.
    func testAnOverlapThatKeepsChangingEndsWithANote() async {
        let model = MontageLoudnessModel()
        var current = TrackTransitionSpec(overlapSeconds: 4)
        var measurements = 0
        var committed: [TrackTransitionSpec] = []

        await model.measureAndApply(
            pair: pair,
            read: { current },
            currentPair: { self.pair },
            commit: { committed.append($0) },
            measure: { measuring in
                measurements += 1
                current.overlapSeconds += 1
                return self.matched(measuring)
            }
        )

        XCTAssertTrue(committed.isEmpty)
        XCTAssertEqual(measurements, 3)
        XCTAssertNotNil(model.note)
    }
}
