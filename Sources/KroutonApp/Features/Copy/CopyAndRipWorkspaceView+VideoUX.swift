import Foundation
import OpticalCore
import SwiftUI
import VideoKit

// MARK: - CopyAndRipWorkspaceView — VideoUX

extension CopyAndRipWorkspaceView {
    func promptForCopySourceOrFolder(isAudioRipTask: Bool) {
        StageImporterBridge.shared.presentImporter(allowedTypes: [.folder], allowsMultiple: false) { urls in
            guard let url = urls.first else { return }
            let fm = FileManager.default
            if fm.fileExists(atPath: url.appendingPathComponent(".TOC.plist").path) {
                copySourceOverrideLabel = url.path
                rescanOpticalDiscForCopyTask(isAudioRipTask: true, fetchMetadata: true)
            } else if !isAudioRipTask && (
                url.lastPathComponent.uppercased() == "VIDEO_TS" ||
                url.lastPathComponent.uppercased() == "BDMV" ||
                fm.fileExists(atPath: url.appendingPathComponent("VIDEO_TS").path) ||
                fm.fileExists(atPath: url.appendingPathComponent("BDMV").path) ||
                url.path.hasPrefix("/Volumes/")
            ) {
                copySourceOverrideLabel = url.path
                rescanOpticalDiscForCopyTask(isAudioRipTask: false, fetchMetadata: false)
            } else {
                copyOutputFolderPath = url.path
                copyStatusBanner = "Output folder set to \(url.path)"
            }
        }
    }

    /// The banner's text. A sector copy reports through the rescue engine that does it.
    func copyBannerText(isShrinkTask: Bool) -> String {
        isShrinkTask && store.rescue.isRunning ? store.rescue.status : copyStatusBanner
    }

    /// Where the disc in the selected drive is mounted, or nil when nothing from it is.
    private var selectedDriveVolume: URL? {
        // The drive as last refreshed: the one this view was drawn with can be older.
        let drives = WindowRouter.shared.driveController.availableDrives
        let drive = drives.first { $0.id == primarySelectedDrive?.id } ?? primarySelectedDrive
        guard let volume = drive?.mountedVolumes.first(where: { !$0.isAudioCD }),
              FileManager.default.fileExists(atPath: volume.mountPath) else { return nil }
        return URL(fileURLWithPath: volume.mountPath)
    }

    /// Scans the disc in the selected drive again before a copy, in case it was swapped since the
    /// last scan. Only that drive's volume counts, never another disk's. The drives are refreshed
    /// first, since that waits while another drive is working.
    private func noticeChangedDisc() {
        store.refreshOpticalDrives()
        guard copySourceOverrideLabel.isEmpty, let volume = selectedDriveVolume else { return }
        showScannedDisc(OpticalDiscVolumeScanner.scanVolume(at: volume))
    }

    /// Shows `disc` as the one to copy or extract. Another disc than before gets its titles
    /// selected, and doesn't keep the bitrate worked out for shrinking the last one.
    func showScannedDisc(_ disc: ScannedOpticalVideoDisc) {
        let isSame = scannedVideoDisc.map { isSameDisc($0, disc) } ?? false
        scannedVideoDisc = disc
        videoExtractTitles = disc.titles
        guard !isSame else { return }
        shrinkRetryKbps = nil
        videoExtractSelectedTitles = Set(disc.titles.map(\.id))
    }

    private func isSameDisc(_ one: ScannedOpticalVideoDisc, _ other: ScannedOpticalVideoDisc) -> Bool {
        one.mountPath == other.mountPath && one.totalBytes == other.totalBytes && one.titles == other.titles
    }

    /// False, with the new disc's titles on screen, when the disc they were read from was changed:
    /// its list would save only part of another disc's titles. A folder chosen with "Folder…" stays.
    private func showsInsertedVideoDisc() -> Bool {
        guard copySourceOverrideLabel.isEmpty, let shown = scannedVideoDisc else { return true }
        if isSameDisc(OpticalDiscVolumeScanner.scanVolume(at: URL(fileURLWithPath: shown.mountPath)), shown) { return true }
        rescanOpticalDiscForCopyTask(isAudioRipTask: false)
        if scannedVideoDisc != nil {
            copyStatusBanner = KroutonL10n.tr("The disc was changed. Check its titles, then extract again.")
        }
        return false
    }

    /// The name for a sector copy of the disc in the selected drive: its volume's, or, when a copy
    /// that stopped left the disc unmounted, the name that copy had. Never another disk's, which a
    /// scan of everything mounted can find.
    private var sectorCopyName: String? {
        selectedDriveVolume?.lastPathComponent ?? store.rescue.duplicatedDiscNames[primarySelectedDrive?.id ?? ""]
    }

    /// Copies every sector of the disc in the drive to the Desktop, named after its volume. The
    /// banner ends with what the rescue engine says, which gives the image's name.
    private func startSectorCopy() {
        let rescue = store.rescue
        guard !rescue.isRunning else {
            copyStatusBanner = "A rescue or copy is already reading a disc."
            return
        }
        guard let name = sectorCopyName else {
            copyStatusBanner = "No disc from the selected drive is mounted. Eject the disc and insert it again, or use Rescue a Damaged Disc."
            return
        }
        let driveKey = primarySelectedDrive?.id ?? ""
        rescue.duplicatedDiscNames[driveKey] = name
        rescue.outputFolder = URL(fileURLWithPath: ("~/Desktop" as NSString).expandingTildeInPath)
        rescue.imageName = name.replacingOccurrences(of: "/", with: "-")
        rescue.retryPasses = 1
        copyStatusBanner = "Copying every sector of \(name) to the Desktop…"
        let run = rescue.start(driveID: primarySelectedDrive?.id, driveController: WindowRouter.shared.driveController)
        Task { @MainActor in
            await run?.value
            // Nothing is left to carry on, so the name isn't kept for the next disc.
            if rescue.lastRunCopiedEverySector { rescue.duplicatedDiscNames[driveKey] = nil }
            copyStatusBanner = rescue.status
        }
    }

    func startVideoOrDiscExtraction(isShrinkTask: Bool) {
        guard !isRippingCD else { return }
        if isShrinkTask { noticeChangedDisc() } else if !showsInsertedVideoDisc() { return }
        let disc = scannedVideoDisc ?? OpticalDiscVolumeScanner.scanMountedVideoOrDataDisc(preferredPath: copySourceOverrideLabel)
        guard let activeDisc = disc else {
            if isShrinkTask, copySourceOverrideLabel.isEmpty, sectorCopyName != nil {
                // A copy that stopped left its disc unmounted: carry on with it.
                startSectorCopy()
                return
            }
            copyStatusBanner = "Insert a Video/Data disc or click 'Folder...' to select a VIDEO_TS, BDMV, or volume directory first."
            return
        }
        scannedVideoDisc = activeDisc

        // Duplicate Disc from a drive, without shrinking, is a sector copy: the rescue engine
        // (`MMCSectorSource` + `DiscRescuer`) reads every 2,048-byte sector into an .iso,
        // so boot records, UDF 2.50 and file order survive. Only the DVD-9 shrink, and a folder
        // chosen with "Folder…", re-master the files with `hdiutil makehybrid`; so does a DVD-Video
        // copied without its menus, since its navigation files are rewritten.
        let wantsShrink = store.fitToDiscDVD9Shrink && activeDisc.totalBytes > 4_700_000_000 && activeDisc.discKind.contains("VIDEO_TS")
        let stripsMenus = !store.preserveMenusAndExtras && activeDisc.discKind.contains("VIDEO_TS")
        if isShrinkTask, !wantsShrink, !stripsMenus, copySourceOverrideLabel.isEmpty {
            startSectorCopy()
            return
        }

        let token = RipCancelToken()
        ripCancelToken = token
        isRippingCD = true
        ripProgressFraction = 0.02

        if isShrinkTask {
            let destDir = URL(fileURLWithPath: ("~/Desktop" as NSString).expandingTildeInPath)
            let safeName = activeDisc.volumeLabel.replacingOccurrences(of: " ", with: "_")
            // An image already on the Desktop is kept: this one gets a name nothing has, now and
            // again when it is moved into place, which can be hours later.
            let isoURL = URL(fileURLWithPath: FreeFileName.first(for: destDir.appendingPathComponent("\(safeName).iso").path))
            let shouldShrink = wantsShrink
            let preserveMenus = store.preserveMenusAndExtras
            let retryKbps = shouldShrink ? shrinkRetryKbps : nil
            shrinkRetryKbps = nil
            copyStatusBanner = shouldShrink
                ? "Re-encoding DVD-9 -> DVD-5 chapter by chapter\(retryKbps.map { " at \($0) kbps" } ?? ""), then building \(isoURL.lastPathComponent)..."
                : preserveMenus
                    ? "Building a hybrid UDF/ISO image of the folder's files: \(isoURL.lastPathComponent)..."
                    : "Removing the menus so the disc plays every title, then building \(isoURL.lastPathComponent)..."

            Task.detached(priority: .userInitiated) {
                do {
                    var sourceToImage = URL(fileURLWithPath: activeDisc.mountPath)
                    var tempShrinkRoot: URL? = nil
                    var usedKbps: Int? = nil
                    if shouldShrink {
                        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonDVDShrink_\(UUID().uuidString)")
                        tempShrinkRoot = tmp
                        let vtsIn = URL(fileURLWithPath: activeDisc.mountPath).appendingPathComponent("VIDEO_TS")
                        let vtsOut = tmp.appendingPathComponent("VIDEO_TS")
                        usedKbps = try VideoDiscPlanner.executeDVD9ToDVD5ShrinkOnDisk(
                            sourceVideoTSDirectory: FileManager.default.fileExists(atPath: vtsIn.path) ? vtsIn : URL(fileURLWithPath: activeDisc.mountPath),
                            outputVideoTSDirectory: vtsOut,
                            preserveMenus: preserveMenus,
                            videoKbps: retryKbps
                        ).videoKbps
                        sourceToImage = tmp
                    } else if !preserveMenus {
                        // No re-encode needed: copy the disc without its menus, playing every title in order.
                        let vtsIn = URL(fileURLWithPath: activeDisc.mountPath).appendingPathComponent("VIDEO_TS")
                        if FileManager.default.fileExists(atPath: vtsIn.appendingPathComponent("VIDEO_TS.IFO").path) {
                            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonDVDPlayAll_\(UUID().uuidString)")
                            tempShrinkRoot = tmp
                            _ = try VideoDiscPlanner.copyDVDWithoutMenus(
                                sourceVideoTSDirectory: vtsIn,
                                outputVideoTSDirectory: tmp.appendingPathComponent("VIDEO_TS")
                            )
                            sourceToImage = tmp
                        }
                    }
                    defer {
                        if let tmp = tempShrinkRoot { try? FileManager.default.removeItem(at: tmp) }
                    }
                    let output = try OutputFileReplacement.begin(replacing: [isoURL])
                    defer { output.discard() }
                    let writtenBytes = try OpticalDiscVolumeScanner.buildOpticalISOImage(
                        sourceDirectory: sourceToImage,
                        outputISOURL: output.stagedURL(for: isoURL),
                        volumeLabel: activeDisc.volumeLabel
                    )
                    let sizeStr = ByteCountFormatter.string(fromByteCount: writtenBytes, countStyle: .file)
                    // A shrunk image must fit the single-layer blank it was made for.
                    let dvd5Bytes = VideoTargetMedium.dvd5SingleLayer.capacityBytes
                    if let usedKbps, writtenBytes > dvd5Bytes {
                        let retry = usedKbps * 95 / 100
                        let limitStr = ByteCountFormatter.string(fromByteCount: dvd5Bytes, countStyle: .file)
                        await MainActor.run {
                            isRippingCD = false
                            ripProgressFraction = 0.0
                            shrinkRetryKbps = retry
                            copyStatusBanner = "The shrunk image came to \(sizeStr), more than the \(limitStr) a DVD-5 holds, so it wasn't kept. Shrink again at \(retry) kbps to fit."
                        }
                        return
                    }
                    let savedPath = try output.commitReplacingNothing().first?.path ?? isoURL.path
                    await MainActor.run {
                        isRippingCD = false
                        ripProgressFraction = 1.0
                        copyStatusBanner = "Created \(savedPath) (\(sizeStr))"
                    }
                } catch {
                    let suggested: Int?
                    if case .outputTooLarge(_, _, let kbps)? = error as? VideoShrinkError { suggested = kbps } else { suggested = nil }
                    await MainActor.run {
                        isRippingCD = false
                        ripProgressFraction = 0.0
                        shrinkRetryKbps = suggested
                        copyStatusBanner = "ISO Creation Failed: \(error.localizedDescription)"
                    }
                }
            }
        } else {
            let selectedIDs = videoExtractSelectedTitles
            let chosenTitles = activeDisc.titles.filter { selectedIDs.contains($0.id) && $0.seconds >= videoExtractMinSeconds }
            guard !chosenTitles.isEmpty else {
                isRippingCD = false
                copyStatusBanner = "Select at least one video title to extract."
                return
            }
            let outRoot = URL(fileURLWithPath: ("~/Movies/Krouton Extracts" as NSString).expandingTildeInPath)
            let ffmpeg = videoExtractMode.contains("MKV") ? OpticalDiscVolumeScanner.locateFFmpeg() : nil
            let chosenIDs = Set(chosenTitles.map(\.id))
            let outputs = OpticalDiscVolumeScanner.outputURLs(
                titles: activeDisc.titleSegmentURLs.filter { chosenIDs.contains($0.key) },
                asMKV: ffmpeg != nil, volumeLabel: activeDisc.volumeLabel, in: outRoot)
            copyStatusBanner = ffmpeg == nil
                ? "Extracting \(chosenTitles.count) title(s) from \(activeDisc.volumeLabel) as MPEG files (install ffmpeg for MKV)..."
                : "Remuxing \(chosenTitles.count) title(s) from \(activeDisc.volumeLabel) to MKV..."

            Task.detached(priority: .userInitiated) {
                var failedTitles: [String] = []
                var firstProblem = ""
                var extractedCount = 0
                var totalWritten: Int64 = 0
                var savedFolder = outRoot
                let countD = Double(chosenTitles.count)
                for (idx, item) in chosenTitles.enumerated() {
                    if token.isCancelled { break }
                    guard let segments = activeDisc.titleSegmentURLs[item.id], !segments.isEmpty,
                          let output = outputs[item.id] else { continue }
                    do {
                        let saved: (outputURL: URL, bytesWritten: Int64)
                        if let ffmpeg {
                            Task { @MainActor in ripProgressFraction = (Double(idx) + 0.5) / countD }
                            saved = try OpticalDiscVolumeScanner.remuxTitleToMKV(
                                segments: segments, outputURL: output, ffmpegURL: ffmpeg, shouldCancel: { token.isCancelled })
                        } else {
                            saved = try OpticalDiscVolumeScanner.extractTitleSegments(
                                segments, to: output,
                                shouldCancel: { token.isCancelled },
                                onProgress: { frac in
                                    let overall = (Double(idx) + frac) / countD
                                    Task { @MainActor in ripProgressFraction = overall }
                                }
                            )
                        }
                        extractedCount += 1
                        totalWritten += saved.bytesWritten
                        savedFolder = saved.outputURL.deletingLastPathComponent()
                    } catch {
                        // One damaged title (a trailer) doesn't keep the film after it from being saved.
                        if failedTitles.isEmpty { firstProblem = error.localizedDescription }
                        failedTitles.append(item.id)
                    }
                }
                let sizeStr = ByteCountFormatter.string(fromByteCount: totalWritten, countStyle: .file)
                let failed = failedTitles.joined(separator: ", "), problem = firstProblem
                let folderPath = savedFolder.path
                await MainActor.run {
                    isRippingCD = false
                    ripProgressFraction = extractedCount > 0 ? 1.0 : 0.0
                    if token.isCancelled {
                        copyStatusBanner = "Canceled video extraction."
                    } else if !failed.isEmpty {
                        copyStatusBanner = "Extracted \(extractedCount) title(s) (\(sizeStr)) to \(folderPath). Not saved: \(failed). \(problem)"
                    } else {
                        copyStatusBanner = "Extracted \(extractedCount) title(s) (\(sizeStr)) to \(folderPath)"
                    }
                }
            }
        }
    }

}
