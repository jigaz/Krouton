import DriveKit
import Foundation
import ImageKit
import OpticalCore
import VideoKit

// MARK: - StateStore — What Actually Goes on the Disc

@MainActor
extension StateStore {
    /// The files a data burn or disc image should carry. Usually the deck as staged; for an MP3
    /// CD, the folder `CarAudioDiscPreparer` builds from it with the workspace's options
    /// (converted, renamed, with a playlist); for M-DISC with PAR2 on, a copy of the deck with
    /// par2 recovery files beside it. Then, on data discs, the Finder layout's `.DS_Store` when
    /// that switch is on, and for the large-file UDF format the whole set as one UDF 2.50 image
    /// (`UDFImageWriter`), which the drive controller burns as an image. `folder` is temporary
    /// and the caller removes it.
    ///
    /// - Parameters:
    ///   - files: the files of one disc of a split deck; the whole deck when nil.
    ///   - volumeLabel: that disc's volume label; the deck's title when nil.
    ///   - burnFormat: the format the burn started with (`PlannedBurnDisc.format`); the
    ///     workspace's format now when nil.
    ///   - discTotal: how many discs the deck's plan has; a lone `.gcm` is renamed only on one.
    func burnInputFiles(
        files: [StagedFileEntry]? = nil, volumeLabel: String? = nil, burnFormat: BurnFormatChoice? = nil,
        discTotal: Int = 1
    ) async throws -> (files: [StagedFileEntry], folder: URL?) {
        let deck = files ?? stagedFiles
        let label = volumeLabel ?? discVolumeTitle
        // Read once, before anything is awaited: the sidebar may change while the files are prepared.
        let choice = burnFormat ?? currentBurnFormat
        guard choice.support != nil else { return (deck, nil) }
        let format = choice.formatID
        var input: (files: [StagedFileEntry], folder: URL?)
        switch format {
        // The MP3 CD is the audio list of Audio CD, in its order; a split deck's disc is as given.
        case .mp3CD:
            let tracks = files == nil
                ? Self.orderedLikeProject(deck, sources: audioController.project.tracks.map(\.source))
                : deck
            input = try await carMP3Files(tracks)
        case .mdiscVault where mdiscParityPercent > 0: input = try await filesWithParity(deck)
        default: input = try await Self.asISONamedImage((deck, nil), discTotal: discTotal)
        }
        if choice.support == .dataDisc, format != .mp3CD, enableCustomFinderLayoutTab {
            input = try await withFinderLayout(input)
        }
        if format?.writesUDF250DataImage == true { input = try await asUDFImage(input, profile: .bluRay, label: label) }
        if format == .macos9HFS { input = try await asHFSImage(input, label: label) }
        if format == .dvdVideo {
            guard let items = await dvdVideoItems(input.files) else {
                throw BurnInputError(message: "Add the folder that holds VIDEO_TS (or VIDEO_TS and AUDIO_TS themselves). Nothing was written.")
            }
            input = try await asUDFImage((items, input.folder), profile: .dvdVideo, label: label)
        }
        return input
    }

    // MARK: - Finder Layout, UDF 2.50 and Renamed Images

    /// Whether `files` is a lone GameCube `.gcm` that is the disc itself, so it is burned as an
    /// image under an `.iso` name: only when the deck is one disc. On one disc of a split data set
    /// the `.gcm` is a file on that disc and keeps its name.
    nonisolated static func burnsLoneGCMAsISO(_ files: [StagedFileEntry], discTotal: Int) -> Bool {
        guard discTotal <= 1, files.count == 1, let only = files.first, !only.isDirectory else { return false }
        return only.url.pathExtension.lowercased() == "gcm"
    }

    /// A GameCube `.gcm` is a plain ISO image under another name; DiscRecording and Krouton
    /// Server go by the name, so a clone named `.iso` is burned instead (instant on APFS; a
    /// full copy elsewhere, so it runs off the main actor).
    private nonisolated static func asISONamedImage(
        _ input: (files: [StagedFileEntry], folder: URL?), discTotal: Int
    ) async throws -> (files: [StagedFileEntry], folder: URL?) {
        guard burnsLoneGCMAsISO(input.files, discTotal: discTotal), let only = input.files.first else { return input }
        let source = only.url
        return try await Task.detached(priority: .userInitiated) { () throws -> (files: [StagedFileEntry], folder: URL?) in
            let folder = FileManager.default.temporaryDirectory
                .appendingPathComponent("KroutonGCM_\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let iso = folder.appendingPathComponent(source.deletingPathExtension().lastPathComponent).appendingPathExtension("iso")
            try FileManager.default.copyItem(at: source, to: iso)
            return ([DriveController.inspectFileOrFolder(url: iso)], folder)
        }.value
    }

    /// Adds the `.DS_Store` that gives the disc's root window the Finder View tab's layout.
    private func withFinderLayout(
        _ input: (files: [StagedFileEntry], folder: URL?)
    ) async throws -> (files: [StagedFileEntry], folder: URL?) {
        let folder = input.folder ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("KroutonLayout_\(UUID().uuidString)", isDirectory: true)
        let names = input.files.map(\.name).filter { !$0.hasPrefix(".") }.sorted()
        let dsStore = finderLayoutBlueprint.serializeDSStore(itemNames: names)
        let entry = try await Task.detached(priority: .userInitiated) { () throws -> StagedFileEntry in
            let layout = folder.appendingPathComponent("Layout", isDirectory: true)
            try FileManager.default.createDirectory(at: layout, withIntermediateDirectories: true)
            let store = layout.appendingPathComponent(".DS_Store")
            try dsStore.write(to: store, options: .atomic)
            return DriveController.inspectFileOrFolder(url: store)
        }.value
        return (input.files.filter { $0.name != ".DS_Store" } + [entry], folder)
    }

    /// Stages the files and writes them as a classic HFS volume in an Apple Partition Map
    /// (`HFSImageWriter`), resource forks and Finder info included, for Mac OS 9 and
    /// earlier. The image is a `.cdr`, which the drive controller burns as it is.
    private func asHFSImage(
        _ input: (files: [StagedFileEntry], folder: URL?), label: String
    ) async throws -> (files: [StagedFileEntry], folder: URL?) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("KroutonHFS_\(UUID().uuidString)", isDirectory: true)
        defer { Self.removeTemporaryItem(input.folder) }
        let tree = folder.appendingPathComponent("Tree", isDirectory: true)
        let items = input.files.map { BurnStageItem(source: $0.url, name: $0.name) }
        if let stagingError = await BurnFolderStager.stage(items, into: tree) {
            Self.removeTemporaryItem(folder)
            throw BurnInputError(message: stagingError)
        }
        let image = folder.appendingPathComponent("disc.cdr")
        do {
            try await Self.ensureScratchSpaceOffMain(for: input.files.reduce(Int64(0)) { $0 + $1.byteSize })
            try await Self.cancellableDetached {
                _ = try HFSImageWriter.build(folder: tree, output: image, label: label)
            }
        } catch {
            Self.removeTemporaryItem(folder)
            throw error
        }
        Self.removeTemporaryItem(tree)
        let imageEntry = await Self.inspectedOffMain(image)
        return ([imageEntry], folder)
    }

    /// The deck's items with VIDEO_TS at the top: a lone folder holding VIDEO_TS stands for its
    /// contents. Nil when there is no VIDEO_TS to put at the top.
    /// The folder's contents are read off the main actor.
    func dvdVideoItems(_ files: [StagedFileEntry]) async -> [StagedFileEntry]? {
        func hasVideoTS(_ entries: [StagedFileEntry]) -> Bool {
            entries.contains { $0.isDirectory && $0.name.uppercased() == "VIDEO_TS" }
        }
        if hasVideoTS(files) { return files }
        guard files.count == 1, let only = files.first, only.isDirectory else { return nil }
        let children = await Self.inspectedChildrenOffMain(of: only.url, visibleOnly: true)
        return hasVideoTS(children) ? children : nil
    }

    /// Stages the files and writes them as one image with Krouton's own writer: UDF 2.50 for
    /// large-file data (any file size; macOS, Windows 10 and later, Linux), or ISO 9660 + UDF
    /// 1.02 with VIDEO_TS in player order for DVD-Video.
    private func asUDFImage(
        _ input: (files: [StagedFileEntry], folder: URL?),
        profile: UDFImageWriter.Profile,
        label: String
    ) async throws -> (files: [StagedFileEntry], folder: URL?) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("KroutonUDF_\(UUID().uuidString)", isDirectory: true)
        defer { Self.removeTemporaryItem(input.folder) }
        let tree = folder.appendingPathComponent("Tree", isDirectory: true)
        let items = input.files.map { BurnStageItem(source: $0.url, name: $0.name) }
        if let stagingError = await BurnFolderStager.stage(items, into: tree) {
            Self.removeTemporaryItem(folder)
            throw BurnInputError(message: stagingError)
        }
        let image = folder.appendingPathComponent("disc.iso")
        do {
            try await Self.ensureScratchSpaceOffMain(for: input.files.reduce(Int64(0)) { $0 + $1.byteSize })
        } catch {
            Self.removeTemporaryItem(folder)
            throw error
        }
        do {
            try await Self.cancellableDetached {
                _ = try UDFImageWriter.build(folder: tree, output: image, label: label, profile: profile)
            }
        } catch {
            Self.removeTemporaryItem(folder)
            throw error
        }
        Self.removeTemporaryItem(tree)
        let imageEntry = await Self.inspectedOffMain(image)
        return ([imageEntry], folder)
    }

    private func filesWithParity(_ deck: [StagedFileEntry]) async throws -> (files: [StagedFileEntry], folder: URL?) {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("KroutonParity_\(UUID().uuidString)", isDirectory: true)
        let tree = folder.appendingPathComponent("Disc", isDirectory: true)
        let items = deck.map { BurnStageItem(source: $0.url, name: $0.name) }
        if let stagingError = await BurnFolderStager.stage(items, into: tree) {
            Self.removeTemporaryItem(folder)
            throw BurnInputError(message: stagingError)
        }
        let percent = Int(mdiscParityPercent)
        // Abort cancels this task, which stops par2 part-way (SIGTERM, then SIGKILL).
        let cancellation = ImageBuildCancellation()
        do {
            try await Self.cancellableDetached(stopping: cancellation) {
                try ParityRecoveryWriter.addRecovery(
                    to: tree, percent: percent, par2: ParityRecoveryWriter.locatePar2(), cancellation: cancellation)
            }
        } catch {
            Self.removeTemporaryItem(folder)
            throw error
        }
        let entries = await Self.inspectedChildrenOffMain(of: tree)
        return (entries, folder)
    }

    private func carMP3Files(_ deck: [StagedFileEntry]) async throws -> (files: [StagedFileEntry], folder: URL?) {
        let sources = deck.map(\.url)
        let options = carAudioOptions
        let project = audioController.project
        let album = project.albumTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let albumArtist = project.albumPerformer.trimmingCharacters(in: .whitespacesAndNewlines)
        // Each track's metadata, keyed by its file; the preparer matches them by file.
        let trackMetadata = Dictionary(grouping: project.tracks, by: { $0.source.standardizedFileURL })
            .mapValues { tracks in
                tracks.map {
                    CarAudioTrackMetadata(
                        title: $0.title, artist: $0.performer,
                        album: album.isEmpty ? nil : album, albumArtist: albumArtist.isEmpty ? nil : albumArtist)
                }
            }
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("KroutonCarMP3_\(UUID().uuidString)", isDirectory: true)
        // Abort cancels this task, which stops ffmpeg part-way and starts no further file.
        let cancellation = ImageBuildCancellation()
        do {
            let tree = try await Self.cancellableDetached(stopping: cancellation) {
                try CarAudioDiscPreparer.prepare(
                    sources: sources, options: options, into: folder.appendingPathComponent("Disc", isDirectory: true),
                    ffmpeg: OpticalDiscVolumeScanner.locateFFmpeg(), trackMetadata: trackMetadata,
                    runTool: { try ImageToolProcess.run(executableURL: $0, arguments: $1, cancellation: cancellation) },
                    isCancelled: { cancellation.isCancelled })
            }
            let entries = await Self.inspectedChildrenOffMain(of: tree)
            return (entries, folder)
        } catch {
            Self.removeTemporaryItem(folder)
            throw error
        }
    }
}

extension StateStore {
    /// Runs `work` on a background thread. Canceling the calling task (Abort, through
    /// `DriveController.cancelOnAbort`) cancels the worker too, so Krouton's image writers,
    /// which check `Task.isCancelled`, stop part-way and remove their partial image, and
    /// cancels `stopping`, which stops a tool run through `ImageToolProcess` (par2, ffmpeg).
    nonisolated static func cancellableDetached<T: Sendable>(
        stopping cancellation: ImageBuildCancellation? = nil,
        _ work: @escaping @Sendable () throws -> T
    ) async throws -> T {
        let worker = Task.detached(priority: .userInitiated) { try work() }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
            cancellation?.cancel()
        }
    }

    /// Stops before building an image the temporary folder's disk can't hold: a 100 GB UHD
    /// Blu-ray needs 100 GB free while it is written, and running out halfway fails late.
    nonisolated static func ensureScratchSpace(for bytes: Int64) throws {
        let tmp = FileManager.default.temporaryDirectory
        guard let free = try? tmp.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage else { return }
        let needed = bytes + bytes / 50 + 268_435_456
        guard needed > free else { return }
        let format = { (n: Int64) in ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
        throw BurnInputError(message: "Building this disc image needs about \(format(needed)) free on the startup disk, and \(format(free)) is free. Free some space and try again. Nothing was written.")
    }
}

/// A problem preparing the files, with the words the report shows.
struct BurnInputError: LocalizedError, Equatable {
    let message: String
    var errorDescription: String? { message }
}
