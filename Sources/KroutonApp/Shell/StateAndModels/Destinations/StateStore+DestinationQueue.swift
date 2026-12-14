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
    /// Where a new Disc Image File card saves, with the format's extension: .cue (with its .bin)
    /// for Red Book and raw CD consoles, .dmg for HFS+/APFS, .iso for the rest. In Copy the card
    /// copies the disc in the drive sector by sector, as Duplicate Disc does, so it's an .iso.
    var defaultDiscImagePath: String {
        let cleanTitle = discVolumeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? (selectedFormatID == .dvdVideo ? "DVD_VIDEO" : "KROUTON_DISC")
            : discVolumeTitle.replacingOccurrences(of: " ", with: "_")
        if selectedCategory == .copy {
            return "~/Desktop/\(cleanTitle).iso"
        }
        let fmt = activeFormatSpec().formatID
        if fmt?.usesRawCueBinImage == true {
            return "~/Desktop/\(cleanTitle).cue"
        } else if fmt?.usesAppleDiskImage == true {
            return "~/Desktop/\(cleanTitle).dmg"
        }
        return "~/Desktop/\(cleanTitle).iso"
    }
    /// The destination kinds each task offers. Ripping and video extraction offer no disc-image
    /// card: Krouton can't yet save an audio CD as .bin/.cue, and video titles are chosen in
    /// the workspace. In Duplicate Disc and Rescue, a disc-image card copies the disc's sectors.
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
        reconcileUniqueDriveAssignments(drives: driveController.availableDrives)
    }

    /// `reconcileUniqueDriveAssignments(driveController:)` with these connected drives.
    func reconcileUniqueDriveAssignments(drives: [OpticalDriveInfo]) {
        let allowed = allowedDestinationsForCurrentCategory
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
                case .discImage:
                    let imgPath = defaultDiscImagePath
                    destinationQueue[idx].targetDriveID = ""
                    destinationQueue[idx].hardwareOrPath = imgPath
                case .networkBurner:
                    destinationQueue[idx].targetDriveID = ""
                    destinationQueue[idx].hardwareOrPath = ""
                case .physicalBurner:
                    break
                }
            }
        }
        // 2. Enforce strict 1-drive-per-card exclusivity across all .physicalBurner cards
        guard !drives.isEmpty else { return }
        // A card keeps its drive when it's connected and no earlier card holds it. This is settled
        // first, so a card whose drive went away never takes the drive of a card further down.
        var claimedIDs = Set<String>()
        var keepsItsDrive = Set<Int>()
        for idx in destinationQueue.indices where destinationQueue[idx].kind == .physicalBurner {
            let currentID = destinationQueue[idx].targetDriveID
            if let matched = drives.first(where: { $0.id == currentID }), !claimedIDs.contains(currentID) {
                claimedIDs.insert(currentID)
                keepsItsDrive.insert(idx)
                destinationQueue[idx].hardwareOrPath = matched.displayName
            }
        }
        for idx in destinationQueue.indices where destinationQueue[idx].kind == .physicalBurner && !keepsItsDrive.contains(idx) {
            let currentID = destinationQueue[idx].targetDriveID
            if let nextFree = drives.first(where: { !claimedIDs.contains($0.id) }) {
                destinationQueue[idx].targetDriveID = nextFree.id
                destinationQueue[idx].hardwareOrPath = nextFree.displayName
                claimedIDs.insert(nextFree.id)
            } else if !currentID.isEmpty, !drives.contains(where: { $0.id == currentID }) {
                // Its drive is away (unplugged, or off the bus for a moment). The card stays a
                // burner card and says no drive is connected until the drive is back; as a server
                // card it would burn the next disc on another computer.
                continue
            } else {
                // All connected USB burners are already claimed by earlier cards in the queue!
                if allowed.contains(.discImage) {
                    let imgPath = defaultDiscImagePath
                    destinationQueue[idx].kind = .discImage
                    destinationQueue[idx].targetDriveID = ""
                    destinationQueue[idx].hardwareOrPath = imgPath
                } else {
                    destinationQueue[idx].kind = .networkBurner
                    destinationQueue[idx].targetDriveID = ""
                    destinationQueue[idx].hardwareOrPath = ""
                }
            }
        }
    }
    /// The card's own action button, localized.
    func cardActionTitle(for kind: DestinationKind) -> String {
        switch kind {
        case .physicalBurner, .networkBurner: return KroutonL10n.tr("Burn Disc")
        case .discImage: return KroutonL10n.tr("Save Image")
        case .audioRip: return KroutonL10n.tr("Rip Audio")
        case .videoExtract: return KroutonL10n.tr("Extract Video")
        case .discPrinter: return KroutonL10n.tr("Print Label")
        case .pdfVector: return KroutonL10n.tr("Save PDF")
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
        let count = Int64(destinationQueue.count)
        switch selectedCategory {
        case .burn:
            return String(format: KroutonL10n.tr("BURN (%lld)"), count)
        case .depot:
            return String(format: KroutonL10n.tr("GET & BURN ISO (%lld)"), count)
        case .copy:
            switch selectedCopyTaskID {
            case .ripAudioCD:
                return String(format: KroutonL10n.tr("RIP AUDIO CD (%lld)"), count)
            case .extractVideoDisc:
                return String(format: KroutonL10n.tr("EXTRACT VIDEO (%lld)"), count)
            default:
                return String(format: KroutonL10n.tr("DUPLICATE DISC (%lld)"), count)
            }
        case .label:
            return String(format: KroutonL10n.tr("PRINT LABEL (%lld)"), count)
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
    /// The line under the main button. Outside Expert Mode it says only what isn't shown
    /// elsewhere (the capacity bar already gives the size), and is empty when there's nothing to say.
    var queueStatusSummaryText: String {
        guard showsExpertDetail else { return plainQueueStatusText }
        let staged = ByteCountFormatter.string(fromByteCount: totalStagedBytes, countStyle: .file)
        switch selectedCategory {
        case .burn:
            return String(format: KroutonL10n.tr("Queue Ready • %lld Items (%@)"), Int64(stagedFiles.count), staged)
        case .depot:
            guard let item = self.depotItems.first(where: { $0.id == self.selectedDepotHeroItemID }) ?? self.depotItems.first else {
                return KroutonL10n.tr("Depot • No disc images listed")
            }
            return String(format: KroutonL10n.tr("Depot Ready • %@ (%@)"), item.title, item.sizeDisplay)
        case .copy:
            switch selectedCopyTaskID {
            case .ripAudioCD:
                if let cd = mountedAudioCD {
                    return String(format: KroutonL10n.tr("Audio Rip Ready • %lld Red Book Tracks (%@)"), Int64(cd.tracks.count),
                                  ByteCountFormatter.string(fromByteCount: cd.totalPCMBytes, countStyle: .file))
                }
                return KroutonL10n.tr("Audio Rip Ready • Insert Red Book Audio CD")
            case .extractVideoDisc:
                return String(format: KroutonL10n.tr("Video Extract • %lld Source(s) (%@)"), Int64(stagedFiles.count), staged)
            default:
                return String(format: KroutonL10n.tr("Disc Duplicator • %@ Staged"), staged)
            }
        case .label:
            return KroutonL10n.tr("Canvas Ready • 300-DPI Polar Vector Disc Label")
        }
    }
    private var plainQueueStatusText: String {
        switch selectedCategory {
        case .depot:
            let item = self.depotItems.first(where: { $0.id == self.selectedDepotHeroItemID }) ?? self.depotItems.first
            return item?.title ?? KroutonL10n.tr("No disc images listed")
        case .copy where selectedCopyTaskID == .ripAudioCD:
            guard let cd = mountedAudioCD else { return KroutonL10n.tr("Insert an audio CD") }
            return String(format: KroutonL10n.tr("%lld Tracks"), Int64(cd.tracks.count))
        default:
            return ""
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
            var restored = candidateQueue.filter { allowed.contains($0.kind) }
            // Update any .discImage card's file extension (.cue vs .iso vs .dmg) to match the new format!
            let imgPath = defaultDiscImagePath
            for i in restored.indices where restored[i].kind == .discImage {
                let currentPath = restored[i].hardwareOrPath
                let dir = (currentPath as NSString).deletingLastPathComponent
                let baseDir = dir.isEmpty ? "~/Desktop" : dir
                let ext = (imgPath as NSString).pathExtension
                let cleanTitle = discVolumeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? (selectedFormatID == .dvdVideo ? "DVD_VIDEO" : "KROUTON_DISC")
                    : discVolumeTitle.replacingOccurrences(of: " ", with: "_")
                restored[i].hardwareOrPath = "\(baseDir)/\(cleanTitle).\(ext)"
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
                .physicalBurner(driveID: currentDriveID, driveName: currentDriveName)
            ]
        case .copy:
            if CopyTaskID(rawValue: taskID) == .ripAudioCD {
                destinationQueue = [.audioRip(.flac)]
            } else if CopyTaskID(rawValue: taskID) == .extractVideoDisc {
                destinationQueue = [.videoExtract()]
            } else {
                destinationQueue = [
                    .physicalBurner(driveID: currentDriveID, driveName: currentDriveName)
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
                    .physicalBurner(driveID: nextUnusedDrive.id, driveName: nextUnusedDrive.displayName)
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
                    .physicalBurner(driveID: nextUnusedDrive.id, driveName: nextUnusedDrive.displayName)
                )
            } else if selectedFormatID == .imageBurn {
                destinationQueue.append(
                    .networkBurner()
                )
            } else {
                let imgPath = defaultDiscImagePath
                destinationQueue.append(
                    .discImage(path: imgPath, compress: true)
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
                let imgPath = defaultDiscImagePath
                destinationQueue.append(
                    .discImage(path: imgPath)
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
