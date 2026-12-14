#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore
@testable import DriveKit

/// Erase and Eject act only on the drive they are given, and only when nothing uses it. A burner
/// card whose drive is away passes no drive (or the away drive's id), and must never reach
/// another card's drive; a multi-disc set burns outside the drive controller and holds its drives.
final class DriveActionGateTests: XCTestCase {
    private let connected = ["drive-A", "drive-B"]

    private func refusal(_ id: String?, busy: Bool = false, holds: [DriveHold] = []) -> DriveActionRefusal? {
        DriveController.driveActionRefusal(driveID: id, connectedDriveIDs: connected,
                                           driveControllerIsBusy: busy, holds: holds)
    }

    // MARK: - A Card Whose Drive Is Away

    func testNoDriveNeverMeansTheSelectedOrFirstDrive() {
        XCTAssertEqual(refusal(""), .noDriveNamed)
        XCTAssertEqual(refusal(nil), .noDriveNamed)
    }

    func testADriveThatIsAwayIsRefused() {
        XCTAssertEqual(DriveController.driveActionRefusal(driveID: "drive-B", connectedDriveIDs: ["drive-A"],
                                                          driveControllerIsBusy: false, holds: []),
                       .driveNotConnected)
        XCTAssertEqual(refusal("network-spool-drive"), .driveNotConnected)
    }

    func testAConnectedIdleDriveIsAllowed() {
        XCTAssertNil(refusal("drive-A"))
        XCTAssertNil(refusal("drive-B"))
    }

    // MARK: - A Drive in Use

    func testTheDriveControllersOwnWorkRefusesEveryDrive() {
        XCTAssertEqual(refusal("drive-A", busy: true), .driveControllerBusy)
        XCTAssertEqual(refusal("drive-B", busy: true), .driveControllerBusy)
    }

    func testAMultiDiscSetHoldsItsDrivesOnly() {
        let set = DriveHold(driveIDs: ["drive-A"], reason: .multiDiscSet)
        XCTAssertEqual(refusal("drive-A", holds: [set]), .heldByMultiDiscSet)
        XCTAssertNil(refusal("drive-B", holds: [set]))
    }

    func testASetThatHasNotFoundItsBurnersYetHoldsEveryDrive() {
        let set = DriveHold(driveIDs: nil, reason: .multiDiscSet)
        XCTAssertEqual(refusal("drive-A", holds: [set]), .heldByMultiDiscSet)
        XCTAssertEqual(refusal("drive-B", holds: [set]), .heldByMultiDiscSet)
    }

    func testARescueHoldsTheDriveItReads() {
        let rescue = DriveHold(driveIDs: ["drive-B"], reason: .rescue)
        XCTAssertEqual(refusal("drive-B", holds: [rescue]), .heldByRescue)
        XCTAssertNil(refusal("drive-A", holds: [rescue]))
    }

    // MARK: - Holds on the Drive Controller

    @MainActor
    func testAReleasedHoldNoLongerRefuses() {
        let controller = DriveController()
        controller.availableDrives = [OpticalDriveInfo(id: "drive-A", vendor: "Pioneer", product: "BDR-XD08", firmware: "1.00")]
        XCTAssertNil(controller.driveActionRefusal(for: "drive-A"))
        let token = controller.holdDrives(["drive-A"], for: .multiDiscSet)
        XCTAssertEqual(controller.driveActionRefusal(for: "drive-A"), .heldByMultiDiscSet)
        XCTAssertEqual(controller.ejectDrive(id: "drive-A"), .heldByMultiDiscSet)
        controller.releaseDrives(token)
        controller.releaseDrives(token)
        XCTAssertNil(controller.driveActionRefusal(for: "drive-A"))
        XCTAssertEqual(controller.ejectDrive(id: ""), .noDriveNamed)
    }
}
