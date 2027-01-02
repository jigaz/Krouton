import DriveKit
import Foundation
import OpticalCore

// MARK: - Pending Rewritable Disc Erase

/// Which window shows the erase confirmation dialog.
enum EraseConfirmationHost: Equatable, Sendable {
    case mainWindow
    case settingsWindow
}

/// One pending Quick Erase or Full Erase request waiting for confirmation.
struct PendingEraseRequest: Equatable, Sendable {
    let driveID: String
    let driveName: String
    let mediaDescription: String
    let fullErase: Bool
    let host: EraseConfirmationHost

    var title: String {
        fullErase
            ? KroutonL10n.tr("Full Erase Rewritable Disc?")
            : KroutonL10n.tr("Quick Erase Rewritable Disc?")
    }

    var confirmButtonTitle: String {
        fullErase ? KroutonL10n.tr("Full Erase") : KroutonL10n.tr("Quick Erase")
    }

    var message: String {
        String(
            format: KroutonL10n.tr(
                "Everything on the %@ in %@ will be erased. Once an erase starts, it cannot be stopped."
            ),
            mediaDescription,
            driveName
        )
    }
}

@MainActor
extension StateStore {
    /// Stages a Quick Erase or Full Erase request for confirmation instead of starting immediately.
    func requestErase(
        driveID: String?,
        fullErase: Bool,
        host: EraseConfirmationHost,
        driveController: DriveController
    ) {
        guard let driveID, !driveID.isEmpty,
              driveController.driveActionRefusal(for: driveID) == nil else { return }
        let drive = driveController.availableDrives.first { $0.id == driveID }
        let driveName = drive?.displayName ?? KroutonL10n.tr("Optical Drive")
        let mediaDescription: String
        if let drive, drive.isMediaPresent, !drive.mediaType.isEmpty {
            mediaDescription = drive.mediaType
        } else {
            mediaDescription = KroutonL10n.tr("rewritable disc")
        }
        pendingErase = PendingEraseRequest(
            driveID: driveID,
            driveName: driveName,
            mediaDescription: mediaDescription,
            fullErase: fullErase,
            host: host
        )
    }

    /// Dismisses the pending erase dialog without touching the disc.
    func cancelPendingErase() {
        pendingErase = nil
    }

    /// Re-checks `driveActionRefusal` and, if still allowed, starts the confirmed erase.
    /// This is the single place in KroutonApp that calls `DriveController.eraseRewritableDisc`.
    @discardableResult
    func confirmPendingErase(
        driveController: DriveController,
        perform: ((String, Bool) -> Void)? = nil
    ) -> Bool {
        guard let request = pendingErase else { return false }
        pendingErase = nil
        if let refusal = driveController.driveActionRefusal(for: request.driveID) {
            driveController.completionReport = refusalReport(refusal.summary, title: "Disc Not Erased")
            return false
        }
        if let perform {
            perform(request.driveID, request.fullErase)
        } else {
            driveController.eraseRewritableDisc(driveID: request.driveID, fullErase: request.fullErase) { _ in }
        }
        return true
    }
}
