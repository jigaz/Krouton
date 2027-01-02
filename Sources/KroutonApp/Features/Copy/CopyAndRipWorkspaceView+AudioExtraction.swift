import AudioKit
import Foundation
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers
import VideoKit

// MARK: - Reading, Looking Up and Ripping an Audio CD

extension CopyAndRipWorkspaceView {
    func rescanOpticalDiscForCopyTask(isAudioRipTask: Bool, fetchMetadata: Bool = false) {
        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        isScanningTOC = true
        store.refreshOpticalDrives()
        if isAudioRipTask {
            if let liveCD = MountedAudioCDReader.scanMountedAudioCD(preferredMountPath: copySourceOverrideLabel) {
                mountedCDSnapshot = liveCD
                if store.cdTextAlbumTitle.isEmpty || store.cdTextAlbumTitle.hasPrefix("Audio CD") {
                    store.cdTextAlbumTitle = liveCD.albumTitle
                }
                if !liveCD.albumPerformer.isEmpty {
                    store.cdTextAlbumPerformer = liveCD.albumPerformer
                }
                audioRipTracks = liveCD.tracks.map { t in
                    RipTrackItem(
                        num: t.trackNumber,
                        title: t.title,
                        performer: "LBA \(t.startBlockLBA) • \(ByteCountFormatter.string(fromByteCount: t.byteSize, countStyle: .file))",
                        duration: t.durationMMSSFF,
                        arStatus: "Ready [PCM 44.1k/16b]"
                    )
                }
                audioRipSelectedTracks = Set(liveCD.tracks.map(\.trackNumber))
                copyStatusBanner = "Scanned TOC [\(stamp)]: \(liveCD.tracks.count) Audio Tracks (\(ByteCountFormatter.string(fromByteCount: liveCD.totalPCMBytes, countStyle: .file)) • DiscID \(liveCD.musicBrainzDiscID))"
                if store.voiceOverSpokenTelemetry { store.announceForVoiceOver("Scanned Audio CD Table of Contents: \(liveCD.tracks.count) tracks ready.") }
                if fetchMetadata {
                    lookupMusicBrainzMetadata(for: liveCD)
                } else {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { isScanningTOC = false }
                }
            } else {
                mountedCDSnapshot = nil
                audioRipTracks = []
                audioRipSelectedTracks = []
                copyStatusBanner = "Scanned [\(stamp)]: No Audio CD mounted in /Volumes."
                isScanningTOC = false
            }
        } else {
            if let disc = OpticalDiscVolumeScanner.scanMountedVideoOrDataDisc(preferredPath: copySourceOverrideLabel) {
                showScannedDisc(disc)
                videoExtractSelectedTitles = Set(disc.titles.map(\.id))
                if store.discVolumeTitle.isEmpty {
                    store.discVolumeTitle = disc.volumeLabel
                }
                let sizeStr = ByteCountFormatter.string(fromByteCount: disc.totalBytes, countStyle: .file)
                copyStatusBanner = "Scanned \(disc.discKind) [\(stamp)]: \(disc.volumeLabel) • \(disc.titles.count) Title(s) (\(sizeStr) • \(disc.totalSectors) LBA)"
            } else {
                scannedVideoDisc = nil
                videoExtractTitles = []
                videoExtractSelectedTitles = []
                copyStatusBanner = "Scanned [\(stamp)]: No mounted VIDEO_TS, BDMV, or Optical volume found in /Volumes (use Folder... to select a source directory)."
            }
            isScanningTOC = false
        }
    }

    func lookupMusicBrainzMetadata(for snap: MountedAudioCDSnapshot) {
        isScanningTOC = true
        copyStatusBanner = "Querying MusicBrainz for DiscID \(snap.musicBrainzDiscID)..."
        guard let url = URL(string: "https://musicbrainz.org/ws/2/discid/\(snap.musicBrainzDiscID)?inc=recordings+artists&fmt=json") else {
            isScanningTOC = false
            return
        }
        var req = URLRequest(url: url)
        req.setValue("KroutonOpticalArchiver/1.0 (https://krouton.app)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 6.0
        URLSession.shared.dataTask(with: req) { data, _, _ in
            DispatchQueue.main.async {
                self.isScanningTOC = false
                guard let data = data,
                      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let releases = json["releases"] as? [[String: Any]],
                      let firstRel = releases.first else {
                    let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
                    self.copyStatusBanner = "TOC Verified [\(stamp)]: \(snap.tracks.count) Audio Tracks • DiscID \(snap.musicBrainzDiscID) (Custom/Unlisted CD — edit names inline or in CD Info)"
                    return
                }
                if let title = firstRel["title"] as? String, !title.isEmpty {
                    self.store.cdTextAlbumTitle = title
                }
                if let dateStr = firstRel["date"] as? String, !dateStr.isEmpty {
                    self.cdInfoYear = String(dateStr.prefix(4))
                }
                if let credits = firstRel["artist-credit"] as? [[String: Any]],
                   let firstArtist = credits.first?["name"] as? String {
                    self.store.cdTextAlbumPerformer = firstArtist
                }
                if let media = firstRel["media"] as? [[String: Any]],
                   let tracks = media.first?["tracks"] as? [[String: Any]] {
                    for tObj in tracks {
                        if let numStr = tObj["number"] as? String, let tNum = Int(numStr),
                           let tTitle = tObj["title"] as? String,
                           let idx = self.audioRipTracks.firstIndex(where: { $0.num == tNum }) {
                            self.audioRipTracks[idx].title = tTitle
                        }
                    }
                }
                self.copyStatusBanner = "Matched MusicBrainz Release: \(self.store.cdTextAlbumPerformer) — \(self.store.cdTextAlbumTitle)"
            }
        }.resume()
    }

    /// Each track's file name by the pattern in Settings, without the extension, one per track.
    private func ripFileStems(of cd: MountedAudioCDSnapshot, titles: [Int: String]) -> [Int: String] {
        let stems = cd.tracks.map { track -> (Int, String) in
            let edited = titles[track.trackNumber] ?? ""
            let title = edited.isEmpty ? track.title : edited
            return (track.trackNumber, RipSettings.ripFileStem(
                tokens: store.namingTokens, number: track.trackNumber,
                artist: track.performer.isEmpty ? store.cdTextAlbumPerformer : track.performer,
                album: store.cdTextAlbumTitle, title: title.isEmpty ? "Track" : title, year: cdInfoYear))
        }
        return RipFolder.distinctStems(Dictionary(stems, uniquingKeysWith: { first, _ in first }))
    }

    /// False, with the new disc's track list on screen, when `cd` is no longer the disc in the
    /// drive: nothing is ripped under another disc's names.
    private func showsMountedDisc(_ cd: MountedAudioCDSnapshot) -> Bool {
        if MountedAudioCDReader.isStillMounted(cd) { return true }
        rescanOpticalDiscForCopyTask(isAudioRipTask: true)
        if mountedCDSnapshot != nil {
            copyStatusBanner = KroutonL10n.tr("The disc was changed. Check the album and track names, then rip again.")
        }
        return false
    }

    func startHardwareAudioCDExtraction(onlyTrackNumber: Int?) {
        guard !isRippingCD else { return }
        let snap = mountedCDSnapshot ?? MountedAudioCDReader.scanMountedAudioCD()
        guard let cd = snap else {
            copyStatusBanner = "Insert an Audio CD into your optical drive first (/Volumes/Audio CD/.TOC.plist not found)."
            return
        }
        guard showsMountedDisc(cd) else { return }
        let selectedNums: Set<Int> = onlyTrackNumber != nil ? [onlyTrackNumber!] : audioRipSelectedTracks
        let editedTitles = Dictionary(uniqueKeysWithValues: audioRipTracks.map { ($0.num, $0.title) })
        let selected: [MountedCDTrackDescriptor] = cd.tracks.compactMap { t in
            guard selectedNums.contains(t.trackNumber) else { return nil }
            var copy = t
            if let customTitle = editedTitles[t.trackNumber], !customTitle.isEmpty { copy.title = customTitle }
            return copy
        }
        guard !selected.isEmpty else {
            copyStatusBanner = "Select at least one track to rip."
            return
        }
        let expandedBase = (copyOutputFolderPath as NSString).expandingTildeInPath
        let baseRoot = expandedBase.hasPrefix("/Volumes/Audio CD") ? ("~/Music/Krouton Rips" as NSString).expandingTildeInPath : expandedBase
        let folder: RipFolder
        do {
            folder = try RipFolder.open(forDisc: cd.musicBrainzDiscID, album: store.cdTextAlbumTitle, in: URL(fileURLWithPath: baseRoot))
        } catch {
            copyStatusBanner = String(format: KroutonL10n.tr("Couldn't create the folder for this rip: %@"), error.localizedDescription)
            return
        }
        let outDir = folder.url
        let chosenCodec = audioRipCodec
        let writeCueLog = audioRipGenerateCueLog
        let albTitle = store.cdTextAlbumTitle
        let albPerf = store.cdTextAlbumPerformer
        var baseTags = AudioTags()
        baseTags.album = albTitle
        baseTags.albumArtist = albPerf
        baseTags.composer = cdInfoComposer
        baseTags.genre = cdInfoGenre
        baseTags.year = cdInfoYear
        baseTags.trackTotal = cd.tracks.count
        baseTags.discNumber = Int(cdInfoDiscNumber) ?? 0
        baseTags.discTotal = Int(cdInfoDiscTotal) ?? 0
        baseTags.isCompilation = cdInfoIsCompilation
        let albumTags = baseTags
        let fileStems = ripFileStems(of: cd, titles: editedTitles)
        let checkAccurateRip = store.verifyAccurateRip
        let arDisc = AccurateRipDiscID(trackStarts: cd.tracks.map(\.startBlockLBA), leadout: cd.leadoutBlockLBA)
        let discTrackNumbers = cd.tracks.map(\.trackNumber)
        let token = RipCancelToken()
        ripCancelToken = token
        isRippingCD = true
        ripProgressFraction = 0.01
        copyStatusBanner = "Spinning up optical drive for \(selected.count) track(s) -> \(outDir.lastPathComponent)..."
        NotificationPoster.shared.dispatchEvent(
            id: "start",
            title: KroutonL10n.tr("Audio CD Extraction Started"),
            subtitle: String(format: KroutonL10n.tr("Ripping %lld track(s) from %@ to %@"), Int64(selected.count), cd.albumTitle, chosenCodec.title),
            driveName: primarySelectedDrive?.displayName ?? "Optical Drive",
            store: store
        )

        DispatchQueue.global(qos: .userInitiated).async {
            var logLines = [
                "KROUTON HARDWARE RED BOOK AUDIO CD EXTRACTION LOG",
                "Ripped: \(Date().formatted(.iso8601))",
                "Source Mount: \(cd.mountPath) | DiscID: \(cd.musicBrainzDiscID) | Leadout LBA: \(cd.leadoutBlockLBA)",
                "Album: \(albTitle) | Artist: \(albPerf) | Codec: \(chosenCodec.title)",
                "------------------------------------------------------------------------"
            ]
            var savedTracks: [RipFolder.SavedTrack] = []
            var firstProblem: String?
            let totalTracks = Double(selected.count)
            var okCount = 0, errCount = 0, cancelCount = 0
            var rippedURLs: [Int: URL] = [:]
            for (idx, trk) in selected.enumerated() {
                if token.isCancelled {
                    cancelCount += 1
                    DispatchQueue.main.async {
                        if let rIdx = audioRipTracks.firstIndex(where: { $0.num == trk.trackNumber }) {
                            audioRipTracks[rIdx].arStatus = "Canceled"
                        }
                    }
                    continue
                }
                DispatchQueue.main.async {
                    activeRippingTrackNum = trk.trackNumber
                    perTrackProgress[trk.trackNumber] = 0.0
                    copyStatusBanner = "Converting Track \(String(format: "%02d", trk.trackNumber))/\(selected.count): \(trk.title)..."
                    if let rIdx = audioRipTracks.firstIndex(where: { $0.num == trk.trackNumber }) {
                        audioRipTracks[rIdx].arStatus = "Converting (0%)..."
                    }
                }
                do {
                    let res = try MountedAudioCDReader.extractSingleTrack(
                        track: trk, of: cd, codec: chosenCodec, into: folder, fileStem: fileStems[trk.trackNumber],
                        shouldCancel: { token.isCancelled || token.canceledTracks.contains(trk.trackNumber) }
                    ) { trackFrac, bytesDone in
                        let overall = (Double(idx) + trackFrac) / totalTracks
                        let mbDone = Double(bytesDone) / (1024.0 * 1024.0)
                        let mbTotal = Double(trk.byteSize) / (1024.0 * 1024.0)
                        DispatchQueue.main.async {
                            ripProgressFraction = overall
                            perTrackProgress[trk.trackNumber] = trackFrac
                            copyStatusBanner = String(format: "Track %02d/%02d: %.1f / %.1f MB (%.0f%%)", trk.trackNumber, selected.count, mbDone, mbTotal, trackFrac * 100.0)
                        }
                    }
                    okCount += 1
                    rippedURLs[trk.trackNumber] = res.outputURL
                    var tags = albumTags
                    tags.title = trk.title
                    tags.artist = trk.performer.isEmpty ? albPerf : trk.performer
                    tags.trackNumber = trk.trackNumber
                    let tagged = AudioTagWriter.writeBlocking(tags, to: res.outputURL)
                    if !tagged { logLines.append("Track \(trk.trackNumber): audio saved, but the tags could not be written") }
                    let statusBadge = "CRC \(res.crc32Hex)"
                    logLines.append(String(format: "Track %02d : %@ | %lld bytes | CRC32: %@", trk.trackNumber, res.outputURL.lastPathComponent, res.bytesWritten, res.crc32Hex))
                    savedTracks.append(RipFolder.SavedTrack(number: trk.trackNumber, title: trk.title, file: res.outputURL))
                    DispatchQueue.main.async {
                        perTrackProgress[trk.trackNumber] = 1.0
                        if let rowIdx = audioRipTracks.firstIndex(where: { $0.num == trk.trackNumber }) {
                            audioRipTracks[rowIdx].arStatus = statusBadge
                        }
                    }
                } catch {
                    let ripError = error as? AudioRipError, isCancelledErr = ripError == .canceled
                    if isCancelledErr { cancelCount += 1 } else { errCount += 1 }
                    if !isCancelledErr, firstProblem == nil { firstProblem = error.localizedDescription }
                    logLines.append("Track \(trk.trackNumber) \(isCancelledErr ? "CANCELED" : "ERROR"): \(error.localizedDescription)")
                    DispatchQueue.main.async {
                        if let rowIdx = audioRipTracks.firstIndex(where: { $0.num == trk.trackNumber }) {
                            audioRipTracks[rowIdx].arStatus = isCancelledErr ? "Canceled" : (ripError?.isAboutSaving == true ? "Save Error" : "Read Error")
                        }
                    }
                }
            }
            // AccurateRip compares whole discs, so it runs only when every track was ripped.
            if checkAccurateRip, discTrackNumbers.allSatisfy({ rippedURLs[$0] != nil }) {
                DispatchQueue.main.async { copyStatusBanner = "Checking the rip against AccurateRip…" }
                let files = discTrackNumbers.compactMap { rippedURLs[$0] }
                switch AccurateRipVerifier.checkBlocking(files: files, disc: arDisc) {
                case .checked(let report):
                    logLines.append("AccurateRip (v1): drive read offset \(report.driveOffset) samples")
                    for result in report.tracks {
                        let number = discTrackNumbers[result.number - 1]
                        let verdict = result.confidence > 0
                            ? "accurate (confidence \(result.confidence))"
                            : (result.bestConfidence > 0 ? "NOT accurate (database has confidence \(result.bestConfidence))" : "no entry for this track")
                        logLines.append(String(format: "Track %02d : AccurateRip %08X %@", number, result.crc, verdict))
                        DispatchQueue.main.async {
                            if let row = audioRipTracks.firstIndex(where: { $0.num == number }) {
                                audioRipTracks[row].arStatus = result.confidence > 0 ? "AR ✓ \(result.confidence)" : "AR ✗"
                            }
                        }
                    }
                case .notInDatabase:
                    logLines.append("AccurateRip: this disc isn't in the database.")
                case .failed(let why):
                    logLines.append("AccurateRip: couldn't check (\(why)).")
                }
            }
            if writeCueLog && okCount > 0 {
                do {
                    try folder.record(album: albTitle, performer: albPerf, tracks: savedTracks, log: logLines)
                } catch {
                    firstProblem = firstProblem ?? error.localizedDescription
                }
            }
            let problem = firstProblem
            DispatchQueue.main.async {
                isRippingCD = false
                activeRippingTrackNum = nil
                ripProgressFraction = okCount > 0 ? 1.0 : 0.0
                if cancelCount > 0 && okCount == 0 {
                    copyStatusBanner = String(format: KroutonL10n.tr("Canceled optical extraction (%lld track(s) stopped)."), Int64(cancelCount))
                } else if errCount == 0 && cancelCount == 0 {
                    copyStatusBanner = String(format: KroutonL10n.tr("Ripped %lld Track(s) to %@"), Int64(okCount), outDir.path)
                } else {
                    copyStatusBanner = String(format: KroutonL10n.tr("Ripped %lld/%lld Track(s) (%lld canceled, %lld errors)"),
                                              Int64(okCount), Int64(selected.count), Int64(cancelCount), Int64(errCount))
                }
                if let problem { copyStatusBanner += " " + problem }
                NotificationPoster.shared.dispatchEvent(
                    id: errCount == 0 ? "done" : "err",
                    title: errCount == 0 ? KroutonL10n.tr("Audio CD Extraction Complete") : KroutonL10n.tr("Audio CD Extraction Notice"),
                    subtitle: copyStatusBanner,
                    driveName: primarySelectedDrive?.displayName ?? "Optical Drive",
                    store: store
                )
                if okCount > 0 {
                    OSDesktopBridge.playAcousticCue()
                    OSDesktopBridge.revealInFinder(url: outDir)
                }
            }
        }
    }
}
