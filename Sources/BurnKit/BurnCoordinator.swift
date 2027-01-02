import DriveKit
import Foundation
import Observation
import OpticalCore

// MARK: - Burn Coordinator

/// Every burn on a drive of this Mac starts here. Krouton burns in two ways:
///
/// - **The destination queue**: one disc at a time through `DriveController`, which
///   writes data discs, disc images, audio CDs, CD-Extra and DiscJuggler images, with copies
///   and a pool of burner cards (`BurnPool`).
/// - **A multi-disc set**: frozen disc images on every connected burner at once through
///   `BurnSetScheduler`, journaled so a set can be resumed.
///
/// The coordinator makes sure only one of them has the drives at a time (each used to start
/// whatever the other was doing), runs the queue's burns, and decides what follows a burn: the
/// next pool ticket, the next copy, or nothing. The hardware calls themselves are unchanged.
@Observable
@MainActor
public final class BurnCoordinator {
    /// The one coordinator the app uses.
    public static let shared = BurnCoordinator()

    /// Drives of the queue burning right now, by drive key.
    public private(set) var queueBurnsInFlight: Set<String> = []
    /// The title of the multi-disc set that has the drives, if one does.
    public private(set) var runningSetTitle: String?

    /// Where each queue burn's start and end are recorded, so a burn a crash or power loss cut
    /// short can be reported at the next launch. The app sets it once the last run's
    /// interrupted burns have been read.
    @ObservationIgnored public var journal: (any QueueBurnJournaling)?

    /// Makes a coordinator of its own, for tests.
    public init() {}

    /// True while any queue burn runs.
    public var isQueueBurning: Bool { !queueBurnsInFlight.isEmpty }
    /// True while a multi-disc set has the drives.
    public var isSetRunning: Bool { runningSetTitle != nil }

    // MARK: - Multi-Disc Sets

    /// Claims the drives for a set. Returns why not when the queue is burning, or when the drives
    /// are busy with something else (an erase, a rip, a sector copy).
    public func beginSet(title: String, drivesAreBusy: Bool) -> String? {
        if isQueueBurning {
            return "A burn from the destination queue is still running. Wait for it to finish, or abort it, then burn the set."
        }
        if drivesAreBusy {
            return "A drive is busy erasing, ripping or copying a disc. Wait for it to finish, then burn the set."
        }
        if let runningSetTitle {
            return "The set \(runningSetTitle) is still burning."
        }
        runningSetTitle = title
        return nil
    }

    /// Gives the drives back after a set.
    public func endSet() {
        runningSetTitle = nil
    }

    // MARK: - Queue Burns

    /// Burns on a drive of this Mac through the drive controller, and returns its report. Refused,
    /// with a report saying so, while a multi-disc set has the drives.
    public func burnOnThisMac(_ request: LocalBurnRequest, driveController: DriveController) async -> BurnSessionReport {
        if let runningSetTitle {
            let report = Self.refusal(
                title: "Burners in Use",
                summary: "The multi-disc set \(runningSetTitle) is burning on this Mac's drives.",
                advice: "Wait for the set to finish, or stop it, before burning from the queue.",
                volume: request.volumeLabel)
            driveController.completionReport = report
            return report
        }
        let key = request.driveID ?? driveController.selectedDrive?.id ?? ""
        queueBurnsInFlight.insert(key)
        defer { queueBurnsInFlight.remove(key) }
        // Recorded before the drive is touched; a simulated burn writes nothing, so it isn't.
        let entry = Self.journalEntry(for: request, driveController: driveController)
        let journal = request.simulationMode ? nil : self.journal
        let abortsBefore = driveController.abortRequestCount
        if let journal { await journal.queueBurnStarted(entry) }
        let report = await burnWithDriveController(request, driveController: driveController)
        if let journal {
            await journal.queueBurnEnded(entry, outcome: Self.outcome(of: report, abortRequested: driveController.abortRequestCount != abortsBefore))
        }
        return report
    }

    private func burnWithDriveController(_ request: LocalBurnRequest, driveController: DriveController) async -> BurnSessionReport {
        await withCheckedContinuation { (continuation: CheckedContinuation<BurnSessionReport, Never>) in
            driveController.startPhysicalDataBurn(
                driveID: request.driveID,
                stagedFiles: request.stagedFiles,
                volumeLabel: request.volumeLabel,
                requestedSpeedLabel: request.speedLabel,
                simulationMode: request.simulationMode,
                verifyDisc: request.verifyDisc,
                allowOverwriteOfWrittenMedia: request.allowOverwriteOfWrittenMedia,
                leaveDiscOpen: request.leaveDiscOpen,
                audioDisc: request.audioDisc,
                isoLevel1: request.isoLevel1,
                burnAsImage: request.burnAsImage
            ) { report in
                continuation.resume(returning: report)
            }
        }
    }

    // MARK: - Journal

    /// What the journal records for a queue burn: the drive and disc as the drive controller last saw them.
    static func journalEntry(for request: LocalBurnRequest, driveController: DriveController) -> QueueBurnJournalEntry {
        let drive = request.driveID.flatMap { id in driveController.availableDrives.first { $0.id == id } } ?? driveController.selectedDrive
        return QueueBurnJournalEntry(
            id: UUID(), startedAt: Date(), driveName: drive?.displayName ?? "Optical Drive",
            mediaDescription: drive?.mediaType ?? "Unknown disc", isRewritable: drive?.isMediaErasable ?? false,
            volumeLabel: request.volumeLabel)
    }

    /// How a burn ended, for the journal: an abort only counts when one was asked for during it.
    nonisolated public static func outcome(of report: BurnSessionReport, abortRequested: Bool) -> QueueBurnOutcome {
        if report.isSuccess { return .succeeded }
        return abortRequested ? .aborted : .failed(reason: report.summary)
    }

    // MARK: - After a Burn

    /// What follows a burner card's burn: with a pool, the card's next ticket; with copies, the
    /// next copy; with Auto-Load, waiting for the next blank in the same drive. Updates `pool`
    /// (the card's ticket and finished copies) and returns the step to take.
    ///
    /// - Parameter card: the card as it was when its burn started.
    public static func stepAfterBurn<Card: BurnPoolCard>(
        of card: Card,
        copiesToBurn: Int,
        succeeded: Bool,
        pool: inout BurnPool<Card>,
        mode: PoolDispatchMode,
        autoLoadNextDisc: Bool,
        claimedTicketSequence: Int? = nil
    ) -> AfterBurnStep {
        let targetSequence = claimedTicketSequence ?? (card.isPoolTicketClaimed ? card.assignedPoolTicket?.sequenceNumber : nil)
        guard succeeded else {
            // The disc wasn't made: its ticket waits again, offered to the same card.
            pool.returnClaim(cardID: card.id, claimedSequence: targetSequence)
            return .finished
        }
        // The card as the pool has it now: its burn may have claimed a ticket it didn't hold.
        let current = pool.cards.first { $0.id == card.id } ?? card
        if !pool.waiting.isEmpty || current.assignedPoolTicket != nil {
            let next = pool.advanceAfterBurn(cardID: card.id, mode: mode, claimedSequence: targetSequence)
            if next != nil, mode == .autoAssign, autoLoadNextDisc {
                // Counted in the pool's discs (every disc of the set, every copy), by all its
                // burners: a ticket's sequence number skips when another burner takes one.
                let done = max(1, pool.completedTicketCount)
                return .waitForNextBlank(completedCopy: done,
                                         totalCopies: max(done + 1, pool.completedTicketCount + pool.unfinishedTicketCount))
            }
            return .finished
        }
        guard copiesToBurn > 1, autoLoadNextDisc else { return .finished }
        let finishedCount = card.completedCopies + 1
        guard let index = pool.cards.firstIndex(where: { $0.id == card.id }) else { return .finished }
        if finishedCount < copiesToBurn {
            pool.cards[index].completedCopies = finishedCount
            return .waitForNextBlank(completedCopy: finishedCount, totalCopies: copiesToBurn)
        }
        pool.cards[index].completedCopies = 0
        return .finished
    }

    // MARK: - Reports

    static func refusal(title: String, summary: String, advice: String, volume: String) -> BurnSessionReport {
        BurnSessionReport(
            isSuccess: false, title: title, summary: summary, driveModel: "—", firmwareRevision: "—",
            mediaFormattedName: "—", subject: volume, sectorsWritten: 0, bytesWritten: 0,
            averageSpeedText: "—", peakSpeedText: "—", elapsedDurationText: "00:00", diagnosticAdvice: advice)
    }
}

// MARK: - Requests & Steps

/// One burn from the destination queue on a drive of this Mac.
public struct LocalBurnRequest: Sendable {
    /// The drive to burn on, or nil for the first one.
    public var driveID: String?
    /// What to burn: the files of a data disc, or one disc image.
    public var stagedFiles: [StagedFileEntry]
    /// The volume label.
    public var volumeLabel: String
    /// The write speed, as a label from the drive's speed list.
    public var speedLabel: String
    /// Runs the burn with the laser off, to test the settings.
    public var simulationMode: Bool
    /// Reads the disc back and compares it after writing.
    public var verifyDisc: Bool
    /// True only when a person started this burn; an automatic next copy never erases a disc.
    public var allowOverwriteOfWrittenMedia: Bool
    /// Leaves the disc appendable for later sessions.
    public var leaveDiscOpen: Bool
    /// The rendered audio CD, for audio burns; nil otherwise.
    public var audioDisc: AudioBurnDisc?
    /// Restricts names to ISO 9660 Level 1 (8.3, upper case).
    public var isoLevel1: Bool
    /// Writes `stagedFiles`, when it is one disc image file, sector for sector as that image.
    /// False puts the file on a data disc as a file. The app decides; see `DriveController.soleDiscImage`.
    public var burnAsImage: Bool

    public init(driveID: String?, stagedFiles: [StagedFileEntry], volumeLabel: String, speedLabel: String,
                simulationMode: Bool, verifyDisc: Bool, allowOverwriteOfWrittenMedia: Bool, leaveDiscOpen: Bool,
                audioDisc: AudioBurnDisc?, isoLevel1: Bool, burnAsImage: Bool) {
        self.driveID = driveID
        self.stagedFiles = stagedFiles
        self.volumeLabel = volumeLabel
        self.speedLabel = speedLabel
        self.simulationMode = simulationMode
        self.verifyDisc = verifyDisc
        self.allowOverwriteOfWrittenMedia = allowOverwriteOfWrittenMedia
        self.leaveDiscOpen = leaveDiscOpen
        self.audioDisc = audioDisc
        self.isoLevel1 = isoLevel1
        self.burnAsImage = burnAsImage
    }
}

/// What a burner card does after its burn.
public enum AfterBurnStep: Equatable, Sendable {
    /// Nothing more for this card now.
    case finished
    /// Eject, wait for the next blank in the same drive, then burn this card again. With a pool,
    /// the counts are the pool's discs: finished by any burner, and in all.
    case waitForNextBlank(completedCopy: Int, totalCopies: Int)
}

// MARK: - Journal Types

/// A queue burn as the crash journal records it.
public struct QueueBurnJournalEntry: Sendable, Equatable {
    /// The same for the burn's start and its end.
    public var id: UUID
    public var startedAt: Date
    /// The drive, such as "ASUS SBW-06D5H-U".
    public var driveName: String
    /// The disc in it, such as "CD-R".
    public var mediaDescription: String
    /// True for a disc that can be erased (CD-RW, DVD±RW, BD-RE).
    public var isRewritable: Bool
    /// The volume label being burned.
    public var volumeLabel: String

    public init(id: UUID, startedAt: Date, driveName: String, mediaDescription: String, isRewritable: Bool,
                volumeLabel: String) {
        self.id = id
        self.startedAt = startedAt
        self.driveName = driveName
        self.mediaDescription = mediaDescription
        self.isRewritable = isRewritable
        self.volumeLabel = volumeLabel
    }
}

/// How a queue burn ended.
public enum QueueBurnOutcome: Sendable, Equatable {
    case succeeded
    case failed(reason: String)
    /// Stopped with Abort.
    case aborted
}

/// Records each queue burn's start and end, flushed to disk before returning, so the next launch
/// can tell which disc was mid-burn when Krouton stopped. The app's implementation writes
/// Persistence's `BurnJournal`.
public protocol QueueBurnJournaling: Sendable {
    func queueBurnStarted(_ entry: QueueBurnJournalEntry) async
    func queueBurnEnded(_ entry: QueueBurnJournalEntry, outcome: QueueBurnOutcome) async
}
