import BurnKit
import Foundation
import XCTest
@testable import KroutonApp

/// A burner card's Erase and Eject wait while a multi-disc set holds the drives. The set burns
/// through BurnKit's scheduler, so the drive controller isn't busy then.
@MainActor
final class BurnerCardDriveActionsTests: XCTestCase {
    private func idleSetController() -> BurnSetController {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("BurnerCardDriveActionsTests-\(UUID().uuidString)", isDirectory: true)
        return BurnSetController(journalDirectory: folder, stagingRoot: folder)
    }

    func testARunningSetLocksEraseAndEject() {
        let coordinator = BurnCoordinator()
        let sets = idleSetController()
        XCTAssertFalse(StateStore.cardDriveActionsLocked(driveIsBusy: false, coordinator: coordinator, setController: sets))

        XCTAssertNil(coordinator.beginSet(title: "Archive", drivesAreBusy: false))
        XCTAssertTrue(StateStore.cardDriveActionsLocked(driveIsBusy: false, coordinator: coordinator, setController: sets))

        coordinator.endSet()
        XCTAssertFalse(StateStore.cardDriveActionsLocked(driveIsBusy: false, coordinator: coordinator, setController: sets))
    }

    func testABusyDriveControllerLocksThemToo() {
        XCTAssertTrue(StateStore.cardDriveActionsLocked(driveIsBusy: true, coordinator: BurnCoordinator(),
                                                        setController: idleSetController()))
    }
}
