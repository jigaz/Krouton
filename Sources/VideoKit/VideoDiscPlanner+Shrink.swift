import Foundation

// MARK: - DVD-9 -> DVD-5 Shrink

/// Why a shrink couldn't run, or why its result wasn't kept. The descriptions are for the user.
public enum VideoShrinkError: Error, LocalizedError, Sendable, Equatable {
    case requantizationUnavailable(sourceBytes: Int64, dvd5Bytes: Int64)
    case transcodeFailed(exitCode: Int32)
    /// A title set the shrink can't rebuild, and why.
    case unsupportedTitleSet(vts: Int, reason: String)
    /// ffmpeg wrote a cell without the navigation packs players need.
    case encodeHasNoNavigationPacks(vts: Int)
    /// Even the lowest video bitrate the shrink uses wouldn't fit.
    case cannotFit(neededKbps: Int, minimumKbps: Int)
    /// The shrunk disc came out larger than a DVD-5; `suggestedVideoKbps` should fit.
    case outputTooLarge(outputBytes: Int64, dvd5Bytes: Int64, suggestedVideoKbps: Int?)

    public var errorDescription: String? {
        let format = ByteCountFormatter()
        format.countStyle = .file
        switch self {
        case .requantizationUnavailable(let source, let limit):
            return "This disc is \(format.string(fromByteCount: source)) and a DVD-5 holds \(format.string(fromByteCount: limit)). "
                + "Install ffmpeg (Homebrew: brew install ffmpeg) to enable DVD-9 -> DVD-5 MPEG-2 shrink, or turn off Fit to DVD-5 for a dual-layer blank."
        case .transcodeFailed(let exitCode):
            return "DVD-9 -> DVD-5 MPEG-2 requantization exited with code \(exitCode)."
        case .unsupportedTitleSet(let vts, let reason):
            return "Title set \(vts) can't be shrunk: \(reason). Use a dual-layer blank for this disc."
        case .encodeHasNoNavigationPacks(let vts):
            return "ffmpeg wrote title set \(vts) without DVD navigation packs, so players couldn't find their way through it. Nothing was kept."
        case .cannotFit(let needed, let minimum):
            return "The video would need \(needed) kbps to fit a DVD-5, below the \(minimum) kbps the shrink goes down to. "
                + "Turn off Keep the DVD menus to make room, or use a dual-layer blank."
        case .outputTooLarge(let output, let limit, let suggested):
            let advice = suggested.map { " Shrink again at \($0) kbps to fit." } ?? " Use a dual-layer blank for this disc."
            return "The shrunk disc came to \(format.string(fromByteCount: output)), more than the "
                + "\(format.string(fromByteCount: limit)) a DVD-5 holds, so it wasn't kept." + advice
        }
    }
}

extension VideoDiscPlanner {
    /// Copies a DVD-Video's `VIDEO_TS` without its menus and rewires it to play every title in
    /// order, without re-encoding anything (for discs that already fit their blank).
    @discardableResult
    public static func copyDVDWithoutMenus(sourceVideoTSDirectory: URL, outputVideoTSDirectory: URL) throws -> DVDVideoPlayAllResult {
        let fm = FileManager.default
        try fm.createDirectory(at: outputVideoTSDirectory, withIntermediateDirectories: true)
        for url in try fm.contentsOfDirectory(at: sourceVideoTSDirectory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            let name = url.lastPathComponent.uppercased()
            guard name.hasSuffix(".IFO") || name.hasSuffix(".BUP") || (name.hasSuffix(".VOB") && !name.hasSuffix("_0.VOB") && name != "VIDEO_TS.VOB")
            else { continue }
            let destination = outputVideoTSDirectory.appendingPathComponent(url.lastPathComponent)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.copyItem(at: url, to: destination)
        }
        return try DVDVideoPlayAllNavigation.convert(videoTSDirectory: outputVideoTSDirectory)
    }

    /// Executes a DVD-9 -> DVD-5 shrink on disk:
    /// 1. When the source `VIDEO_TS` already fits inside DVD-5, copies all files intact.
    /// 2. Otherwise reads every title set's cells first (refusing multi-angle and other layouts
    ///    it can't rebuild), works out the video bitrate from the cells' play time and the size
    ///    of the audio and subpicture streams it copies, then re-encodes each cell on its own
    ///    with ffmpeg, streaming the result into new title VOBs while filling in every NV_PCK.
    ///    `VTS_C_ADT`, `VTS_VOBU_ADMAP`, the cell playback tables and `VTS_TMAPTI` are rebuilt
    ///    with the cells' numbers kept, so chapters still point at their cells. Kept menus are
    ///    copied intact. `videoKbps` overrides the computed bitrate.
    /// 3. Without `preserveMenus`, the menus are left out (their space goes to the video) and the
    ///    disc is rewired to play every title in order (`DVDVideoPlayAllNavigation`).
    /// A result larger than a DVD-5 is deleted and `VideoShrinkError.outputTooLarge` says which
    /// bitrate should fit.
    @discardableResult
    public static func executeDVD9ToDVD5ShrinkOnDisk(
        sourceVideoTSDirectory: URL,
        outputVideoTSDirectory: URL,
        preserveMenus: Bool,
        videoKbps: Int? = nil
    ) throws -> DVD9ShrinkPlan {
        let fm = FileManager.default
        let entries = try fm.contentsOfDirectory(
            at: sourceVideoTSDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ).sorted { $0.lastPathComponent < $1.lastPathComponent }

        var mainBytes: Int64 = 0
        var menuBytes: Int64 = 0
        var menuVOBBytes: Int64 = 0
        for url in entries {
            let size = fileSize(url)
            if isTitleVOB(url) {
                mainBytes += size
            } else {
                menuBytes += size
                if url.lastPathComponent.uppercased().hasSuffix(".VOB") { menuVOBBytes += size }
            }
        }
        let keptMenuBytes = preserveMenus ? menuBytes : menuBytes - menuVOBBytes

        let plan = planDVD9ToDVD5Shrink(
            mainFeatureBytes: mainBytes,
            menusAndExtrasBytes: keptMenuBytes,
            preserveMenusAndExtras: preserveMenus
        )

        if !plan.requiresRequantization {
            try fm.createDirectory(at: outputVideoTSDirectory, withIntermediateDirectories: true)
            for url in entries where preserveMenus || !isMenuVOB(url) {
                let destURL = outputVideoTSDirectory.appendingPathComponent(url.lastPathComponent)
                if fm.fileExists(atPath: destURL.path) { try fm.removeItem(at: destURL) }
                try fm.copyItem(at: url, to: destURL)
            }
            if !preserveMenus { try DVDVideoPlayAllNavigation.convert(videoTSDirectory: outputVideoTSDirectory) }
            return plan
        }

        guard let ffmpegURL = DVDVideoIFORelinker.locateFFmpegExecutable() else {
            throw VideoShrinkError.requantizationUnavailable(
                sourceBytes: mainBytes + menuBytes, dvd5Bytes: plan.targetUsableDVD5Bytes
            )
        }
        var result = plan
        result.videoKbps = try requantizeVideoTS(
            entries: entries,
            outputVideoTSDirectory: outputVideoTSDirectory,
            preserveMenus: preserveMenus,
            videoKbps: videoKbps,
            ffmpegURL: ffmpegURL,
            capacityBytes: VideoTargetMedium.dvd5SingleLayer.capacityBytes
        )
        return result
    }

    // MARK: - Re-encoding

    /// Re-encodes the title sets in `entries` into `outputVideoTSDirectory` so the folder fits
    /// `capacityBytes`, and returns the video bitrate used. Nothing is written until every
    /// title set has been read and the bitrate is known; on any failure the output is deleted.
    static func requantizeVideoTS(
        entries: [URL],
        outputVideoTSDirectory: URL,
        preserveMenus: Bool,
        videoKbps: Int?,
        ffmpegURL: URL,
        capacityBytes: Int64
    ) throws -> Int {
        let fm = FileManager.default
        let source = try readShrinkSource(entries: entries)
        // A bitrate given by the caller skips counting the streams; the peak then leaves room
        // for the heaviest common audio.
        let rates = try videoKbps.map { (videoKbps: $0, maxKbps: 7_500) }
            ?? shrinkVideoRates(source: source, preserveMenus: preserveMenus, capacityBytes: capacityBytes)
        let kbps = rates.videoKbps
        let maxKbps = rates.maxKbps
        guard kbps >= minimumShrinkVideoKbps else {
            throw VideoShrinkError.cannotFit(neededKbps: kbps, minimumKbps: minimumShrinkVideoKbps)
        }

        // Only now that the shrink can actually run does anything get written.
        try fm.createDirectory(at: outputVideoTSDirectory, withIntermediateDirectories: true)
        let work = fm.temporaryDirectory.appendingPathComponent("KroutonVTSWork_\(UUID().uuidString)")
        defer { try? fm.removeItem(at: work) }
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            var vmgMenuSectors: UInt32 = 0
            if preserveMenus, let menu = source.vmgMenuVOB {
                vmgMenuSectors = try copyIntact(menu, into: outputVideoTSDirectory)
            }
            var layouts: [DVDVideoVTSLayout] = []
            var videoBytes: Int64 = 0
            for titleSet in source.titleSets {
                let shrunk = try shrinkTitleSet(titleSet, ffmpegURL: ffmpegURL, output: outputVideoTSDirectory, work: work,
                                                preserveMenus: preserveMenus, videoKbps: kbps, maxKbps: maxKbps)
                layouts.append(shrunk.layout)
                videoBytes += shrunk.videoBytes
            }
            if let vmg = source.vmgIFO {
                let relinked = DVDVideoIFORelinker.relinkVideoManagerIFO(
                    vmgIfoData: Data(vmg), vmgMenuVobSectors: vmgMenuSectors, vtsLayouts: layouts
                )
                try relinked.write(to: outputVideoTSDirectory.appendingPathComponent("VIDEO_TS.IFO"))
                try relinked.write(to: outputVideoTSDirectory.appendingPathComponent("VIDEO_TS.BUP"))
            }
            if !preserveMenus { try DVDVideoPlayAllNavigation.convert(videoTSDirectory: outputVideoTSDirectory) }

            let written = try fm.contentsOfDirectory(at: outputVideoTSDirectory, includingPropertiesForKeys: [.fileSizeKey])
                .reduce(Int64(0)) { $0 + fileSize($1) }
            let limit = capacityBytes - shrinkFileSystemReserveBytes
            if written > limit {
                throw VideoShrinkError.outputTooLarge(
                    outputBytes: written, dvd5Bytes: capacityBytes,
                    suggestedVideoKbps: suggestedShrinkVideoKbps(usedKbps: kbps, writtenBytes: written,
                                                                 videoBytes: videoBytes, limitBytes: limit)
                )
            }
        } catch {
            try? fm.removeItem(at: outputVideoTSDirectory)
            throw error
        }
        return kbps
    }

    /// Copies a menu VOB unchanged and returns its size in sectors.
    static func copyIntact(_ url: URL, into directory: URL) throws -> UInt32 {
        let fm = FileManager.default
        let destination = directory.appendingPathComponent(url.lastPathComponent.uppercased())
        if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
        try fm.copyItem(at: url, to: destination)
        let sector = Int64(DVDVideoIFORelinker.sectorBytes)
        return UInt32((fileSize(destination) + sector - 1) / sector)
    }

    static func fileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    static func isMenuVOB(_ url: URL) -> Bool {
        let name = url.lastPathComponent.uppercased()
        return name == "VIDEO_TS.VOB" || (name.hasPrefix("VTS_") && name.hasSuffix("_0.VOB"))
    }

    static func isTitleVOB(_ url: URL) -> Bool {
        let name = url.lastPathComponent.uppercased()
        return name.hasSuffix(".VOB") && !isMenuVOB(url)
    }
}
