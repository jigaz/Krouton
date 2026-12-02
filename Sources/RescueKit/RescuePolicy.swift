import Foundation

// MARK: - Sector Rescue Decisions

/// What `RescuePolicy.evaluateSectorRescue` decides for one sector.
public enum SectorRescueAction: String, Codable, Sendable, Equatable {
    case readCleanFullSpeed    = "CLEAN_BURST"
    case downshiftRetry2xCLV   = "DOWNSHIFT_2X_RETRY"
    case substituteZeroSector  = "ZERO_PAD_SUBSTITUTE"
}

/// One sector's rescue decision: what to do, at what speed, and where to read next.
public struct SectorRescueDecision: Sendable, Equatable {
    /// The sector the decision is for.
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    public let lba: Int64
    /// What to do with it.
    public let action: SectorRescueAction
    /// The read speed to use, as a multiple of 1x.
    public let recommendedSpindleSpeedX: Int
    /// The next sector to read.
    public let nextCursorLBA: Int64
    /// Bytes of zeros to write in place of the sector; 0 unless it is substituted.
    public let replacementSectorBytes: Int

    public init(
        lba: Int64,
        action: SectorRescueAction,
        recommendedSpindleSpeedX: Int,
        nextCursorLBA: Int64,
        replacementSectorBytes: Int
    ) {
        self.lba = lba
        self.action = action
        self.recommendedSpindleSpeedX = recommendedSpindleSpeedX
        self.nextCursorLBA = nextCursorLBA
        self.replacementSectorBytes = replacementSectorBytes
    }
}

public enum RescuePolicy {
    /// Decides what to do with a sector from its C2 error count and the retries so far: read on at
    /// full speed, retry at 2x, or give up and substitute zeros. Only krouton-verify calls it
    /// today.
    public static func evaluateSectorRescue(
        lba: Int64,
        c2ErrorCount: Int,
        retryAttempt: Int,
        maxRetries: Int = 5,
        normalSpeedX: Int = 16,
        sectorSizeBytes: Int = 2048,
        fastSkipStepLBA: Int64 = 16
    ) -> SectorRescueDecision {
        if c2ErrorCount <= 0 {
            return SectorRescueDecision(
                lba: lba,
                action: .readCleanFullSpeed,
                recommendedSpindleSpeedX: normalSpeedX,
                nextCursorLBA: lba + 1,
                replacementSectorBytes: 0
            )
        }

        if retryAttempt < maxRetries {
            return SectorRescueDecision(
                lba: lba,
                action: .downshiftRetry2xCLV,
                recommendedSpindleSpeedX: 2,
                nextCursorLBA: lba, // stay on current LBA for low-speed CLV re-read
                replacementSectorBytes: 0
            )
        }

        // Out of retries: substitute zeros so every later sector keeps its offset, and skip ahead.
        let step = max(1, fastSkipStepLBA)
        return SectorRescueDecision(
            lba: lba,
            action: .substituteZeroSector,
            recommendedSpindleSpeedX: 2,
            nextCursorLBA: lba + step,
            replacementSectorBytes: sectorSizeBytes
        )
    }
}
