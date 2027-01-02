import AudioKit
import CryptoKit
import Foundation
import ImageIO
import Observation
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - .krut Project Files

extension UTType {
    static var kroutonProject: UTType {
        UTType(filenameExtension: "krut", conformingTo: .json) ?? .json
    }
}

struct ProjectSourceRecord: Codable, Hashable, Sendable {
    var absolutePath: String
    var relativePath: String?
    var bookmarkData: Data?
    var name: String
    var isDirectory: Bool
    var byteSize: Int64
    var itemCount: Int
    var posixPermissions: String
    var showOnMac: Bool
    var showOnPC: Bool
    /// A manual disc break before this source.
    var startsNewDisc: Bool
    /// A folder's sectors with each file rounded up (`StagedFileEntry.measuredSectors`); nil for
    /// a file, and for a folder known only by its total size.
    var measuredSectors: Int64?

    static func redactHomePath(_ rawPath: String) -> String {
        let normalized = KrutSecurity.normalizeCrossFilesystemPath(rawPath)
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if normalized.hasPrefix(home + "/") {
            return "~/" + String(normalized.dropFirst(home.count + 1))
        }
        return normalized
    }

    init(from entry: StagedFileEntry, relativeTo projectURL: URL? = nil) {
        self.absolutePath = Self.redactHomePath(entry.url.path)
        if let baseDir = projectURL?.deletingLastPathComponent().path,
           entry.url.path.hasPrefix(baseDir + "/") {
            let rel = String(entry.url.path.dropFirst(baseDir.count + 1))
            self.relativePath = KrutSecurity.normalizeCrossFilesystemPath(rel)
        } else {
            self.relativePath = nil
        }
        self.bookmarkData = try? entry.url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        self.name = entry.name.precomposedStringWithCanonicalMapping
        self.isDirectory = entry.isDirectory
        self.byteSize = entry.byteSize
        self.itemCount = entry.itemCount
        self.posixPermissions = entry.posixPermissions
        self.showOnMac = entry.showOnMac
        self.showOnPC = entry.showOnPC
        self.startsNewDisc = entry.startsNewDisc
        self.measuredSectors = entry.measuredSectors
    }

    init(audioTrackURL url: URL, startsNewDisc: Bool, relativeTo projectURL: URL? = nil) {
        self.absolutePath = Self.redactHomePath(url.path)
        if let baseDir = projectURL?.deletingLastPathComponent().path,
           url.path.hasPrefix(baseDir + "/") {
            let rel = String(url.path.dropFirst(baseDir.count + 1))
            self.relativePath = KrutSecurity.normalizeCrossFilesystemPath(rel)
        } else {
            self.relativePath = nil
        }
        self.bookmarkData = try? url.bookmarkData(options: .minimalBookmark, includingResourceValuesForKeys: nil, relativeTo: nil)
        self.name = url.lastPathComponent.precomposedStringWithCanonicalMapping
        self.isDirectory = false
        let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
        self.byteSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        self.itemCount = 1
        self.posixPermissions = "0644"
        self.showOnMac = true
        self.showOnPC = true
        self.startsNewDisc = startsNewDisc
        self.measuredSectors = nil
    }

    /// 4-tier cross-filesystem resolver (APFS Inode -> Safe Relative Path -> Case-Insensitive ext4/Btrfs/NTFS -> Expanded '~' Path)
    func resolveURL(relativeTo projectURL: URL? = nil) -> (url: URL, isMissing: Bool) {
        let fm = FileManager.default
        if let bm = bookmarkData {
            var isStale = false
            if let resolved = try? URL(resolvingBookmarkData: bm, options: .withoutUI, relativeTo: nil, bookmarkDataIsStale: &isStale),
               fm.fileExists(atPath: resolved.path) {
                return (resolved, false)
            }
        }
        if let rel = relativePath, KrutSecurity.isSafeRelativePath(rel),
           let baseDir = projectURL?.deletingLastPathComponent() {
            let candidate = baseDir.appendingPathComponent(rel).standardizedFileURL
            if candidate.path.hasPrefix(baseDir.standardizedFileURL.path) {
                if fm.fileExists(atPath: candidate.path) {
                    return (candidate, false)
                }
                let parentDir = candidate.deletingLastPathComponent()
                let targetLower = candidate.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased()
                if let siblings = try? fm.contentsOfDirectory(at: parentDir, includingPropertiesForKeys: nil),
                   let matched = siblings.first(where: { $0.lastPathComponent.precomposedStringWithCanonicalMapping.lowercased() == targetLower }) {
                    return (matched, false)
                }
            }
        }
        let expandedAbs = (absolutePath as NSString).expandingTildeInPath
        let absURL = URL(fileURLWithPath: expandedAbs)
        return (absURL, !fm.fileExists(atPath: absURL.path))
    }
}

/// The Audio CD project saved inside a `.krut` file, paired with `ProjectSourceRecord` entries
/// so moved folders still resolve via relative paths and bookmarks.
struct SavedAudioProject: Codable, Equatable, Sendable {
    var project: AudioProject
    var trackSources: [ProjectSourceRecord]
}

/// A destination card in a `.krut` project. Each card saves only the settings its kind
/// reads: a burner on this Mac its `burnSpeed`, an audio rip its `ripCodec`.
struct SavedDestinationRecord: Codable, Hashable, Sendable {
    var kindRawValue: String
    var targetDriveID: String
    var hardwareOrPath: String
    var burnSpeed: BurnSpeed?
    var ripCodec: RipCodec?
    var simulationMode: Bool
    var verifyAfterBurn: Bool
    var compressAfterCreation: Bool
    var copiesToBurn: Int

    init(from item: DestinationCard) {
        self.kindRawValue = item.kind.rawValue
        self.targetDriveID = item.targetDriveID
        self.hardwareOrPath = item.hardwareOrPath
        self.burnSpeed = item.kind == .physicalBurner ? item.burnSpeed : nil
        self.ripCodec = item.kind == .audioRip ? item.ripCodec : nil
        self.simulationMode = item.simulationMode
        self.verifyAfterBurn = item.verifyAfterBurn
        self.compressAfterCreation = item.compressAfterCreation
        self.copiesToBurn = item.copiesToBurn
    }

    /// The card, or nil when its kind is one Krouton doesn't know (never a disc burner in its place).
    func toBatchItem() -> DestinationCard? {
        guard let resolvedKind = DestinationKind(rawValue: kindRawValue) else { return nil }
        return DestinationCard(
            kind: resolvedKind,
            targetDriveID: targetDriveID,
            hardwareOrPath: hardwareOrPath,
            burnSpeed: burnSpeed ?? .maxSafe,
            ripCodec: ripCodec ?? .flac,
            simulationMode: simulationMode,
            verifyAfterBurn: verifyAfterBurn,
            compressAfterCreation: compressAfterCreation,
            copiesToBurn: copiesToBurn
        )
    }
}

struct ProjectManifest: Codable, Equatable, Sendable {
    var schemaURL: String = WebEndpoints.krutSchemaURLString
    var generatorURL: String = WebEndpoints.homeURLString
    var schemaVersion: String = "1.0"
    var savedAtISO8601: String
    var isSidecarFile: Bool = false
    var coreSpec: KrutCoreSpec
    var selectedCategoryRaw: String
    var selectedTaskID: String
    var discVolumeTitle: String
    var discPerformer: String
    var discMCNBarcode: String
    var discLabel: EmbeddedLabelSpec = EmbeddedLabelSpec()
    var labelDiscTitle: String
    var labelSubtitle: String
    var labelTemplateRaw: String
    var labelPresetIndex: Int
    var stagedSources: [ProjectSourceRecord]
    var activeQueue: [SavedDestinationRecord]
    var savedQueuesByDomain: [String: [SavedDestinationRecord]]
    /// The kind of content `stagedSources` is the deck of (`ContentKind.storageKey`: audio, data,
    /// video or single:format). Absent in older projects: the selected task's kind.
    var activeContentKindKey: String?
    /// The decks of the other kinds, by `ContentKind.storageKey`. Absent when there are none.
    var otherDeckSources: [String: [ProjectSourceRecord]]?
    /// The Audio CD editor's project (titles, performers, ISRC, UPC, pauses, crossfades, disc
    /// breaks) and track source records. Absent in older projects and sidecars.
    var audioProject: SavedAudioProject? = nil

    static let maxAllowedKrutBytes: Int = 16 * 1024 * 1024

    func encodePrettyJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }

    /// Reads a project in the current format. A file that lacks a field or holds a value Krouton
    /// doesn't know is refused, not patched.
    static func decode(from data: Data) throws -> ProjectManifest {
        guard data.count <= maxAllowedKrutBytes else {
            throw CocoaError(.fileReadTooLarge)
        }
        return try JSONDecoder().decode(ProjectManifest.self, from: data)
    }
}

struct ProjectFileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.kroutonProject, .json] }
    var jsonData: Data

    init(jsonData: Data = Data()) {
        self.jsonData = jsonData
    }

    init(configuration: ReadConfiguration) throws {
        self.jsonData = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: jsonData)
    }
}

@Observable
@MainActor
final class ProjectDialogBridge {
    static let shared = ProjectDialogBridge()
    var isShowingExporter: Bool = false
    var isShowingImporter: Bool = false
    var exportDocument: ProjectFileDocument = ProjectFileDocument()
    var defaultFilename: String = "Krouton_Master.krut"
}

@MainActor
extension StateStore {
    func buildProjectManifest(
        relativeTo projectURL: URL? = nil,
        isSidecar: Bool = false,
        verifiedSHA256: String = "",
        writeMethod: String = "DAO / SAO Sector-Exact"
    ) -> ProjectManifest {
        snapshotCurrentDestinationQueue()
        var domainMap: [String: [SavedDestinationRecord]] = [:]
        for (k, v) in savedQueuesByDomain {
            domainMap[k] = v.map { SavedDestinationRecord(from: $0) }
        }
        let spec = activeFormatSpec()
        let sectorSize = (spec.workspaceKind == .redBookAudio || spec.id == "console-ps1") ? 2352 : 2048
        let core = KrutCoreSpec(
            formatID: selectedTaskID,
            volumeLabel: discVolumeTitle,
            sectorSizeBytes: sectorSize,
            totalSectors: totalStagedSectors,
            expectedPayloadBytes: totalStagedBytes,
            payloadSHA256Hex: verifiedSHA256,
            writeMethod: writeMethod,
            dualLayerBreakSectorLBA: dualLayerBreakSectorLBA,
            performOPCBeforeWrite: true,
            ephemeralAutoPurgeOnComplete: true
        )
        let activePreset = self.labelPresets[min(max(0, self.selectedLabelPresetIndex), max(0, self.labelPresets.count - 1))]
        let resolvedLines: [String] = !stagedFiles.isEmpty
            ? stagedFiles.prefix(8).enumerated().map { idx, f in String(format: "%02d. %@", idx + 1, f.name) }
            : redBookTracks.prefix(8).map { $0.title }
        // The label's own title as typed: an empty one stays empty rather than taking the
        // volume title, so reopening the project doesn't give the label a title it never had.
        let labelTitle = self.labelDiscTitle

        let (r1, g1, b1, a1) = ColorMath.extractSRGB(self.labelBgPrimaryColor)
        let (r2, g2, b2, a2) = ColorMath.extractSRGB(self.labelBgSecondaryColor)
        var embeddedLabel = EmbeddedLabelSpec(
            primaryArcTitle: labelTitle,
            bottomSubtitle: self.labelSubtitle,
            performer: discPerformer,
            mcnCatalogBarcode: discMCNBarcode,
            templateStyleRaw: self.selectedLabelTemplate.rawValue,
            trayPresetName: activePreset.name,
            outerDiameterMM: activePreset.outerDiameterMM,
            innerDiameterMM: activePreset.innerDiameterMM,
            offsetXMM: activePreset.offsetXMM,
            offsetYMM: activePreset.offsetYMM,
            stampedTracklistLines: resolvedLines,
            accentPresetIndex: self.selectedAccentIndex,
            useHarmonySplitComplement: self.enableSecondaryAccentUITints,
            autoSearchQuery: self.autoLabelSearchQuery
        )
        embeddedLabel.backgroundStyle = self.labelBackgroundStyle
        embeddedLabel.backgroundPrimaryColor = RGBAColor(r: Double(r1), g: Double(g1), b: Double(b1), a: Double(a1))
        embeddedLabel.backgroundSecondaryColor = RGBAColor(r: Double(r2), g: Double(g2), b: Double(b2), a: Double(a2))
        embeddedLabel.gradientAngleDegrees = self.labelGradientAngle
        embeddedLabel.topArcRadiusMM = self.labelTopArcRadiusMM
        embeddedLabel.bottomArcRadiusMM = self.labelBottomArcRadiusMM
        embeddedLabel.arcLetterSpacing = self.labelArcLetterSpacing
        embeddedLabel.vectorShapeLayers = self.labelVectorShapes
        embeddedLabel.textElements = self.labelTextElements
        embeddedLabel.gradientMidpointRatio = self.labelGradientMidpoint
        embeddedLabel.bgAdjustments = self.labelBgAdjustments
        embeddedLabel.gpuSeedPattern = self.labelGPUSeedPattern
        embeddedLabel.kaleidoscopeFacetCount = self.labelKaleidoscopeFacets
        embeddedLabel.kaleidoscopeMirrorRig = self.labelKaleidoscopeRig
        embeddedLabel.kaleidoscopeChamberTumble = self.labelChamberTumble
        embeddedLabel.planet = self.labelPlanet
        embeddedLabel.planetPhotoPath = self.labelPlanetPhotoURL?.path
        embeddedLabel.artwork = self.labelArtwork?.placement
        embeddedLabel.printSettings = self.labelPrint
        embeddedLabel.useVisionForegroundCutout = self.labelUseVisionForeground

        let savedAudioProject: SavedAudioProject? = if !isSidecar && (!audioController.project.tracks.isEmpty || audioController.project != AudioProject()) {
            SavedAudioProject(
                project: audioController.project,
                trackSources: audioController.project.tracks.map {
                    ProjectSourceRecord(audioTrackURL: $0.source, startsNewDisc: $0.startsNewDisc, relativeTo: projectURL)
                }
            )
        } else {
            nil
        }

        return ProjectManifest(
            savedAtISO8601: ISO8601DateFormatter().string(from: Date()),
            isSidecarFile: isSidecar,
            coreSpec: core,
            selectedCategoryRaw: selectedCategory.rawValue,
            selectedTaskID: selectedTaskID,
            discVolumeTitle: discVolumeTitle,
            discPerformer: discPerformer,
            discMCNBarcode: discMCNBarcode,
            discLabel: embeddedLabel,
            labelDiscTitle: labelTitle,
            labelSubtitle: self.labelSubtitle,
            labelTemplateRaw: self.selectedLabelTemplate.rawValue,
            labelPresetIndex: self.selectedLabelPresetIndex,
            stagedSources: stagedFiles.map { ProjectSourceRecord(from: $0, relativeTo: projectURL) },
            activeQueue: destinationQueue.map { SavedDestinationRecord(from: $0) },
            savedQueuesByDomain: domainMap,
            activeContentKindKey: activeContentKind.storageKey,
            otherDeckSources: otherKindFiles.isEmpty || isSidecar ? nil : Dictionary(
                uniqueKeysWithValues: otherKindFiles.map { kind, files in
                    (kind.storageKey, files.map { ProjectSourceRecord(from: $0, relativeTo: projectURL) })
                }),
            audioProject: savedAudioProject
        )
    }

    func presentSaveKrutProjectSheet() {
        guard let data = try? buildProjectManifest().encodePrettyJSON() else { return }
        let cleanTitle = discVolumeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Krouton_Master"
            : discVolumeTitle.replacingOccurrences(of: " ", with: "_")
        ProjectDialogBridge.shared.exportDocument = ProjectFileDocument(jsonData: data)
        ProjectDialogBridge.shared.defaultFilename = "\(cleanTitle).krut"
        ProjectDialogBridge.shared.isShowingExporter = true
    }

    /// After Save Project writes the file: writes it again now that its place is known, so each
    /// source inside the project's folder also records its path relative to the project, and the
    /// project still finds it when the folder is moved or opened on another Mac.
    func finishSavingProject(at url: URL) {
        let folder = url.deletingLastPathComponent().path + "/"
        guard allDeckURLs.contains(where: { $0.path.hasPrefix(folder) }) else { return }
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        do {
            try buildProjectManifest(relativeTo: url).encodePrettyJSON().write(to: url, options: .atomic)
        } catch {
            rejectedDropNotice = String(format: KroutonL10n.tr("Couldn't finish saving %@: %@"), url.lastPathComponent, error.localizedDescription)
        }
    }

    func presentOpenKrutProjectSheet() {
        ProjectDialogBridge.shared.isShowingImporter = true
    }
}
