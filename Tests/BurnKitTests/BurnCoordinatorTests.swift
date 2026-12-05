#if canImport(XCTest)
import XCTest
#endif
import BurnKit
import Foundation
import OpticalCore

/// What `BurnCoordinator` decides: pools, auto-load, copies, and refusing a busy drive.
final class BurnCoordinatorTests: XCTestCase {
    @MainActor func testAFailedBurnChangesNothing() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 1, copies: 3))
        let before = pool.cards
        let step = BurnCoordinator.stepAfterBurn(of: pool.cards[0], copiesToBurn: 3, succeeded: false, pool: &pool,
                                                        mode: .autoAssign, autoLoadNextDisc: true)
        XCTAssertEqual(step, .finished)
        XCTAssertEqual(pool.cards, before)
    }

    @MainActor func testPoolWithAutoLoadWaitsForTheNextBlank() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 1, copies: 3))
        let step = BurnCoordinator.stepAfterBurn(of: pool.cards[0], copiesToBurn: 3, succeeded: true, pool: &pool,
                                                        mode: .autoAssign, autoLoadNextDisc: true)
        XCTAssertEqual(step, .waitForNextBlank(completedCopy: 1, totalCopies: 3))
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.copyNumber, 2)
    }

    @MainActor func testPoolWithoutAutoLoadOnlyAdvances() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 1, copies: 2))
        let step = BurnCoordinator.stepAfterBurn(of: pool.cards[0], copiesToBurn: 2, succeeded: true, pool: &pool,
                                                        mode: .autoAssign, autoLoadNextDisc: false)
        XCTAssertEqual(step, .finished)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.copyNumber, 2)
    }

    @MainActor func testAskOperatorNeverStartsTheNextDiscOnItsOwn() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 2, copies: 1))
        let step = BurnCoordinator.stepAfterBurn(of: pool.cards[0], copiesToBurn: 1, succeeded: true, pool: &pool,
                                                        mode: .askOperator, autoLoadNextDisc: true)
        XCTAssertEqual(step, .finished)
        XCTAssertEqual(pool.cards[0].pendingApprovalTicket?.spannedDiscNumber, 2)
    }

    @MainActor func testCopiesWithoutAPoolCountUpThenReset() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        var steps: [AfterBurnStep] = []
        for _ in 0..<3 {
            steps.append(BurnCoordinator.stepAfterBurn(of: pool.cards[0], copiesToBurn: 3, succeeded: true, pool: &pool,
                                                              mode: .autoAssign, autoLoadNextDisc: true))
        }
        XCTAssertEqual(steps, [.waitForNextBlank(completedCopy: 1, totalCopies: 3),
                               .waitForNextBlank(completedCopy: 2, totalCopies: 3), .finished])
        XCTAssertEqual(pool.cards[0].completedCopies, 0)
    }

    @MainActor func testASetCantStartWhileTheDriveBankIsBusy() {
        let coordinator = BurnCoordinator()
        XCTAssertFalse(coordinator.beginSet(title: "Photos", driveBankIsBusy: true) == nil)
        XCTAssertFalse(coordinator.isSetRunning)
    }

    @MainActor func testOnlyOneSetAtATime() {
        let coordinator = BurnCoordinator()
        XCTAssertTrue(coordinator.beginSet(title: "Photos", driveBankIsBusy: false) == nil)
        XCTAssertTrue(coordinator.isSetRunning)
        XCTAssertFalse(coordinator.beginSet(title: "Music", driveBankIsBusy: false) == nil)
        coordinator.endSet()
        XCTAssertFalse(coordinator.isSetRunning)
        XCTAssertTrue(coordinator.beginSet(title: "Music", driveBankIsBusy: false) == nil)
    }

    func testTheJournalTellsAnAbortFromAFailure() {
        func report(_ ok: Bool) -> BurnSessionReport {
            BurnSessionReport(isSuccess: ok, title: "T", summary: "The drive reported a write error.", driveModel: "-",
                              firmwareRevision: "-", mediaFormattedName: "-", volumeName: "V", sectorsWrittenLBA: 0,
                              bytesWritten: 0, averageSpeedText: "-", peakSpeedText: "-", elapsedDurationText: "00:00",
                              diagnosticAdvice: "")
        }
        XCTAssertEqual(BurnCoordinator.outcome(of: report(true), abortRequested: true), .succeeded)
        XCTAssertEqual(BurnCoordinator.outcome(of: report(false), abortRequested: true), .aborted)
        XCTAssertEqual(BurnCoordinator.outcome(of: report(false), abortRequested: false),
                       .failed(reason: "The drive reported a write error."))
    }
}
