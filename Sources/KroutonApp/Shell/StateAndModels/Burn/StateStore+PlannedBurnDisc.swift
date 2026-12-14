import AudioKit
import Foundation
import OpticalCore

// MARK: - The Disc a Burner Card Burns

/// The workspace's format as it was when a burn started. Preparing a disc can take minutes, and
/// the sidebar may show another format by the time it's done; the burn still makes this one.
struct BurnFormatChoice: Equatable {
    /// The format's burn support, or nil outside the Burn workspace (`activeBurnSupport`).
    var support: BurnSupport?
    /// The format itself.
    var formatID: FormatID?
}

/// One disc of the deck's split plan, as a burner card builds it: the whole deck when it fits
/// one disc.
struct PlannedBurnDisc {
    /// Which disc of the plan, from 1.
    var number: Int
    /// How many discs the plan has.
    var total: Int
    /// The files on this disc (data discs, MP3 CDs, disc images).
    var files: [StagedFileEntry]
    /// The disc's volume label.
    var volumeLabel: String
    /// This disc's part of the Audio CD project, for audio burns.
    var audioProject: AudioProject?
    /// The format the disc is burned as, read when it was planned.
    var format: BurnFormatChoice
    /// A CD-Extra's data session as it was when the disc was planned; empty for other formats.
    var cdExtraDataFiles: [StagedFileEntry]
}

@MainActor
extension StateStore {
    /// The workspace's format now.
    var currentBurnFormat: BurnFormatChoice {
        BurnFormatChoice(support: activeBurnSupport, formatID: activeFormatSpec().formatID)
    }

    /// A planned disc with the workspace's format and CD-Extra data as they are now, so the
    /// burn makes what was on screen when it started.
    private func planned(number: Int, total: Int, files: [StagedFileEntry], volumeLabel: String,
                         audioProject: AudioProject?) -> PlannedBurnDisc {
        let format = currentBurnFormat
        return PlannedBurnDisc(number: number, total: total, files: files, volumeLabel: volumeLabel,
                               audioProject: audioProject, format: format,
                               cdExtraDataFiles: format.formatID == .cdExtra ? cdExtraDataFiles : [])
    }

    /// The disc `ticket` asks for: for a split deck, the files (or, for an Audio CD, the tracks
    /// and album details) the plan puts on that disc, with its volume label; otherwise the whole
    /// deck. A failure says why the disc can't be built now, in the words the report shows.
    func plannedBurnDisc(for ticket: PoolBurnTicket?) -> Result<PlannedBurnDisc, BurnInputError> {
        let isAudio = activeBurnSupport == .audioCD
        let discsNeeded = activeSpannedDiscLabels().count
        guard let ticket, ticket.totalSpannedDiscs > 1 else {
            if discsNeeded > 1 {
                return .failure(BurnInputError(message: "This needs \(discsNeeded) discs. Each burner card burns the disc the waiting pool gives it; set the copies again to deal the set once more. Nothing was written."))
            }
            return .success(planned(number: 1, total: 1, files: stagedFiles, volumeLabel: discVolumeTitle,
                                    audioProject: isAudio ? audioController.project : nil))
        }
        return plannedDisc(
            number: ticket.spannedDiscNumber, of: ticket.totalSpannedDiscs, volumeLabel: ticket.volumeLabel,
            changed: "The disc set changed after the waiting pool was dealt. Check the discs in the pool, then burn again. Nothing was written.")
    }

    /// Disc `number` of a split deck that had `total` discs when the job started: that disc's
    /// files, or for an Audio CD its tracks and album details, under `volumeLabel`. Burner cards
    /// and Disc Image File cards both build each disc from this. `changed` is what the report
    /// says when the plan no longer has `total` discs.
    func plannedDisc(number: Int, of total: Int, volumeLabel: String,
                     changed: String) -> Result<PlannedBurnDisc, BurnInputError> {
        if activeBurnSupport == .audioCD {
            if activeFormatSpec().formatID == .cdExtra {
                return .failure(BurnInputError(message: "A CD-Extra keeps its data on one disc, so it must fit one CD. Remove tracks or data, then try again. Nothing was written."))
            }
            let plan = audioController.project.discPlan()
            guard plan.isBurnable else {
                return .failure(BurnInputError(message: "Some tracks are still being measured, or a track is longer than a CD. Wait for every length, then try again. Nothing was written."))
            }
            guard plan.discs.count == total,
                  let disc = audioController.project.project(forDisc: number) else { return .failure(BurnInputError(message: changed)) }
            return .success(planned(number: number, total: plan.discs.count, files: [],
                                    volumeLabel: volumeLabel, audioProject: disc))
        }
        let plan = dataDiscPlan(forFormatID: activeFormatSpec().id)
        guard plan.isBurnable else {
            return .failure(BurnInputError(message: "Some sizes are still being measured, or an item is larger than one disc. Wait for the sizes, or move that item to a larger disc, then try again. Nothing was written."))
        }
        guard plan.discs.count == total,
              let disc = plan.discs.first(where: { $0.number == number }) else { return .failure(BurnInputError(message: changed)) }
        return .success(planned(number: number, total: plan.discs.count, files: disc.items,
                                volumeLabel: volumeLabel, audioProject: nil))
    }
}
