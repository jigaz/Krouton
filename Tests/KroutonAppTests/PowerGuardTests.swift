import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Burn Power Guard

/// During a burn the Mac stays awake but the display may sleep (owner's decision, 2026-11-28),
/// and the hold ends however the burn does.
final class PowerGuardTests: XCTestCase {
    func testHoldsOffSystemSleepButNotDisplaySleep() {
        let options = PowerAndBurnAssertion.activityOptions
        XCTAssertTrue(options.contains(.idleSystemSleepDisabled))
        XCTAssertTrue(options.contains(.suddenTerminationDisabled))
        XCTAssertFalse(options.contains(.idleDisplaySleepDisabled))
        XCTAssertFalse(options.contains(.latencyCritical))
    }

    func testAcquireAndReleaseAreBalanced() {
        let guardian = PowerAndBurnAssertion()
        XCTAssertFalse(guardian.isHeld)
        guardian.releaseAssertion() // nothing held: does nothing
        XCTAssertFalse(guardian.isHeld)
        guardian.acquire(reason: "PowerGuardTests")
        guardian.acquire(reason: "PowerGuardTests again") // already held: no second activity
        XCTAssertTrue(guardian.isHeld)
        guardian.releaseAssertion()
        XCTAssertFalse(guardian.isHeld)
        guardian.acquire(reason: "PowerGuardTests after release")
        XCTAssertTrue(guardian.isHeld)
        guardian.releaseAssertion()
        XCTAssertFalse(guardian.isHeld)
    }
}
