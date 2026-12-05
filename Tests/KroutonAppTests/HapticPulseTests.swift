import Foundation
import SwiftUI
import XCTest
@testable import KroutonApp

/// Trackpad haptics per sound and per burn result.
@MainActor
final class HapticPulseTests: XCTestCase {
    func testEachSoundAsksForItsHapticAgainEvenWhenTheSame() {
        let pulse = HapticPulse.shared
        pulse.isEnabled = true
        let before = pulse.event.count
        pulse.fire(.impact)
        pulse.fire(.impact)
        XCTAssertEqual(pulse.event.count, before + 2)
        XCTAssertEqual(pulse.event.role, .impact)
    }

    func testOffMeansNoHaptic() {
        let pulse = HapticPulse.shared
        pulse.isEnabled = false
        defer { pulse.isEnabled = true }
        let before = pulse.event
        pulse.fire(.success)
        XCTAssertEqual(pulse.event, before)
    }

    func testFinishedAndFailedBurnsTapFirmerThanNotices() {
        XCTAssertEqual(HapticPulse.feedback(for: .impact), .alignment)
        XCTAssertEqual(HapticPulse.feedback(for: .success), .levelChange)
        XCTAssertEqual(HapticPulse.feedback(for: .warning), .levelChange)
    }
}
