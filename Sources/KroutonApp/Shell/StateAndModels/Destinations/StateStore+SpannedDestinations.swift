import AudioKit
import BurnKit
import DriveKit
import Foundation
import OpticalCore
import SwiftUI

// MARK: - StateStore — Spanned Discs, Copies and the Burn Pool

@MainActor
extension StateStore {

    /// Computes the active spanning disc count & resolved per-disc volume labels across
    /// Audio CD (`audioController.discPlan`) and all staged file/media workspaces (`dataDiscPlan`).
    func activeSpannedDiscLabels() -> [String] {
        guard selectedCategory == .burn else { return [] }
        let spec = activeFormatSpec()
        if spec.filterGroup == .audio && spec.id != "mp3-cd" {
            return DiscImageSet.audioVolumeLabels(plan: audioController.project.discPlan(), baseTitle: discVolumeTitle)
        }
        let plan = dataDiscPlan(forFormatID: spec.id)
        return DiscImageSet.dataVolumeLabels(
            discCount: plan.discs.count, baseTitle: discVolumeTitle, overrides: dataDiscVolumeOverrides,
            fallback: selectedFormatID == .dvdVideo ? "DVD_VIDEO" : "KROUTON_DISC")
    }

    /// Per-disc byte estimates for the active single-disc or multi-disc plan.
    func activeSpannedDiscByteEstimates() -> [Int64] {
        guard selectedCategory == .burn else { return [max(0, totalStagedBytes)] }
        let spec = activeFormatSpec()
        if spec.filterGroup == .audio && spec.id != "mp3-cd" {
            let plan = audioController.project.discPlan()
            if plan.discs.isEmpty { return [0] }
            return plan.discs.map { Int64($0.usedFrames) * 2352 }
        }
        let plan = dataDiscPlan(forFormatID: spec.id)
        if plan.discs.isEmpty { return [max(0, totalStagedBytes)] }
        return plan.discs.map { $0.usedUnits }
    }

    /// Synchronizes the Right Destination Rack Column:
    /// - If physical burners are present in `destinationQueue`, keeps the physical burner drive slots
    ///   in the upper active zone (sorted fastest-first) and populates `waitingBurnPool` (the lower
    ///   secondary-tinted waiting zone) with all remaining copies (`Copy 2..20`) or spanned discs (`Disc 2..7`).
    /// - A Disc Image File card saves the whole set itself, one image per disc
    ///   (`saveDiscImageSet`), so it never holds a pool ticket or a disc number.
    ///
    /// Called when the plan's labels, the Audio CD project, the drives or the queue's cards change.
    /// Before 2026-12-01 a pure image queue got one auto-spawned card per extra disc, but only when
    /// the labels changed: a burner card turned into an image card (or a burner removed) kept its
    /// "DISC 1" ticket and no card for Disc 2 ever appeared, and the one card refused the set.
    func syncSpannedDestinations(driveController: DriveController) {
        guard selectedCategory == .burn || selectedCategory == .depot || selectedCategory == .copy else {
            waitingBurnPool.removeAll()
            completedPoolTicketCount = 0
            completedPoolTicketSequences.removeAll()
            burnPoolPlanKey = []
            burnPoolDiscKey = []
            return
        }
        retireSpannedImageCards()

        if destinationQueue.contains(where: { $0.kind == .physicalBurner }) {
            syncBurnPoolTickets(driveController: driveController)
            savedQueuesByDomain[currentDestinationDomainKey] = destinationQueue
            return
        }

        waitingBurnPool.removeAll()
        completedPoolTicketCount = 0
        completedPoolTicketSequences.removeAll()
        burnPoolPlanKey = []
        burnPoolDiscKey = []
        // The first image card follows the deck's title: one disc's label, or for a set the
        // title alone (each disc's image adds "_Disc_N").
        if selectedCategory == .burn, let index = destinationQueue.firstIndex(where: { $0.kind == .discImage }) {
            let labels = activeSpannedDiscLabels()
            let defaultPath = defaultDiscImagePath as NSString
            let titleStem = (defaultPath.lastPathComponent as NSString).deletingPathExtension
            let raw = labels.count == 1 ? labels[0] : titleStem
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "_")
            let stem = cleaned.isEmpty ? "KROUTON_DISC" : cleaned
            let folder = (destinationQueue[index].hardwareOrPath as NSString).deletingLastPathComponent
            let path = "\(folder.isEmpty ? "~/Desktop" : folder)/\(stem).\(defaultPath.pathExtension)"
            if destinationQueue[index].hardwareOrPath != path { destinationQueue[index].hardwareOrPath = path }
        }
        savedQueuesByDomain[currentDestinationDomainKey] = destinationQueue
    }

    /// Removes the per-disc image cards older versions added for Disc 2 onwards, and clears the
    /// pool ticket and disc number a card kept when it was turned from a burner into another
    /// kind. Only burner cards take tickets.
    private func retireSpannedImageCards() {
        var queue = destinationQueue
        queue.removeAll { card in
            card.kind == .discImage && (card.spannedDiscNumber ?? 0) > 1
                && card.assignedPoolTicket == nil && card.pendingApprovalTicket == nil
        }
        for index in queue.indices where queue[index].kind != .physicalBurner {
            queue[index].spannedDiscNumber = nil
            queue[index].assignedPoolTicket = nil
            queue[index].pendingApprovalTicket = nil
            queue[index].isPoolTicketClaimed = false
        }
        if queue != destinationQueue { destinationQueue = queue }
    }

    // MARK: - Burn Pool

    /// Synchronizes the upper assigned physical burner slots and the lower `waitingBurnPool`
    /// based on spanned disc count, requested copy count, and connected burner write speeds.
    /// The burner cards are put fastest first every time; the tickets are dealt again only when
    /// the disc plan itself changed. When only the burners or copy count changed, existing claims
    /// and finished tickets are kept.
    func syncBurnPoolTickets(driveController: DriveController) {
        let burnerIndices = destinationQueue.indices.filter { destinationQueue[$0].kind == .physicalBurner }
        guard !burnerIndices.isEmpty else {
            waitingBurnPool.removeAll()
            completedPoolTicketCount = 0
            completedPoolTicketSequences.removeAll()
            burnPoolPlanKey = []
            burnPoolDiscKey = []
            return
        }

        // Determine total copies from the maximum copiesToBurn across burner cards or poolTotalCopies
        let maxCardCopies = burnerIndices.map { destinationQueue[$0].copiesToBurn }.max() ?? 1
        let effectiveCopies = max(poolTotalCopies, maxCardCopies)
        if poolTotalCopies != effectiveCopies {
            poolTotalCopies = effectiveCopies
        }

        rankBurnerCardsFastestFirst(driveController: driveController)

        let labels = activeSpannedDiscLabels()
        let resolvedLabels = labels.isEmpty
            ? [discVolumeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "KROUTON_DISC" : discVolumeTitle]
            : labels
        let byteEstimates = activeSpannedDiscByteEstimates()

        let discKey = resolvedLabels + byteEstimates.map { String($0) }
        let burnerCardIDs = destinationQueue.filter { $0.kind == .physicalBurner }.map(\.id.uuidString).sorted()
        let planKey = discKey + ["copies \(effectiveCopies)"] + burnerCardIDs
        let poolIsEmpty = waitingBurnPool.isEmpty && completedPoolTicketCount == 0
            && !destinationQueue.contains { $0.assignedPoolTicket != nil || $0.pendingApprovalTicket != nil }
        guard planKey != burnPoolPlanKey || poolIsEmpty else { return }
        let sameDiscPlan = !poolIsEmpty && !burnPoolDiscKey.isEmpty && discKey == burnPoolDiscKey
        burnPoolPlanKey = planKey
        burnPoolDiscKey = discKey

        let allTickets = DrivePoolState.buildTickets(
            spannedVolumeLabels: resolvedLabels,
            perDiscBytes: byteEstimates,
            totalCopies: effectiveCopies
        )

        if sameDiscPlan {
            withBurnPool { $0.reconcile(with: allTickets) }
        } else {
            withBurnPool { $0.fill(with: allTickets) }
        }
    }

    /// Puts the burner cards in fastest-drive-first order (e.g. 24x -> 10x -> 4x) in the places
    /// burner cards already hold; other cards stay where they are. Drives of the same speed keep
    /// their order.
    private func rankBurnerCardsFastestFirst(driveController: DriveController) {
        let speedByDriveID: [String: Double] = Dictionary(
            driveController.availableDrives.map { ($0.id, $0.parsedMaxWriteSpeedX) }, uniquingKeysWith: { first, _ in first }
        )
        let slots = destinationQueue.indices.filter { destinationQueue[$0].kind == .physicalBurner }
        // The descriptor's ID is the card's place, so equal speeds sort by it and keep their order.
        let descriptors = slots.enumerated().map { place, index in
            PoolDriveDescriptor(
                id: String(format: "%04d", place),
                displayName: destinationQueue[index].hardwareOrPath,
                maxWriteSpeedX: speedByDriveID[destinationQueue[index].targetDriveID] ?? 16.0
            )
        }
        let ranked = DrivePoolState.rankDrivesFastestFirst(descriptors).compactMap { Int($0.id) }.map { destinationQueue[slots[$0]] }
        guard ranked.map(\.id) != slots.map({ destinationQueue[$0].id }) else { return }
        for (slot, card) in zip(slots, ranked) { destinationQueue[slot] = card }
    }

    /// Updates the total copy count for the pool and immediately rebuilds the upper assigned slots & lower waiting tasks.
    func setPoolTotalCopies(_ copies: Int, driveController: DriveController) {
        let clamped = max(1, min(99, copies))
        poolTotalCopies = clamped
        for idx in destinationQueue.indices where destinationQueue[idx].kind == .physicalBurner {
            destinationQueue[idx].copiesToBurn = clamped
        }
        syncBurnPoolTickets(driveController: driveController)
    }

    /// Adds all connected physical optical drives into the upper active pool, sorted fastest-first (e.g. 24x, 10x, 4x).
    func poolAllConnectedBurners(driveController: DriveController) {
        let sortedDrives = driveController.availableDrives.sorted { $0.parsedMaxWriteSpeedX > $1.parsedMaxWriteSpeedX }
        guard !sortedDrives.isEmpty else { return }
        let usedIDs = Set(destinationQueue.filter { $0.kind == .physicalBurner }.map(\.targetDriveID))
        for drv in sortedDrives where !usedIDs.contains(drv.id) {
            destinationQueue.append(
                .physicalBurner(driveID: drv.id, driveName: drv.displayName, copies: poolTotalCopies)
            )
        }
        reconcileUniqueDriveAssignments(driveController: driveController)
        syncBurnPoolTickets(driveController: driveController)
    }

    /// Moves a waiting ticket onto a burner card (or the first idle one when `targetCardID` is
    /// nil); whatever that card held goes back to the waiting tickets.
    func promoteWaitingTicket(_ ticketID: UUID, toCardID targetCardID: UUID? = nil) {
        withBurnPool { $0.promote(ticketID, toCardID: targetCardID) }
    }

    /// Moves a burner card's tickets back to the waiting tickets.
    func demoteAssignedTicketToWaitingPool(fromCardID cardID: UUID) {
        withBurnPool { $0.demote(cardID: cardID) }
    }

    /// The operator clicked "Next" on an idle burner card; refuses a card whose burn is in flight.
    @discardableResult
    func advancePoolAfterCardBurnCompleted(cardID: UUID) -> PoolBurnTicket? {
        withBurnPool { $0.advanceManually(cardID: cardID, mode: self.poolDispatchMode) }
    }

    /// Approves the pending ticket on a burner card.
    func approvePendingTicketOnCard(_ cardID: UUID) {
        withBurnPool { $0.approvePending(cardID: cardID) }
    }

    /// Skips this burner for its pending ticket, which goes back to the waiting tickets.
    func skipDriveForPendingTicket(onCardID cardID: UUID) {
        withBurnPool { $0.skipPending(cardID: cardID) }
    }

    /// Which tickets the burner cards hold (claimed or offered) and which wait, for the rack.
    var burnPoolSnapshot: BurnPoolSnapshot {
        BurnPool(
            cards: destinationQueue,
            waiting: waitingBurnPool,
            completedTicketCount: completedPoolTicketCount,
            completedSequenceNumbers: completedPoolTicketSequences
        ).snapshot
    }

    /// Runs `body` on the burn pool (the queue's cards, the waiting tickets and the finished
    /// count) and keeps what it changed.
    @discardableResult
    func withBurnPool<Result>(_ body: (inout BurnPool<DestinationCard>) -> Result) -> Result {
        var pool = BurnPool(
            cards: destinationQueue,
            waiting: waitingBurnPool,
            completedTicketCount: completedPoolTicketCount,
            completedSequenceNumbers: completedPoolTicketSequences
        )
        let result = body(&pool)
        if pool.cards != destinationQueue { destinationQueue = pool.cards }
        if pool.waiting != waitingBurnPool { waitingBurnPool = pool.waiting }
        if pool.completedTicketCount != completedPoolTicketCount { completedPoolTicketCount = pool.completedTicketCount }
        if pool.completedSequenceNumbers != completedPoolTicketSequences {
            completedPoolTicketSequences = pool.completedSequenceNumbers
        }
        return result
    }

    // MARK: - Data Span Repacking

    /// Only data-span workspaces may reorder staged files; audio, video and playlists never repack.
    func allowsDataSpanRepack(forFormatID formatID: String) -> Bool {
        discFormats.first(where: { $0.id == formatID })?.workspaceKind == .dataAndArchival
    }

    /// Returns a first-fit-decreasing proposal when repacking reduces the disc count, or `nil`.
    func dataRepackProposal(forFormatID formatID: String) -> DiscRepacker.Proposal<StagedFileEntry>? {
        guard allowsDataSpanRepack(forFormatID: formatID), stagedFiles.count > 1 else { return nil }
        let medium = resolvedDataDiscMedium(forFormatID: formatID)
        let plan = dataDiscPlan(forFormatID: formatID)
        guard plan.discs.count > 1 else { return nil }
        return DiscRepacker.proposal(
            for: stagedFiles,
            capacityUnits: max(1, medium.maxDataSectors2048),
            currentDiscCount: plan.discs.count
        ) { max(1, $0.dataSectorCount) }
    }

    /// Reorders staged files to use fewer discs as one undoable edit, clearing manual breaks.
    @discardableResult
    func repackDataSpan(forFormatID formatID: String, undoManager: UndoManager? = nil) -> Bool {
        guard let proposal = dataRepackProposal(forFormatID: formatID) else { return false }
        let repacked = proposal.order.map { entry -> StagedFileEntry in
            var copy = entry
            copy.startsNewDisc = false
            return copy
        }
        applyStagedFilesOrder(repacked, undoManager: undoManager, actionName: KroutonL10n.tr("Repack to Use Fewer Discs"))
        return true
    }

    private func applyStagedFilesOrder(_ newOrder: [StagedFileEntry], undoManager: UndoManager?, actionName: String) {
        let previous = stagedFiles
        stagedFiles = newOrder
        guard let undoManager else { return }
        undoManager.registerUndo(withTarget: self) { store in
            store.applyStagedFilesOrder(previous, undoManager: undoManager, actionName: actionName)
        }
        undoManager.setActionName(actionName)
    }
}
