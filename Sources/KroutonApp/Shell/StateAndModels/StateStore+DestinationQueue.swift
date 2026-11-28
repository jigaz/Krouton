import AudioKit
import DriveKit
import Foundation
import OpticalCore
import SwiftUI

// MARK: - Destination Queue Management & Execution Helpers on StateStore
@MainActor
extension StateStore {
    func updateQueueItem(_ id: UUID, mutate: @escaping (inout DestinationCard) -> Void) {
        guard let idx = destinationQueue.firstIndex(where: { $0.id == id }) else { return }
        mutate(&destinationQueue[idx])
        savedQueuesByDomain[currentDestinationDomainKey] = destinationQueue
    }
    /// Format-aware Disc Image extension (.cue/.bin for Red Book & Raw CD Consoles, .dmg for macOS HFS+/APFS, .iso for Hybrid/UDF/Video/DVD)
    var defaultDiscImageTarget: (path: String, description: String) {
        let cleanTitle = discVolumeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (selectedFormatID == .dvdVideo ? "DVD_VIDEO" : "KROUTON_DISC")
            : discVolumeTitle.replacingOccurrences(of: " ", with: "_")
        if selectedCategory == .copy {
            // A queue card doesn't read the disc; Duplicate Disc in the workspace does (see
            // `runTargetDestination`).
            return ("~/Desktop/\(cleanTitle).iso", "Disc image (.iso)")
        }
        let fmt = activeFormatSpec().formatID
        if fmt?.usesRawCueBinImage == true {
            return ("~/Desktop/\(cleanTitle).cue", "2,352-Byte Raw .BIN + .CUE Image")
        } else if fmt?.usesAppleDiskImage == true {
            return ("~/Desktop/\(cleanTitle).dmg", "Apple HFS+ Disk Image")
        }
        return ("~/Desktop/\(cleanTitle).iso", "Sector-Exact .ISO Optical Image")
    }
    /// The destination kinds each task offers. Ripping and video extraction offer no disc-image
    /// card: Krouton can't yet save an audio CD as .bin/.cue, and a queue card can't read a disc.
    var allowedDestinationsForCurrentCategory: [DestinationKind] {
        switch selectedCategory {
        case .depot:
            return [.physicalBurner, .networkBurner]
        case .burn:
            if selectedFormatID == .imageBurn {
                return [.physicalBurner, .networkBurner]
            }
            return [.physicalBurner, .networkBurner, .discImage]
        case .copy:
            switch selectedCopyTaskID {
            case .ripAudioCD:
                return [.audioRip]
            case .extractVideoDisc:
                return [.videoExtract]
            default:
                return [.physicalBurner, .networkBurner, .discImage]
            }
        case .label:
            return [.discPrinter, .pdfVector]
        }
    }
    func reconcileUniqueDriveAssignments(driveController: DriveController) {
        let allowed = allowedDestinationsForCurrentCategory
        var claimedIDs = Set<String>()
        for idx in destinationQueue.indices {
            // 1. If a card's kind is incompatible with the active task, convert it to the task's primary valid kind
            if !allowed.contains(destinationQueue[idx].kind), let fallbackKind = allowed.first {
                destinationQueue[idx].kind = fallbackKind
                switch fallbackKind {
                case .audioRip:
                    destinationQueue[idx].becomeAudioRip()
                case .videoExtract, .discPrinter, .pdfVector:
                    let preset = fallbackKind == .videoExtract ? DestinationCard.videoExtract() : DestinationCard.label(fallbackKind)
                    destinationQueue[idx].targetDriveID = ""
                    destinationQueue[idx].hardwareOrPath = preset.hardwareOrPath
                    destinationQueue[idx].speedOrCodec = preset.speedOrCodec
                case .discImage:
                    let imgTarget = defaultDiscImageTarget
                    destinationQueue[idx].targetDriveID = ""
                    destinationQueue[idx].hardwareOrPath = imgTarget.path
                    destinationQueue[idx].speedOrCodec = imgTarget.description
                case .networkBurner:
                    destinationQueue[idx].targetDriveID = ""
                    destinationQueue[idx].hardwareOrPath = ""
                    destinationQueue[idx].speedOrCodec = DestinationCard.burnSpeedAuto
                case .physicalBurner:
                    break
                }
            }
            // 2. Enforce strict 1-drive-per-card exclusivity across all .physicalBurner cards
            guard destinationQueue[idx].kind == .physicalBurner else { continue }
            guard !driveController.availableDrives.isEmpty else { continue }
            let currentID = destinationQueue[idx].targetDriveID
            let isValidDrive = driveController.availableDrives.contains(where: { $0.id == currentID })
            if isValidDrive && !claimedIDs.contains(currentID) {
                claimedIDs.insert(currentID)
                if let matched = driveController.availableDrives.first(where: { $0.id == currentID }) {
                    destinationQueue[idx].hardwareOrPath = matched.displayName
                }
            } else if let nextFree = driveController.availableDrives.first(where: { !claimedIDs.contains($0.id) }) {
                destinationQueue[idx].targetDriveID = nextFree.id
                destinationQueue[idx].hardwareOrPath = nextFree.displayName
                claimedIDs.insert(nextFree.id)
            } else {
                // All connected USB burners are already claimed by earlier cards in the queue!
                if allowed.contains(.discImage) {
                    let imgTarget = defaultDiscImageTarget
                    destinationQueue[idx].kind = .discImage
                    destinationQueue[idx].targetDriveID = ""
                    destinationQueue[idx].hardwareOrPath = imgTarget.path
                    destinationQueue[idx].speedOrCodec = imgTarget.description
                } else {
                    destinationQueue[idx].kind = .networkBurner
                    destinationQueue[idx].targetDriveID = ""
                    destinationQueue[idx].hardwareOrPath = ""
                    destinationQueue[idx].speedOrCodec = DestinationCard.burnSpeedAuto
                }
            }
        }
    }
    func cardActionTitle(for kind: DestinationKind) -> String {
        switch kind {
        case .physicalBurner, .networkBurner: return "Burn Disc"
        case .discImage: return "Save Image"
        case .audioRip: return "Rip Audio"
        case .videoExtract: return "Extract Video"
        case .discPrinter: return "Print Label"
        case .pdfVector: return "Save PDF"
        }
    }
    func cardActionSymbol(for kind: DestinationKind) -> String {
        switch kind {
        case .physicalBurner, .networkBurner: return "flame.fill"
        case .discImage: return "internaldrive.fill"
        case .audioRip: return "waveform"
        case .videoExtract: return "film"
        case .discPrinter: return "printer.fill"
        case .pdfVector: return "doc.richtext.fill"
        }
    }
    var primaryActionTitle: String {
        let count = destinationQueue.count
        switch selectedCategory {
        case .burn:
            return "BURN (\(count))"
        case .depot:
            return "GET & BURN ISO (\(count))"
        case .copy:
            switch selectedCopyTaskID {
            case .ripAudioCD:
                return "RIP AUDIO CD (\(count))"
            case .extractVideoDisc:
                return "EXTRACT VIDEO (\(count))"
            default:
                return "DUPLICATE DISC (\(count))"
            }
        case .label:
            return "PRINT LABEL (\(count))"
        }
    }
    var primaryActionSymbol: String {
        switch selectedCategory {
        case .burn: return "flame.fill"
        case .depot: return "arrow.down.doc.fill"
        case .copy:
            switch selectedCopyTaskID {
            case .ripAudioCD: return "waveform.badge.plus"
            case .extractVideoDisc: return "film.stack.fill"
            default: return "doc.on.doc.fill"
            }
        case .label: return "printer.fill"
        }
    }
    var queueStatusSummaryText: String {
        switch selectedCategory {
        case .burn:
            return "Queue Ready • \(stagedFiles.count) Items (\(ByteCountFormatter.string(fromByteCount: totalStagedBytes, countStyle: .file)))"
        case .depot:
            guard let item = self.depotItems.first(where: { $0.id == self.selectedDepotHeroItemID }) ?? self.depotItems.first else {
                return "Depot • No disc images listed"
            }
            return "Depot Ready • \(item.title) (\(item.sizeDisplay))"
        case .copy:
            switch selectedCopyTaskID {
            case .ripAudioCD:
                if let cd = mountedAudioCD { return "Audio Rip Ready • \(cd.tracks.count) Red Book Tracks (\(ByteCountFormatter.string(fromByteCount: cd.totalPCMBytes, countStyle: .file)))" }
                return "Audio Rip Ready • Insert Red Book Audio CD"
            case .extractVideoDisc:
                return "Video Extract • \(stagedFiles.count) Source(s) (\(ByteCountFormatter.string(fromByteCount: totalStagedBytes, countStyle: .file)))"
            default:
                return "Disc Duplicator • \(ByteCountFormatter.string(fromByteCount: totalStagedBytes, countStyle: .file)) Staged"
            }
        case .label:
            return "Canvas Ready • 300-DPI Polar Vector Disc Label"
        }
    }
    /// Maps any (category, taskID) pair to its logical Destination Domain bucket
    static func destinationDomainKey(category: SidebarGroup, taskID: String) -> String {
        switch category {
        case .burn, .depot:
            return "domain.opticalBurn"
        case .copy:
            switch CopyTaskID(rawValue: taskID) {
            case .ripAudioCD: return "domain.audioRip"
            case .extractVideoDisc: return "domain.videoExtract"
            default: return "domain.opticalBurn"
            }
        case .label:
            return "domain.discLabel"
        }
    }
    var currentDestinationDomainKey: String {
        Self.destinationDomainKey(category: selectedCategory, taskID: selectedTaskID)
    }
    /// Saves the active destinationQueue into the current domain bucket
    func snapshotCurrentDestinationQueue() {
        let key = currentDestinationDomainKey
        if !destinationQueue.isEmpty {
            savedQueuesByDomain[key] = destinationQueue
        }
    }
    /// Non-destructive destination switcher:
    /// 1. Saves the outgoing queue in savedQueuesByDomain[outgoingDomain]
    /// 2. If switching within the same domain (e.g. Audio CD -> DVD-Video -> Hybrid Data), keeps compatible
    ///    USB Burner & LAN Server cards and updates any .discImage extension (.cue <-> .iso <-> .dmg)!
    /// 3. If switching to a different domain (e.g. Label -> Audio CD -> Label), restores the saved queue for that domain!
    func syncDefaultDestinationForCategory(_ category: SidebarGroup, taskID: String, driveController: DriveController) {
        let targetDomain = Self.destinationDomainKey(category: category, taskID: taskID)
        let allowed = allowedDestinationsForCurrentCategory
        // 1. Check if we already have a saved queue for the target domain (or compatible cards in the current queue)
        let candidateQueue: [DestinationCard] = {
            if let saved = savedQueuesByDomain[targetDomain], !saved.isEmpty {
                return saved
            }
            let compatibleCurrent = destinationQueue.filter { allowed.contains($0.kind) }
            if !compatibleCurrent.isEmpty {
                return compatibleCurrent
            }
            return []
        }()
        if !candidateQueue.isEmpty {
            var restored = candidateQueue.filter { allowed.contains($0.kind) }.map { $0.repairingLegacyPresets() }
            // Update any .discImage card's file extension (.cue vs .iso vs .dmg) to match the new format!
            let imgTarget = defaultDiscImageTarget
            for i in restored.indices where restored[i].kind == .discImage {
                let currentPath = restored[i].hardwareOrPath
                let dir = (currentPath as NSString).deletingLastPathComponent
                let baseDir = dir.isEmpty ? "~/Desktop" : dir
                let ext = (imgTarget.path as NSString).pathExtension
                let cleanTitle = discVolumeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (selectedFormatID == .dvdVideo ? "DVD_VIDEO" : "KROUTON_DISC")
                    : discVolumeTitle.replacingOccurrences(of: " ", with: "_")
                restored[i].hardwareOrPath = "\(baseDir)/\(cleanTitle).\(ext)"
                restored[i].speedOrCodec = imgTarget.description
            }
            if !restored.isEmpty {
                destinationQueue = restored
                reconcileUniqueDriveAssignments(driveController: driveController)
                savedQueuesByDomain[targetDomain] = destinationQueue
                return
            }
        }
        // 2. First time visiting this domain: seed its default destination card
        let firstDrive = driveController.availableDrives.first
        let currentDriveName = firstDrive?.displayName ?? "Optical Drive"
        let currentDriveID = firstDrive?.id ?? ""
        switch category {
        case .burn, .depot:
            destinationQueue = [
                DestinationCard(kind: .physicalBurner, targetDriveID: currentDriveID, hardwareOrPath: currentDriveName, speedOrCodec: "Max Safe (Auto)", simulationMode: false, verifyAfterBurn: true, compressAfterCreation: false)
            ]
        case .copy:
            if CopyTaskID(rawValue: taskID) == .ripAudioCD {
                destinationQueue = [.audioRip(.flac)]
            } else if CopyTaskID(rawValue: taskID) == .extractVideoDisc {
                destinationQueue = [.videoExtract()]
            } else {
                destinationQueue = [
                    DestinationCard(kind: .physicalBurner, targetDriveID: currentDriveID, hardwareOrPath: currentDriveName, speedOrCodec: "Max Safe (Auto)", simulationMode: false, verifyAfterBurn: true, compressAfterCreation: false)
                ]
            }
        case .label:
            destinationQueue = [.label(.discPrinter)]
        }
        savedQueuesByDomain[targetDomain] = destinationQueue
    }
    func appendContextAwareDestination(driveController: DriveController) {
        switch selectedCategory {
        case .depot:
            let usedDriveIDs = Set(destinationQueue.filter { $0.kind == .physicalBurner }.map { $0.targetDriveID })
            if let nextUnusedDrive = driveController.availableDrives.first(where: { !usedDriveIDs.contains($0.id) }) {
                destinationQueue.append(
                    DestinationCard(kind: .physicalBurner, targetDriveID: nextUnusedDrive.id, hardwareOrPath: nextUnusedDrive.displayName, speedOrCodec: "Max Safe (Auto)", simulationMode: false, verifyAfterBurn: true, compressAfterCreation: false)
                )
            } else {
                destinationQueue.append(
                    .networkBurner()
                )
            }
        case .burn:
            let usedDriveIDs = Set(destinationQueue.filter { $0.kind == .physicalBurner }.map { $0.targetDriveID })
            if let nextUnusedDrive = driveController.availableDrives.first(where: { !usedDriveIDs.contains($0.id) }) {
                destinationQueue.append(
                    DestinationCard(kind: .physicalBurner, targetDriveID: nextUnusedDrive.id, hardwareOrPath: nextUnusedDrive.displayName, speedOrCodec: "Max Safe (Auto)", simulationMode: false, verifyAfterBurn: true, compressAfterCreation: false)
                )
            } else if selectedFormatID == .imageBurn {
                destinationQueue.append(
                    .networkBurner()
                )
            } else {
                let imgTarget = defaultDiscImageTarget
                destinationQueue.append(
                    DestinationCard(kind: .discImage, targetDriveID: "", hardwareOrPath: imgTarget.path, speedOrCodec: imgTarget.description, simulationMode: false, verifyAfterBurn: true, compressAfterCreation: true)
                )
            }
        case .copy:
            if selectedCopyTaskID == .ripAudioCD {
                // Another rip card in the next format not yet queued, such as Apple Lossless beside FLAC.
                let used = Set(destinationQueue.filter { $0.kind == .audioRip }.map(\.ripCodec))
                if let codec = RipCodec.allCases.first(where: { !used.contains($0) }) {
                    destinationQueue.append(.audioRip(codec))
                }
            } else if selectedCopyTaskID == .extractVideoDisc {
                // The titles are chosen and extracted in the workspace, so one card is enough.
                if !destinationQueue.contains(where: { $0.kind == .videoExtract }) {
                    destinationQueue.append(.videoExtract())
                }
            } else {
                let imgTarget = defaultDiscImageTarget
                destinationQueue.append(
                    DestinationCard(kind: .discImage, targetDriveID: "", hardwareOrPath: imgTarget.path, speedOrCodec: imgTarget.description, simulationMode: false, verifyAfterBurn: true, compressAfterCreation: false)
                )
            }
        case .label:
            destinationQueue.append(.label(.pdfVector))
        }
    }
}

// MARK: - The Mounted Audio CD

@MainActor
extension StateStore {
    /// Reads the mounted audio CD again when the discs mounted from the drives change (a disc
    /// inserted or ejected), off the main actor, and keeps it in `mountedAudioCD` for the queue
    /// column and the capacity bar, which used to read it each time they were drawn.
    func refreshMountedAudioCD(drives: [OpticalDriveInfo]) {
        let volumeKey = drives.flatMap(\.mountedVolumes).map(\.mountPath).sorted()
        guard volumeKey != mountedAudioCDVolumeKey else { return }
        mountedAudioCDVolumeKey = volumeKey
        mountedAudioCDScan?.cancel()
        mountedAudioCDScan = Task { @MainActor [weak self] in
            let snapshot = await Task.detached(priority: .utility) {
                MountedAudioCDReader.scanMountedAudioCD()
            }.value
            guard !Task.isCancelled, let self, self.mountedAudioCD != snapshot else { return }
            self.mountedAudioCD = snapshot
        }
    }
}
