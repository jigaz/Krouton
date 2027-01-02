import AudioKit
import DriveKit
import Foundation
import OpticalCore

// MARK: - StateStore — Saving a Disc Image File Card's Images

/// Programmer's notes: a Disc Image File card (in Burn) writes one image per disc of the deck's
/// plan (`DiscImageSet.jobs`), each built as a burner card builds that disc
/// (`plannedDisc(number:of:volumeLabel:changed:)`): an Audio CD disc's tracks and album details
/// as a .cue/.bin, a data disc's files as an .iso, .dmg or .cdr. A deck that fits one disc keeps
/// the card's file name. Nothing already saved is replaced: when a file with one of the names is
/// there, the images get a number ("Backup 2.iso") and the report says so. Each image is written
/// beside its final name and moved into place once complete (`OutputFileReplacement`). Abort
/// stops the disc being built and deletes only what it wrote; the discs already finished stay,
/// and the report lists them.
@MainActor
extension StateStore {
    /// The images `card` writes for the deck as it is now: one, or one per disc of a set.
    func discImageJobs(for card: DestinationCard) -> [DiscImageJob] {
        DiscImageSet.jobs(cardPath: card.hardwareOrPath, volumeLabels: activeSpannedDiscLabels())
    }

    /// Why `card` can't save its images (a folder, or no file name), or nil.
    func discImagePathRefusal(for card: DestinationCard) -> String? {
        DiscImageSet.pathRefusal(cardPath: card.hardwareOrPath, volumeLabels: activeSpannedDiscLabels(),
                                 defaultExtension: (defaultDiscImagePath as NSString).pathExtension)
    }

    /// Runs a Disc Image File card: writes every image of `discImageJobs(for:)` in disc order and
    /// sets the report, which lists the files written.
    func saveDiscImageSet(_ target: DestinationCard, driveController: DriveController) async {
        let wanted = discImageJobs(for: target)
        let total = wanted.count
        let started = Date()
        if let refusal = discImagePathRefusal(for: target) ?? DiscImageSet.setRefusal(formatID: activeFormatSpec().formatID, burnSupport: activeBurnSupport,
                                                 discCount: total) {
            driveController.completionReport = imageSaveReport(
                ok: false, title: KroutonL10n.tr("Could Not Save the Disc Images"), summary: refusal, files: [],
                advice: KroutonL10n.tr("Nothing was written."), since: started)
            return
        }
        // Every disc is planned now, before anything is awaited: building an image takes
        // minutes, and the sidebar may show another format or deck by the time a disc's turn comes.
        let planned = plannedImageDiscs(for: wanted)
        if let problem = planned.failure {
            driveController.completionReport = imageSetReport(.failed(disc: problem.disc, reason: problem.message),
                                                              total: total, written: [], since: started)
            return
        }
        let writer = planned.discs.first.map { Self.imageWriter(for: $0) } ?? .diskImageTool
        let jobs = DiscImageSet.jobsReplacingNothing(
            cardPath: target.hardwareOrPath, volumeLabels: wanted.map(\.volumeLabel), writer: writer)
        var renamed = jobs != wanted
        let abortCount = driveController.beginDriveWork(total > 1
            ? String(format: KroutonL10n.tr("Saving %lld disc images..."), Int64(total))
            : String(format: KroutonL10n.tr("Preparing %@ for the Image..."), discVolumeTitle))
        var written: [SavedImageFile] = []
        var outcome = ImageSetOutcome.finished
        discs: for (job, disc) in zip(jobs, planned.discs) {
            guard driveController.abortRequestCount == abortCount else {
                outcome = .stopped(disc: job.number)
                break discs
            }
            if total > 1 {
                driveController.activeJobPhase = String(format: KroutonL10n.tr("Saving disc %lld of %lld (%@)..."),
                                                        Int64(job.number), Int64(total), job.volumeLabel)
                driveController.activeJobProgress = Double(job.number - 1) / Double(total)
            }
            let compress = target.compressAfterCreation
            let result: Result<[URL], any Error> = await driveController.cancelOnAbort { [self] in
                do {
                    return .success(try await self.writeDiscImage(job, disc: disc, compress: compress,
                                                                  driveController: driveController))
                } catch {
                    return .failure(error)
                }
            }
            // The writers remove only their own unfinished files; an image finished before Abort
            // was seen is complete and stays (the next disc's turn reports the stop).
            switch result {
            case .success(let urls):
                renamed = renamed || DiscImageSet.wasRenamed(urls, job: job, writer: writer)
                for url in urls {
                    let bytes = await Self.fileSizeOffMain(url)
                    written.append(SavedImageFile(url: url, bytes: bytes))
                }
            case .failure(let error):
                outcome = driveController.abortRequestCount != abortCount
                    ? .stopped(disc: job.number)
                    : .failed(disc: job.number, reason: error.localizedDescription)
                break discs
            }
        }
        driveController.endDriveWork(since: abortCount)
        driveController.completionReport = imageSetReport(outcome, total: total, written: written, renamed: renamed,
                                                          since: started)
    }

    // MARK: - One Disc's Image

    /// Every disc of `jobs`, planned with the workspace's format and deck as they are now, or
    /// the first disc that can't be planned and why, in the words the report shows.
    func plannedImageDiscs(for jobs: [DiscImageJob]) -> (discs: [PlannedBurnDisc], failure: (disc: Int, message: String)?) {
        var discs: [PlannedBurnDisc] = []
        for job in jobs {
            let planned: Result<PlannedBurnDisc, BurnInputError> = job.total > 1
                ? plannedDisc(number: job.number, of: job.total, volumeLabel: job.volumeLabel,
                              changed: "The disc set changed while its images were being saved. Check the discs, then save the images again.")
                : plannedBurnDisc(for: nil)
            switch planned {
            case .success(let disc): discs.append(disc)
            case .failure(let problem): return (discs, (job.number, problem.message))
            }
        }
        return (discs, nil)
    }

    /// Writes disc `job.number`'s image from `disc`, as planned when the card's turn started, and
    /// returns the files it wrote. They are built in a staging folder beside their final names and
    /// moved there once complete, replacing nothing: a name taken in the meantime gets a number.
    /// Throws the reason, in the words the report shows, when the disc can't be built.
    private func writeDiscImage(_ job: DiscImageJob, disc: PlannedBurnDisc, compress: Bool,
                                driveController: DriveController) async throws -> [URL] {
        if disc.format.support == .bluRayVideo {
            try FileManager.default.createDirectory(at: job.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        let output = try OutputFileReplacement.begin(replacing: [job.url])
        do {
            try await buildDiscImage(job, disc: disc, at: output.stagedURL(for: job.url), compress: compress,
                                     driveController: driveController)
            return try await Task.detached(priority: .userInitiated) { try output.commitReplacingNothing() }.value
        } catch {
            output.discard()
            throw error
        }
    }

    /// Builds `disc`'s image at `staged`, with the extension its writer uses.
    private func buildDiscImage(_ job: DiscImageJob, disc: PlannedBurnDisc, at staged: URL, compress: Bool,
                                driveController: DriveController) async throws {
        func named(_ ext: String) -> URL {
            staged.pathExtension.lowercased() == ext ? staged : staged.deletingPathExtension().appendingPathExtension(ext)
        }
        if let project = disc.audioProject {
            try await writeAudioImage(project, cueURL: named("cue"))
            return
        }
        if disc.format.support == .bluRayVideo {
            // Refused for a set (`DiscImageSet.setRefusal`): the one BDMV folder is one disc.
            switch await bluRayVideoRoot() {
            case .success(let root): _ = try await buildBluRayImage(root: root, output: named("iso"))
            case .failure(let problem): throw BurnInputError(message: problem.message)
            }
            return
        }
        let input = try await burnInputFiles(files: disc.files, volumeLabel: disc.volumeLabel, burnFormat: disc.format,
                                             discTotal: disc.total)
        defer { Self.removeTemporaryItem(input.folder) }
        // Large-file UDF, DVD-Video and Mac OS 9 arrive as a finished image from Krouton's writers.
        if Self.arrivesAsFinishedImage(disc.format), let image = input.files.first?.url {
            try await Self.moveFile(image, to: named(image.pathExtension))
            return
        }
        let report = await driveController.createDiscImageFile(
            stagedFiles: input.files, volumeLabel: disc.volumeLabel,
            outputPathString: staged.path, shownPath: job.url.path, compressImage: compress)
        guard report.isSuccess else { throw BurnInputError(message: report.summary) }
    }

    /// How `writeDiscImage` writes `disc`, for the names its files can get.
    static func imageWriter(for disc: PlannedBurnDisc) -> DiscImageSet.Writer {
        if disc.audioProject != nil { return .audio }
        return disc.format.support == .bluRayVideo || arrivesAsFinishedImage(disc.format) ? .finishedImage : .diskImageTool
    }

    /// Whether `burnInputFiles` returns a finished image for `format` (large-file UDF, DVD-Video,
    /// Mac OS 9), which is saved as it is instead of being put in another image.
    static func arrivesAsFinishedImage(_ format: BurnFormatChoice) -> Bool {
        guard let id = format.formatID else { return false }
        return id.writesUDF250DataImage || id == .dvdVideo || id == .macos9HFS
    }

    /// Renders one disc's tracks, stopping part-way on Abort, and writes them as `cueURL` and
    /// the .bin beside it.
    private func writeAudioImage(_ project: AudioProject, cueURL: URL) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("KroutonAudioImage_\(UUID().uuidString)", isDirectory: true)
        defer { Self.removeTemporaryItem(folder) }
        let tracks = try await Self.cancellableDetached {
            try AudioDiscRenderer.render(project: project, into: folder, isCancelled: { Task.isCancelled })
        }
        try Task.checkCancellation()
        try await Self.cancellableDetached {
            try AudioDiscRenderer.writeBinCue(tracks, project: project, cueURL: cueURL)
        }
        try Task.checkCancellation()
    }
}

// MARK: - The Report

/// How saving a card's images ended.
enum ImageSetOutcome: Equatable, Sendable {
    /// Every image was written.
    case finished
    /// Abort stopped disc `disc`, whose files were deleted.
    case stopped(disc: Int)
    /// Disc `disc` couldn't be built, for `reason`.
    case failed(disc: Int, reason: String)
}

@MainActor
extension StateStore {
    /// The report for a card's images: the files written, or why the save stopped. `renamed`
    /// says that the card's name was in use, so the images got a number.
    func imageSetReport(_ outcome: ImageSetOutcome, total: Int, written: [SavedImageFile],
                        renamed: Bool = false, since started: Date) -> BurnSessionReport {
        let kept = written.isEmpty ? "" : " " + KroutonL10n.tr("The images listed were finished and kept.")
        switch outcome {
        case .finished:
            let title = total > 1
                ? String(format: KroutonL10n.tr("%lld Disc Images Saved"), Int64(total))
                : KroutonL10n.tr("Disc Image Saved")
            let summary = total > 1
                ? String(format: KroutonL10n.tr("Wrote one image for each of the %lld discs, ready for Burn Disc Image."), Int64(total))
                : String(format: KroutonL10n.tr("Wrote %@, ready for Burn Disc Image."), written.first?.name ?? "")
            let note = renamed
                ? " " + KroutonL10n.tr("The name on the card was already in use, so a number was added to it and nothing was replaced.") : ""
            let advice = total > 1
                ? KroutonL10n.tr("Burn the images in disc order with Burn Disc Image, one blank each.")
                : KroutonL10n.tr("Burn it later with Burn Disc Image, here or on another Mac.")
            return imageSaveReport(ok: true, title: title, summary: summary + note, files: written, advice: advice, since: started)
        case .stopped(let disc):
            let summary = total > 1
                ? String(format: KroutonL10n.tr("Abort stopped disc %lld of %lld while its image was being built. The unfinished image was deleted."),
                         Int64(disc), Int64(total))
                : KroutonL10n.tr("Abort stopped the image while it was being built. The unfinished image was deleted.")
            return imageSaveReport(ok: false, title: KroutonL10n.tr("Image Save Stopped"), summary: summary + kept, files: written,
                                   advice: KroutonL10n.tr("Run the card again to save the images."), since: started)
        case .failed(let disc, let reason):
            let summary = total > 1
                ? String(format: KroutonL10n.tr("Disc %lld of %lld couldn't be saved: %@"), Int64(disc), Int64(total), reason)
                : reason
            let title = total > 1 ? KroutonL10n.tr("Could Not Save the Disc Images") : KroutonL10n.tr("Could Not Save the Disc Image")
            return imageSaveReport(ok: false, title: title, summary: summary + kept, files: written,
                                   advice: KroutonL10n.tr("See Help › Krouton User Manual for what each format can do today."),
                                   since: started)
        }
    }

    /// A report for a disc image save: no drive, speed or archival rows, only the files.
    func imageSaveReport(ok: Bool, title: String, summary: String, files: [SavedImageFile], advice: String,
                         since started: Date) -> BurnSessionReport {
        let seconds = max(0, Int(Date().timeIntervalSince(started)))
        return BurnSessionReport(
            isSuccess: ok, title: title, summary: summary, driveModel: "—", firmwareRevision: "—",
            mediaFormattedName: "—", subject: discVolumeTitle, sectorsWritten: 0,
            bytesWritten: files.reduce(Int64(0)) { $0 + $1.bytes },
            averageSpeedText: "—", peakSpeedText: "—",
            elapsedDurationText: String(format: "%02d:%02d", seconds / 60, seconds % 60),
            diagnosticAdvice: advice, savedImageFiles: files)
    }
}
