#if canImport(XCTest)
import XCTest
#endif
import BurnKit
import Foundation
import OpticalCore

// MARK: - Burn Pool & Coordinator

/// A burner card as the pool sees it, without the app.
private struct Card: BurnPoolCard, Equatable {
    let id = UUID()
    var isPooledBurner = true
    var targetDriveID: String
    var assignedPoolTicket: PoolBurnTicket?
    var isPoolTicketClaimed = false
    var pendingApprovalTicket: PoolBurnTicket?
    var spannedDiscNumber: Int?
    var completedCopies = 0
}

private func tickets(discs: Int, copies: Int) -> [PoolBurnTicket] {
    DrivePoolState.buildTickets(spannedVolumeLabels: (1...discs).map { "DISC_\($0)" },
                                       perDiscBytes: [700_000_000], totalCopies: copies)
}

final class BurnQueuePoolTests: XCTestCase {
    func testFillGivesEachBurnerOneTicketInOrder() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a"), Card(targetDriveID: "b")], waiting: [], completedTicketCount: 4)
        pool.fill(with: tickets(discs: 3, copies: 1))
        XCTAssertEqual(pool.cards.map { $0.assignedPoolTicket?.spannedDiscNumber }, [1, 2])
        XCTAssertEqual(pool.cards.map(\.spannedDiscNumber), [1, 2])
        XCTAssertEqual(pool.waiting.map(\.spannedDiscNumber), [3])
        XCTAssertEqual(pool.completedTicketCount, 0)
    }

    func testFillSkipsCardsThatAreNotBurners() {
        var rip = Card(targetDriveID: "")
        rip.isPooledBurner = false
        var pool = BurnPool(cards: [rip, Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 1, copies: 2))
        XCTAssertTrue(pool.cards[0].assignedPoolTicket == nil)
        XCTAssertEqual(pool.cards[1].assignedPoolTicket?.copyNumber, 1)
        XCTAssertEqual(pool.waiting.count, 1)
    }

    func testAdvanceAutoAssignTakesTheNextTicketAndCountsTheFinishedOne() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 1, copies: 3))
        let card = pool.cards[0].id
        let next = pool.advanceAfterBurn(cardID: card, mode: .autoAssign)
        XCTAssertEqual(next?.copyNumber, 2)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.copyNumber, 2)
        XCTAssertEqual(pool.cards[0].completedCopies, 1)
        XCTAssertEqual(pool.completedTicketCount, 1)
    }

    func testAdvanceAskOperatorHoldsTheNextTicketForApproval() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 2, copies: 1))
        let card = pool.cards[0].id
        pool.advanceAfterBurn(cardID: card, mode: .askOperator)
        XCTAssertTrue(pool.cards[0].assignedPoolTicket == nil)
        XCTAssertEqual(pool.cards[0].pendingApprovalTicket?.spannedDiscNumber, 2)
        pool.approvePending(cardID: card)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.spannedDiscNumber, 2)
        XCTAssertEqual(pool.cards[0].spannedDiscNumber, 2)
    }

    func testAdvancePrefersATicketPinnedToTheDrive() {
        var all = tickets(discs: 3, copies: 1)
        all[2].preferredDriveID = "a"
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: all)
        XCTAssertEqual(pool.advanceAfterBurn(cardID: pool.cards[0].id, mode: .autoAssign)?.spannedDiscNumber, 3)
    }

    func testSkipReturnsThePendingTicketInSequence() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 3, copies: 1))
        let card = pool.cards[0].id
        pool.advanceAfterBurn(cardID: card, mode: .askOperator)
        pool.skipPending(cardID: card)
        XCTAssertTrue(pool.cards[0].pendingApprovalTicket == nil)
        XCTAssertEqual(pool.waiting.map(\.spannedDiscNumber), [2, 3])
    }

    func testPromoteSwapsWhatTheCardHeldBackIntoTheWaitingTickets() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 3, copies: 1))
        let third = pool.waiting[1].id
        pool.promote(third, toCardID: pool.cards[0].id)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.spannedDiscNumber, 3)
        XCTAssertEqual(pool.waiting.map(\.spannedDiscNumber), [1, 2])
    }

    func testDemoteEmptiesTheCard() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 2, copies: 1))
        pool.demote(cardID: pool.cards[0].id)
        XCTAssertTrue(pool.cards[0].assignedPoolTicket == nil)
        XCTAssertTrue(pool.cards[0].spannedDiscNumber == nil)
        XCTAssertEqual(pool.waiting.map(\.spannedDiscNumber), [1, 2])
    }
}

// MARK: - Late Binding

final class BurnPoolClaimTests: XCTestCase {
    func testAClaimMakesTheOfferedTicketTheCards() throws {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 2, copies: 1))
        XCTAssertFalse(pool.cards[0].isPoolTicketClaimed)
        let offered = try XCTUnwrap(pool.cards[0].assignedPoolTicket)
        let claim = pool.claim(cardID: pool.cards[0].id)
        XCTAssertEqual(claim, .claimed(offered))
        XCTAssertTrue(pool.cards[0].isPoolTicketClaimed)
        XCTAssertEqual(pool.snapshot.active.map(\.isCommitted), [true])
    }

    func testAFinishedBurnerTakesTheLastTicketFromAnIdleOne() {
        var pool = BurnPool(cards: [Card(targetDriveID: "fast"), Card(targetDriveID: "slow")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 3, copies: 1))
        let (fast, slow) = (pool.cards[0].id, pool.cards[1].id)
        // The slow burner never gets a blank; the fast one burns Disc 1, then Disc 3.
        for _ in 0..<2 {
            _ = pool.claim(cardID: fast)
            pool.advanceAfterBurn(cardID: fast, mode: .autoAssign)
        }
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.spannedDiscNumber, 2, "Disc 2 is offered to the fast burner too")
        guard case .claimed(let ticket) = pool.claim(cardID: fast) else { return XCTFail("The fast burner claims Disc 2") }
        XCTAssertEqual(ticket.spannedDiscNumber, 2)
        XCTAssertTrue(pool.cards[1].assignedPoolTicket == nil, "The idle burner no longer shows it")
        XCTAssertEqual(pool.claim(cardID: slow), .nothingLeft)
        pool.advanceAfterBurn(cardID: fast, mode: .autoAssign)
        XCTAssertEqual(pool.completedTicketCount, 3)
        XCTAssertTrue(pool.waiting.isEmpty)
    }

    @MainActor func testAFailedClaimedBurnOffersTheTicketAgain() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 1, copies: 2))
        _ = pool.claim(cardID: pool.cards[0].id)
        let step = BurnCoordinator.stepAfterBurn(of: pool.cards[0], copiesToBurn: 2, succeeded: false, pool: &pool,
                                                 mode: .autoAssign, autoLoadNextDisc: true)
        XCTAssertEqual(step, .finished)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.copyNumber, 1)
        XCTAssertFalse(pool.cards[0].isPoolTicketClaimed)
        XCTAssertEqual(pool.completedTicketCount, 0)
    }

    func testClaimingWithoutAPoolBurnsAsUsual() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        XCTAssertEqual(pool.claim(cardID: pool.cards[0].id), .notPooled)
    }

    func testAnAutoLoadCopyNeverBurnsPastAFinishedPool() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a"), Card(targetDriveID: "b")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 1, copies: 1))
        let (a, b) = (pool.cards[0].id, pool.cards[1].id)
        _ = pool.claim(cardID: a)
        pool.advanceAfterBurn(cardID: a, mode: .autoAssign)
        XCTAssertEqual(pool.claim(cardID: b, continuingRun: true), .nothingLeft)
        XCTAssertEqual(pool.claim(cardID: b), .notPooled)
    }

    func testBurningAPendingTicketApprovesIt() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 2, copies: 1))
        let card = pool.cards[0].id
        _ = pool.claim(cardID: card)
        pool.advanceAfterBurn(cardID: card, mode: .askOperator)
        guard case .claimed(let ticket) = pool.claim(cardID: card) else { return XCTFail("The pending ticket is claimed") }
        XCTAssertEqual(ticket.spannedDiscNumber, 2)
        XCTAssertTrue(pool.cards[0].pendingApprovalTicket == nil)
    }

    func testPromoteLeavesABurningCardAlone() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a"), Card(targetDriveID: "b")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 3, copies: 1))
        _ = pool.claim(cardID: pool.cards[0].id)
        pool.promote(pool.waiting[0].id, toCardID: pool.cards[0].id)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.spannedDiscNumber, 1)
        XCTAssertEqual(pool.cards[1].assignedPoolTicket?.spannedDiscNumber, 3)
        XCTAssertEqual(pool.waiting.map(\.spannedDiscNumber), [2])
    }
}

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
