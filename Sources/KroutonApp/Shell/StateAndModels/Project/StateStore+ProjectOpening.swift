import DriveKit
import Foundation
import LabelKit
import OpticalCore
import SwiftUI
import os

// MARK: - Opening a Project

@MainActor
extension StateStore {
    private static let projectLogger = Logger(subsystem: KroutonDomainIdentity.Module.kroutonApp.subsystem, category: "ProjectFiles")

    /// Opens a `.krut` file. A file that can't be read says why instead of doing nothing. The
    /// project's files are found off the main actor, so they appear a moment after its settings.
    func openProjectFile(at url: URL, driveController: DriveController?) {
        let name = url.lastPathComponent
        let accessing = url.startAccessingSecurityScopedResource()
        do {
            let data = try Data(contentsOf: url)
            let manifest = try ProjectManifest.decode(from: data)
            Task { @MainActor in
                await applyProjectManifest(manifest, projectURL: url, driveController: driveController)
                if accessing { url.stopAccessingSecurityScopedResource() }
            }
        } catch {
            if accessing { url.stopAccessingSecurityScopedResource() }
            Self.projectLogger.error("Couldn't open \(name, privacy: .public): \(String(describing: error), privacy: .public)")
            let reason = (error as? DecodingError) != nil
                ? KroutonL10n.tr("it isn't a Krouton project, or it's damaged.")
                : error.localizedDescription
            rejectedDropNotice = String(format: KroutonL10n.tr("Couldn't open %@: %@"), name, reason)
        }
    }

    // MARK: - Applying a Project

    /// Puts a project back: its settings, label and queues at once, then its files and planet
    /// photo, which are found and decoded off the main actor (a bookmark can wait on a sleeping
    /// network volume, and a panorama takes a while to decode).
    func applyProjectManifest(_ manifest: ProjectManifest, projectURL: URL? = nil, driveController: DriveController? = nil) async {
        applyProjectSettings(manifest)
        let photoURL = manifest.discLabel.planetPhotoPath.map { URL(fileURLWithPath: $0) }
        let photo = await Task.detached(priority: .userInitiated) {
            photoURL.flatMap { StateStore.decodePlanetPreview($0) }
        }.value
        if let photoURL, let photo { applyPlanetPhoto(photo, from: photoURL) }
        // The deck on screen is the kind it was saved as; an older project holds the deck of the
        // selected task's kind. A project that names BD-R SL, BD-R DL or BDXL, which were video
        // formats, keeps its video list for Blu-ray Video and opens those as data formats.
        let taskKind = FormatID(rawValue: manifest.selectedTaskID)?.contentKind
        let savedKind = manifest.activeContentKindKey.flatMap(ContentKind.init(storageKey:)) ?? taskKind
        let main = await Self.restoredProjectEntries(manifest.stagedSources, projectURL: projectURL)
        var missingNames = main.missing
        var savedDecks: [String: [StagedFileEntry]] = [:]
        for (key, records) in (manifest.otherDeckSources ?? [:]).sorted(by: { $0.key < $1.key }) {
            let deck = await Self.restoredProjectEntries(records, projectURL: projectURL)
            missingNames.append(contentsOf: deck.missing)
            savedDecks[key] = deck.entries
        }
        let activeKind = taskKind ?? savedKind ?? activeContentKind
        let placed = Self.placeSavedDecks(main: main.entries, savedKind: savedKind, activeKind: activeKind, others: savedDecks)
        activeContentKind = activeKind
        stagedFiles = placed.active
        restoreOtherDecks(placed.others, includeAudio: true)
        // The audio deck is the audio project: restore the full edited project when present,
        // resolving moved track paths through `ProjectSourceRecord`; older files rebuild from paths.
        if let savedAudio = manifest.audioProject {
            let resolved = await Self.restoredProjectEntries(savedAudio.trackSources, projectURL: projectURL)
            for name in resolved.missing where !missingNames.contains(name) {
                missingNames.append(name)
            }
            var restoredProject = savedAudio.project
            for (track, entry) in zip(savedAudio.project.tracks, resolved.entries) {
                restoredProject.update(track.id) { $0.source = entry.url }
            }
            audioController.restore(restoredProject)
            if activeContentKind == .audio {
                stagedFiles = resolved.entries
                syncAudioDeckWithProject()
            } else if !resolved.entries.isEmpty {
                otherKindFiles[.audio] = resolved.entries
            }
        } else {
            let audioDeck = activeContentKind == .audio ? placed.active : (otherKindFiles[.audio] ?? [])
            if activeContentKind == .audio || otherKindFiles[.audio] != nil {
                audioController.clearAll()
                audioController.add(audioDeck.map(\.url))
            }
            if activeContentKind == .audio { syncAudioDeckWithProject() }
        }

        if !missingNames.isEmpty {
            rejectedDropNotice = "Offline Media Notice: \(missingNames.count) source file(s) (\(missingNames.joined(separator: ", "))) could not be found at their original path."
        } else {
            rejectedDropNotice = nil
        }

        if let dm = driveController {
            reconcileUniqueDriveAssignments(driveController: dm)
        }
    }

    /// A project's sources found and read as staged entries, with the names of those that
    /// couldn't be found (they stay on the deck, as missing). A bookmark can wait on a sleeping
    /// network volume, so the lookup runs off the main actor.
    private nonisolated static func restoredProjectEntries(
        _ sources: [ProjectSourceRecord], projectURL: URL?
    ) async -> (entries: [StagedFileEntry], missing: [String]) {
        let resolved = await Task.detached(priority: .userInitiated) {
            sources.map { $0.resolveURL(relativeTo: projectURL) }
        }.value
        var missing: [String] = []
        var entries: [StagedFileEntry] = []
        for (src, location) in zip(sources, resolved) {
            if location.isMissing { missing.append(src.name) }
            entries.append(StagedFileEntry(
                url: location.url,
                name: src.name,
                isDirectory: src.isDirectory,
                byteSize: src.byteSize,
                itemCount: src.itemCount,
                posixPermissions: src.posixPermissions,
                modifiedDate: Date(),
                showOnMac: src.showOnMac,
                showOnPC: src.showOnPC,
                startsNewDisc: src.startsNewDisc,
                measuredSectors: src.measuredSectors
            ))
        }
        return (entries, missing)
    }

    /// The part of a project that needs no disk: the task, the disc's text, the label and the
    /// destination queues.
    private func applyProjectSettings(_ manifest: ProjectManifest) {
        if let cat = SidebarGroup(rawValue: manifest.selectedCategoryRaw) {
            selectedCategory = cat
        }
        selectedTaskID = manifest.selectedTaskID
        discVolumeTitle = manifest.discVolumeTitle
        discPerformer = manifest.discPerformer
        discMCNBarcode = manifest.discMCNBarcode
        let lbl = manifest.discLabel
        self.labelDiscTitle = !lbl.primaryArcTitle.isEmpty ? lbl.primaryArcTitle : manifest.labelDiscTitle
        self.labelSubtitle = !lbl.bottomSubtitle.isEmpty ? lbl.bottomSubtitle : manifest.labelSubtitle
        if let tpl = LabelTemplate(rawValue: lbl.templateStyleRaw) ?? LabelTemplate(rawValue: manifest.labelTemplateRaw) {
            self.selectedLabelTemplate = tpl
        }
        self.selectedLabelPresetIndex = min(max(0, manifest.labelPresetIndex), max(0, self.labelPresets.count - 1))
        self.labelBackgroundStyle = lbl.backgroundStyle
        self.labelBgPrimaryColor = Color(red: lbl.backgroundPrimaryColor.r, green: lbl.backgroundPrimaryColor.g, blue: lbl.backgroundPrimaryColor.b, opacity: lbl.backgroundPrimaryColor.a)
        self.labelBgSecondaryColor = Color(red: lbl.backgroundSecondaryColor.r, green: lbl.backgroundSecondaryColor.g, blue: lbl.backgroundSecondaryColor.b, opacity: lbl.backgroundSecondaryColor.a)
        self.labelGradientAngle = lbl.gradientAngleDegrees
        self.labelTopArcRadiusMM = lbl.topArcRadiusMM
        self.labelBottomArcRadiusMM = lbl.bottomArcRadiusMM
        self.labelArcLetterSpacing = lbl.arcLetterSpacing
        self.labelVectorShapes = lbl.vectorShapeLayers
        self.labelTextElements = lbl.textElements
        self.labelGradientMidpoint = lbl.gradientMidpointRatio
        self.labelBgAdjustments = lbl.bgAdjustments
        self.labelGPUSeedPattern = lbl.gpuSeedPattern
        self.labelKaleidoscopeFacets = lbl.kaleidoscopeFacetCount
        self.labelKaleidoscopeRig = lbl.kaleidoscopeMirrorRig
        self.labelChamberTumble = lbl.kaleidoscopeChamberTumble
        self.labelPlanet = lbl.planet
        self.labelArtwork = nil
        if let placement = lbl.artwork {
            // Decoded off the main actor; the disc shows its color until it arrives.
            Task { @MainActor in
                let artwork = await LabelArtwork.decode(placement)
                if self.labelArtwork == nil { self.labelArtwork = artwork }
            }
        }
        self.labelPrint = lbl.printSettings
        self.labelUseVisionForeground = lbl.useVisionForegroundCutout
        if let breakLBA = manifest.coreSpec.dualLayerBreakSectorLBA {
            dualLayerBreakSectorLBA = breakLBA
        }

        var restoredDomainMap: [String: [DestinationCard]] = [:]
        for (k, records) in manifest.savedQueuesByDomain {
            restoredDomainMap[k] = records.compactMap { $0.toBatchItem() }
        }
        savedQueuesByDomain = restoredDomainMap

        let restoredQueue = manifest.activeQueue.compactMap { $0.toBatchItem() }
        if !restoredQueue.isEmpty {
            destinationQueue = restoredQueue
        }
    }
}
