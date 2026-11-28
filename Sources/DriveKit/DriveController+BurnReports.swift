@preconcurrency import DiscRecording
import Foundation
import OpticalCore

// MARK: - Burn Reports

@MainActor
extension DriveController {
    func abortedReport(for session: ActiveBurnSession, driveConfirmed: Bool) -> BurnSessionReport {
        let context = session.context
        let reachedDisc = session.burn != nil && !context.simulationMode
        activeJobPhase = "Operation Aborted by User"
        let advice: String
        if !driveConfirmed {
            advice = "\(context.driveName) did not confirm the abort within \(Int(Self.burnAbortGraceSeconds)) seconds. Power-cycle the drive before using it again."
        } else if reachedDisc {
            advice = context.isErasable
                ? "The disc was partly written. Erase it before reusing it."
                : "The disc was partly written. Write-once media that was interrupted is usually not reusable."
        } else {
            advice = "Nothing was written to the disc."
        }
        return makeBurnReport(
            context,
            isSuccess: false,
            title: "Burn Aborted",
            summary: "The burn of '\(context.volumeTitle)' on \(context.driveName) was stopped before it finished.",
            sectors: reachedDisc ? currentSectorLBA : 0,
            bytes: reachedDisc ? currentSectorLBA * 2048 : 0,
            advice: advice
        )
    }

    func makeBurnReport(
        _ context: BurnJobContext,
        isSuccess: Bool,
        title: String,
        summary: String,
        sectors: Int64,
        bytes: Int64,
        advice: String
    ) -> BurnSessionReport {
        let elapsed = max(0, Int(Date().timeIntervalSince(jobStartTime)))
        return BurnSessionReport(
            isSuccess: isSuccess,
            title: title,
            summary: summary,
            driveModel: context.driveName,
            firmwareRevision: context.firmware,
            mediaFormattedName: context.mediaType,
            volumeName: context.volumeTitle,
            sectorsWrittenLBA: sectors,
            bytesWritten: bytes,
            averageSpeedText: averageSpeedX > 0 ? String(format: "%.1fx (%.0f KB/s)", averageSpeedX, averageSpeedX * context.speedDivisor) : "—",
            peakSpeedText: peakSpeedX > 0 ? String(format: "%.1fx (%.0f KB/s)", peakSpeedX, peakSpeedX * context.speedDivisor) : "—",
            elapsedDurationText: String(format: "%02d:%02d", elapsed / 60, elapsed % 60),
            diagnosticAdvice: advice
        )
    }
}
