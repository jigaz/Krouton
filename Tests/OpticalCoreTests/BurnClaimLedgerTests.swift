#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

// MARK: - Burn Claim Ledger

final class BurnClaimLedgerTests: XCTestCase {
    private let fast = DriveID("fast")
    private let slow = DriveID("slow")

    func testAnExplicitOfferNeedsAWaitingDisc() {
        var ledger = BurnClaimLedger(discs: [1, 2, 3], drivesFastestFirst: [fast, slow])
        XCTAssertTrue(ledger.offer(3, to: fast))
        XCTAssertEqual(ledger.commit(drive: fast), 3)
        XCTAssertFalse(ledger.offer(3, to: slow), "Disc 3 is claimed")
        XCTAssertFalse(ledger.offer(1, to: fast), "A drive with a claim takes no other offer")
    }

    func testAnOfferCanWaitForTheOperator() {
        var ledger = BurnClaimLedger(discs: [1, 2], drivesFastestFirst: [fast])
        ledger.offer(to: fast, awaitingOperator: true)
        XCTAssertEqual(ledger.snapshot.active.first?.awaitingOperator, true)
        ledger.offer(1, to: fast)
        XCTAssertEqual(ledger.snapshot.active.first?.awaitingOperator, false)
        _ = ledger.commit(drive: fast)
        XCTAssertTrue(ledger.awaitingOperator.isEmpty)
    }

    func testTheSnapshotHidesAnOfferAnotherDriveClaimed() {
        var ledger = BurnClaimLedger(discs: [1], drivesFastestFirst: [fast, slow])
        ledger.offer(1, to: slow)
        ledger.offer(1, to: fast)
        _ = ledger.commit(drive: fast)
        XCTAssertEqual(ledger.snapshot.active.map(\.drive), [fast])
        XCTAssertTrue(ledger.snapshot.waiting.isEmpty)
    }
}
