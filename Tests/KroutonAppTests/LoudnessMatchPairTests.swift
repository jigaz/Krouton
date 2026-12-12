import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Match Loudness Lands Only on the Pair It Measured

@MainActor
final class LoudnessMatchPairTests: XCTestCase {
    private let first = URL(fileURLWithPath: "/tmp/a.wav")
    private let second = URL(fileURLWithPath: "/tmp/b.wav")
    private let third = URL(fileURLWithPath: "/tmp/c.wav")

    /// The figure the fake measurement returns.
    private func matched(_ spec: TrackTransitionSpec) -> TrackTransitionSpec {
        var updated = spec
        updated.gainMatchOffsetDB = 6
        return updated
    }

    /// A→B is measured; while it measures, B is moved away and C now follows A. The figure was
    /// measured for B, so nothing is committed onto A→C.
    func testAFigureMeasuredForAnotherIncomingTrackIsNotCommitted() async {
        let model = MontageLoudnessModel()
        let spec = TrackTransitionSpec(overlapSeconds: 4)
        let measuredPair: [URL?] = [first, second]
        let changedPair: [URL?] = [first, third]
        var pairNow = measuredPair
        var committed: [TrackTransitionSpec] = []

        await model.measureAndApply(
            pair: measuredPair,
            read: { spec },
            currentPair: { pairNow },
            commit: { committed.append($0) },
            measure: { measuring in
                pairNow = changedPair
                return self.matched(measuring)
            }
        )

        XCTAssertTrue(committed.isEmpty)
        XCTAssertNotNil(model.note)
    }

    /// The same pair when the measurement returns: the figure is committed.
    func testAFigureForTheSamePairIsCommitted() async {
        let model = MontageLoudnessModel()
        let spec = TrackTransitionSpec(overlapSeconds: 4)
        let pair: [URL?] = [first, second]
        var committed: [TrackTransitionSpec] = []

        await model.measureAndApply(
            pair: pair,
            read: { spec },
            currentPair: { pair },
            commit: { committed.append($0) },
            measure: { self.matched($0) }
        )

        XCTAssertEqual(committed.map(\.gainMatchOffsetDB), [6])
    }
}
