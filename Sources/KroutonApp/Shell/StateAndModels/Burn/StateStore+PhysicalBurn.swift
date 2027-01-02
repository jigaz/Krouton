import AudioKit
import BurnKit
import DriveKit
import Foundation
import OpticalCore

// MARK: - Burn to a Drive on This Mac

extension StateStore {
    /// Burns the deck on a local drive. Audio CDs are rendered from the editor's project and
    /// Blu-ray video becomes a UDF 2.50 image first; everything else goes to the drive controller as
    /// staged. `BurnCoordinator` runs the burn and decides what follows: the card's next
    /// pool ticket or copy and, with Auto-Load on, waiting for the next blank.
    func runPhysicalBurn(
        _ target: DestinationCard,
        driveController: DriveController,
        primarySelectedDrive: OpticalDriveInfo?,
        isAutoLoadedCopy: Bool
    ) async {
        // Checked before the image is built: a set holds the drives for as long as it burns.
        if let setTitle = BurnCoordinator.shared.runningSetTitle {
            preparedBurnCache.discard(cardID: target.id)
            driveController.completionReport = refusalReport(
                "The multi-disc set \(setTitle) is burning on this Mac's drives. Wait for it to finish, or stop it, then burn again. Nothing was written.",
                title: "Burners in Use")
            return
        }
        // A card whose drive is away is refused now, not after minutes of preparing its disc.
        if let away = Self.driveAwayMessage(targetDriveID: target.targetDriveID, connected: driveController.availableDrives) {
            preparedBurnCache.discard(cardID: target.id)
            if isAutoLoadedCopy { driveController.endCopyRun(for: copyDriveKey(target, driveController)) }
            driveController.completionReport = refusalReport(away, title: "Optical Burner Disconnected")
            return
        }
        // The card's pool ticket was only offered until now; with a blank in the drive it becomes
        // the card's. Claimed before the image is built, so the image is for the ticket it holds.
        guard let claimResult = claimPoolTicket(for: target, isAutoLoadedCopy: isAutoLoadedCopy, driveController: driveController) else {
            return
        }
        let claimedSequence: Int? = if case .claimed(let ticket) = claimResult { ticket.sequenceNumber } else { nil }
        var burnStarted = false
        defer {
            // Stopped before writing: the ticket waits again, offered to this card.
            if let claimedSequence, !burnStarted {
                withBurnPool { $0.returnClaim(cardID: target.id, claimedSequence: claimedSequence) }
            }
        }
        // The disc the card's ticket asks for: one disc of a split deck, or the whole deck.
        let disc: PlannedBurnDisc
        switch plannedBurnDisc(for: destinationQueue.first { $0.id == target.id }?.assignedPoolTicket) {
        case .success(let planned):
            disc = planned
        case .failure(let problem):
            preparedBurnCache.discard(cardID: target.id)
            if isAutoLoadedCopy { driveController.endCopyRun(for: copyDriveKey(target, driveController)) }
            driveController.completionReport = refusalReport(problem.message, title: "Can't Burn This Disc Yet")
            return
        }
        // Building an image can take many minutes; the drive controller shows it as busy, and Abort cancels the
        // build part-way (hdiutil is stopped, Krouton's writers stop between megabytes).
        let abortCount = driveController.beginPreparingBurn(disc.total > 1
            ? "Preparing \(disc.volumeLabel) (Disc \(disc.number) of \(disc.total))..."
            : "Preparing \(disc.volumeLabel) for the Disc...")
        let outcome = await driveController.cancelOnAbort { [self] in
            await self.preparedOrKept(for: target, disc: disc, isAutoLoadedCopy: isAutoLoadedCopy, driveController: driveController)
        }
        driveController.endPreparingBurn(since: abortCount)
        if driveController.abortRequestCount != abortCount {
            preparedBurnCache.discard(cardID: target.id)
            outcome?.prepared.removeTemporaryFolder()
            driveController.completionReport = refusalReport(
                "The burn was stopped while the disc was being prepared. Nothing was written.", title: "Burn Aborted")
            return
        }
        guard let outcome else {
            preparedBurnCache.discard(cardID: target.id)
            return
        }
        let prepared = outcome.prepared
        let inputs = outcome.inputs
        // Kept for the card's next Auto-Load copy, or deleted once this burn is over.
        var keepForNextCopy = false
        defer {
            if keepForNextCopy, let inputs {
                preparedBurnCache.keep(prepared, for: target.id, inputs: inputs)
            } else {
                preparedBurnCache.discard(cardID: target.id)
                prepared.removeTemporaryFolder()
            }
        }
        // The drives weren't polled while the drive controller was busy; the blank may have been swapped.
        driveController.refreshDrives()
        let filesToBurn = prepared.files
        let audioDisc = prepared.audioDisc
        let burnAsImage = Self.burnsAsImage(filesToBurn, discTotal: disc.total, format: disc.format)
        if audioDisc == nil, let tooBig = discTooSmallMessage(filesToBurn, asImage: burnAsImage,
                                                              driveID: target.targetDriveID, driveController: driveController) {
            driveController.completionReport = refusalReport(tooBig, title: "Too Big for This Disc")
            return
        }
        if let audioDisc, !audioDisc.dataSessionFiles.isEmpty,
           let tooBig = cdExtraTooBigMessage(audioDisc, dataFiles: disc.cdExtraDataFiles,
                                             driveID: target.targetDriveID, driveController: driveController) {
            driveController.completionReport = refusalReport(tooBig, title: "Too Big for This Disc")
            return
        }
        if let audioDisc, audioDisc.dataSessionFiles.isEmpty,
           let tooBig = audioDiscTooBigMessage(audioDisc, driveID: target.targetDriveID, driveController: driveController) {
            driveController.completionReport = refusalReport(tooBig, title: "Too Big for This Disc")
            return
        }
        // The speed the card shows: the chosen one if the drive offers it for this disc, or the maximum.
        let burnDrive = driveController.availableDrives.first { $0.id == target.targetDriveID } ?? driveController.selectedDrive
        let speed = target.burnSpeed.offered(byDriveLabels: burnDrive?.availableWriteSpeeds ?? [])
        let request = LocalBurnRequest(
            driveID: target.targetDriveID.isEmpty ? nil : target.targetDriveID,
            stagedFiles: filesToBurn,
            volumeLabel: disc.volumeLabel,
            speedLabel: speed.driveLabel,
            simulationMode: target.simulationMode,
            verifyDisc: target.verifyAfterBurn,
            allowOverwriteOfWrittenMedia: !isAutoLoadedCopy,
            leaveDiscOpen: self.leaveDiscOpenForMoreSessions,
            audioDisc: audioDisc,
            isoLevel1: disc.format.support != nil && disc.format.formatID == .dataRetroISO,
            burnAsImage: burnAsImage)
        burnStarted = true
        let report = await BurnCoordinator.shared.burnOnThisMac(request, driveController: driveController)
        let step = withBurnPool { pool in
            BurnCoordinator.stepAfterBurn(
                of: target, copiesToBurn: target.copiesToBurn, succeeded: report.isSuccess, pool: &pool,
                mode: self.poolDispatchMode, autoLoadNextDisc: self.autoLoadNextDiscBatchMode,
                claimedTicketSequence: claimedSequence)
        }
        guard case .waitForNextBlank(let completedCopy, let totalCopies) = step else { return }
        keepForNextCopy = prepared.temporaryFolder != nil
        let driveKey = target.targetDriveID.isEmpty ? (driveController.selectedDrive?.id ?? "") : target.targetDriveID
        notifyInsertNextBlank(discTitle: disc.volumeLabel,
                              driveName: driveController.availableDrives.first { $0.id == driveKey }?.displayName ?? "Optical Drive")
        let cardID = target.id
        driveController.startBatchAutoLoadMonitor(
            for: driveKey,
            completedCopy: completedCopy,
            totalCopies: totalCopies,
            countdownSeconds: autoLoadCountdownSeconds,
            onFireNextCopy: { [weak self] in
                guard let self else { return }
                guard var updatedItem = self.destinationQueue.first(where: { $0.id == cardID }) else {
                    self.preparedBurnCache.discard(cardID: cardID)
                    driveController.endCopyRun(for: driveKey)
                    return
                }
                // The copies stay on the drive the run started on, even when the card may use any.
                if updatedItem.targetDriveID.isEmpty { updatedItem.targetDriveID = driveKey }
                self.executeSingleDestination(
                    updatedItem,
                    driveController: driveController,
                    primarySelectedDrive: primarySelectedDrive,
                    isAutoLoadedCopy: true
                )
            },
            onCancel: { [weak self] in
                self?.preparedBurnCache.discard(cardID: cardID)
            }
        )
    }

    // MARK: - Claiming the Card's Pool Ticket

    /// What the report says when a burner card's own drive isn't connected, or nil when it is,
    /// or when the card may use any drive (no drive id).
    static func driveAwayMessage(targetDriveID: String, connected: [OpticalDriveInfo]) -> String? {
        guard !targetDriveID.isEmpty, !connected.contains(where: { $0.id == targetDriveID }) else { return nil }
        return "The burner this card uses isn't connected. Reconnect it, then burn again. Nothing was written."
    }

    /// Claims the card's pool ticket when its drive holds a disc it can write (a blank, or, for a
    /// burn a person started, a rewritable disc it may erase). Returns the pool claim (`.notPooled`
    /// or `.claimed`), or nil, having said why, when the other burners took the tickets that were left.
    /// With no usable disc nothing is claimed, and the drive controller says what's wrong as before.
    private func claimPoolTicket(
        for target: DestinationCard, isAutoLoadedCopy: Bool, driveController: DriveController
    ) -> PoolClaim? {
        let drive = driveController.availableDrives.first { $0.id == target.targetDriveID } ?? driveController.selectedDrive
        let usable = drive.map { $0.isMediaPresent && ($0.isMediaBlank || ($0.isMediaErasable && !isAutoLoadedCopy)) } ?? true
        guard usable else { return .notPooled }
        let claim: PoolClaim = withBurnPool { $0.claim(cardID: target.id, continuingRun: isAutoLoadedCopy) }
        switch claim {
        case .notPooled, .claimed: return claim
        case .nothingLeft:
            preparedBurnCache.discard(cardID: target.id)
            if isAutoLoadedCopy { driveController.endCopyRun(for: copyDriveKey(target, driveController)) }
            driveController.completionReport = refusalReport(
                "The other burners took the discs that were left in the pool, so this burner has nothing to burn. Nothing was written.",
                title: "Nothing Left to Burn")
            return nil
        }
    }

    // MARK: - Reusing a Card's Prepared Disc

    /// An Auto-Load copy reuses the disc its card built for the copy before, while what it was
    /// built from is unchanged; anything else builds it again. With Auto-Load off there's no next
    /// copy, so the sources aren't read for the comparison.
    private func preparedOrKept(
        for target: DestinationCard, disc: PlannedBurnDisc, isAutoLoadedCopy: Bool, driveController: DriveController
    ) async -> (prepared: PreparedPhysicalBurn, inputs: PreparedBurnInputs?)? {
        var inputs: PreparedBurnInputs?
        if autoLoadNextDiscBatchMode { inputs = await preparedBurnInputs(disc) }
        if isAutoLoadedCopy, let inputs, let kept = preparedBurnCache.reusable(for: target.id, inputs: inputs) {
            return (kept, inputs)
        }
        // A burn a person started, or changed inputs: what was kept is out of date.
        preparedBurnCache.discard(cardID: target.id)
        guard let built = await preparePhysicalBurn(disc, driveController: driveController) else { return nil }
        return (built, inputs)
    }

    /// What this burn of `disc` is built from, read now. Another disc of the set differs, so a
    /// card's kept image is only reused for another copy of the same disc.
    private func preparedBurnInputs(_ disc: PlannedBurnDisc) async -> PreparedBurnInputs {
        let support = disc.format.support
        let format = disc.format.formatID
        let sources = await PreparedBurnInputs.sources(of: disc.files.map { (url: $0.url, name: $0.name) })
        var cdExtraSources: [PreparedBurnInputs.Source] = []
        if format == .cdExtra {
            cdExtraSources = await PreparedBurnInputs.sources(of: disc.cdExtraDataFiles.map { (url: $0.url, name: $0.name) })
        }
        return PreparedBurnInputs(
            support: support, formatID: format, volumeLabel: disc.volumeLabel, sources: sources,
            cdExtraSources: cdExtraSources, audioProject: support == .audioCD ? disc.audioProject : (format == .mp3CD ? audioController.project : nil),
            carAudioOptions: carAudioOptions, parityPercent: mdiscParityPercent,
            finderLayout: enableCustomFinderLayoutTab ? finderLayoutBlueprint : nil)
    }

    /// What a local burn writes, built from `disc` (the deck, or one disc of a split deck): the
    /// files (or one image), or an audio CD's rendered tracks. Blu-ray video becomes a UDF 2.50
    /// image first. The format is the one `disc` was planned with, not the one the sidebar shows
    /// once the minutes of preparation are over. On failure it says why in the drive controller's
    /// report, removes what it made and returns nil.
    private func preparePhysicalBurn(_ disc: PlannedBurnDisc, driveController: DriveController) async -> PreparedPhysicalBurn? {
        // An audio CD is the disc's part of the project rendered to one PCM file per track.
        if Self.burnsAsAudioCD(disc) {
            do {
                let rendered = try await renderAudioTracks(disc.audioProject)
                return PreparedPhysicalBurn(files: [], audioDisc: audioBurnDisc(rendered.tracks, for: disc),
                                            temporaryFolder: rendered.folder)
            } catch {
                driveController.completionReport = refusalReport(error.localizedDescription, title: "Could Not Prepare the Audio CD")
                return nil
            }
        }
        var prepared: PreparedPhysicalBurn
        do {
            let input = try await burnInputFiles(files: disc.files, volumeLabel: disc.volumeLabel, burnFormat: disc.format,
                                                 discTotal: disc.total)
            prepared = PreparedPhysicalBurn(files: input.files, audioDisc: nil, temporaryFolder: input.folder)
        } catch {
            driveController.completionReport = refusalReport(error.localizedDescription, title: "Could Not Prepare the Disc")
            return nil
        }
        let removeInputFolder = { [folder = prepared.temporaryFolder] in
            if let folder { try? FileManager.default.removeItem(at: folder) }
        }
        // Blu-ray video becomes a UDF 2.50 image first; the drive controller then burns that image.
        if disc.format.support == .bluRayVideo, case .success(let root) = await bluRayVideoRoot() {
            do {
                let image = try await buildBluRayImage(root: root)
                removeInputFolder()
                let imageEntry = await Self.inspectedOffMain(image)
                prepared = PreparedPhysicalBurn(files: [imageEntry], audioDisc: nil,
                                                temporaryFolder: image.deletingLastPathComponent())
            } catch {
                removeInputFolder()
                driveController.completionReport = refusalReport(error.localizedDescription, title: "Could Not Build the Blu-ray Image")
                return nil
            }
        }
        return prepared
    }

    /// Whether `disc` is burned as an audio CD from its rendered tracks, or as a data disc: by the
    /// format it was planned with, never by the one the sidebar shows when preparing ends.
    static func burnsAsAudioCD(_ disc: PlannedBurnDisc) -> Bool {
        disc.format.support == .audioCD
    }

    /// Whether a burner card writes `files` sector for sector as one disc image: when the deck
    /// as a whole is one disc image (manual ch. 2), or when the disc is an image Krouton built
    /// (UDF 2.50, classic HFS, DVD-Video, Blu-ray video). One disc of a split data set that holds
    /// only an image file carries that file instead. An image no burner can write (`.wbfs`, `.rvz`,
    /// `.chd`, `.gdi`) counts as one, so the drive controller refuses it where it would be the disc
    /// and carries it as a file on one disc of a split set.
    static func burnsAsImage(_ files: [StagedFileEntry], discTotal: Int, format: BurnFormatChoice) -> Bool {
        let unburnable = files.count == 1 && files.first.map {
            !$0.isDirectory && DriveController.unburnableImageExtensions[$0.url.pathExtension.lowercased()] != nil
        } == true
        guard DriveController.soleDiscImage(in: files) != nil || unburnable else { return false }
        if discTotal <= 1 { return true }
        if format.support == .discImage || format.support == .bluRayVideo { return true }
        let id = format.formatID
        return id?.writesUDF250DataImage == true || id == .macos9HFS || id == .dvdVideo
    }

    /// Auto-Load has ejected a finished copy and waits for the next blank. `discTitle` is that
    /// disc's own label: in a multi-disc set, "Album (Disc 2)" rather than the set's title.
    private func notifyInsertNextBlank(discTitle: String, driveName: String) {
        NotificationPoster.shared.dispatchEvent(
            id: "swap", title: KroutonL10n.tr("Insert the Next Blank"),
            subtitle: String(format: KroutonL10n.tr("%@ finished; the next copy starts when a blank goes in."), discTitle),
            driveName: driveName, store: self)
    }

    /// Says so before a write that can't fit on the blank in the drive, as reported by the drive.
    /// A disc image needs its own size; files need a little more for the file systems.
    /// Nothing is said when the drive hasn't reported its free space (`freeBytes` is then 0).
    /// CD-Extra: the audio, the second session's overhead and the data against the blank's
    /// room (80 minutes when the drive doesn't say).
    private func cdExtraTooBigMessage(_ disc: AudioBurnDisc, dataFiles: [StagedFileEntry], driveID: String,
                                      driveController: DriveController) -> String? {
        let drive = driveController.availableDrives.first { $0.id == driveID } ?? driveController.selectedDrive
        let known = drive.map { $0.isMediaBlank && $0.freeBytes > 0 } ?? false
        let capacityFrames = known ? (drive?.freeBytes ?? 0) / 2_048 : 360_000
        return CDExtraLayout.overflowMessage(
            audioFrames: disc.totalFrames, dataBytes: dataFiles.reduce(0) { $0 + $1.byteSize },
            capacityFrames: capacityFrames)
    }

    private func discTooSmallMessage(_ files: [StagedFileEntry], asImage isImage: Bool, driveID: String,
                                     driveController: DriveController) -> String? {
        let drive = driveController.availableDrives.first { $0.id == driveID } ?? driveController.selectedDrive
        guard let drive, drive.isMediaPresent, drive.isMediaBlank, drive.freeBytes > 0 else { return nil }
        let content = files.reduce(Int64(0)) { $0 + $1.byteSize }
        let needed = isImage ? content : content + content / 50 + 4_194_304
        guard needed > drive.freeBytes else { return nil }
        let format = { (n: Int64) in ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
        return "This needs about \(format(needed)), and the \(drive.mediaType) in the drive holds \(format(drive.freeBytes)). Use a larger disc (BD-R XL holds 100 or 128 GB) or split the files into a disc set. Nothing was written."
    }
}
