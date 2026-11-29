import AudioKit
import DriveKit
import Foundation
import ImageKit
import OpticalCore

// MARK: - StateStore — What a Burn Will Really Produce

/// Programmer's notes: every burn, local or on a Krouton Server, and every disc-image card asks
/// `burnRefusal(for:)` first. Formats whose disc Krouton can't make yet (see
/// `FormatID.burnSupport`) stop here with a report, before anything is staged, so a
/// blank is never spent on the wrong kind of disc. Blu-ray video goes through the UDF 2.50
/// writer, which DiscRecording (UDF 1.02) can't replace: BD players need 2.50.
@MainActor
extension StateStore {
    /// The selected format's burn support, or nil outside the Burn workspace (the Depot and the
    /// Copy tasks stage their own disc images).
    var activeBurnSupport: BurnSupport? {
        selectedCategory == .burn ? activeFormatSpec().formatID?.burnSupport : nil
    }

    /// Why a destination of this kind can't run on the current deck, or nil if it can. The
    /// Blu-ray folder and DTS tracks are read off the main actor.
    func burnRefusal(for kind: DestinationKind) async -> String? {
        guard [.physicalBurner, .networkBurner, .discImage].contains(kind), let support = activeBurnSupport else { return nil }
        switch support {
        case .notYet(let reason):
            return reason
        case .dataDisc:
            if activeFormatSpec().formatID == .dataRetroISO, kind != .physicalBurner {
                return "DOS 8.3 discs are written by a burner on this Mac, which can limit the names to ISO 9660 Level 1. Nothing was written."
            }
            return nil
        case .discImage:
            if kind == .discImage {
                return "The deck already holds a disc image; burn it, or copy the file itself."
            }
            guard stagedFiles.count == 1, let only = stagedFiles.first, !only.isDirectory else {
                return "Add one disc image: .iso, .cue (with its .bin), .dmg, .cdr or .toc. Nothing was written."
            }
            let ext = only.url.pathExtension.lowercased()
            if kind == .networkBurner, !["iso", "cdr", "gcm"].contains(ext) {
                return "Krouton Server burns .iso images. Burn this .\(ext) image on a drive connected to this Mac."
            }
            // Recognised-but-unburnable images (.cdi, .wbfs…) are refused by the drive bank with their own advice.
            let known = ext == "gcm" || DriveController.burnableImageExtensions.contains(ext)
                || DriveController.unburnableImageExtensions[ext] != nil
            return known ? nil : "Krouton can't burn a .\(ext) file as a disc image. Add an .iso, .cue/.bin, .dmg, .cdr or .toc."
        case .bluRayVideo:
            if case .failure(let error) = await bluRayVideoRoot() { return error.message }
            return nil
        case .audioCD:
            if kind == .networkBurner {
                return "Krouton Server burns data discs and disc images. Burn audio CDs on a drive connected to this Mac, or save a disc image (.cue/.bin) and send that. Nothing was written."
            }
            let project = audioController.project
            if project.tracks.isEmpty {
                return "Add tracks in the Audio CD editor first. The CD is burned from the editor's track list. Nothing was written."
            }
            if activeFormatSpec().formatID == .cdExtra {
                if kind == .discImage {
                    return "A .cue/.bin image holds one session, so it can't carry CD-Extra's data. Burn the CD-Extra on a drive connected to this Mac. Nothing was written."
                }
                if cdExtraDataFiles.isEmpty {
                    return "Add the files for the data session under Data Session, or choose Audio CD for the music alone. Nothing was written."
                }
            }
            if activeFormatSpec().formatID == .dtsCD {
                let sources = project.tracks.map(\.source)
                let notRedBook = await Task.detached(priority: .userInitiated) {
                    sources.first { !AudioDiscRenderer.isRedBookWAV($0) }
                }.value
                if let source = notRedBook {
                    return "\(source.lastPathComponent) isn't a 44.1 kHz 16-bit stereo WAV. A DTS CD needs the DTS-encoded WAV files exactly as they are; converting them would destroy the DTS stream. Nothing was written."
                }
                if project.tracks.dropLast().contains(where: { $0.transitionToNext.isCrossfading }) {
                    return "A crossfade would mix two DTS streams into noise. Use pauses or gapless joins on a DTS CD. Nothing was written."
                }
            }
            return nil
        }
    }

    // MARK: - Audio CD

    /// Renders the Audio CD editor's project, or `disc` (one disc of a split project), off the
    /// main actor into a new temporary folder the caller removes. Throws the renderer's own
    /// explanation when the project can't be a single CD (tracks unanalysed, too long, too
    /// short, more than 99).
    func renderAudioTracks(_ disc: AudioProject? = nil) async throws -> (tracks: [RenderedAudioTrack], folder: URL) {
        let project = disc ?? audioController.project
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("KroutonAudioCD_\(UUID().uuidString)", isDirectory: true)
        do {
            let tracks = try await Task.detached(priority: .userInitiated) {
                try AudioDiscRenderer.render(project: project, into: folder)
            }.value
            return (tracks, folder)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    /// CD-Extra: adds files and folders to the data session, once each. A folder is walked off
    /// the main actor; the items land in the order given, after any batch still being read.
    @discardableResult
    func addCDExtraDataFiles(_ urls: [URL]) -> Task<Void, Never> {
        let previous = stagingTask
        let task = Task { @MainActor [weak self] in
            if let previous { await previous.value }
            guard let known = self?.cdExtraDataFiles.map(\.url) else { return }
            let entries = await StateStore.inspectedOffMain(existing: urls.filter { !known.contains($0) })
            guard let self else { return }
            for entry in entries where !self.cdExtraDataFiles.contains(where: { $0.url == entry.url }) {
                self.cdExtraDataFiles.append(entry)
            }
        }
        stagingTask = task
        return task
    }

    /// What the drive bank burns for the rendered tracks, with the album details of `disc` (one
    /// disc of a split project) or of the editor's project.
    func audioBurnDisc(_ rendered: [RenderedAudioTrack], disc: AudioProject? = nil,
                       volumeLabel: String? = nil) -> AudioBurnDisc {
        let project = disc ?? audioController.project
        return AudioBurnDisc(
            tracks: rendered.map {
                AudioBurnTrack(pcm: $0.pcm, frames: $0.frames, pregapFrames: $0.pregapFrames,
                                      title: $0.title, performer: $0.performer, isrc: $0.isrc)
            },
            albumTitle: project.albumTitle,
            albumPerformer: project.albumPerformer,
            mediaCatalogNumber: AudioDiscRenderer.mediaCatalogNumber(project.upc),
            writeCDText: project.writeCDText,
            dataSessionFiles: activeFormatSpec().formatID == .cdExtra ? cdExtraDataFiles.map(\.url) : [],
            dataVolumeName: volumeLabel ?? discVolumeTitle)
    }

    /// Renders the project and saves it as a `.cue` + `.bin` pair at `path`.
    func saveAudioDiscImage(path: String) async throws -> URL {
        let project = audioController.project
        var cue = URL(fileURLWithPath: NSString(string: path).expandingTildeInPath)
        if cue.pathExtension.lowercased() != "cue" { cue = cue.deletingPathExtension().appendingPathExtension("cue") }
        let (tracks, folder) = try await renderAudioTracks()
        defer { try? FileManager.default.removeItem(at: folder) }
        let target = cue
        try await Task.detached(priority: .userInitiated) {
            try AudioDiscRenderer.writeBinCue(tracks, project: project, cueURL: target)
        }.value
        return target
    }

    // MARK: - Blu-ray Video

    /// The folder to put at the root of a Blu-ray disc: the staged folder that holds `BDMV`, or
    /// the folder holding staged `BDMV` (and `CERTIFICATE`) when nothing else is beside them.
    /// The folders are read off the main actor.
    func bluRayVideoRoot() async -> Result<URL, BluRayRootError> {
        let staged = stagedFiles
        return await Task.detached(priority: .userInitiated) {
            StateStore.bluRayVideoRoot(of: staged)
        }.value
    }

    /// `bluRayVideoRoot()` for these staged files. Reads the disk.
    nonisolated static func bluRayVideoRoot(of stagedFiles: [StagedFileEntry]) -> Result<URL, BluRayRootError> {
        let fm = FileManager.default
        func hasBDMV(_ url: URL) -> Bool {
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: url.appendingPathComponent("BDMV").path, isDirectory: &isDir) && isDir.boolValue
        }
        func checked(_ root: URL) -> Result<URL, BluRayRootError> {
            BDMVFolderCheck.problem(root: root).map { .failure(BluRayRootError(message: $0)) } ?? .success(root)
        }
        if stagedFiles.count == 1, let only = stagedFiles.first, only.isDirectory, hasBDMV(only.url) {
            return checked(only.url)
        }
        let names = Set(stagedFiles.map { $0.name.uppercased() })
        if names.contains("BDMV"), names.isSubset(of: ["BDMV", "CERTIFICATE"]),
           let parent = stagedFiles.first?.url.deletingLastPathComponent(),
           stagedFiles.allSatisfy({ $0.url.deletingLastPathComponent() == parent }) {
            let beside = (try? fm.contentsOfDirectory(atPath: parent.path)) ?? []
            if beside.filter({ !$0.hasPrefix(".") }).allSatisfy({ ["BDMV", "CERTIFICATE"].contains($0.uppercased()) }) {
                return checked(parent)
            }
        }
        return .failure(BluRayRootError(message:
            "Add one folder that holds an authored BDMV folder (or BDMV itself, on its own). Nothing was written."))
    }

    /// Writes the Blu-ray folder as a UDF 2.50 image, off the main actor. With no `output`, the
    /// image goes in a new temporary folder the caller removes.
    func buildBluRayImage(root: URL, output: URL? = nil) async throws -> URL {
        let target = output ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("KroutonBluRay_\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("disc.iso")
        let label = discVolumeTitle
        let isTemporary = output == nil
        do {
            // Walking a 100 GB BDMV folder and writing the image both stay off the main actor.
            // Abort cancels the calling task, which stops the writer part-way.
            try await StateStore.cancellableDetached {
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if isTemporary { try StateStore.ensureScratchSpace(for: StateStore.folderBytes(root)) }
                _ = try UDFImageWriter.build(folder: root, output: target, label: label, leaveOut: BDMVFolderCheck.leftOut)
            }
        } catch {
            // The temporary folder is the caller's to remove only once this returns it.
            if isTemporary { try? FileManager.default.removeItem(at: target.deletingLastPathComponent()) }
            throw error
        }
        return target
    }

    /// Total size of the files under `root`.
    nonisolated static func folderBytes(_ root: URL) -> Int64 {
        let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.fileSizeKey])
        var total: Int64 = 0
        while let url = walker?.nextObject() as? URL {
            total += Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return total
    }

    /// A short report for a destination that didn't burn (or, with `ok`, that only wrote a file).
    func refusalReport(_ summary: String, title: String = "Nothing Was Written", ok: Bool = false) -> BurnSessionReport {
        BurnSessionReport(
            isSuccess: ok, title: title, summary: summary, driveModel: "—", firmwareRevision: "—",
            mediaFormattedName: "—", volumeName: discVolumeTitle, sectorsWrittenLBA: 0, bytesWritten: 0,
            averageSpeedText: "—", peakSpeedText: "—", elapsedDurationText: "00:00",
            diagnosticAdvice: "See Help › Krouton User Manual for what each format can do today."
        )
    }
}

struct BluRayRootError: Error, Equatable {
    let message: String
}
