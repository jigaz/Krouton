import BurnKit
import Foundation
import Persistence

// MARK: - Queue Burn Journal

/// Writes the destination queue's burns to Persistence's `BurnJournal` for `BurnCoordinator`: a
/// `started` record before the drive is touched and a `succeeded`, `failed` or `cancelled` one
/// after. A burn whose last record is `started` was cut short by a crash or power loss, and the
/// next launch shows it (`CrashRecoveryBannerView`).
struct QueueBurnJournalWriter: QueueBurnJournaling {
    let journal: BurnJournal

    func queueBurnStarted(_ entry: QueueBurnJournalEntry) async {
        try? await journal.append(Self.record(entry, phase: .started, at: entry.startedAt, detail: nil))
    }

    func queueBurnEnded(_ entry: QueueBurnJournalEntry, outcome: QueueBurnOutcome) async {
        let phase: BurnJournalRecord.Phase
        var detail: String?
        switch outcome {
        case .succeeded: phase = .succeeded
        case .aborted: phase = .cancelled
        case .failed(let reason):
            phase = .failed
            detail = reason
        }
        try? await journal.append(Self.record(entry, phase: phase, at: Date(), detail: detail))
    }

    static func record(_ entry: QueueBurnJournalEntry, phase: BurnJournalRecord.Phase, at: Date,
                       detail: String?) -> BurnJournalRecord {
        BurnJournalRecord(jobID: entry.id, at: at, phase: phase, deviceName: entry.driveName,
                          mediaDescription: entry.mediaDescription, projectTitle: entry.volumeLabel,
                          detail: detail, isRewritable: entry.isRewritable)
    }
}
