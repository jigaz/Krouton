#if canImport(XCTest)
import XCTest
#endif
import BurnKit
import Foundation
import OpticalCore

/// How the burner pool hands tickets to cards.
final class BurnPoolTests: XCTestCase {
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
