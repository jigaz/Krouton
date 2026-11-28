import Foundation

// MARK: - Burn Preflight
//
// Pure decision logic for the physical burn path. Nothing here touches
// DiscRecording, so it is covered by ordinary unit tests without a drive.

/// What to do with the disc that is in the tray when a burn is requested.
public enum BurnMediaDecision: Equatable, Sendable {
    /// Start the burn. `overwriteExistingData` is passed to DiscRecording as-is.
    case proceed(overwriteExistingData: Bool)
    /// The disc holds data that the burn would erase, and nobody approved that.
    case refuseWouldDestroyData
    /// The disc is closed write-once media.
    case refuseNotWritable
}

/// Decides whether a burn may use the disc in the tray.
public enum BurnMediaPolicy {
    /// Blank discs and open write-once discs proceed; rewritable discs with data proceed only
    /// when `allowOverwrite`; closed write-once discs are refused.
    ///
    /// - Parameter allowOverwrite: true only when a person started this burn with
    ///   this disc in the drive. Unattended continuations (auto-load batches) pass false.
    public static func evaluate(
        isBlank: Bool,
        isErasable: Bool,
        isOverwritable: Bool,
        isAppendable: Bool,
        allowOverwrite: Bool
    ) -> BurnMediaDecision {
        if isBlank {
            return .proceed(overwriteExistingData: false)
        }
        if isErasable || isOverwritable {
            return allowOverwrite ? .proceed(overwriteExistingData: true) : .refuseWouldDestroyData
        }
        if isAppendable {
            // Adding a session to open write-once media leaves the earlier sessions intact.
            return .proceed(overwriteExistingData: false)
        }
        return .refuseNotWritable
    }
}
