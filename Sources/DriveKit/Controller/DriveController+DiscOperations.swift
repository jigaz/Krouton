import AVFoundation
import Combine
import CryptoKit
@preconcurrency import DiscRecording
import Foundation
import IOKit
import IOKit.storage
import ImageKit
import OpticalCore
import SwiftUI

// MARK: - DriveController Phase Scope Sweep, Eject, Erase & Disc Image Authoring

@MainActor
extension DriveController {
    public func telemetryForDrive(_ driveID: String) -> DrivePhaseScopeTelemetry? {
        if let existing = driveTelemetry[driveID] {
            return existing
        }
        return nil
    }

    public func setFloatingScopeOpen(for driveID: String, isOpen: Bool, keepInlineVisible: Bool = true) {
        if var tel = driveTelemetry[driveID] {
            tel.isFloatingWindowOpen = isOpen
            if !isOpen && keepInlineVisible {
                tel.isManuallyPinnedInline = true
            }
            driveTelemetry[driveID] = tel
        } else {
            let name = driveForID(driveID)?.displayName ?? "Optical Drive"
            driveTelemetry[driveID] = DrivePhaseScopeTelemetry(id: driveID, driveName: name, isManuallyPinnedInline: !isOpen && keepInlineVisible, isFloatingWindowOpen: isOpen)
        }
    }

    public func setManualInlinePin(for driveID: String, isPinned: Bool) {
        if var tel = driveTelemetry[driveID] {
            tel.isManuallyPinnedInline = isPinned
            driveTelemetry[driveID] = tel
        } else {
            let name = driveForID(driveID)?.displayName ?? "Optical Drive"
            driveTelemetry[driveID] = DrivePhaseScopeTelemetry(id: driveID, driveName: name, isManuallyPinnedInline: isPinned)
        }
    }

    /// Snapshots the drive's current DiscRecording state without fabricating speed, RPM, or buffer curves.
    public func runPhaseScopeTestSweep(for driveID: String, keepPinnedAfterSweep: Bool = true) {
        refreshDrives()
        let resolved = driveForID(driveID)
        let targetID = resolved?.id ?? driveID
        guard !targetID.isEmpty else { return }
        let driveName = resolved?.displayName ?? "Optical Drive"

        perDriveTimers[targetID]?.invalidate()
        perDriveTimers.removeValue(forKey: targetID)

        let isFloated = driveTelemetry[targetID]?.isFloatingWindowOpen ?? false
        let isPinned = keepPinnedAfterSweep || (driveTelemetry[targetID]?.isManuallyPinnedInline ?? false)
        let mediaType = resolved?.mediaType ?? "None"
        let totalSectors: Int64 = max(0, resolved?.freeSectors ?? 0)
        let laserStr = mediaType.contains("BD") ? "405 nm Violet" : (mediaType.contains("DVD") ? "650 nm Red" : (mediaType.contains("CD") ? "780 nm IR" : "—"))

        driveTelemetry[targetID] = DrivePhaseScopeTelemetry(
            id: targetID,
            driveName: driveName,
            isActive: false,
            isManuallyPinnedInline: isPinned,
            isFloatingWindowOpen: isFloated,
            phaseTitle: "Idle (Hardware Ready)",
            progressFraction: 0.0,
            currentSpeedX: 0.0,
            currentSpeedKBs: 0.0,
            peakSpeedX: 0.0,
            averageSpeedX: 0.0,
            targetSpeedX: nil,
            currentSpindleRPM: 0,
            currentSectorLBA: 0,
            totalSectors: totalSectors,
            bufferFillPercent: 0.0,
            laserWavelengthText: laserStr,
            writeStrategyText: "—",
            elapsedSeconds: 0,
            samples: []
        )
    }

    public func driveForID(_ id: String) -> OpticalDriveInfo? {
        if let match = availableDrives.first(where: { $0.id == id }) {
            return match
        }
        return selectedDrive ?? availableDrives.first
    }

    /// Every connected drive paired with its identifier. Two identical drives get distinct identifiers.
    static func identifiedDevices() -> [(device: DRDevice, id: String)] {
        guard let devices = DRDevice.devices() as? [DRDevice], !devices.isEmpty else { return [] }
        var baseIDs: [String] = []
        var registryPaths: [String] = []
        for dev in devices {
            let info = dev.info() as? [String: Any] ?? [:]
            baseIDs.append(DriveIdentity.baseID(
                vendor: (info[DRDeviceVendorNameKey] as? String ?? "").trimmingCharacters(in: .whitespaces),
                product: (info[DRDeviceProductNameKey] as? String ?? "Optical Drive").trimmingCharacters(in: .whitespaces),
                firmware: (info[DRDeviceFirmwareRevisionKey] as? String ?? "—").trimmingCharacters(in: .whitespaces)
            ))
            registryPaths.append(info[DRDeviceIORegistryEntryPathKey] as? String ?? "")
        }
        let ids = DriveIdentity.uniqueIDs(baseIDs: baseIDs, registryPaths: registryPaths)
        return zip(devices, ids).map { (device: $0, id: $1) }
    }

    /// With no identifier: the selected drive, else the first one. With an identifier: that
    /// drive or nil. It never substitutes a different drive for one that has gone away.
    func resolveDRDevice(id: String? = nil) -> DRDevice? {
        let identified = Self.identifiedDevices()
        guard let targetID = id, !targetID.isEmpty else {
            if let selectedID = selectedDrive?.id, let match = identified.first(where: { $0.id == selectedID }) {
                return match.device
            }
            return identified.first?.device
        }
        return identified.first { $0.id == targetID }?.device
    }

    /// Ejects the disc in drive `id`, or opens its tray. Refused, with the reason returned and
    /// shown in the status line, when `driveActionRefusal(for:)` gives one: an empty or unknown
    /// id, or a drive that is in use. It never ejects another drive instead.
    @discardableResult
    public func ejectDrive(id: String?) -> DriveActionRefusal? {
        if let refusal = driveActionRefusal(for: id) {
            hardwareStatusLog = "Eject refused: \(refusal.summary)"
            return refusal
        }
        sendEject(toDrive: id ?? "")
        return nil
    }

    /// Ejects drive `id` without asking the gate: for the drive controller's own work, such as
    /// Auto-Load ejecting the copy it has just finished.
    func sendEject(toDrive id: String) {
        guard !id.isEmpty, let targetDevice = resolveDRDevice(id: id) else {
            hardwareStatusLog = "Eject failed: No physical drive connected."
            return
        }
        let targetInfo = availableDrives.first { $0.id == id }
        let didEject = targetDevice.ejectMedia()
        if !didEject {
            _ = targetDevice.openTray()
        }
        hardwareStatusLog = "Sent Eject command to \(targetInfo?.displayName ?? "Optical Drive")"
        refreshDrives()
    }

    /// The "Disc Image File" destination: stages the deck and runs `hdiutil` — `makehybrid`
    /// (HFS+ + ISO + Joliet + UDF) for .iso/.cdr paths, `create` (an HFS+ .dmg) for anything else.
    ///
    /// NOTE(status, 2026-11): format-agnostic. Formats with their own image are handled before
    /// this: audio CDs become .cue/.bin (`AudioDiscRenderer.writeBinCue`) and Blu-ray
    /// video a UDF 2.50 image (`UDFImageWriter`); `burnRefusal(for:)` stops the rest.
    ///
    /// `outputPathString` is where the image is written, and `shownPath` what progress and the
    /// report call it: a card's image is written in a staging folder first.
    public func createDiscImageFile(
        stagedFiles: [StagedFileEntry],
        volumeLabel: String,
        outputPathString: String,
        shownPath: String,
        compressImage: Bool
    ) async -> BurnSessionReport {
        // A folder, or a path with no file name, is refused before any work: nothing is staged,
        // written or removed.
        let ext = (outputPathString as NSString).pathExtension
        if let refusal = OutputFileReplacement.refusal(forOutputPath: outputPathString,
                                                       defaultExtension: ext.isEmpty ? "iso" : ext) {
            return imagePathRefusedReport(volumeLabel: volumeLabel, refusal: refusal)
        }
        // The drive controller stays busy until hdiutil ends; Abort stops it (SIGTERM, then SIGKILL).
        holdDriveWork()
        let cancellation = ImageBuildCancellation()
        let abortToken = addAbortHandler { cancellation.cancel() }
        defer { removeAbortHandler(abortToken) }
        jobStartTime = Date()
        activeJobPhase = "Staging Hybrid Volume Tree..."
        activeJobProgress = 0.15
        activeJobDetail = "Preparing \(stagedFiles.count) items for \(volumeLabel)"

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("KroutonStage_\(UUID().uuidString)")
        let totalBytes = stagedFiles.reduce(0) { $0 + $1.byteSize }
        let totalSectors = stagedFiles.reduce(0) { $0 + $1.dataSectorCount }
        // hdiutil writes beside the final name; the image is moved into place only once it is
        // complete, so a failed or stopped build leaves an earlier image at that path as it was.
        var replacement: OutputFileReplacement?

        do {
            // Copy off the main actor; duplicate names and missing files come back as a message.
            let items = stagedFiles.map { BurnStageItem(source: $0.url, name: $0.name) }
            if let stagingError = await BurnFolderStager.stage(items, into: tempRoot) {
                throw DiscImageError.staging(stagingError)
            }
            activeJobProgress = 0.5

            let expandedPath = NSString(string: outputPathString).expandingTildeInPath
            let isISO = expandedPath.lowercased().hasSuffix(".iso") || expandedPath.lowercased().hasSuffix(".cdr")
            let finalURL = URL(fileURLWithPath: expandedPath)
            let output = try OutputFileReplacement.begin(replacing: [finalURL])
            replacement = output

            activeJobPhase = isISO ? "Mastering Hybrid UDF / ISO9660 Image..." : "Mastering macOS Disk Image (.dmg)..."
            activeJobProgress = 0.65
            activeJobDetail = shownPath

            let args = DiscImageArguments.make(
                outputPath: output.stagedURL(for: finalURL).path, sourcePath: tempRoot.path, volumeLabel: volumeLabel,
                compress: compressImage
            )

            let status: Int32
            do {
                status = try await ImageToolProcess.runInBackground(
                    executableURL: URL(fileURLWithPath: "/usr/bin/hdiutil"), arguments: args, cancellation: cancellation)
            } catch is CancellationError {
                // Abort: hdiutil was stopped (or never started); only what it wrote is removed.
                output.discard()
                Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: tempRoot) }
                releaseDriveWork()
                return imageAbortedReport(volumeLabel: volumeLabel, outputPath: shownPath)
            }

            Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: tempRoot) }
            let secs = max(1, Int(Date().timeIntervalSince(jobStartTime)))

            if status == 0 {
                // hdiutil may have added .cdr or .dmg to the name: every file it wrote moves.
                try output.commit()
                activeJobProgress = 1.0
                activeJobPhase = "Disc Image Created Successfully"
                activeJobDetail = shownPath
                releaseDriveWork()
                /* Acoustic cue handled by KroutonApp UI layer */
                let report = BurnSessionReport(
                    isSuccess: true,
                    title: "Disc Image Mastered Successfully",
                    summary: "Created a mountable hybrid disc image containing \(stagedFiles.count) items at \(shownPath).",
                    driveModel: "Apple DiskImages Virtual Mastering Engine",
                    firmwareRevision: "macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)",
                    mediaFormattedName: isISO ? "ISO9660 / Joliet / UDF / HFS+ Hybrid" : (compressImage ? "Compressed UDZO .dmg" : "Read/Write UDRW .dmg"),
                    subject: volumeLabel,
                    sectorsWritten: totalSectors,
                    bytesWritten: totalBytes,
                    averageSpeedText: "—",
                    peakSpeedText: "—",
                    elapsedDurationText: String(format: "%02d:%02d", secs / 60, secs % 60),
                    diagnosticAdvice: "Double-click the image in Finder to mount it, or burn it to physical media anytime."
                )
                self.completionReport = report
                return report
            } else {
                output.discard()
                releaseDriveWork()
                activeJobPhase = "Image Creation Failed (Code \(status))"
                let report = BurnSessionReport(
                    isSuccess: false,
                    title: "Disc Image Creation Failed",
                    summary: "The macOS hdiutil imaging engine exited with status code \(status).",
                    driveModel: "Apple DiskImages Engine",
                    firmwareRevision: "macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)",
                    mediaFormattedName: "Virtual Image",
                    subject: volumeLabel,
                    sectorsWritten: 0,
                    bytesWritten: 0,
                    averageSpeedText: "—",
                    peakSpeedText: "—",
                    elapsedDurationText: "00:01",
                    diagnosticAdvice: "Check that the destination folder exists and has sufficient free disk space."
                )
                self.completionReport = report
                return report
            }
        } catch {
            replacement?.discard()
            Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: tempRoot) }
            releaseDriveWork()
            activeJobPhase = "Error: \(error.localizedDescription)"
            let report = BurnSessionReport(
                isSuccess: false,
                title: "Disc Image Mastering Error",
                summary: error.localizedDescription,
                driveModel: "Apple DiskImages Engine",
                firmwareRevision: "macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)",
                mediaFormattedName: "Virtual Image",
                subject: volumeLabel,
                sectorsWritten: 0,
                bytesWritten: 0,
                averageSpeedText: "—",
                peakSpeedText: "—",
                elapsedDurationText: "00:01",
                diagnosticAdvice: "Verify read permissions on all staged files."
            )
            self.completionReport = report
            return report
        }
    }

    /// The report when the Disc Image File path is a folder or has no file name.
    private func imagePathRefusedReport(volumeLabel: String, refusal: String) -> BurnSessionReport {
        let report = BurnSessionReport(
            isSuccess: false,
            title: "Disc Image Not Saved",
            summary: refusal,
            driveModel: "Apple DiskImages Engine",
            firmwareRevision: "macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)",
            mediaFormattedName: "Virtual Image",
            subject: volumeLabel,
            sectorsWritten: 0,
            bytesWritten: 0,
            averageSpeedText: "—",
            peakSpeedText: "—",
            elapsedDurationText: "00:00",
            diagnosticAdvice: "Nothing was written or deleted. Fix the path on the card, then save the image again."
        )
        completionReport = report
        return report
    }

    /// The report after Abort stopped `hdiutil` building a Disc Image File.
    private func imageAbortedReport(volumeLabel: String, outputPath: String) -> BurnSessionReport {
        activeJobPhase = "Operation Aborted by User"
        activeJobDetail = ""
        activeJobProgress = 0
        let report = BurnSessionReport(
            isSuccess: false,
            title: "Burn Aborted",
            summary: "Abort stopped hdiutil while it was building \((outputPath as NSString).lastPathComponent). The unfinished image was deleted; a file saved earlier at that path is kept.",
            driveModel: "Apple DiskImages Engine",
            firmwareRevision: "macOS \(ProcessInfo.processInfo.operatingSystemVersion.majorVersion)",
            mediaFormattedName: "Virtual Image",
            subject: volumeLabel,
            sectorsWritten: 0,
            bytesWritten: 0,
            averageSpeedText: "—",
            peakSpeedText: "—",
            elapsedDurationText: "00:00",
            diagnosticAdvice: "Nothing was written to a disc. Create the image again when you're ready."
        )
        completionReport = report
        return report
    }
}
