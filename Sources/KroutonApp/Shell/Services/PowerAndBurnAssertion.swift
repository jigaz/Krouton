import Foundation
import OSLog
import OpticalCore
import os

// MARK: - Power Guard

/// Keeps the Mac awake while a physical optical burn, disc image master or extraction runs:
/// no idle system sleep, no App Nap, no sudden termination. The display may still sleep (owner's
/// decision, 2026-11-28): an hour-long Blu-ray burn doesn't need the screen on, and a sleeping
/// display doesn't slow the burn. One `ProcessInfo` activity does all of it; `.userInitiated`
/// on its own leaves display sleep alone, and `.idleDisplaySleepDisabled` is never asked for.
final class PowerAndBurnAssertion: Sendable {
    static let shared = PowerAndBurnAssertion()

    static let logger = Logger(subsystem: KroutonDomainIdentity.Module.kroutonApp.subsystem, category: "HardwareBurnGuard")
    static let signposter = OSSignposter(logger: logger)

    /// What the activity asks for. Idle system sleep is held off; display sleep is not.
    static let activityOptions: ProcessInfo.ActivityOptions = [.userInitiated, .idleSystemSleepDisabled, .suddenTerminationDisabled]

    private struct AssertionState {
        var processActivityToken: NSObjectProtocol? = nil
        var signpostState: OSSignpostIntervalState? = nil
    }

    private let stateLock = OSAllocatedUnfairLock(uncheckedState: AssertionState())

    init() {}

    // MARK: - Acquire and Release

    // periphery:ignore - read by PowerGuardTests.
    /// True between `acquire` and `releaseAssertion`.
    var isHeld: Bool {
        stateLock.withLockUnchecked { $0.processActivityToken != nil }
    }

    /// Begins the activity for an optical job. A second call while it is held does nothing.
    func acquire(reason: String = "Krouton Optical Laser Mastering Active") {
        stateLock.withLockUnchecked { st in
            guard st.processActivityToken == nil else { return }
            st.processActivityToken = ProcessInfo.processInfo.beginActivity(options: Self.activityOptions, reason: reason)
            let spID = Self.signposter.makeSignpostID()
            st.signpostState = Self.signposter.beginInterval("OpticalMasteringJob", id: spID, "\(reason, privacy: .public)")
            Self.logger.notice("Holding off idle system sleep (the display may sleep) for: \(reason, privacy: .public)")
        }
    }

    /// Ends the activity and restores normal power management. Safe to call when nothing is held.
    func releaseAssertion() {
        stateLock.withLockUnchecked { st in
            guard let token = st.processActivityToken else { return }
            ProcessInfo.processInfo.endActivity(token)
            st.processActivityToken = nil
            if let spState = st.signpostState {
                Self.signposter.endInterval("OpticalMasteringJob", spState)
                st.signpostState = nil
            }
            Self.logger.notice("Released the burn's sleep hold; normal system sleep restored.")
        }
    }

    deinit {
        releaseAssertion()
    }
}
