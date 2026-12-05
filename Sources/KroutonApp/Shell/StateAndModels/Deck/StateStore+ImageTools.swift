import DriveKit
import Foundation
import ImageKit
import OpticalCore

// MARK: - StateStore — Converting and Mounting Staged Images

/// The image tools of the file list and the Disc Image Inspector. Each holds the drive controller while
/// it runs, so Abort stops it part-way (SIGTERM, then SIGKILL) and the partial file is deleted.
@MainActor
extension StateStore {
    /// Converts a staged image: .dmg ⇄ .iso/.cdr with `hdiutil convert`, .bin/.cue ⇄ .iso with
    /// Krouton's sector converter. Both hold the drives, so Abort stops them part-way and the
    /// partial file is deleted. The converted file is read off the main actor.
    func convertStagedBinOrIso(id: UUID) {
        guard let idx = stagedFiles.firstIndex(where: { $0.id == id }) else { return }
        let entry = stagedFiles[idx]
        let lower = entry.name.lowercased()
        let driveController = WindowRouter.shared.driveController
        Task { @MainActor in
            if lower.hasSuffix(".dmg") || lower.hasSuffix(".cdr") {
                let outExt = lower.hasSuffix(".dmg") ? "iso" : "dmg"
                let source = entry.url
                let outURL = entry.url.deletingPathExtension().appendingPathExtension(outExt)
                let result = await driveController.runStoppableDriveWork("Converting \(entry.name)...") { cancellation in
                    try DiscImageInspector.convertDiskImageWithHdiutil(sourceURL: source, outputURL: outURL, cancellation: cancellation)
                }
                switch result {
                case .success:
                    let converted = await Self.inspectedOffMain(outURL)
                    if let currentIdx = stagedFiles.firstIndex(where: { $0.id == id }) {
                        stagedFiles[currentIdx] = converted
                        announceForVoiceOver("Converted to \(outURL.lastPathComponent)")
                    }
                case .failure(is CancellationError):
                    rejectedDropNotice = "Stopped converting \(entry.name). The partial image was deleted."
                case .failure(let error):
                    rejectedDropNotice = error.localizedDescription
                }
                return
            }
            let (outputURL, report) = await driveController.convertBinAndIsoSectorImage(sourceURL: entry.url)
            guard report.isSuccess, let outURL = outputURL,
                  let converted = await Self.inspectedOffMain(existing: [outURL]).first else {
                rejectedDropNotice = report.summary
                return
            }
            if let currentIdx = stagedFiles.firstIndex(where: { $0.id == id }) {
                stagedFiles[currentIdx] = converted
                announceForVoiceOver(report.title)
            }
        }
    }

    /// Mounts a disc image in Finder with `hdiutil attach`, off the main actor. It holds the drives
    /// while hdiutil runs (an image's checksums can take minutes to check), so Abort stops it.
    /// - Returns: the line the Disc Image Inspector shows.
    func mountImageInFinder(_ url: URL) async -> String {
        let result = await WindowRouter.shared.driveController.runStoppableDriveWork("Mounting \(url.lastPathComponent)...") { cancellation in
            try DiscImageInspector.mountDiskImageInFinder(url: url, cancellation: cancellation)
        }
        switch result {
        case .success(let volume): return "Mounted: \(volume)"
        case .failure(is CancellationError): return "Stopped mounting \(url.lastPathComponent)."
        case .failure(let error): return error.localizedDescription
        }
    }
}
