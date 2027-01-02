import Foundation
import XCTest
@testable import DriveKit

/// The fallback poll's schedule, and the hardware watcher's registration. No drive needed.
final class DriveHardwareWatchingTests: XCTestCase {
    // MARK: - Fallback poll

    func testPollIsQuickWhileATraySettlesOrRightAfterAnEvent() {
        XCTAssertEqual(DrivePollSchedule.interval(driveCount: 1, anySettling: true, secondsSinceHardwareEvent: 999),
                       DrivePollSchedule.settlingInterval)
        XCTAssertEqual(DrivePollSchedule.interval(driveCount: 0, anySettling: false, secondsSinceHardwareEvent: 1),
                       DrivePollSchedule.settlingInterval)
    }

    func testPollIsSlowWhenIdleAndRareWithNoDrive() {
        XCTAssertEqual(DrivePollSchedule.interval(driveCount: 2, anySettling: false, secondsSinceHardwareEvent: 60),
                       DrivePollSchedule.idleInterval)
        XCTAssertEqual(DrivePollSchedule.interval(driveCount: 0, anySettling: false, secondsSinceHardwareEvent: 60),
                       DrivePollSchedule.noDriveInterval)
        // The old poll ran every 2 seconds whatever was attached.
        XCTAssertGreaterThan(DrivePollSchedule.idleInterval, 2)
        XCTAssertGreaterThan(DrivePollSchedule.noDriveInterval, DrivePollSchedule.idleInterval)
    }

    func testToleranceIsAFifthWithAFloor() {
        XCTAssertEqual(DrivePollSchedule.tolerance(for: 5), 1, accuracy: 1e-9)
        XCTAssertEqual(DrivePollSchedule.tolerance(for: 0.2), 0.1, accuracy: 1e-9)
    }

    // MARK: - Watcher

    @MainActor
    func testWatcherStartsOnceAndStopsCleanly() {
        let watcher = DriveHardwareWatcher { }
        XCTAssertFalse(watcher.isRunning)
        watcher.start()
        XCTAssertTrue(watcher.isRunning, "IOKit and DiskArbitration should accept the registrations")
        watcher.start()
        watcher.stop()
        XCTAssertFalse(watcher.isRunning)
        watcher.stop()
    }

    @MainActor
    func testABurstOfSignalsGivesOneChange() async throws {
        let changes = ChangeCounter()
        let watcher = DriveHardwareWatcher { changes.count += 1 }
        for _ in 0..<10 { watcher.signal() }
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(changes.count, 1)
    }

    /// DiskArbitration reports every existing disk to a new session, after `start()` has returned.
    /// A watcher released before that must not be called: it used to crash the process.
    @MainActor
    func testAReleasedWatcherIsNotCalled() async throws {
        let changes = ChangeCounter()
        weak var released: DriveHardwareWatcher?
        for _ in 0..<50 {
            let watcher = DriveHardwareWatcher { changes.count += 1 }
            watcher.start()
            XCTAssertTrue(watcher.isRunning)
            released = watcher
        }
        XCTAssertNil(released)
        try await Task.sleep(for: .milliseconds(600))
        XCTAssertEqual(changes.count, 0)
    }
}

@MainActor
private final class ChangeCounter {
    var count = 0
}
