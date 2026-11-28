import AudioKit
import DriveKit
import Foundation
import NetworkSpool
import OpticalCore
import SwiftUI

// MARK: - StateStore — Running Destination Cards

extension StateStore {
    func executeSingleDestination(
        _ target: DestinationCard,
        driveController: DriveController,
        primarySelectedDrive: OpticalDriveInfo?,
        isAutoLoadedCopy: Bool = false
    ) {
        if driveController.isExecutingQueue {
            guard isAutoLoadedCopy else {
                driveController.abortActiveBurn()
                return
            }
            // The Auto-Load monitor waits for a free bank before it starts a copy, so this is a
            // job that took the bank in the same moment. Say so rather than drop the copies.
            preparedBurnCache.discard(cardID: target.id)
            driveController.endCopyRun(for: copyDriveKey(target, driveController))
            driveController.completionReport = refusalReport(
                "The next copy of \(discVolumeTitle) couldn't start because the drives were busy with another job. Burn the card again for the copies that are left. Nothing was written.",
                title: "Copy Not Started")
            return
        }
        if stagedFiles.isEmpty && selectedCategory == .burn {
            preparedBurnCache.discard(cardID: target.id)
            if isAutoLoadedCopy { driveController.endCopyRun(for: copyDriveKey(target, driveController)) }
            driveController.completionReport = BurnSessionReport(
                isSuccess: false,
                title: "File List Is Empty",
                summary: "There are no files or folders staged in the central workspace.",
                driveModel: primarySelectedDrive?.displayName ?? "Optical Burner",
                firmwareRevision: primarySelectedDrive?.firmware ?? "—",
                mediaFormattedName: primarySelectedDrive?.mediaType ?? "None",
                volumeName: discVolumeTitle,
                sectorsWrittenLBA: 0,
                bytesWritten: 0,
                averageSpeedText: "0.0x",
                peakSpeedText: "0.0x",
                elapsedDurationText: "00:00",
                diagnosticAdvice: "Drag files or folders from Finder into the File List (or click 'Add Media or Files...') before starting the operation."
            )
            return
        }
        Task { @MainActor in
            await runTargetDestination(
                target,
                driveController: driveController,
                primarySelectedDrive: primarySelectedDrive,
                isAutoLoadedCopy: isAutoLoadedCopy
            )
        }
    }
    func executeDestinationQueue(
        driveController: DriveController,
        primarySelectedDrive: OpticalDriveInfo?
    ) {
        if driveController.isExecutingQueue {
            driveController.abortActiveBurn()
            return
        }
        if stagedFiles.isEmpty && selectedCategory == .burn {
            driveController.completionReport = BurnSessionReport(
                isSuccess: false,
                title: "File List Is Empty",
                summary: "There are no files or folders staged in the central workspace.",
                driveModel: primarySelectedDrive?.displayName ?? "Optical Burner",
                firmwareRevision: primarySelectedDrive?.firmware ?? "—",
                mediaFormattedName: primarySelectedDrive?.mediaType ?? "None",
                volumeName: discVolumeTitle,
                sectorsWrittenLBA: 0,
                bytesWritten: 0,
                averageSpeedText: "0.0x",
                peakSpeedText: "0.0x",
                elapsedDurationText: "00:00",
                diagnosticAdvice: "Drag files or folders from Finder into the File List (or click 'Add Media or Files...') before starting the burn."
            )
            return
        }
        // Abort ends the whole run, not only the card that was burning. Each card is read as it is
        // when its turn comes, after the cards before it changed the pool.
        let abortCount = driveController.abortRequestCount
        let cardIDs = destinationQueue.map(\.id)
        Task { @MainActor in
            for id in cardIDs {
                guard driveController.abortRequestCount == abortCount else { break }
                guard let card = destinationQueue.first(where: { $0.id == id }) else { continue }
                // An Auto-Load copy run keeps its drive, and its blank, until its last copy.
                guard let target = await waitForDrive(card, driveController: driveController, abortCount: abortCount) else { break }
                await runTargetDestination(
                    target,
                    driveController: driveController,
                    primarySelectedDrive: primarySelectedDrive
                )
            }
        }
    }
    func runTargetDestination(
        _ target: DestinationCard,
        driveController: DriveController,
        primarySelectedDrive: OpticalDriveInfo?,
        isAutoLoadedCopy: Bool = false
    ) async {
        // A copy run ends with its last copy; one that waits for the next blank goes on.
        defer { if isAutoLoadedCopy { driveController.endCopyRun(for: copyDriveKey(target, driveController)) } }
        let drvName = primarySelectedDrive?.displayName ?? "Optical Drive"
        NotificationPoster.shared.dispatchEvent(
            id: "start", title: "Optical Mastering Started", subtitle: "\(target.kind.title) • \(discVolumeTitle)",
            progress: 0.05, driveName: drvName, speedLabel: target.speedOrCodec, store: self
        )
        defer {
            let rep = driveController.completionReport
            let ok = rep?.isSuccess ?? true
            NotificationPoster.shared.dispatchEvent(
                id: ok ? "done" : "err", title: rep?.title ?? "Mastering Task Complete",
                subtitle: rep?.summary ?? "\(target.kind.title) finished for \(discVolumeTitle)",
                progress: ok ? 1.0 : 0.0, driveName: drvName, speedLabel: target.speedOrCodec, store: self
            )
        }
        // Formats Krouton can't make yet stop here, before anything is staged or written.
        if let refusal = burnRefusal(for: target.kind) {
            preparedBurnCache.discard(cardID: target.id)
            driveController.completionReport = refusalReport(refusal)
            return
        }
        switch target.kind {
        case .networkBurner:
            await runNetworkBurn(target, driveController: driveController)
        case .physicalBurner:
            await runPhysicalBurn(target, driveController: driveController, primarySelectedDrive: primarySelectedDrive,
                                  isAutoLoadedCopy: isAutoLoadedCopy)
        case .discImage:
            // Outside Burn there's no deck to image, and a queue card doesn't read the disc.
            if selectedCategory == .copy {
                driveController.completionReport = refusalReport(
                    "To save the disc in the drive as an .iso, use Duplicate Disc in Copy: it copies every sector. Nothing was written.",
                    title: "Copy the Disc From the Workspace")
                return
            }
            if activeBurnSupport == .audioCD {
                do {
                    let cue = try await saveAudioDiscImage(path: target.hardwareOrPath)
                    driveController.completionReport = refusalReport(
                        "Wrote \(cue.lastPathComponent) and its .bin: the audio CD as it will play, ready for Burn Disc Image.",
                        title: "Audio CD Image Saved", ok: true)
                } catch {
                    driveController.completionReport = refusalReport(error.localizedDescription, title: "Could Not Save the Audio CD Image")
                }
                return
            }
            if activeBurnSupport == .bluRayVideo, case .success(let root) = bluRayVideoRoot() {
                let path = NSString(string: target.hardwareOrPath).expandingTildeInPath
                let output = URL(fileURLWithPath: path).pathExtension.lowercased() == "iso"
                    ? URL(fileURLWithPath: path) : URL(fileURLWithPath: path).deletingPathExtension().appendingPathExtension("iso")
                let built = await buildingImage(driveController) { [self] in
                    try await self.buildBluRayImage(root: root, output: output)
                }
                switch built {
                case nil: return
                case .success(let image)?:
                    driveController.completionReport = refusalReport(
                        "Wrote \(image.lastPathComponent): UDF 2.50, ready to burn to a BD-R.", title: "Blu-ray Image Saved", ok: true)
                case .failure(let error)?:
                    driveController.completionReport = refusalReport(error.localizedDescription, title: "Could Not Build the Blu-ray Image")
                }
                return
            }
            let built = await buildingImage(driveController, discard: { made in
                if let folder = made.folder { try? FileManager.default.removeItem(at: folder) }
            }) { [self] in try await self.burnInputFiles() }
            let input: (files: [StagedFileEntry], folder: URL?)
            switch built {
            case nil: return
            case .success(let value)?: input = value
            case .failure(let error)?:
                driveController.completionReport = refusalReport(error.localizedDescription, title: "Could Not Prepare the Disc")
                return
            }
            defer { if let folder = input.folder { try? FileManager.default.removeItem(at: folder) } }
            // Large-file UDF and DVD-Video arrive as a finished image from Krouton's writer.
            if [.dataUDFModern, .dvdVideo, .macos9HFS].contains(activeFormatSpec().formatID), let image = input.files.first?.url {
                let path = NSString(string: target.hardwareOrPath).expandingTildeInPath
                let output = URL(fileURLWithPath: path).deletingPathExtension().appendingPathExtension(image.pathExtension)
                do {
                    try? FileManager.default.removeItem(at: output)
                    try FileManager.default.moveItem(at: image, to: output)
                    driveController.completionReport = refusalReport(
                        "Wrote \(output.lastPathComponent), ready for Burn Disc Image.", title: "Disc Image Saved", ok: true)
                } catch {
                    driveController.completionReport = refusalReport(error.localizedDescription, title: "Could Not Save the UDF Image")
                }
                return
            }
            let _ = await driveController.createDiscImageFile(
                stagedFiles: input.files,
                volumeTitle: discVolumeTitle,
                outputPathString: target.hardwareOrPath,
                compressImage: target.compressAfterCreation
            )
        case .discPrinter, .pdfVector:
            executeLabelDestinationExport(target)
        case .videoExtract:
            // Extraction runs from the workspace, where the titles are chosen; a queue card can't pick them.
            driveController.completionReport = BurnSessionReport(
                isSuccess: false, title: "Extract From the Workspace",
                summary: "Choose the titles in the Video Disc Extractor and click Extract. Nothing was written.",
                driveModel: primarySelectedDrive?.displayName ?? "Optical Drive", firmwareRevision: "-",
                mediaFormattedName: "-", volumeName: discVolumeTitle, sectorsWrittenLBA: 0, bytesWritten: 0,
                averageSpeedText: "-", peakSpeedText: "-", elapsedDurationText: "00:00",
                diagnosticAdvice: "See Help › Krouton User Manual › Video, copying and other formats."
            )
        case .audioRip:
            if selectedCategory == .copy && selectedCopyTaskID == .ripAudioCD,
               let liveCD = MountedAudioCDReader.scanMountedAudioCD() {
                await ripAudioCD(liveCD, for: target, driveController: driveController, drive: primarySelectedDrive)
                return
            }
            // Before 2026-11-26 this fell through to building an ISO of the deck in a temporary
            // folder that nothing ever read.
            driveController.completionReport = refusalReport(
                "Insert an audio CD, choose Rip Audio CD under Copy, then rip again. Nothing was written.",
                title: "No Audio CD to Rip")
        }
    }

    // MARK: - Run All and Auto-Load Copy Runs

    /// The drive a card's Auto-Load copies run on: its own, or the selected one.
    func copyDriveKey(_ card: DestinationCard, _ driveController: DriveController) -> String {
        card.targetDriveID.isEmpty ? (driveController.selectedDrive?.id ?? "") : card.targetDriveID
    }

    /// Run All's next card, once it can start. While an Auto-Load copy run holds the card's drive
    /// (a copy waits for its blank or burns), the card waits for that run to end, so it never
    /// burns on the blank meant for the next copy. A card that may use any drive takes another
    /// drive with no copy run instead, a blank one first. Any card waits while another job has
    /// the bank. Nil when Abort was chosen meanwhile.
    private func waitForDrive(
        _ card: DestinationCard, driveController: DriveController, abortCount: Int
    ) async -> DestinationCard? {
        var announced = false
        while driveController.abortRequestCount == abortCount {
            var target = card
            let drive = copyDriveKey(card, driveController)
            let driveIsTaken = card.kind == .physicalBurner && driveController.isInCopyRun(drive)
            if driveIsTaken, card.targetDriveID.isEmpty, let other = Self.freeDrive(driveController) {
                target.targetDriveID = other.id
            } else if driveIsTaken || driveController.isExecutingQueue {
                if !announced {
                    announced = true
                    let name = driveController.driveForID(drive)?.displayName ?? "the drive"
                    driveController.hardwareStatusLog = driveIsTaken
                        ? "Run All: \(card.kind.title) waits for the Auto-Load copies on \(name) to finish."
                        : "Run All: \(card.kind.title) waits for the current job to finish."
                }
                try? await Task.sleep(for: .seconds(1), tolerance: .milliseconds(250))
                continue
            }
            return target
        }
        return nil
    }

    /// A drive with no Auto-Load copy run, a blank one first.
    private static func freeDrive(_ driveController: DriveController) -> OpticalDriveInfo? {
        let free = driveController.availableDrives.filter { !driveController.isInCopyRun($0.id) }
        return free.first { $0.isMediaPresent && $0.isMediaBlank } ?? free.first
    }

    // MARK: - Building a Disc Image File

    /// Builds what a Disc Image File card saves while the bank shows it as busy. Abort cancels the
    /// build part-way (Krouton's writers remove their partial image); then the report says so
    /// and this returns nil. When the build finished just as Abort came, `discard` gets what it
    /// made and this returns nil too, unless there is no `discard`: then the result is kept.
    private func buildingImage<T: Sendable>(
        _ driveController: DriveController,
        discard: ((T) -> Void)? = nil,
        _ work: @escaping @MainActor @Sendable () async throws -> T
    ) async -> Result<T, any Error>? {
        let abortCount = driveController.beginBankWork("Preparing \(discVolumeTitle) for the Image...")
        let result: Result<T, any Error> = await driveController.cancelOnAbort {
            do { return .success(try await work()) } catch { return .failure(error) }
        }
        driveController.endBankWork(since: abortCount)
        guard driveController.abortRequestCount != abortCount else { return result }
        if case .success(let made) = result {
            guard let discard else { return result }
            discard(made)
        }
        driveController.completionReport = refusalReport(
            "Abort stopped the image while it was being built. The unfinished image was deleted.", title: "Burn Aborted")
        return nil
    }

    // MARK: - Ripping From the Queue

    /// Rips the mounted audio CD track by track. The bank shows it as busy until the rip ends;
    /// Abort stops it after the track being read.
    private func ripAudioCD(_ liveCD: MountedAudioCDSnapshot, for target: DestinationCard,
                            driveController: DriveController, drive: OpticalDriveInfo?) async {
        let rawOut = target.hardwareOrPath.isEmpty ? "~/Music/Krouton Rips" : target.hardwareOrPath
        let expanded = (rawOut as NSString).expandingTildeInPath
        let outDir = URL(fileURLWithPath: expanded).appendingPathComponent(liveCD.albumTitle.replacingOccurrences(of: "/", with: "-"))
        let codec = target.ripCodec
        let t0 = Date()
        let abortCount = driveController.beginBankWork("Ripping \(liveCD.albumTitle)...")
        var totalBytes: Int64 = 0, okTracks = 0, failedTracks = 0
        for (index, track) in liveCD.tracks.enumerated() {
            guard driveController.abortRequestCount == abortCount else { break }
            driveController.activeJobProgress = Double(index) / Double(max(1, liveCD.tracks.count))
            driveController.activeJobDetail = "Track \(track.trackNumber) of \(liveCD.tracks.count)"
            let ripped = await Task.detached(priority: .userInitiated) {
                try? MountedAudioCDReader.extractSingleTrack(track: track, codec: codec, outputDirectory: outDir)
            }.value
            if let ripped { totalBytes += ripped.bytesWritten; okTracks += 1 } else { failedTracks += 1 }
        }
        let stopped = driveController.abortRequestCount != abortCount
        driveController.endBankWork(since: abortCount)
        let elapsed = max(1, Int(Date().timeIntervalSince(t0)))
        let avgX = max(0.1, Double(liveCD.totalPCMBytes) / Double(elapsed) / 176_400.0)
        let trackCount = liveCD.tracks.count
        let title: String
        if stopped {
            title = "Audio CD Rip Stopped (\(okTracks)/\(trackCount) Tracks)"
        } else if failedTracks == 0 {
            title = "Audio CD Extraction Complete (\(okTracks) Tracks)"
        } else {
            title = "Audio CD Partial Extraction (\(okTracks)/\(trackCount) Tracks)"
        }
        let advice: String
        if stopped {
            advice = "Abort was chosen, so the tracks after the last one read were not ripped."
        } else if failedTracks == 0 {
            advice = "All \(okTracks) tracks were read. To check them against AccurateRip, rip from the Audio CD Ripper in Copy."
        } else {
            advice = "\(failedTracks) track(s) couldn't be read. The Audio CD Ripper in Copy retries and checks against AccurateRip."
        }
        driveController.completionReport = BurnSessionReport(
            isSuccess: !stopped && failedTracks == 0 && okTracks > 0,
            title: title,
            summary: "Extracted \(okTracks)/\(trackCount) Red Book tracks (\(failedTracks) errors) from \(liveCD.mountPath) (DiscID \(liveCD.musicBrainzDiscID)) to \(outDir.path).",
            driveModel: drive?.displayName ?? "Optical Drive",
            firmwareRevision: drive?.firmware ?? "—",
            mediaFormattedName: "Red Book Audio CD (\(trackCount) Audio Tracks)",
            volumeName: liveCD.albumTitle,
            sectorsWrittenLBA: Int64(liveCD.leadoutBlockLBA),
            bytesWritten: totalBytes,
            averageSpeedText: String(format: "%.1fx", avgX),
            peakSpeedText: "-",
            elapsedDurationText: String(format: "%02d:%02d", elapsed / 60, elapsed % 60),
            diagnosticAdvice: advice
        )
        if okTracks > 0 { OSDesktopBridge.revealInFinder(url: outDir) }
    }
}
