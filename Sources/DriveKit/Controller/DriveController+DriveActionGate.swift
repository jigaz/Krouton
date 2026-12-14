import Foundation

// MARK: - Erase and Eject: One Gate
//
// Erase and Eject can spoil a disc, so the drive controller decides them in one place,
// `driveActionRefusal(for:)`, and `eraseRewritableDisc` and `ejectDrive` ask it before they touch
// a drive. Every control that offers them asks the same function for its enabled state, so an
// enabled control is one the drive controller will carry out. Neither ever falls back to "the
// selected drive" or "the first drive": they act on the drive they are given, or not at all.
//
// Work that doesn't run through the drive controller tells it which drives it holds: a
// multi-disc set (BurnKit's scheduler, started by the app) and a disc rescue register their
// drives with `holdDrives(_:for:)` and give them back with `releaseDrives(_:)`. DriveKit can't
// see BurnKit (BurnKit depends on DriveKit), so the information comes this way.

/// Why the drive controller won't erase or eject a drive now.
public enum DriveActionRefusal: Equatable, Sendable {
    /// No drive was given: a burner card whose drive is away has none.
    case noDriveNamed
    /// The drive given isn't connected.
    case driveNotConnected
    /// The drive controller is burning, erasing, preparing a burn, ripping or converting an image.
    case driveControllerBusy
    /// A multi-disc set holds the drive.
    case heldByMultiDiscSet
    /// A disc rescue or sector copy is reading from the drive.
    case heldByRescue

    /// One short sentence saying why, for reports and the status line.
    public var summary: String {
        switch self {
        case .noDriveNamed: "No drive is connected for this."
        case .driveNotConnected: "That drive isn't connected."
        case .driveControllerBusy: "A burn, erase, rip or disc preparation is running."
        case .heldByMultiDiscSet: "A multi-disc set is using this drive."
        case .heldByRescue: "A disc rescue is reading from this drive."
        }
    }
}

/// What holds drives outside the drive controller's own work (`holdDrives(_:for:)`).
public enum DriveHoldReason: Equatable, Sendable {
    /// A multi-disc set, from the moment it claims the burners until it ends.
    case multiDiscSet
    /// A disc rescue or sector copy reading the disc.
    case rescue
}

/// One hold: the drives it covers (nil for every drive) and why.
struct DriveHold: Equatable, Sendable {
    var driveIDs: Set<String>?
    var reason: DriveHoldReason

    func covers(_ driveID: String) -> Bool {
        driveIDs?.contains(driveID) ?? true
    }
}

@MainActor
extension DriveController {
    // MARK: - Holds

    /// Marks `driveIDs` (nil: every drive) as in use by work that doesn't run through the drive
    /// controller, until `releaseDrives(_:)` is called with the returned token. Erase and Eject are
    /// refused on them meanwhile.
    public func holdDrives(_ driveIDs: Set<String>?, for reason: DriveHoldReason) -> UUID {
        let token = UUID()
        driveHolds[token] = DriveHold(driveIDs: driveIDs, reason: reason)
        return token
    }

    /// Ends the hold `holdDrives(_:for:)` returned `token` for. Releasing it twice does nothing.
    public func releaseDrives(_ token: UUID) {
        driveHolds[token] = nil
    }

    // MARK: - The Gate

    /// Why `driveID` can't be erased or ejected now, or nil when it can. Controls that offer
    /// Erase or Eject use this for their enabled state; `eraseRewritableDisc` and `ejectDrive`
    /// refuse with it.
    public func driveActionRefusal(for driveID: String?) -> DriveActionRefusal? {
        Self.driveActionRefusal(driveID: driveID, connectedDriveIDs: availableDrives.map(\.id),
                                driveControllerIsBusy: isBusy, holds: Array(driveHolds.values))
    }

    /// The decision itself, without hardware: the drive given, the drives connected, whether the
    /// drive controller is running a job (it runs one at a time, on any drive), and what else
    /// holds drives.
    nonisolated static func driveActionRefusal(
        driveID: String?, connectedDriveIDs: [String], driveControllerIsBusy: Bool, holds: [DriveHold]
    ) -> DriveActionRefusal? {
        guard let driveID, !driveID.isEmpty else { return .noDriveNamed }
        guard connectedDriveIDs.contains(driveID) else { return .driveNotConnected }
        if driveControllerIsBusy { return .driveControllerBusy }
        if holds.contains(where: { $0.reason == .multiDiscSet && $0.covers(driveID) }) { return .heldByMultiDiscSet }
        if holds.contains(where: { $0.reason == .rescue && $0.covers(driveID) }) { return .heldByRescue }
        return nil
    }
}
