import DriveKit
import Foundation
import OpticalCore

// MARK: - Audio CD Against the Blank in the Drive

extension StateStore {
    /// Says so before an audio CD that can't fit on the blank in the drive, as the drive reports
    /// it. The plan only knows the disc size picked in the workspace; a 74-minute blank in the
    /// drive holds less. Nothing is said when the drive hasn't reported its free space: the
    /// plan's disc size is all there is then. A CD-Extra has its own check (`cdExtraTooBigMessage`).
    func audioDiscTooBigMessage(_ disc: AudioBurnDisc, driveID: String,
                                driveController: DriveController) -> String? {
        let drive = driveController.availableDrives.first { $0.id == driveID } ?? driveController.selectedDrive
        guard let drive, drive.isMediaPresent, drive.isMediaBlank, drive.freeSectors > 0,
              let over = RedBookRoom.overflowFrames(programFrames: disc.totalFrames, freeBlocks: drive.freeSectors)
        else { return nil }
        let seconds = (over + 74) / 75
        return String(format: KroutonL10n.tr("The audio runs %lld seconds longer than the %@ in the drive holds. Insert a larger blank or take off a track. Nothing was written."),
                      seconds, drive.mediaType)
    }
}
