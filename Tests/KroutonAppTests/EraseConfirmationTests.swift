import DriveKit
import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

/// Quick Erase and Full Erase ask to confirm first, naming the drive and disc, and re-check
/// `driveActionRefusal` when confirmed (RACK-03).
@MainActor
final class EraseConfirmationTests: XCTestCase {
    private let burner = OpticalDriveInfo(
        id: "drive-rw",
        vendor: "Pioneer",
        product: "BDR-XD08",
        firmware: "1.02",
        mediaType: "CD-RW",
        isMediaPresent: true,
        isMediaErasable: true
    )

    private func makePair() -> (StateStore, DriveController) {
        let store = StateStore()
        store.isHydratingPreferences = true
        let controller = DriveController()
        controller.availableDrives = [burner]
        return (store, controller)
    }

    func testRequestEraseStagesDialogNamingDriveAndDiscWithoutErasing() throws {
        let (store, controller) = makePair()
        store.requestErase(driveID: burner.id, fullErase: true, host: .mainWindow, driveController: controller)

        let pending = try XCTUnwrap(store.pendingErase)
        XCTAssertEqual(pending.driveID, burner.id)
        XCTAssertTrue(pending.fullErase)
        XCTAssertEqual(pending.host, .mainWindow)
        XCTAssertTrue(pending.message.contains(burner.displayName))
        XCTAssertTrue(pending.message.contains("CD-RW"))
        XCTAssertTrue(pending.message.localizedCaseInsensitiveContains("cannot be stopped"))
    }

    func testCancelPendingEraseClearsWithoutErasing() {
        let (store, controller) = makePair()
        store.requestErase(driveID: burner.id, fullErase: false, host: .settingsWindow, driveController: controller)
        XCTAssertNotNil(store.pendingErase)

        store.cancelPendingErase()
        XCTAssertNil(store.pendingErase)

        var erased: [(String, Bool)] = []
        XCTAssertFalse(store.confirmPendingErase(driveController: controller) { erased.append(($0, $1)) })
        XCTAssertTrue(erased.isEmpty)
    }

    func testConfirmPendingEraseStartsEraseWhenAllowed() {
        let (store, controller) = makePair()
        store.requestErase(driveID: burner.id, fullErase: true, host: .mainWindow, driveController: controller)

        var erased: [(String, Bool)] = []
        let started = store.confirmPendingErase(driveController: controller) { erased.append(($0, $1)) }

        XCTAssertTrue(started)
        XCTAssertNil(store.pendingErase)
        XCTAssertEqual(erased.count, 1)
        XCTAssertEqual(erased.first?.0, burner.id)
        XCTAssertEqual(erased.first?.1, true)
    }

    func testConfirmPendingEraseRechecksDriveActionRefusal() {
        let (store, controller) = makePair()
        store.requestErase(driveID: burner.id, fullErase: false, host: .mainWindow, driveController: controller)

        // Drive becomes held by a multi-disc set before the user clicks confirm.
        let token = controller.holdDrives([burner.id], for: .multiDiscSet)
        defer { controller.releaseDrives(token) }

        var erased = false
        let started = store.confirmPendingErase(driveController: controller) { _, _ in erased = true }

        XCTAssertFalse(started)
        XCTAssertFalse(erased)
        XCTAssertNil(store.pendingErase)
        XCTAssertEqual(controller.completionReport?.title, "Disc Not Erased")
    }

    func testRequestEraseRefusesDisconnectedDrive() {
        let (store, controller) = makePair()
        store.requestErase(driveID: "missing-drive", fullErase: false, host: .mainWindow, driveController: controller)
        XCTAssertNil(store.pendingErase)
    }

    func testKroutonAppCallsEraseRewritableDiscFromOnePlace() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/KroutonApp")
        let enumerator = try XCTUnwrap(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var callSites: [String] = []
        for case let url as URL in enumerator where url.pathExtension == "swift" {
            let text = try String(contentsOf: url, encoding: .utf8)
            for (offset, line) in text.components(separatedBy: .newlines).enumerated() {
                if line.contains("eraseRewritableDisc(") {
                    callSites.append("\(url.lastPathComponent):\(offset + 1)")
                }
            }
        }
        XCTAssertEqual(callSites.count, 1, "Expected one eraseRewritableDisc call site in KroutonApp, found: \(callSites)")
    }
}
