import Foundation
import OpticalCore

// MARK: - Fallback Poll Schedule

/// How often the drive bank asks DiscRecording again when no notification came. Notifications
/// (`DriveHardwareWatcher`) cover drives coming and going, media published or gone and volumes
/// mounting; what they may miss is a drive's own state moving on without a new IOKit object,
/// such as a blank disc settling after the tray closes. So the poll is quick only while
/// something is settling, slow while drives sit idle, and a rare safety net with no drive at all.
enum DrivePollSchedule {
    /// While a tray is settling, and for `settleWindow` seconds after any notification.
    static let settlingInterval: TimeInterval = 1
    /// Drives attached, nothing happening.
    static let idleInterval: TimeInterval = 5
    /// No drive attached: IOKit reports a new one, so this only guards against a missed notification.
    static let noDriveInterval: TimeInterval = 30
    /// DiscRecording catches up with IOKit a moment after it: keep looking quickly for this long.
    static let settleWindow: TimeInterval = 6

    /// The wait before the next fallback refresh.
    static func interval(driveCount: Int, anySettling: Bool, secondsSinceHardwareEvent: TimeInterval) -> TimeInterval {
        if anySettling || secondsSinceHardwareEvent < settleWindow { return settlingInterval }
        return driveCount == 0 ? noDriveInterval : idleInterval
    }

    /// The timer tolerance for `interval`: a fifth of it, so macOS can fold the wakeup into others.
    static func tolerance(for interval: TimeInterval) -> TimeInterval {
        max(0.1, interval / 5)
    }
}

// MARK: - Mounted Volume Cache

/// One drive's last mounted-volume scan, and what it was scanned for.
struct MountedVolumeScan {
    /// The BSD node, blank flag and used bytes the scan was for.
    let key: String
    /// `DriveController.volumeScanGeneration` when it ran.
    let generation: UInt64
    let volumes: [MountedDiscVolume]
}

// MARK: - Watching the Hardware

extension DriveController {
    /// The media state shown while a drive is reading a newly closed tray.
    static let readingSlotState = "Reading Slot..."

    /// Starts the hardware notifications and the fallback poll.
    func startHardwareWatching() {
        let watcher = DriveHardwareWatcher { [weak self] in
            self?.hardwareDidChange()
        }
        hardwareWatcher = watcher
        watcher.start()
        scheduleNextDrivePoll()
    }

    /// A drive or disc may have changed: look now, scan volumes again, and poll quickly for a
    /// few seconds while DiscRecording catches up. A running job keeps the drives as they are.
    func hardwareDidChange() {
        lastHardwareEvent = Date()
        volumeScanGeneration &+= 1
        if !isExecutingQueue { refreshDrives() }
        scheduleNextDrivePoll()
    }

    /// Replaces the pending fallback refresh with one at the interval `DrivePollSchedule` picks
    /// now. One-shot, with tolerance, so the interval follows what the drives are doing.
    func scheduleNextDrivePoll() {
        pollTimer?.invalidate()
        let interval = DrivePollSchedule.interval(
            driveCount: availableDrives.count,
            anySettling: availableDrives.contains { $0.mediaState == Self.readingSlotState },
            secondsSinceHardwareEvent: Date().timeIntervalSince(lastHardwareEvent))
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if !self.isExecutingQueue { self.refreshDrives() }
                self.scheduleNextDrivePoll()
            }
        }
        timer.tolerance = DrivePollSchedule.tolerance(for: interval)
        RunLoop.main.add(timer, forMode: .default)
        pollTimer = timer
    }

    /// The volumes mounted from the disc in a drive, scanned again only when the disc changed or
    /// DiskArbitration reported something since the last scan. Before, every 2-second poll listed
    /// all mounted volumes, opened a DiskArbitration session and read the disc's top folder.
    /// An empty result isn't kept: the disc may be about to mount.
    func cachedMountedVolumes(driveID: String, bsdName: String, isMediaBlank: Bool, usedBytes: Int64) -> [MountedDiscVolume] {
        let key = "\(bsdName)|\(isMediaBlank)|\(usedBytes)"
        if let scan = mountedVolumeScans[driveID], scan.key == key, scan.generation == volumeScanGeneration {
            return scan.volumes
        }
        let volumes = Self.scanMountedOpticalVolumes(
            bsdName: bsdName, isMediaPresent: true, isMediaBlank: isMediaBlank, usedBytes: usedBytes)
        if volumes.isEmpty {
            mountedVolumeScans.removeValue(forKey: driveID)
        } else {
            mountedVolumeScans[driveID] = MountedVolumeScan(key: key, generation: volumeScanGeneration, volumes: volumes)
        }
        return volumes
    }
}
