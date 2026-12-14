import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - A/B Compare Stays on One Transition

final class TransitionABCompareTests: XCTestCase {
    /// Comparing one transition, stepping to the next and clicking A must not bring back the
    /// first transition's settings.
    func testSteppingToAnotherTransitionStartsANewComparison() {
        let first = UUID(), second = UUID()
        let spec1 = TrackTransitionSpec(overlapSeconds: 3, index01Ratio: 0.3)
        let spec2 = TrackTransitionSpec(overlapSeconds: 8, index01Ratio: 0.7)
        var comparison = ABComparison()

        XCTAssertEqual(comparison.switchSlot(to: .b, current: spec1, transition: first, incoming: nil), spec1)
        XCTAssertEqual(comparison.active(for: first, incoming: nil), .b)
        XCTAssertEqual(comparison.active(for: second, incoming: nil), .a)

        XCTAssertEqual(comparison.switchSlot(to: .a, current: spec2, transition: second, incoming: nil), spec2)
        XCTAssertEqual(comparison.active(for: second, incoming: nil), .a)
    }

    /// Within one transition, A and B still swap the two stored versions.
    func testOneTransitionSwapsBetweenItsTwoVersions() {
        let key = UUID()
        let versionA = TrackTransitionSpec(overlapSeconds: 3)
        var versionB = versionA
        versionB.overlapSeconds = 6
        var comparison = ABComparison()

        _ = comparison.switchSlot(to: .b, current: versionA, transition: key, incoming: nil)
        XCTAssertEqual(comparison.switchSlot(to: .a, current: versionB, transition: key, incoming: nil), versionA)
        XCTAssertEqual(comparison.switchSlot(to: .b, current: versionA, transition: key, incoming: nil), versionB)
    }

    /// Comparing A→B, B moves away and C now follows A: clicking A must not bring back the
    /// version stored for A→B, with B's loudness match, onto A→C.
    func testANewIncomingTrackStartsANewComparison() {
        let track = UUID()
        let second = URL(fileURLWithPath: "/tmp/b.wav")
        let third = URL(fileURLWithPath: "/tmp/c.wav")
        var matched = TrackTransitionSpec(overlapSeconds: 4)
        matched.gainMatchOffsetDB = 6
        var comparison = ABComparison()

        _ = comparison.switchSlot(to: .b, current: matched, transition: track, incoming: second)
        XCTAssertEqual(comparison.active(for: track, incoming: second), .b)

        // The edit that moved B cleared the match on A's transition.
        var cleared = matched
        cleared.gainMatchOffsetDB = nil
        XCTAssertEqual(comparison.active(for: track, incoming: third), .a)
        let shown = comparison.switchSlot(to: .a, current: cleared, transition: track, incoming: third)
        XCTAssertNil(shown.gainMatchOffsetDB)
    }
}
