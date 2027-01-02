import DriveKit
import Foundation
import OpticalCore

// MARK: - StateStore — A Disc Image File Card in Copy

@MainActor
extension StateStore {
    /// A Disc Image File card under Duplicate Disc or Rescue: the same sector copy as Duplicate
    /// Disc in the workspace (`RescueController`, the rescue engine), into the card's path as an
    /// .iso with its .iso.map beside it. The drive controller shows it as busy, and Abort stops the copy
    /// after the current read; starting the card again with the same path and disc carries on.
    /// Another disc gets a name of its own, which the report gives.
    func copyDiscSectors(for target: DestinationCard, driveController: DriveController, drive: OpticalDriveInfo?) async {
        guard !rescue.isRunning else {
            driveController.completionReport = refusalReport(
                "A rescue or copy is already reading a disc. Wait for it to finish, then run the card again. Nothing was written.",
                title: "The Drive Is Busy")
            return
        }
        let destination = Self.sectorCopyDestination(path: target.hardwareOrPath, fallbackName: discVolumeTitle)
        rescue.outputFolder = destination.folder
        rescue.imageName = destination.name
        // Rescue keeps the passes chosen in its workspace; Duplicate Disc reads once, as there.
        if selectedCopyTaskID != .rescueDisc { rescue.retryPasses = 1 }
        let abortCount = driveController.beginDriveWork("Copying every sector of the disc...")
        let stopOnAbort = driveController.addAbortHandler { [weak self] in self?.rescue.stop() }
        let run = rescue.start(driveID: drive?.id, driveController: driveController)
        await run?.value
        driveController.removeAbortHandler(stopOnAbort)
        driveController.endDriveWork(since: abortCount)
        let copied = rescue.lastRunCopiedEverySector
        driveController.completionReport = refusalReport(
            rescue.status,
            title: copied ? "Disc Copied" : "The Copy Didn't Finish",
            ok: copied)
        if copied, let image = rescue.savedImageURL { OSDesktopBridge.revealInFinder(url: image) }
    }

    /// Where a card's sector copy goes: the folder and the image's name without ".iso", which
    /// `RescueController` adds. An empty path saves on the Desktop under the disc's title.
    nonisolated static func sectorCopyDestination(path: String, fallbackName: String) -> (folder: URL, name: String) {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        let title = fallbackName.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = (title.isEmpty ? "Copied Disc" : title).replacingOccurrences(of: "/", with: "-")
        guard !trimmed.isEmpty else {
            return (URL(fileURLWithPath: ("~/Desktop" as NSString).expandingTildeInPath, isDirectory: true), fallback)
        }
        let file = URL(fileURLWithPath: (trimmed as NSString).expandingTildeInPath)
        let name = file.deletingPathExtension().lastPathComponent
        return (file.deletingLastPathComponent(), name.isEmpty ? fallback : name)
    }
}
