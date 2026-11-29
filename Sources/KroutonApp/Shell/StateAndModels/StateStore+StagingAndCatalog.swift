import AudioKit
import CryptoKit
import DriveKit
import Foundation
import ImageKit
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - StateStore — Staging and the Format Catalogue

/// What a batch of added files turned out to be: what the workspace takes (audio folders
/// opened up into their tracks), each read as a staged entry, and the names it refused.
struct StagedURLScan: Sendable {
    var compatibleURLs: [URL] = []
    var entries: [StagedFileEntry] = []
    var rejectedNames: [String] = []
}

@MainActor
extension StateStore {
    func toggleFormatVisibility(id: String) {
        if let idx = discFormats.firstIndex(where: { $0.id == id }) {
            discFormats[idx].showInTaskChooser.toggle()
        }
    }

    func activeFormatSpec() -> OpticalWorkflowSpec {
        discFormats.first(where: { $0.id == selectedTaskID }) ?? discFormats[0]
    }

    // MARK: - Reading What Was Added

    /// The files with `allowedExtensions` (any, when empty) in `dirURL` and below, files before
    /// subfolders, each level in Finder's name order.
    nonisolated static func expandAudioFilesInDirectory(_ dirURL: URL, allowedExtensions: Set<String>) -> [URL] {
        guard let children = try? FileManager.default.contentsOfDirectory(
            at: dirURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        let sorted = children.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }

        var directFiles: [URL] = []
        var subDirs: [URL] = []
        for child in sorted {
            var isSubDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: child.path, isDirectory: &isSubDir), isSubDir.boolValue {
                subDirs.append(child)
            } else if allowedExtensions.isEmpty || allowedExtensions.contains(child.pathExtension.lowercased()) {
                directFiles.append(child)
            }
        }

        var result = directFiles
        for subDir in subDirs {
            result.append(contentsOf: expandAudioFilesInDirectory(subDir, allowedExtensions: allowedExtensions))
        }
        return result
    }

    /// True when `dirURL` or a folder below it holds a visible file with one of
    /// `allowedExtensions`; stops at the first one.
    nonisolated static func folderContainsFile(_ dirURL: URL, allowedExtensions: Set<String>) -> Bool {
        guard let walk = FileManager.default.enumerator(at: dirURL, includingPropertiesForKeys: [.isDirectoryKey],
                                                        options: [.skipsHiddenFiles]) else { return false }
        for case let child as URL in walk where allowedExtensions.contains(child.pathExtension.lowercased()) {
            if (try? child.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true { return true }
        }
        return false
    }

    /// Whether `spec`'s workspace takes `url`. Reads the disk (an audio folder is searched for
    /// audio files), so call it off the main actor.
    nonisolated static func isURLCompatible(_ url: URL, for spec: OpticalWorkflowSpec) -> Bool {
        var isDir: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir)
        let ext = url.pathExtension.lowercased()
        let allowed = spec.allowedFileExtensions
        if allowed.isEmpty {
            return true // Data & Archival discs accept any file or folder
        }
        if isDir.boolValue && exists {
            if spec.filterGroup == .audio {
                return folderContainsFile(url, allowedExtensions: Set(allowed))
            }
            if !spec.allowsDirectorySelection { return false }
            let dirName = url.lastPathComponent.uppercased()
            if spec.filterGroup == .video && (dirName == "VIDEO_TS" || dirName == "BDMV") {
                return true
            }
            // The folder that holds an authored disc, as the manual asks for: MOVIE/BDMV, MOVIE/VIDEO_TS.
            if spec.filterGroup == .video, let children = try? FileManager.default.contentsOfDirectory(atPath: url.path),
               children.contains(where: { ["VIDEO_TS", "BDMV"].contains($0.uppercased()) }) {
                return true
            }
            if let children = try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
                return children.contains { allowed.contains($0.pathExtension.lowercased()) }
            }
            return false
        }
        return allowed.contains(ext)
    }

    /// Sorts `urls` by name, checks each against `spec` when `checksFormat` (the Burn tab), and
    /// reads every one it takes. Walks folders, so it runs off the main actor.
    nonisolated static func scanForStaging(_ urls: [URL], spec: OpticalWorkflowSpec, checksFormat: Bool) -> StagedURLScan {
        var scan = StagedURLScan()
        let allowedSet = Set(spec.allowedFileExtensions)
        let sortedInput = urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        for u in sortedInput {
            var isDir: ObjCBool = false
            let exists = FileManager.default.fileExists(atPath: u.path, isDirectory: &isDir)
            if checksFormat && spec.filterGroup == .audio && exists && isDir.boolValue {
                let expanded = expandAudioFilesInDirectory(u, allowedExtensions: allowedSet)
                if expanded.isEmpty {
                    scan.rejectedNames.append(u.lastPathComponent)
                } else {
                    scan.compatibleURLs.append(contentsOf: expanded)
                }
            } else if checksFormat && !isURLCompatible(u, for: spec) {
                scan.rejectedNames.append(u.lastPathComponent)
            } else {
                scan.compatibleURLs.append(u)
            }
        }
        var read: [URL: StagedFileEntry] = [:]
        scan.entries = scan.compatibleURLs.map { url in
            if let entry = read[url] { return entry }
            let entry = DriveController.inspectFileOrFolder(url: url)
            read[url] = entry
            return entry
        }
        return scan
    }

    // MARK: - Staging and Purging

    /// Removes the staged files the chosen Burn task can't take. The check reads the disk (an
    /// audio folder is searched for tracks), so it runs off the main actor, after any files
    /// still being added.
    func purgeIncompatibleStagedFilesForCurrentTask() {
        guard selectedCategory == .burn else { return }
        let spec = activeFormatSpec()
        guard !spec.allowedFileExtensions.isEmpty else { return }
        let taskID = selectedTaskID
        let previous = stagingTask
        stagingTask = Task { @MainActor [weak self] in
            if let previous { await previous.value }
            guard let candidates = self?.stagedFiles.map(\.url), !candidates.isEmpty else { return }
            let incompatible = await Task.detached(priority: .userInitiated) {
                Set(candidates.filter { !StateStore.isURLCompatible($0, for: spec) })
            }.value
            // A later task switch purges for its own task.
            guard let self, !incompatible.isEmpty, self.selectedCategory == .burn, self.selectedTaskID == taskID else { return }
            let beforeCount = self.stagedFiles.count
            self.stagedFiles.removeAll { incompatible.contains($0.url) }
            if self.stagedFiles.count < beforeCount {
                self.stagedDepotItemID = nil
            }
        }
    }

    /// Stages dropped or chosen files. Folders are read off the main actor; the files land in
    /// the order they were added, after any batch still being read. Await the returned task to
    /// act on the result (`rejectedDropNotice`, `stagedFiles`).
    @discardableResult
    func addStagedURLs(_ urls: [URL]) -> Task<Void, Never> {
        let spec = activeFormatSpec()
        let taskID = selectedTaskID
        let checksFormat = selectedCategory == .burn
        let previous = stagingTask
        let task = Task { @MainActor [weak self] in
            if let previous { await previous.value }
            let scan = await Task.detached(priority: .userInitiated) {
                StateStore.scanForStaging(urls, spec: spec, checksFormat: checksFormat)
            }.value
            self?.applyStagedURLScan(scan, spec: spec, addedForTaskID: taskID)
        }
        stagingTask = task
        return task
    }

    /// Stages files opened from Finder (a double-click, a drop on the Dock icon), as they are and
    /// without the task's format check; a disc image opens Burn Disc Image. The files are read
    /// off the main actor and land after any batch still being read, in the order given.
    @discardableResult
    func stageOpenedFiles(_ urls: [URL]) -> Task<Void, Never> {
        let previous = stagingTask
        let task = Task { @MainActor [weak self] in
            if let previous { await previous.value }
            let entries = await StateStore.inspectedOffMain(existing: urls)
            guard let self else { return }
            for entry in entries {
                if Self.opensAsDiscImage(entry.url) {
                    self.selectedCategory = .burn
                    self.selectedTaskID = FormatID.imageBurn.rawValue
                }
                if !self.stagedFiles.contains(where: { $0.url.standardizedFileURL == entry.url.standardizedFileURL }) {
                    self.stagedFiles.append(entry)
                }
            }
        }
        stagingTask = task
        return task
    }

    /// Whether a file opened from Finder is a disc image, which opens Burn Disc Image.
    nonisolated static func opensAsDiscImage(_ url: URL) -> Bool {
        ["iso", "dmg", "cdr", "bin", "cue", "mds", "nrg"].contains(url.pathExtension.lowercased())
    }

    private func applyStagedURLScan(_ scan: StagedURLScan, spec: OpticalWorkflowSpec, addedForTaskID taskID: String) {
        if !scan.rejectedNames.isEmpty {
            let joined = scan.rejectedNames.prefix(2).joined(separator: ", ")
            rejectedDropNotice = "Rejected \(joined): \(spec.technicalName) only accepts \(spec.expectedMediaDescription)."
            OSDesktopBridge.playAcousticCue()
            announceForVoiceOver(rejectedDropNotice ?? "Incompatible file rejected")
        } else {
            rejectedDropNotice = nil
        }
        guard !scan.compatibleURLs.isEmpty else { return }
        var staged = (spec.id == "image-burn" || spec.filterGroup == .console) ? [] : stagedFiles
        for entry in scan.entries where !staged.contains(where: { $0.url == entry.url }) {
            staged.append(entry)
        }
        stagedFiles = staged
        if spec.filterGroup == .audio {
            audioController.add(scan.compatibleURLs)
        }
        // The task changed while the files were read: keep only what the new one takes.
        if selectedTaskID != taskID {
            purgeIncompatibleStagedFilesForCurrentTask()
        }
    }

    func removeStagedFile(id: UUID) {
        stagedFiles.removeAll { $0.id == id }
        audioController.remove(id)
    }

    func toggleMacVisibility(id: UUID) {
        guard let idx = stagedFiles.firstIndex(where: { $0.id == id }) else { return }
        stagedFiles[idx].showOnMac.toggle()
        if !stagedFiles[idx].showOnMac && !stagedFiles[idx].showOnPC {
            stagedFiles[idx].showOnPC = true
        }
    }

    func togglePCVisibility(id: UUID) {
        guard let idx = stagedFiles.firstIndex(where: { $0.id == id }) else { return }
        stagedFiles[idx].showOnPC.toggle()
        if !stagedFiles[idx].showOnPC && !stagedFiles[idx].showOnMac {
            stagedFiles[idx].showOnMac = true
        }
    }

    func enableCurrentTaskChooserFormat() {
        if let idx = discFormats.firstIndex(where: { $0.id == selectedTaskID }) {
            discFormats[idx].showInTaskChooser = true
        }
    }

    var resolvedFolderIconColor: Color {
        self.folderColorMode.resolvedFolderColor(accent: activeAccent)
    }

    func announceForVoiceOver(_ message: String) {
        guard self.voiceOverSpokenTelemetry else { return }
        OSDesktopBridge.postVoiceOverAnnouncement(message)
    }


    func parseSizeDisplayToBytes(_ sizeDisplay: String) -> Int64 {
        let parts = sizeDisplay.split(separator: " ")
        guard let val = Double(parts.first ?? "0") else { return 0 }
        if sizeDisplay.uppercased().contains("GB") {
            return Int64(val * 1_000_000_000)
        } else if sizeDisplay.uppercased().contains("MB") {
            return Int64(val * 1_000_000)
        }
        return 0
    }

    /// Converts a staged image: .dmg ⇄ .iso/.cdr with `hdiutil convert`, .bin/.cue ⇄ .iso with
    /// Krouton's sector converter. Both hold the bank, so Abort stops them part-way and the
    /// partial file is deleted. The converted file is read off the main actor.
    func convertStagedBinOrIso(id: UUID) {
        guard let idx = stagedFiles.firstIndex(where: { $0.id == id }) else { return }
        let entry = stagedFiles[idx]
        let lower = entry.name.lowercased()
        let driveController = WindowRouter.shared.driveController
        Task { @MainActor in
            if lower.hasSuffix(".dmg") || lower.hasSuffix(".cdr") {
                let outExt = lower.hasSuffix(".dmg") ? "iso" : "dmg"
                let source = entry.url
                let outURL = entry.url.deletingPathExtension().appendingPathExtension(outExt)
                let result = await driveController.runStoppableBankWork("Converting \(entry.name)...") { cancellation in
                    try DiscImageInspector.convertDiskImageWithHdiutil(sourceURL: source, outputURL: outURL, cancellation: cancellation)
                }
                switch result {
                case .success:
                    let converted = await Self.inspectedOffMain(outURL)
                    if let currentIdx = stagedFiles.firstIndex(where: { $0.id == id }) {
                        stagedFiles[currentIdx] = converted
                        announceForVoiceOver("Converted to \(outURL.lastPathComponent)")
                    }
                case .failure(is CancellationError):
                    rejectedDropNotice = "Stopped converting \(entry.name). The partial image was deleted."
                case .failure(let error):
                    rejectedDropNotice = error.localizedDescription
                }
                return
            }
            let (outputURL, report) = await driveController.convertBinAndIsoSectorImage(sourceURL: entry.url)
            guard report.isSuccess, let outURL = outputURL,
                  let converted = await Self.inspectedOffMain(existing: [outURL]).first else {
                rejectedDropNotice = report.summary
                return
            }
            if let currentIdx = stagedFiles.firstIndex(where: { $0.id == id }) {
                stagedFiles[currentIdx] = converted
                announceForVoiceOver(report.title)
            }
        }
    }

    /// Mounts a disc image in Finder with `hdiutil attach`, off the main actor. It holds the bank
    /// while hdiutil runs (an image's checksums can take minutes to check), so Abort stops it.
    /// - Returns: the line the Disc Image Inspector shows.
    func mountImageInFinder(_ url: URL) async -> String {
        let result = await WindowRouter.shared.driveController.runStoppableBankWork("Mounting \(url.lastPathComponent)...") { cancellation in
            try DiscImageInspector.mountDiskImageInFinder(url: url, cancellation: cancellation)
        }
        switch result {
        case .success(let volume): return "Mounted: \(volume)"
        case .failure(is CancellationError): return "Stopped mounting \(url.lastPathComponent)."
        case .failure(let error): return error.localizedDescription
        }
    }

    // Depot downloads and staging live in StateStore+DepotFeed.swift.
}

// MARK: - Staged files -> hybrid disc image

@MainActor
extension StateStore {
    // MARK: - Shared Data Disc Spanning Helpers

    func resolvedDataDiscMedium(forFormatID formatID: String) -> SpanningDiscMedium {
        let allowed = SpanningDiscMedium.allowedMedia(forFormatID: formatID)
        let spec = discFormats.first(where: { $0.id == formatID })
        if spec?.workspaceKind == .redBookAudio {
            let audioMed = audioController.project.targetDiscMedium
            if allowed.contains(audioMed) { return audioMed }
        }
        if let saved = targetDiscMediumByTask[formatID], allowed.contains(saved) {
            return saved
        }
        let def = SpanningDiscMedium.defaultMedium(forFormatID: formatID)
        if allowed.contains(def) { return def }
        return allowed.first ?? .dvd5Single
    }

    func setTargetDiscMedium(_ medium: SpanningDiscMedium, forFormatID formatID: String) {
        let allowed = SpanningDiscMedium.allowedMedia(forFormatID: formatID)
        let resolved = allowed.contains(medium) ? medium : SpanningDiscMedium.defaultMedium(forFormatID: formatID)
        targetDiscMediumByTask[formatID] = resolved
        let spec = discFormats.first(where: { $0.id == formatID })
        if spec?.workspaceKind == .redBookAudio {
            audioController.targetDiscMediumBinding.wrappedValue = resolved
        }
    }

    func targetDiscMediumBinding(forFormatID formatID: String) -> Binding<SpanningDiscMedium> {
        Binding(
            get: { [weak self] in
                self?.resolvedDataDiscMedium(forFormatID: formatID) ?? SpanningDiscMedium.defaultMedium(forFormatID: formatID)
            },
            set: { [weak self] newMed in
                self?.setTargetDiscMedium(newMed, forFormatID: formatID)
            }
        )
    }

    func dataDiscPlan(forFormatID formatID: String) -> DiscPlan<StagedFileEntry> {
        let medium = resolvedDataDiscMedium(forFormatID: formatID)
        return DiscPlanner<StagedFileEntry>(dataMedium: medium).plan(stagedFiles)
    }

    func toggleDataManualDiscBreak(before entryID: UUID) {
        stagedFiles.toggleManualDiscBreak(before: entryID)
    }

    func dataDiscVolumeBinding(forDisc discNumber: Int) -> Binding<String> {
        Binding(
            get: { [weak self] in self?.dataDiscVolumeOverrides[discNumber] ?? "" },
            set: { [weak self] newValue in
                let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.isEmpty {
                    self?.dataDiscVolumeOverrides.removeValue(forKey: discNumber)
                } else {
                    self?.dataDiscVolumeOverrides[discNumber] = newValue
                }
            }
        )
    }
}
