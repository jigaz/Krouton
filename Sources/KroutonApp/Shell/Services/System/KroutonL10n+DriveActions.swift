import DriveKit
import Foundation

// MARK: - Why Erase or Eject Is Refused

extension KroutonL10n {
    /// The drive controller's reason for refusing an erase or an eject, in one short sentence.
    static func text(for refusal: DriveActionRefusal) -> String {
        switch refusal {
        case .noDriveNamed: KroutonL10n.tr("No drive is connected for this.")
        case .driveNotConnected: KroutonL10n.tr("That drive isn't connected.")
        case .driveControllerBusy: KroutonL10n.tr("A burn, erase, rip or disc preparation is running.")
        case .heldByMultiDiscSet: KroutonL10n.tr("A multi-disc set is using this drive.")
        case .heldByRescue: KroutonL10n.tr("A disc rescue is reading from this drive.")
        }
    }
}
