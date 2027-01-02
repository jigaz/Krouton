import Foundation
import OpticalCore

// MARK: - Destination Queue Burn Pool

/// A burner card in the destination queue, as the pool sees it: which drive it is, which
/// ticket (disc of a set, copy of a run) it is burning or offered, and how many it has done.
public protocol BurnPoolCard {
    /// The card's ID.
    var id: UUID { get }
    /// True for a card that burns on a drive of this Mac; only those take tickets.
    var isPooledBurner: Bool { get }
    /// The drive the card burns on.
    var targetDriveID: String { get }
    /// The ticket the card burns next.
    var assignedPoolTicket: PoolBurnTicket? { get set }
    /// True once the card's burn started with a blank in its drive: the ticket is the card's
    /// alone. Until then it is only offered, and a burner that is ready first may take it.
    var isPoolTicketClaimed: Bool { get set }
    /// A ticket offered to the card, waiting for the user.
    var pendingApprovalTicket: PoolBurnTicket? { get set }
    /// Which disc of a span the card burns, when the queue spans discs.
    var spannedDiscNumber: Int? { get set }
    /// How many copies the card finished.
    var completedCopies: Int { get set }
}

/// What claiming a card's ticket at the start of its burn found.
public enum PoolClaim: Equatable, Sendable {
    /// No pool is running; the card burns as it is.
    case notPooled
    /// The card's drive now owns this ticket.
    case claimed(PoolBurnTicket)
    /// Other burners took or are burning the tickets that were left.
    case nothingLeft
}

/// The burn pool of the destination queue: each burner card holds the ticket it burns next
/// (or one waiting for the operator's approval), and the rest wait below the divider.
///
/// Tickets are bound late, through `BurnClaimLedger`: a card's ticket is only offered until its
/// burn starts, when the card claims it. So a burner that finishes can take a ticket offered to
/// an idle one, and a drive with no blank never holds a disc another drive could burn. The
/// ledger is rebuilt from the cards for every change, so the cards stay the one record.
///
/// It lives in BurnKit so it can be tested, and so `BurnCoordinator` decides what follows a burn
/// in one place.
public struct BurnPool<Card: BurnPoolCard> {
    /// The destination queue's cards, in order: burners fastest first.
    public var cards: [Card]
    /// Tickets no card holds, in order.
    public var waiting: [PoolBurnTicket]
    /// Tickets finished since the pool was last filled.
    public var completedTicketCount: Int
    /// Sequence numbers of tickets finished since the pool was last filled.
    public var completedSequenceNumbers: Set<Int>

    public init(
        cards: [Card],
        waiting: [PoolBurnTicket],
        completedTicketCount: Int,
        completedSequenceNumbers: Set<Int> = []
    ) {
        self.cards = cards
        self.waiting = waiting
        self.completedTicketCount = completedTicketCount
        self.completedSequenceNumbers = completedSequenceNumbers
    }

    /// Which tickets the burners hold (claimed or offered) and which wait. Its `finished` list
    /// is empty: `completedTicketCount` is the count.
    public var snapshot: BurnPoolSnapshot { ledger().snapshot }

    /// Tickets not finished yet: waiting, or held, offered or pending on a burner card.
    var unfinishedTicketCount: Int { ticketsBySequence().count }

    // MARK: - Filling

    /// Offers each burner card, in the cards' order, the next ticket; the rest wait. Clears
    /// claims, pending approvals and the finished count.
    public mutating func fill(with tickets: [PoolBurnTicket]) {
        completedTicketCount = 0
        completedSequenceNumbers.removeAll()
        for index in burnerIndices { clearTickets(at: index) }
        waiting = tickets
        let lookup = ticketsBySequence()
        var claims = ledger()
        for index in burnerIndices where !claims.snapshot.waiting.isEmpty {
            claims.offer(to: key(index))
        }
        apply(claims, lookup)
    }

    /// Updates the pool for a changed burner list or copy count without dropping active claims
    /// or forgetting tickets that already finished. Newly idle burners receive waiting tickets.
    public mutating func reconcile(with tickets: [PoolBurnTicket]) {
        let existingLookup = ticketsBySequence()
        let incomingBySeq = Dictionary(tickets.map { ($0.sequenceNumber, $0) }, uniquingKeysWith: { first, _ in first })
        var claimedByCardID: [UUID: PoolBurnTicket] = [:]
        var offeredByCardID: [UUID: (ticket: PoolBurnTicket, awaitingOperator: Bool)] = [:]
        for index in burnerIndices {
            let card = cards[index]
            if card.isPoolTicketClaimed, let ticket = card.assignedPoolTicket {
                claimedByCardID[card.id] = mergedTicket(existing: ticket, incoming: incomingBySeq[ticket.sequenceNumber])
            } else if let ticket = card.assignedPoolTicket,
                      !completedSequenceNumbers.contains(ticket.sequenceNumber),
                      let incoming = incomingBySeq[ticket.sequenceNumber] {
                offeredByCardID[card.id] = (mergedTicket(existing: ticket, incoming: incoming), false)
            } else if let pending = card.pendingApprovalTicket,
                      !completedSequenceNumbers.contains(pending.sequenceNumber),
                      let incoming = incomingBySeq[pending.sequenceNumber] {
                offeredByCardID[card.id] = (mergedTicket(existing: pending, incoming: incoming), true)
            }
        }
        let claimedSequences = Set(claimedByCardID.values.map(\.sequenceNumber))
        var lookup: [Int: PoolBurnTicket] = [:]
        for ticket in claimedByCardID.values {
            lookup[ticket.sequenceNumber] = ticket
        }
        for ticket in tickets {
            let seq = ticket.sequenceNumber
            guard !completedSequenceNumbers.contains(seq), !claimedSequences.contains(seq) else { continue }
            lookup[seq] = mergedTicket(existing: existingLookup[seq], incoming: ticket)
        }
        let burners = burnerIndices
        var claims = BurnClaimLedger(discs: lookup.keys.sorted(), drivesFastestFirst: burners.map(key))
        for index in burners {
            guard let claimed = claimedByCardID[cards[index].id] else { continue }
            let k = key(index)
            claims.offer(claimed.sequenceNumber, to: k)
            _ = claims.commit(drive: k)
        }
        for index in burners {
            let k = key(index)
            guard claims.committed[k] == nil, let offer = offeredByCardID[cards[index].id] else { continue }
            guard !claimedSequences.contains(offer.ticket.sequenceNumber) else { continue }
            claims.offer(offer.ticket.sequenceNumber, to: k, awaitingOperator: offer.awaitingOperator)
        }
        for index in burners {
            let k = key(index)
            guard claims.committed[k] == nil, claims.offered[k] == nil, !claims.snapshot.waiting.isEmpty else { continue }
            claims.offer(to: k)
        }
        apply(claims, lookup)
    }

    // MARK: - Claiming

    /// The card's burn is starting with a blank in its drive: it claims its ticket (approving a
    /// pending one), or, when another burner took that, the next ticket left.
    /// - Parameter continuingRun: true for an Auto-Load copy, which never burns past the pool.
    public mutating func claim(cardID: UUID, continuingRun: Bool = false) -> PoolClaim {
        guard let index = cards.firstIndex(where: { $0.id == cardID }), cards[index].isPooledBurner else {
            return .notPooled
        }
        if cards[index].isPoolTicketClaimed, let ticket = cards[index].assignedPoolTicket { return .claimed(ticket) }
        let anyTicketHeld = burnerIndices.contains { cards[$0].assignedPoolTicket != nil || cards[$0].pendingApprovalTicket != nil }
        guard anyTicketHeld || !waiting.isEmpty || (continuingRun && completedTicketCount > 0) else { return .notPooled }
        let lookup = ticketsBySequence()
        var claims = ledger()
        let k = key(index)
        if claims.awaitingOperator.contains(k), let disc = claims.offered[k] { claims.offer(disc, to: k) }
        let claimed = claims.commit(drive: k).flatMap { lookup[$0] }
        apply(claims, lookup)
        return claimed.map(PoolClaim.claimed) ?? .nothingLeft
    }

    /// A claimed burn ended without a disc (it failed, or stopped before writing): the ticket
    /// waits again, offered to the same card. When `claimedSequence` is given, only that claimed
    /// ticket is returned.
    public mutating func returnClaim(cardID: UUID, claimedSequence: Int? = nil) {
        guard let index = cards.firstIndex(where: { $0.id == cardID }), cards[index].isPoolTicketClaimed else { return }
        if let claimedSequence, cards[index].assignedPoolTicket?.sequenceNumber != claimedSequence { return }
        let lookup = ticketsBySequence()
        var claims = ledger()
        let k = key(index)
        let disc = claims.committed[k]
        claims.release(drive: k, succeeded: false, requeue: true)
        if let disc { claims.offer(disc, to: k) }
        apply(claims, lookup)
    }

    // MARK: - Moving Tickets

    /// Moves a waiting ticket onto a burner card that isn't burning: the one given, else the
    /// first idle one, else the first. Whatever that card held goes back to the waiting tickets.
    public mutating func promote(_ ticketID: UUID, toCardID targetCardID: UUID? = nil) {
        guard let ticket = waiting.first(where: { $0.id == ticketID }) else { return }
        let open = burnerIndices.filter { !cards[$0].isPoolTicketClaimed }
        let chosen = open.first { cards[$0].id == targetCardID }
            ?? open.first { cards[$0].assignedPoolTicket == nil && cards[$0].pendingApprovalTicket == nil }
            ?? open.first
        guard let chosen else { return }
        let lookup = ticketsBySequence()
        var claims = ledger()
        claims.withdraw(drive: key(chosen))
        claims.offer(ticket.sequenceNumber, to: key(chosen))
        apply(claims, lookup)
    }

    /// Moves an idle card's offered ticket back to the waiting tickets. Refuses a burning card.
    public mutating func demote(cardID: UUID) {
        guard let index = cards.firstIndex(where: { $0.id == cardID }),
              cards[index].isPooledBurner, !cards[index].isPoolTicketClaimed else { return }
        let lookup = ticketsBySequence()
        var claims = ledger()
        claims.release(drive: key(index), succeeded: false, requeue: true)
        apply(claims, lookup)
    }

    /// The operator marks an idle card's offered ticket done by hand ("Next") and pulls the next
    /// one. Refuses a card whose burn is in flight.
    @discardableResult
    public mutating func advanceManually(cardID: UUID, mode: PoolDispatchMode) -> PoolBurnTicket? {
        guard let index = cards.firstIndex(where: { $0.id == cardID }), cards[index].isPooledBurner else { return nil }
        guard !cards[index].isPoolTicketClaimed else {
            return cards[index].assignedPoolTicket ?? cards[index].pendingApprovalTicket
        }
        return finishTicket(at: index, mode: mode, claimedSequence: nil)
    }

    /// A card finished its ticket: counts it, then offers the card the next ticket (one pinned to
    /// its drive first, else one no card holds, else one an idle card was offered). With
    /// `.askOperator` the ticket waits for approval instead. When `claimedSequence` is given, only
    /// that claimed ticket is finished; an unclaimed offer or another ticket is left alone.
    @discardableResult
    public mutating func advanceAfterBurn(
        cardID: UUID,
        mode: PoolDispatchMode,
        claimedSequence: Int? = nil
    ) -> PoolBurnTicket? {
        guard let index = cards.firstIndex(where: { $0.id == cardID }), cards[index].isPooledBurner else { return nil }
        return finishTicket(at: index, mode: mode, claimedSequence: claimedSequence)
    }

    /// The operator approves a card's pending ticket, or, with none pending and none held,
    /// gives it the first waiting one.
    public mutating func approvePending(cardID: UUID) {
        guard let index = cards.firstIndex(where: { $0.id == cardID }), cards[index].isPooledBurner else { return }
        let lookup = ticketsBySequence()
        var claims = ledger()
        let k = key(index)
        if claims.awaitingOperator.contains(k), let disc = claims.offered[k] {
            claims.offer(disc, to: k)
        } else if cards[index].assignedPoolTicket == nil, let first = claims.snapshot.waiting.first {
            claims.offer(first, to: k)
        }
        apply(claims, lookup)
    }

    /// The operator skips this card for its pending ticket, which goes back to the waiting tickets.
    public mutating func skipPending(cardID: UUID) {
        guard let index = cards.firstIndex(where: { $0.id == cardID }),
              cards[index].isPooledBurner, cards[index].pendingApprovalTicket != nil else { return }
        let lookup = ticketsBySequence()
        var claims = ledger()
        claims.withdraw(drive: key(index))
        apply(claims, lookup)
    }

    // MARK: - The Ledger

    private var burnerIndices: [Int] { cards.indices.filter { cards[$0].isPooledBurner } }

    /// A card's place in the ledger. Two cards may name the same drive (or none, for "first
    /// available"), so cards are told apart by their IDs.
    private func key(_ index: Int) -> DriveID { DriveID(cards[index].id.uuidString) }

    private mutating func finishTicket(at index: Int, mode: PoolDispatchMode, claimedSequence: Int?) -> PoolBurnTicket? {
        let lookup = ticketsBySequence()
        var claims = ledger()
        let k = key(index)
        let held: Int?
        if let claimedSequence {
            guard claims.committed[k] == claimedSequence else {
                return cards[index].assignedPoolTicket ?? cards[index].pendingApprovalTicket
            }
            held = claimedSequence
        } else {
            let isOffered = claims.offered[k] != nil && !claims.awaitingOperator.contains(k)
            held = claims.committed[k] ?? (isOffered ? claims.commit(drive: k) : nil)
        }
        if let held {
            claims.release(drive: k, succeeded: true, requeue: false)
            completedSequenceNumbers.insert(held)
            completedTicketCount += 1
            cards[index].completedCopies += 1
        } else {
            claims.withdraw(drive: k)
        }
        let waits = mode == .askOperator
        let driveID = cards[index].targetDriveID
        if let pinned = claims.snapshot.waiting.first(where: { lookup[$0]?.preferredDriveID == driveID }) {
            claims.offer(pinned, to: k, awaitingOperator: waits)
        } else {
            claims.offer(to: k, awaitingOperator: waits)
        }
        apply(claims, lookup)
        return cards[index].assignedPoolTicket ?? cards[index].pendingApprovalTicket
    }

    private func mergedTicket(existing: PoolBurnTicket?, incoming: PoolBurnTicket?) -> PoolBurnTicket {
        switch (existing, incoming) {
        case (let existing?, let incoming?):
            var updated = incoming
            updated.id = existing.id
            updated.preferredDriveID = existing.preferredDriveID ?? incoming.preferredDriveID
            return updated
        case (let existing?, nil):
            return existing
        case (nil, let incoming?):
            return incoming
        case (nil, nil):
            preconditionFailure("mergedTicket requires at least one ticket")
        }
    }

    /// Every ticket not finished, by sequence number.
    private func ticketsBySequence() -> [Int: PoolBurnTicket] {
        var lookup: [Int: PoolBurnTicket] = [:]
        for ticket in waiting { lookup[ticket.sequenceNumber] = ticket }
        for index in burnerIndices {
            for ticket in [cards[index].assignedPoolTicket, cards[index].pendingApprovalTicket].compactMap({ $0 }) {
                lookup[ticket.sequenceNumber] = ticket
            }
        }
        return lookup
    }

    /// The ledger as the cards record it: claims first, then offers.
    private func ledger() -> BurnClaimLedger {
        let burners = burnerIndices
        var claims = BurnClaimLedger(discs: ticketsBySequence().keys.sorted(), drivesFastestFirst: burners.map(key))
        for index in burners where cards[index].isPoolTicketClaimed {
            guard let ticket = cards[index].assignedPoolTicket else { continue }
            claims.offer(ticket.sequenceNumber, to: key(index))
            _ = claims.commit(drive: key(index))
        }
        for index in burners where !cards[index].isPoolTicketClaimed {
            if let ticket = cards[index].assignedPoolTicket {
                claims.offer(ticket.sequenceNumber, to: key(index))
            } else if let pending = cards[index].pendingApprovalTicket {
                claims.offer(pending.sequenceNumber, to: key(index), awaitingOperator: true)
            }
        }
        return claims
    }

    /// Writes the ledger back onto the cards and the waiting tickets.
    private mutating func apply(_ claims: BurnClaimLedger, _ lookup: [Int: PoolBurnTicket]) {
        let snapshot = claims.snapshot
        let slots = Dictionary(snapshot.active.map { ($0.drive, $0) }, uniquingKeysWith: { first, _ in first })
        for index in burnerIndices {
            clearTickets(at: index)
            guard let slot = slots[key(index)], let ticket = lookup[slot.discIndex] else { continue }
            if slot.awaitingOperator {
                cards[index].pendingApprovalTicket = ticket
            } else {
                cards[index].assignedPoolTicket = ticket
                cards[index].isPoolTicketClaimed = slot.isCommitted
                cards[index].spannedDiscNumber = ticket.totalSpannedDiscs > 1 ? ticket.spannedDiscNumber : nil
            }
        }
        waiting = snapshot.waiting.compactMap { lookup[$0] }.sorted { $0.sequenceNumber < $1.sequenceNumber }
    }

    private mutating func clearTickets(at index: Int) {
        cards[index].assignedPoolTicket = nil
        cards[index].pendingApprovalTicket = nil
        cards[index].isPoolTicketClaimed = false
        cards[index].spannedDiscNumber = nil
    }
}
