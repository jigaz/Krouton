import Foundation
import RescueKit

// MARK: - VerifyHarness — Suite 16: Rescue Policy and Disc Grading

extension VerifyHarness {
    mutating func runVerifyRescuePolicySuite() {
        self.runSuite("16. RescueKit Optical Bad-Sector Rescue Copy Engine & Archival Disc Quality Grading") { h in
            // Optical Rescue 3-stage state machine (Clean -> 2x CLV Downshift -> Zero-Pad Substitute)
            let clean = RescuePolicy.evaluateSectorRescue(lba: 1000, c2ErrorCount: 0, retryAttempt: 0)
            h.check(clean.action == .readCleanFullSpeed && clean.nextCursorLBA == 1001, "Clean sector advances LBA by 1 at full speed")

            let retry = RescuePolicy.evaluateSectorRescue(lba: 1000, c2ErrorCount: 4, retryAttempt: 2, maxRetries: 5)
            h.check(retry.action == .downshiftRetry2xCLV && retry.recommendedSpindleSpeedX == 2 && retry.nextCursorLBA == 1000,
                    "Damaged sector under retry threshold downshifts to 2x CLV and re-reads same LBA")

            let exhausted = RescuePolicy.evaluateSectorRescue(
                lba: 1000,
                c2ErrorCount: 12,
                retryAttempt: 5,
                maxRetries: 5,
                sectorSizeBytes: 2048,
                fastSkipStepLBA: 16
            )
            h.check(exhausted.action == .substituteZeroSector && exhausted.replacementSectorBytes == 2048 && exhausted.nextCursorLBA == 1016,
                    "Exhausted sector substitutes 2048B zero-pad and fast-skips 16 LBA sectors")
        }
    }
}
