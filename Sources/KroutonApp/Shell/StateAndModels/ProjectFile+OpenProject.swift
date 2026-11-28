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

    /// Opens a `.krut` file. A file from another version opens with what it lacks filled in, and
    /// the banner says so; a file that can't be read says why instead of doing nothing. The
    /// project's files are found off the main actor, so they appear a moment after its settings.
    func openProjectFile(at url: URL, driveController: DriveController?) {
        let name = url.lastPathComponent
        let accessing = url.startAccessingSecurityScopedResource()
        do {
            let data = try Data(contentsOf: url)
            let read = try ProjectManifest.decode(from: data)
            let manifest = read.value
            let repairs = read.repairs
            Task { @MainActor in
                await applyProjectManifest(manifest, projectURL: url, driveController: driveController)
                reportPersistedRepairs(repairs, opening: name)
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
        let sources = manifest.stagedSources
        let photoURL = manifest.discLabel.planetPhotoPath.map { URL(fileURLWithPath: $0) }
        let (resolved, photo) = await Task.detached(priority: .userInitiated) {
            (sources.map { $0.resolveURL(relativeTo: projectURL) }, photoURL.flatMap { StateStore.decodePlanetPreview($0) })
        }.value
        if let photoURL, let photo { applyPlanetPhoto(photo, from: photoURL) }

        var missingNames: [String] = []
        var restoredFiles: [StagedFileEntry] = []
        for (src, location) in zip(sources, resolved) {
            if location.isMissing {
                missingNames.append(src.name)
            }
            restoredFiles.append(StagedFileEntry(
                url: location.url,
                name: src.name,
                isDirectory: src.isDirectory,
                byteSize: src.byteSize,
                itemCount: src.itemCount,
                posixPermissions: src.posixPermissions,
                modifiedDate: Date(),
                showOnMac: src.showOnMac,
                showOnPC: src.showOnPC,
                startsNewDisc: src.startsNewDisc ?? false,
                measuredSectors: src.measuredSectors
            ))
        }
        stagedFiles = restoredFiles

        if !missingNames.isEmpty {
            rejectedDropNotice = "Offline Media Notice: \(missingNames.count) source file(s) (\(missingNames.joined(separator: ", "))) could not be found at their original path."
        } else {
            rejectedDropNotice = nil
        }

        if let dm = driveController {
            reconcileUniqueDriveAssignments(driveController: dm)
        }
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
        self.labelShowTracklistOnDisc = lbl.showTracklistOnDisc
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
        self.labelPlanet = lbl.planet ?? PlanetSettings()
        self.labelPrint = lbl.printSettings ?? LabelPrintSettings()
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

    /// Adds a line to the banner when a project or session needed repairs to open, keeping any
    /// notice already there (such as files that couldn't be found). The full list goes to the log.
    func reportPersistedRepairs(_ repairs: [String], opening name: String) {
        guard !repairs.isEmpty else { return }
        for repair in repairs {
            Self.projectLogger.notice("\(name, privacy: .public) \(repair, privacy: .public)")
        }
        let leftOut = repairs.filter { $0.hasSuffix("left out") }.count
        let filled = repairs.count - leftOut
        let line = leftOut == 0
            ? String(format: KroutonL10n.tr("%@ was saved by another version of Krouton. Settings it didn't include now use their defaults: %lld."),
                     name, filled)
            : String(format: KroutonL10n.tr("%@ was saved by another version of Krouton. Settings set to their defaults: %lld. Items it couldn't read, left out: %lld."),
                     name, filled, leftOut)
        if let existing = rejectedDropNotice, !existing.isEmpty {
            rejectedDropNotice = existing + "\n" + line
        } else {
            rejectedDropNotice = line
        }
    }
}

// MARK: - Defaults for Older and Newer Files

extension ProjectManifest: PersistedDefault {
    static var persistedDefault: Self {
        Self(savedAtISO8601: "", coreSpec: KrutCoreSpec(), selectedCategoryRaw: "", selectedTaskID: "",
             discVolumeTitle: "", discPerformer: "", discMCNBarcode: "", labelDiscTitle: "", labelSubtitle: "",
             labelTemplateRaw: "", labelPresetIndex: EmbeddedLabelSpec().accentPresetIndex,
             labelShowTracklistOnDisc: true, stagedSources: [], activeQueue: [], savedQueuesByDomain: [:])
    }
}

extension PersistedSessionSnapshot: PersistedDefault {
    static var persistedDefault: Self {
        Self(selectedCategoryRaw: "", selectedTaskID: "", discVolumeTitle: "", discPerformer: "", discMCNBarcode: "",
             stagedFilePaths: [], destinationQueue: [], savedAtISO8601: "")
    }
}

extension DestinationCard: PersistedDefault {
    static var persistedDefault: Self {
        Self(kind: .physicalBurner, hardwareOrPath: "", speedOrCodec: "", simulationMode: false,
             verifyAfterBurn: true, compressAfterCreation: false)
    }
    /// A card whose kind can't be read is left out rather than turned into a disc burner.
    static var requiredKeys: Set<String> { ["kind"] }
}

extension SavedDestinationRecord: PersistedDefault {
    static var persistedDefault: Self { Self(from: DestinationCard.persistedDefault) }
    static var requiredKeys: Set<String> { ["kindRawValue"] }
}

extension ProjectSourceRecord: PersistedDefault {
    static var persistedDefault: Self {
        let placeholder = StagedFileEntry(url: URL(fileURLWithPath: "/"), name: "", isDirectory: false, byteSize: 0,
                                                 itemCount: 0, posixPermissions: "", modifiedDate: Date())
        var record = Self(from: placeholder)
        record.bookmarkData = nil
        return record
    }
    /// A source without its path can't be found again, so it isn't listed.
    static var requiredKeys: Set<String> { ["absolutePath"] }
}
