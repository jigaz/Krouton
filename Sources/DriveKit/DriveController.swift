import AVFoundation
import Combine
import CryptoKit
@preconcurrency import DiscRecording
import DiskArbitration
import Foundation
import IOKit
import IOKit.storage
import Observation
import OpticalCore
import SwiftUI
import os

// MARK: - Drive Controller

/// The drives of this Mac and everything that runs on them: it reads DiscRecording's drives when
/// IOKit or DiskArbitration says something changed (`DriveHardwareWatcher`), with a slow fallback
/// poll (`DrivePollSchedule`), runs one burn, erase, rip or copy at a time, and publishes progress
/// and telemetry for the UI. Only `BurnCoordinator` (BurnKit) starts a burn.
@Observable
@MainActor
public final class DriveController: OpticalDriveControlling, DriveTelemetryStore {
    public var mediaKind: OpticalMediaKind {
        OpticalMediaKind(mediaDescription: availableDrives.first?.mediaType ?? "DVD-R")
    }
    /// The drives found by the last refresh.
    public var availableDrives: [OpticalDriveInfo] = []
    /// The drive the user picked, if any.
    public var selectedDrive: OpticalDriveInfo?
    /// The latest status line for the drive panel.
    public var hardwareStatusLog: String = "Scanning IOKit / DiscRecording bus..."

    /// True while a job runs, or a burn is being prepared; polling pauses meanwhile.
    public var isExecutingQueue: Bool = false
    /// How many times Abort was chosen (`abortActiveBurn`); see `beginPreparingBurn`.
    public internal(set) var abortRequestCount = 0
    /// Work holding the bank that Abort can't stop at once (`beginBankWork`): an image being
    /// built, a sector image converted, tracks ripped.
    var bankWorkCount = 0
    /// What Abort calls to stop bank work part-way (`cancelOnAbort`): a running `hdiutil`, or
    /// the task building a disc image.
    var abortHandlers: [UUID: @MainActor () -> Void] = [:]
    /// Per drive, `abortRequestCount` when an Auto-Load copy started waiting for the bank.
    var batchWaitAbortCounts: [String: Int] = [:]
    /// The drives with an Auto-Load multi-copy run in progress: from the first copy's end until the
    /// last copy ends or the run is cancelled, including while a copy waits for a blank or for
    /// the bank. Run All doesn't give these drives to another card (`isInCopyRun`).
    public internal(set) var copyRunDriveIDs: Set<String> = []
    /// Per drive, what to call when its multi-copy run ends without its next copy starting.
    var batchCancelHandlers: [String: @MainActor () -> Void] = [:]
    /// What the running job is doing, for display.
    public var activeJobPhase: String = "Idle"
    public var activeJobProgress: Double = 0.0
    public var activeJobDetail: String = ""
    /// Live burn graph state per drive ID.
    public var driveTelemetry: [String: DrivePhaseScopeTelemetry] = [:]
    /// Multi-copy run state per drive ID.
    public var batchStates: [String: BatchBurnState] = [:]
    var batchCountdownTimers: [String: Timer] = [:]
    var perDriveTimers: [String: Timer] = [:]

    var speedSamples: [BurnTelemetrySample] = []
    public var currentSpeedX: Double = 0.0
    public var currentSpeedKBs: Double = 0.0
    public var peakSpeedX: Double = 0.0
    public var averageSpeedX: Double = 0.0
    public var currentSpindleRPM: Int = 0
    public var currentSectorLBA: Int64 = 0
    var totalTargetSectorsLBA: Int64 = 0
    var driveBufferFillPercent: Double = 0.0
    public var laserWavelengthText: String = "780 nm IR (CD)"
    public var writeStrategyText: String = "P-CAV / CLV"
    var activeTrackNumber: Int = 1
    public var elapsedSeconds: Int = 0
    /// The report of the last job that finished.
    public var completionReport: BurnSessionReport? = nil

    /// The next fallback refresh (`scheduleNextDrivePoll`).
    @ObservationIgnored var pollTimer: Timer?
    /// Tells `hardwareDidChange` when drives or discs change.
    @ObservationIgnored var hardwareWatcher: DriveHardwareWatcher?
    /// When the watcher last reported a change: polling is quicker for a few seconds after.
    @ObservationIgnored var lastHardwareEvent: Date = .distantPast
    /// Bumped on every watcher event, so mounted volumes are scanned again.
    @ObservationIgnored var volumeScanGeneration: UInt64 = 0
    /// Per drive, the last scan of its mounted volumes (`cachedMountedVolumes`).
    @ObservationIgnored var mountedVolumeScans: [String: MountedVolumeScan] = [:]
    var activeBurnSession: ActiveBurnSession?
    var activeEraseSession: ActiveEraseSession?
    var burnMonitorTimer: Timer?
    var eraseMonitorTimer: Timer?
    var jobStartTime: Date = Date()

    public init() {
        startHardwareWatching()
        Task { @MainActor [weak self] in
            self?.hardwareDidChange()
        }
    }

    static func formatHumanMediaType(_ raw: String) -> String {
        let u = raw.uppercased()
        // ROM first in each family: "CDROM" contains "CDR", "DVDROM" "DVDR" and "BDROM" "BDR".
        if u.contains("CDROM") { return "CD-ROM" }
        if u.contains("CDRW") { return "CD-RW" }
        if u.contains("CDR") { return "CD-R" }
        if u.contains("DVDROM") { return "DVD-ROM" }
        if u.contains("DVDRW") && u.contains("PLUS") && u.contains("DOUBLE") { return "DVD+RW DL" }
        if u.contains("DVDR") && u.contains("PLUS") && u.contains("DOUBLE") { return "DVD+R DL" }
        if u.contains("DVDR") && u.contains("DUAL") { return "DVD-R DL" }
        if u.contains("DVDRW") && u.contains("PLUS") { return "DVD+RW" }
        if u.contains("DVDR") && u.contains("PLUS") { return "DVD+R" }
        if u.contains("DVDRW") { return "DVD-RW" }
        if u.contains("DVDRAM") { return "DVD-RAM" }
        if u.contains("DVDR") { return "DVD-R" }
        if u.contains("BDROM") { return "BD-ROM" }
        if u.contains("BDRE") { return "BD-RE" }
        if u.contains("BDR") { return "BD-R" }
        let stripped = raw.replacingOccurrences(of: "DRDeviceMediaType", with: "", options: .caseInsensitive)
        return stripped.isEmpty ? "Optical Media" : stripped
    }

    /// What the media type alone says about a disc. DiscRecording reports no book type and no
    /// recording layer, so those say so, with what is typical for the format; the laser and the
    /// sector layout follow from the format's standard and are named as such.
    static func deduceMediaPhysics(mediaType: String, isErasable: Bool) -> (book: String, dye: String, laser: String, block: String) {
        let book = "\(mediaType): book type not read from the disc"
        if mediaType.contains("BD") {
            let dye = isErasable
                ? "Not reported (BD-RE is typically phase-change)"
                : "Not reported (BD-R is typically inorganic, sometimes organic dye)"
            return (book, dye, "405 nm, 0.85 NA (Blu-ray standard)", "2,048-byte sectors, 64 KB ECC clusters")
        } else if mediaType.contains("DVD") {
            let dye = isErasable
                ? "Not reported (rewritable DVD is typically phase-change)"
                : "Not reported (DVD±R is typically organic dye)"
            return (book, dye, "650 nm, 0.60 NA (DVD standard)", "2,048-byte sectors, 32 KB ECC blocks")
        } else {
            let dye = isErasable
                ? "Not reported (CD-RW is typically phase-change)"
                : "Not reported (CD-R is typically organic dye)"
            return (book, dye, "780 nm, 0.45 NA (CD standard)", "2,048-byte Mode 1 sectors (2,352 raw)")
        }
    }

    /// Asks DiscRecording for the drives and their discs, and updates `availableDrives`.
    public func refreshDrives() {
        var found: [OpticalDriveInfo] = []

        do {
            for (dev, deviceID) in Self.identifiedDevices() {
                let info = dev.info() as? [String: Any] ?? [:]
                let status = dev.status() as? [String: Any] ?? [:]

                let vendor = (info[DRDeviceVendorNameKey] as? String ?? "").trimmingCharacters(in: .whitespaces)
                let product = (info[DRDeviceProductNameKey] as? String ?? "Optical Drive").trimmingCharacters(in: .whitespaces)
                let revision = (info[DRDeviceFirmwareRevisionKey] as? String ?? "—").trimmingCharacters(in: .whitespaces)
                let interconnect = (info[DRDevicePhysicalInterconnectKey] as? String ?? "USB").trimmingCharacters(in: .whitespaces)

                let writeCaps = info[DRDeviceWriteCapabilitiesKey] as? [String: Any] ?? [:]
                var capList: [String] = []
                if (writeCaps[DRDeviceCanWriteCDRKey] as? Bool) == true { capList.append("CD-R") }
                if (writeCaps[DRDeviceCanWriteCDRWKey] as? Bool) == true { capList.append("CD-RW") }
                if (writeCaps[DRDeviceCanWriteDVDRKey] as? Bool) == true { capList.append("DVD-R") }
                if (writeCaps[DRDeviceCanWriteDVDRDualLayerKey] as? Bool) == true { capList.append("DVD-R DL") }
                if (writeCaps[DRDeviceCanWriteDVDPlusRKey] as? Bool) == true { capList.append("DVD+R") }
                if (writeCaps[DRDeviceCanWriteDVDPlusRDoubleLayerKey] as? Bool) == true { capList.append("DVD+R DL") }
                if (writeCaps[DRDeviceCanWriteDVDRAMKey] as? Bool) == true { capList.append("DVD-RAM") }
                if (writeCaps[DRDeviceCanWriteBDREKey] as? Bool) == true || (writeCaps[DRDeviceCanWriteBDRKey] as? Bool) == true {
                    capList.append("BD-R/RE")
                }
                if (writeCaps[DRDeviceCanWriteCDTextKey] as? Bool) == true { capList.append("CD-TEXT") }
                let capSummary = capList.isEmpty ? "Not reported by the drive" : capList.joined(separator: " • ")

                let rawState = status[DRDeviceMediaStateKey] as? String ?? DRDeviceMediaStateNone
                let isPresent = (rawState == DRDeviceMediaStateMediaPresent)
                let isTransition = (rawState == DRDeviceMediaStateInTransition)

                var humanState = "Slot Empty"
                var mType = "No Disc"
                var bsdNode = "Unmounted"
                var isBlank = false
                var isErasable = false
                var isOverwritable = false
                var isAppendable = false
                var sessions = 0
                var tracks = 0
                var freeBlocks: Int64 = 0
                var freeByteCount: Int64 = 0
                var usedBlocks: Int64 = 0
                var usedByteCount: Int64 = 0
                var manufacturer = "No Media Inserted"
                var bookSpec = "—"
                var dyeSpec = "—"
                var laserSpec = "—"
                var blockSpec = "—"
                var drmStatus = "Unencrypted (Clear Sectors)"
                var mountedVols: [MountedDiscVolume] = []
                var speeds: [String] = ["Max Safe (Auto)"]

                if isTransition {
                    humanState = Self.readingSlotState
                } else if isPresent {
                    let mediaInfo = status[DRDeviceMediaInfoKey] as? [String: Any] ?? [:]
                    let rawMediaType = mediaInfo[DRDeviceMediaTypeKey] as? String ?? "Optical Media"
                    mType = Self.formatHumanMediaType(rawMediaType)
                    if let rawBSD = mediaInfo[DRDeviceMediaBSDNameKey] as? String, !rawBSD.isEmpty {
                        bsdNode = "/dev/\(rawBSD)"
                    }
                    isBlank = (mediaInfo[DRDeviceMediaIsBlankKey] as? Bool) ?? false
                    isErasable = (mediaInfo[DRDeviceMediaIsErasableKey] as? Bool) ?? false
                    isOverwritable = (mediaInfo[DRDeviceMediaIsOverwritableKey] as? Bool) ?? false
                    isAppendable = (mediaInfo[DRDeviceMediaIsAppendableKey] as? Bool) ?? false
                    sessions = (mediaInfo[DRDeviceMediaSessionCountKey] as? NSNumber)?.intValue ?? (isBlank ? 0 : 1)
                    tracks = (mediaInfo["DRDeviceMediaTrackCountKey"] as? NSNumber)?.intValue ?? (isBlank ? 0 : max(1, sessions))

                    if let blocks = mediaInfo[DRDeviceMediaBlocksFreeKey] as? NSNumber, blocks.int64Value > 0 {
                        freeBlocks = blocks.int64Value
                        freeByteCount = freeBlocks * 2048
                    } else if let totalBlocks = mediaInfo[DRDeviceMediaBlocksOverwritableKey] as? NSNumber, totalBlocks.int64Value > 0 {
                        freeBlocks = totalBlocks.int64Value
                        freeByteCount = freeBlocks * 2048
                    }
                    // Otherwise the free space stays 0, "not reported": callers fall back to the
                    // format's nominal size and say so, instead of a made-up figure.

                    if let uBlocks = mediaInfo[DRDeviceMediaBlocksUsedKey] as? NSNumber, uBlocks.int64Value > 0 {
                        usedBlocks = uBlocks.int64Value
                        usedByteCount = usedBlocks * 2048
                    }

                    if let mfg = mediaInfo["DRDeviceMediaManufacturerKey"] as? String, !mfg.isEmpty {
                        manufacturer = mfg
                    } else {
                        manufacturer = "Not reported by the drive"
                    }

                    let physics = Self.deduceMediaPhysics(mediaType: mType, isErasable: isErasable)
                    bookSpec = physics.book
                    dyeSpec = physics.dye
                    laserSpec = physics.laser
                    blockSpec = physics.block
                    drmStatus = mType.contains("ROM") ? "Read-Only Mastered (Check CSS/AACS)" : "Unencrypted Recordable Media"

                    mountedVols = cachedMountedVolumes(
                        driveID: deviceID,
                        bsdName: bsdNode,
                        isMediaBlank: isBlank,
                        usedBytes: usedByteCount
                    )
                    if tracks == 0 && !mountedVols.isEmpty {
                        tracks = mountedVols.count
                    }

                    if let rawSpeeds = mediaInfo[DRDeviceBurnSpeedsKey] as? [NSNumber], !rawSpeeds.isEmpty {
                        let divisor: Double = mType.contains("BD") ? 4500.0 : (mType.contains("DVD") ? 1385.0 : 176.4)
                        var parsedSpeeds: [String] = ["Max Safe (Auto)"]
                        for kbs in rawSpeeds {
                            let mult = max(1, Int(round(kbs.doubleValue / divisor)))
                            let label = "\(mult)x (\(Int(kbs.doubleValue)) KB/s)"
                            if !parsedSpeeds.contains(label) {
                                parsedSpeeds.append(label)
                            }
                        }
                        speeds = parsedSpeeds
                    }
                    if isBlank {
                        humanState = "Blank \(mType) Ready"
                    } else if isErasable {
                        humanState = "Rewritable \(mType)"
                    } else {
                        humanState = "\(mType) Mounted"
                    }
                }

                found.append(OpticalDriveInfo(
                    id: deviceID,
                    vendor: vendor,
                    product: product,
                    firmware: revision,
                    interconnect: interconnect,
                    bsdDeviceNode: bsdNode,
                    capabilitiesSummary: capSummary,
                    isNetworkNode: false,
                    hostName: "Local \(interconnect)",
                    mediaState: humanState,
                    mediaType: mType,
                    isMediaPresent: isPresent,
                    isMediaBlank: isBlank,
                    isMediaErasable: isErasable,
                    isMediaOverwritable: isOverwritable,
                    isMediaAppendable: isAppendable,
                    sessionCount: sessions,
                    trackCount: tracks,
                    freeSectorsLBA: freeBlocks,
                    freeBytes: freeByteCount,
                    usedSectorsLBA: usedBlocks,
                    usedBytes: usedByteCount,
                    mediaManufacturer: manufacturer,
                    bookStandard: bookSpec,
                    dyeChemistry: dyeSpec,
                    laserWavelengthNA: laserSpec,
                    sectorBlockSize: blockSpec,
                    copyProtectionStatus: drmStatus,
                    mountedVolumes: mountedVols,
                    availableWriteSpeeds: speeds
                ))
            }
        }

        let previousSelectedID = self.selectedDrive?.id
        if self.availableDrives != found {
            self.availableDrives = found
        }
        let nextSelected = (previousSelectedID.flatMap { prevID in found.first(where: { $0.id == prevID }) }) ?? found.first
        if self.selectedDrive != nextSelected {
            self.selectedDrive = nextSelected
        }

        let nextStatusLog: String
        if let primary = nextSelected {
            nextStatusLog = "\(primary.displayName) [FW \(primary.firmware)] — \(primary.statusBadgeText)"
        } else {
            nextStatusLog = "No Local Optical Drive Detected — Check USB Connection"
        }
        if self.hardwareStatusLog != nextStatusLog {
            self.hardwareStatusLog = nextStatusLog
        }
    }

    func beginNewPhaseScopeEvent(
        for driveID: String,
        driveName: String,
        eventTitle: String,
        totalSectorsLBA: Int64,
        laserText: String,
        strategyText: String,
        pinInlineOverride: Bool? = nil
    ) {
        guard !driveID.isEmpty else { return }
        let wasFloated = driveTelemetry[driveID]?.isFloatingWindowOpen ?? false
        let wasPinned = pinInlineOverride ?? (driveTelemetry[driveID]?.isManuallyPinnedInline ?? false)
        driveTelemetry[driveID] = DrivePhaseScopeTelemetry(
            id: driveID,
            driveName: driveName,
            isActive: true,
            isManuallyPinnedInline: wasPinned,
            isFloatingWindowOpen: wasFloated,
            phaseTitle: eventTitle,
            progressFraction: 0.0,
            currentSpeedX: 0.0,
            currentSpeedKBs: 0.0,
            peakSpeedX: 0.0,
            averageSpeedX: 0.0,
            targetSpeedX: 0.0,
            currentSpindleRPM: 0,
            currentSectorLBA: 0,
            totalSectorsLBA: max(0, totalSectorsLBA),
            bufferFillPercent: 0.0,
            laserWavelengthText: laserText,
            writeStrategyText: strategyText,
            elapsedSeconds: 0,
            samples: []
        )
    }
}
