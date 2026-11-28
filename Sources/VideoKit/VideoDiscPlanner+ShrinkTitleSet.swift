import Foundation

// MARK: - Shrink Sources

/// One title set of the source, read before anything is re-encoded.
struct DVDShrinkTitleSetSource: Sendable {
    let number: Int
    let ifo: [UInt8]
    let cells: DVDVideoTitleSetCells
    let vobs: DVDVideoVOBSet
    let menuVOB: URL?
}

/// The whole source `VIDEO_TS`, read before anything is re-encoded.
struct DVDShrinkSource: Sendable {
    let vmgIFO: [UInt8]?
    let vmgMenuVOB: URL?
    let titleSets: [DVDShrinkTitleSetSource]
}

extension VideoDiscPlanner {
    /// The lowest video bitrate the shrink re-encodes at.
    static let minimumShrinkVideoKbps = 1_000
    /// Room left on the DVD-5 for the ISO 9660 and UDF file systems.
    static let shrinkFileSystemReserveBytes: Int64 = 16 * 1024 * 1024

    /// Groups the files of a `VIDEO_TS` by title set and reads every title set IFO, refusing
    /// before anything is written what the shrink can't rebuild.
    static func readShrinkSource(entries: [URL]) throws -> DVDShrinkSource {
        var titleVOBs: [Int: [URL]] = [:]
        var menuVOBs: [Int: URL] = [:]
        var ifos: [Int: URL] = [:]
        var vmgIFO: [UInt8]?
        var vmgMenu: URL?
        for url in entries {
            let name = url.lastPathComponent.uppercased()
            if name == "VIDEO_TS.IFO" {
                vmgIFO = try [UInt8](Data(contentsOf: url))
            } else if name == "VIDEO_TS.VOB" {
                vmgMenu = url
            } else if name.hasPrefix("VTS_"), name.count == 12, let number = Int(name.dropFirst(4).prefix(2)) {
                if name.hasSuffix("_0.IFO") {
                    ifos[number] = url
                } else if name.hasSuffix("_0.VOB") {
                    menuVOBs[number] = url
                } else if name.hasSuffix(".VOB") {
                    titleVOBs[number, default: []].append(url)
                }
            }
        }
        var titleSets: [DVDShrinkTitleSetSource] = []
        for number in Set(ifos.keys).union(titleVOBs.keys).sorted() {
            guard let ifoURL = ifos[number] else {
                throw VideoShrinkError.unsupportedTitleSet(vts: number, reason: "its VTS_\(String(format: "%02d", number))_0.IFO is missing")
            }
            let ifo = try [UInt8](Data(contentsOf: ifoURL))
            let vobs = try DVDVideoVOBSet(urls: (titleVOBs[number] ?? []).sorted { $0.lastPathComponent < $1.lastPathComponent })
            let cells = try vobs.files.isEmpty
                ? DVDVideoTitleSetCells(addresses: [], secondsByCell: [:], frameRateCode: 3)
                : DVDVideoIFORelinker.readTitleSetCells(ifo, vts: number)
            if let last = cells.addresses.map(\.endSector).max(), last >= vobs.sectorCount {
                throw VideoShrinkError.unsupportedTitleSet(vts: number, reason: "its cell table points past the end of its title VOBs")
            }
            titleSets.append(DVDShrinkTitleSetSource(number: number, ifo: ifo, cells: cells, vobs: vobs, menuVOB: menuVOBs[number]))
        }
        return DVDShrinkSource(vmgIFO: vmgIFO, vmgMenuVOB: vmgMenu, titleSets: titleSets)
    }

    // MARK: - Bitrate

    /// The video bitrate that fills `capacityBytes`, from the cells' play time and the audio
    /// and subpicture packs the shrink copies unchanged (counted pack by pack), and the peak
    /// video rate that leaves room for that audio under DVD's 9.8 Mbps.
    static func shrinkVideoRates(source: DVDShrinkSource, preserveMenus: Bool, capacityBytes: Int64) throws -> (videoKbps: Int, maxKbps: Int) {
        var seconds = 0.0
        var copiedPacks: Int64 = 0
        var fixedBytes = Int64(source.vmgIFO?.count ?? 0) * 2
        if preserveMenus, let menu = source.vmgMenuVOB { fixedBytes += fileSize(menu) }
        for titleSet in source.titleSets {
            // The IFO grows by at most a sector or two when its tables are rebuilt.
            fixedBytes += (Int64(titleSet.ifo.count) + 2 * Int64(DVDVideoIFORelinker.sectorBytes)) * 2
            if preserveMenus, let menu = titleSet.menuVOB { fixedBytes += fileSize(menu) }
            seconds += titleSet.cells.totalSeconds
            for address in titleSet.cells.addresses {
                copiedPacks += try titleSet.vobs.countPacks(first: address.startSector, last: address.endSector).other
            }
        }
        guard seconds > 0 else {
            throw VideoShrinkError.unsupportedTitleSet(vts: source.titleSets.first?.number ?? 1, reason: "its cells have no play time")
        }
        let copiedBytes = copiedPacks * Int64(DVDVideoIFORelinker.sectorBytes)
        let videoKbps = shrinkVideoKbps(seconds: seconds, copiedStreamBytes: copiedBytes, fixedBytes: fixedBytes,
                                        capacityBytes: capacityBytes)
        let copiedKbps = Int(Double(copiedBytes) * 8 / seconds / 1000)
        return (videoKbps, max(videoKbps, min(9_000, 9_800 - copiedKbps)))
    }

    /// The video bitrate for `seconds` of video that leaves room for `copiedStreamBytes` of
    /// audio and subpictures (plus 2 % for their new packs), `fixedBytes` of IFOs and menus, one
    /// NV_PCK every half second, and the file systems; 3 % is kept back for ffmpeg's rate
    /// control, and video packs carry about 2,025 bytes of video each. At most 8,000 kbps.
    static func shrinkVideoKbps(seconds: Double, copiedStreamBytes: Int64, fixedBytes: Int64, capacityBytes: Int64) -> Int {
        guard seconds > 0 else { return 0 }
        let navigationBytes = (seconds / 0.5).rounded(.up) * Double(DVDVideoIFORelinker.sectorBytes)
        let available = Double(capacityBytes - shrinkFileSystemReserveBytes - fixedBytes)
            - Double(copiedStreamBytes) * 1.02 - navigationBytes
        let videoBytes = max(0, available) * 0.97 * (2025.0 / 2048.0)
        return min(8_000, Int(videoBytes * 8 / seconds / 1000))
    }

    /// A bitrate that should fit `limitBytes` after a shrink at `usedKbps` wrote `writtenBytes`,
    /// `videoBytes` of them video packs; nil when it would be below the shrink's minimum.
    static func suggestedShrinkVideoKbps(usedKbps: Int, writtenBytes: Int64, videoBytes: Int64, limitBytes: Int64) -> Int? {
        let otherBytes = writtenBytes - videoBytes
        guard videoBytes > 0, limitBytes > otherBytes else { return nil }
        let suggested = Int(Double(usedKbps) * Double(limitBytes - otherBytes) / Double(videoBytes) * 0.98)
        return suggested >= minimumShrinkVideoKbps && suggested < usedKbps ? suggested : nil
    }

    // MARK: - One Title Set

    /// Re-encodes one title set cell by cell, in the order the cells lie on the source, into
    /// `output`, and writes its relinked IFO and BUP. Returns its layout and the bytes of video
    /// packs it wrote. A title set without title VOBs is copied unchanged.
    static func shrinkTitleSet(
        _ titleSet: DVDShrinkTitleSetSource,
        ffmpegURL: URL,
        output: URL,
        work: URL,
        preserveMenus: Bool,
        videoKbps: Int,
        maxKbps: Int
    ) throws -> (layout: DVDVideoVTSLayout, videoBytes: Int64) {
        let fm = FileManager.default
        let prefix = String(format: "VTS_%02d", titleSet.number)
        var menuSectors: UInt32 = 0
        if preserveMenus, let menu = titleSet.menuVOB {
            menuSectors = try copyIntact(menu, into: output)
        }
        let writer = DVDVideoVOBSetWriter(directory: output, prefix: prefix, vts: titleSet.number)
        var relinked: [DVDVideoRelinkedCellRange] = []
        var videoBytes: Int64 = 0
        for address in titleSet.cells.addresses.sorted(by: { $0.startSector < $1.startSector }) {
            guard let input = titleSet.vobs.ffmpegInput(first: address.startSector, last: address.endSector) else {
                throw VideoShrinkError.unsupportedTitleSet(vts: titleSet.number, reason: "its folder's path has a | or ,, in it, which ffmpeg can't read")
            }
            let encoded = work.appendingPathComponent("\(prefix)_cell.vob")
            defer { try? fm.removeItem(at: encoded) }
            try DVDVideoIFORelinker.transcodeCell(ffmpegURL: ffmpegURL, input: input, output: encoded,
                                                  videoKbps: videoKbps, maxKbps: maxKbps)
            let cell = try appendEncodedCell(encoded, key: address.key, writer: writer,
                                             frameRateCode: titleSet.cells.frameRateCode, vts: titleSet.number)
            relinked.append(cell.range)
            videoBytes += cell.videoBytes
        }
        try writer.close()

        let titleSectors = writer.sectorsWritten
        let ifo = titleSet.vobs.files.isEmpty
            ? titleSet.ifo
            : DVDVideoIFORelinker.relinkVTSIFO(titleSet.ifo, cells: relinked, menuVobSectors: menuSectors, titleVobSectors: titleSectors)
        try Data(ifo).write(to: output.appendingPathComponent("\(prefix)_0.IFO"))
        try Data(ifo).write(to: output.appendingPathComponent("\(prefix)_0.BUP"))
        let ifoSectors = UInt32((ifo.count + DVDVideoIFORelinker.sectorBytes - 1) / DVDVideoIFORelinker.sectorBytes)
        let layout = DVDVideoVTSLayout(vtsNumber: titleSet.number, ifoSectors: ifoSectors,
                                       menuVobSectors: menuSectors, titleVobSectors: titleSectors)
        return (layout, videoBytes)
    }

    /// Reads a re-encoded cell twice, a chunk at a time: first to find its VOBUs and their
    /// times, then to fill in each NV_PCK while appending the cell to `writer`.
    static func appendEncodedCell(
        _ url: URL,
        key: DVDVideoCellKey,
        writer: DVDVideoVOBSetWriter,
        frameRateCode: UInt8,
        vts: Int
    ) throws -> (range: DVDVideoRelinkedCellRange, videoBytes: Int64) {
        let sector = Int64(DVDVideoIFORelinker.sectorBytes)
        let length = fileSize(url) / sector * sector
        var scanner = DVDVideoVOBUScanner()
        try DVDVideoVOBSet.forEachChunk(of: url, from: 0, to: length) { bytes in
            var offset = 0
            while offset + Int(sector) <= bytes.count {
                scanner.scan(bytes, at: offset)
                offset += Int(sector)
            }
        }
        scanner.finish()
        guard scanner.vobus.first?.sector == 0 else { throw VideoShrinkError.encodeHasNoNavigationPacks(vts: vts) }

        let navigation = DVDVideoIFORelinker.cellNavigation(
            vobus: scanner.vobus, sectorCount: scanner.sectorCount, cellStart: writer.sectorsWritten,
            key: key, frameRateCode: frameRateCode, frameTicks: scanner.frameTicks
        )
        let vobus = scanner.vobus
        var next = 0
        var current: UInt32 = 0
        try DVDVideoVOBSet.forEachChunk(of: url, from: 0, to: length) { chunk in
            var bytes = chunk
            var offset = 0
            while offset + Int(sector) <= bytes.count {
                if next < vobus.count, vobus[next].sector == current {
                    DVDVideoIFORelinker.patchNavigationPack(&bytes, at: offset, with: navigation.fields[next])
                    next += 1
                }
                offset += Int(sector)
                current += 1
            }
            try writer.append(bytes)
        }
        return (navigation.cell, Int64(scanner.videoSectors) * sector)
    }
}
