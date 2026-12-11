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
            summary: "The burn of '\(context.volumeLabel)' on \(context.driveName) was stopped before it finished.",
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
        // A burn with a track whose source couldn't be read is never reported as good, and
        // its report names the track instead of DiscRecording's generic error.
        let unreadable = unreadableSourceReport(context)
        return BurnSessionReport(
            isSuccess: isSuccess && unreadable == nil,
            title: unreadable?.title ?? title,
            summary: unreadable?.summary ?? summary,
            driveModel: context.driveName,
            firmwareRevision: context.firmware,
            mediaFormattedName: context.mediaType,
            subject: context.volumeLabel,
            sectorsWritten: sectors,
            bytesWritten: bytes,
            averageSpeedText: averageSpeedX > 0 ? String(format: "%.1fx (%.0f KB/s)", averageSpeedX, averageSpeedX * context.speedDivisor) : "—",
            peakSpeedText: peakSpeedX > 0 ? String(format: "%.1fx (%.0f KB/s)", peakSpeedX, peakSpeedX * context.speedDivisor) : "—",
            elapsedDurationText: String(format: "%02d:%02d", elapsed / 60, elapsed % 60),
            diagnosticAdvice: unreadable?.advice ?? advice
        )
    }

    /// The report's text when a track producer of the active burn could not read its source.
    private func unreadableSourceReport(_ context: BurnJobContext) -> (title: String, summary: String, advice: String)? {
        guard let source = activeBurnSession?.audioProducers
            .compactMap({ $0 as? any TrackSourceReporting })
            .first(where: { $0.sourceReadFailed })?.sourceName else { return nil }
        let advice: String
        if context.simulationMode {
            advice = "Nothing was written to the disc: this was a simulation. Check that the source files are still there and readable, then try again."
        } else if context.isErasable {
            advice = "The disc was partly written. Erase it, check that the source files are still there and readable, then burn again."
        } else {
            advice = "The disc was partly written; a CD-R that stopped mid-burn can't be reused. Check that the source files are still there and readable, then burn again on a new disc."
        }
        return (
            title: "Source Could Not Be Read",
            summary: "Krouton couldn't read the source for \u{201C}\(source)\u{201D}, so it stopped the burn on \(context.driveName) rather than write anything else in its place.",
            advice: advice
        )
    }
}
