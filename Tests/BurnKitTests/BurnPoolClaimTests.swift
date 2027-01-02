#if canImport(XCTest)
import XCTest
#endif
import BurnKit
import Foundation
import OpticalCore

/// Late binding: how a card claims the ticket it is offered, and what happens when the burn fails or ends.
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

    func testDemoteLeavesABurningCardAlone() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 3, copies: 1))
        _ = pool.claim(cardID: pool.cards[0].id)
        pool.demote(cardID: pool.cards[0].id)
        XCTAssertTrue(pool.cards[0].isPoolTicketClaimed)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.spannedDiscNumber, 1)
        XCTAssertEqual(pool.waiting.map(\.spannedDiscNumber), [2, 3])
    }

    @MainActor func testManualAdvanceDuringClaimedBurnDoesNotSkipNextDiscOnSuccess() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 3, copies: 1))
        let cardID = pool.cards[0].id
        _ = pool.claim(cardID: cardID)
        let started = pool.cards[0]

        // Simulating Next while the card's burn is in flight.
        _ = pool.advanceManually(cardID: cardID, mode: .autoAssign)
        _ = BurnCoordinator.stepAfterBurn(
            of: started, copiesToBurn: 1, succeeded: true, pool: &pool,
            mode: .autoAssign, autoLoadNextDisc: true)

        XCTAssertEqual(pool.completedTicketCount, 1)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.spannedDiscNumber, 2)
        XCTAssertEqual(pool.waiting.map(\.spannedDiscNumber), [3])
    }

    @MainActor func testManualAdvanceDuringClaimedBurnRestoresDisc1OnFailure() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 3, copies: 1))
        let cardID = pool.cards[0].id
        _ = pool.claim(cardID: cardID)
        let started = pool.cards[0]

        // Simulating Next while the card's burn is in flight, then the burn fails.
        _ = pool.advanceManually(cardID: cardID, mode: .autoAssign)
        _ = BurnCoordinator.stepAfterBurn(
            of: started, copiesToBurn: 1, succeeded: false, pool: &pool,
            mode: .autoAssign, autoLoadNextDisc: true)

        XCTAssertEqual(pool.completedTicketCount, 0)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.spannedDiscNumber, 1)
        XCTAssertFalse(pool.cards[0].isPoolTicketClaimed)
        XCTAssertEqual(pool.waiting.map(\.spannedDiscNumber), [2, 3])
    }

    @MainActor func testStepAfterBurnOnlyFinishesItsClaimedSequenceNumber() {
        var pool = BurnPool(cards: [Card(targetDriveID: "a")], waiting: [], completedTicketCount: 0)
        pool.fill(with: tickets(discs: 3, copies: 1))
        let cardID = pool.cards[0].id
        guard case .claimed(let disc1) = pool.claim(cardID: cardID) else {
            return XCTFail("Expected claim for Disc 1")
        }
        let started = pool.cards[0]
        // Even if Disc 1 was already finished and Disc 2 is now offered unclaimed, a completion
        // for Disc 1's sequence number must never mark Disc 2 done.
        _ = pool.advanceAfterBurn(cardID: cardID, mode: .autoAssign, claimedSequence: disc1.sequenceNumber)
        _ = BurnCoordinator.stepAfterBurn(
            of: started, copiesToBurn: 1, succeeded: true, pool: &pool,
            mode: .autoAssign, autoLoadNextDisc: true, claimedTicketSequence: disc1.sequenceNumber)

        XCTAssertEqual(pool.completedTicketCount, 1)
        XCTAssertEqual(pool.cards[0].assignedPoolTicket?.spannedDiscNumber, 2)
        XCTAssertEqual(pool.waiting.map(\.spannedDiscNumber), [3])
    }
}
