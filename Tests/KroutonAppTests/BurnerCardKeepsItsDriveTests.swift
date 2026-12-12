import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

/// A burner card whose drive goes away (unplugged, or off the bus for a moment) stays a burner
/// card on that drive. It used to become a Krouton Server card, and stayed one when the drive
/// came back.
@MainActor
final class BurnerCardKeepsItsDriveTests: XCTestCase {
    private let first = OpticalDriveInfo(id: "drive-1", vendor: "Pioneer", product: "BDR-XD08", firmware: "1.00")
    private let second = OpticalDriveInfo(id: "drive-2", vendor: "LG", product: "WH16NS60", firmware: "1.02")

    private func makeStore(_ format: FormatID) -> StateStore {
        let store = StateStore()
        store.isHydratingPreferences = true
        store.selectedCategory = .burn
        store.selectedTaskID = format.rawValue
        store.destinationQueue = [
            .physicalBurner(driveID: first.id, driveName: first.displayName),
            .physicalBurner(driveID: second.id, driveName: second.displayName)
        ]
        return store
    }

    func testTheSecondDriveGoingAwayLeavesBothBurnerCards() {
        for format in [FormatID.imageBurn, .dataHybrid] {
            let store = makeStore(format)
            store.reconcileUniqueDriveAssignments(drives: [first])
            XCTAssertEqual(store.destinationQueue.map(\.kind), [.physicalBurner, .physicalBurner], format.rawValue)
            XCTAssertEqual(store.destinationQueue.map(\.targetDriveID), [first.id, second.id], format.rawValue)

            store.reconcileUniqueDriveAssignments(drives: [first, second])
            XCTAssertEqual(store.destinationQueue.map(\.targetDriveID), [first.id, second.id], format.rawValue)
        }
    }

    func testTheFirstDriveGoingAwayDoesntTakeTheSecondCardsDrive() {
        let store = makeStore(.imageBurn)
        store.reconcileUniqueDriveAssignments(drives: [second])
        XCTAssertEqual(store.destinationQueue.map(\.kind), [.physicalBurner, .physicalBurner])
        XCTAssertEqual(store.destinationQueue.map(\.targetDriveID), [first.id, second.id])
    }

    func testACardWhoseDriveIsAwayTakesAThirdFreeDrive() {
        let third = OpticalDriveInfo(id: "drive-3", vendor: "ASUS", product: "SBW-06D5H-U", firmware: "1.00")
        let store = makeStore(.imageBurn)
        store.reconcileUniqueDriveAssignments(drives: [first, third])
        XCTAssertEqual(store.destinationQueue.map(\.kind), [.physicalBurner, .physicalBurner])
        XCTAssertEqual(store.destinationQueue.map(\.targetDriveID), [first.id, third.id])
    }

    func testAnAnyDriveCardTakesAFreeDriveOrStopsBeingABurner() {
        let store = makeStore(.imageBurn)
        store.destinationQueue[1].targetDriveID = ""
        store.reconcileUniqueDriveAssignments(drives: [first, second])
        XCTAssertEqual(store.destinationQueue.map(\.targetDriveID), [first.id, second.id])

        let alone = makeStore(.imageBurn)
        alone.destinationQueue[1].targetDriveID = ""
        alone.reconcileUniqueDriveAssignments(drives: [first])
        XCTAssertEqual(alone.destinationQueue.map(\.kind), [.physicalBurner, .networkBurner])
    }

    func testACardWhoseDriveIsAwayIsRefusedBeforeItsDiscIsPrepared() {
        XCTAssertNotNil(StateStore.driveAwayMessage(targetDriveID: second.id, connected: [first]))
        XCTAssertNil(StateStore.driveAwayMessage(targetDriveID: second.id, connected: [first, second]))
        // A card that may use any drive isn't refused here; the drive controller picks one.
        XCTAssertNil(StateStore.driveAwayMessage(targetDriveID: "", connected: [first]))
    }

    func testTwoCardsOnOneConnectedDriveStillSplit() {
        let store = makeStore(.imageBurn)
        store.destinationQueue[1].targetDriveID = first.id
        store.reconcileUniqueDriveAssignments(drives: [first])
        XCTAssertEqual(store.destinationQueue.map(\.kind), [.physicalBurner, .networkBurner])
    }
}
