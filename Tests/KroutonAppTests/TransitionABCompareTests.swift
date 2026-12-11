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

        XCTAssertEqual(comparison.switchSlot(to: .b, current: spec1, transition: first), spec1)
        XCTAssertEqual(comparison.active(for: first), .b)
        XCTAssertEqual(comparison.active(for: second), .a)

        XCTAssertEqual(comparison.switchSlot(to: .a, current: spec2, transition: second), spec2)
        XCTAssertEqual(comparison.active(for: second), .a)
    }

    /// Within one transition, A and B still swap the two stored versions.
    func testOneTransitionSwapsBetweenItsTwoVersions() {
        let key = UUID()
        let versionA = TrackTransitionSpec(overlapSeconds: 3)
        var versionB = versionA
        versionB.overlapSeconds = 6
        var comparison = ABComparison()

        _ = comparison.switchSlot(to: .b, current: versionA, transition: key)
        XCTAssertEqual(comparison.switchSlot(to: .a, current: versionB, transition: key), versionA)
        XCTAssertEqual(comparison.switchSlot(to: .b, current: versionA, transition: key), versionB)
    }
}
