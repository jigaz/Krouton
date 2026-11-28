import Foundation

// MARK: - VOBUs of a Re-encoded Cell

/// One VOBU of a re-encoded cell, as `DVDVideoVOBUScanner` finds it.
struct DVDVideoVOBU: Sendable, Equatable {
    /// Its NV_PCK, in sectors from the start of the cell.
    let sector: UInt32
    /// The earliest and latest video presentation times in it (90 kHz), if it holds video.
    var firstPTS: UInt64?
    var lastPTS: UInt64?
}

/// What a pack carries, by the first stream in it.
enum DVDVideoPackKind: Sendable, Equatable {
    case navigation, video, padding, other, notAPack
}

/// Walks a re-encoded cell sector by sector and notes where each VOBU starts and which video
/// times it covers. ffmpeg's `dvd` muxer starts a VOBU, with an empty NV_PCK, before each I-frame.
struct DVDVideoVOBUScanner: Sendable {
    private(set) var vobus: [DVDVideoVOBU] = []
    private(set) var sectorCount: UInt32 = 0
    private(set) var videoSectors: UInt32 = 0
    /// The shortest step between two video presentation times: one frame. 0 until seen.
    private(set) var frameTicks: UInt64 = 0
    private var times: [UInt64] = []

    /// Takes the 2,048-byte sector at `offset` of `bytes` as the next sector of the cell.
    mutating func scan(_ bytes: [UInt8], at offset: Int) {
        defer { sectorCount += 1 }
        if DVDVideoIFORelinker.isNavigationPack(bytes, at: offset) {
            closeVOBU()
            vobus.append(DVDVideoVOBU(sector: sectorCount, firstPTS: nil, lastPTS: nil))
            return
        }
        let video = DVDVideoIFORelinker.videoPresentationTimes(bytes, at: offset)
        if video.isVideo { videoSectors += 1 }
        times.append(contentsOf: video.times)
    }

    /// Call after the last sector.
    mutating func finish() { closeVOBU() }

    private mutating func closeVOBU() {
        defer { times.removeAll(keepingCapacity: true) }
        guard !vobus.isEmpty, !times.isEmpty else { return }
        let sorted = times.sorted()
        vobus[vobus.count - 1].firstPTS = sorted.first
        vobus[vobus.count - 1].lastPTS = sorted.last
        for (earlier, later) in zip(sorted, sorted.dropFirst()) where later > earlier {
            if frameTicks == 0 || later - earlier < frameTicks { frameTicks = later - earlier }
        }
    }
}

/// The values the shrink writes into one NV_PCK.
struct DVDVideoNavPackFields: Sendable, Equatable {
    /// The pack's own sector, from the start of the title VOBs (`nv_pck_lbn`).
    let sector: UInt32
    /// The VOBU's last sector, counted from the NV_PCK (`vobu_ea`).
    let lastSectorOffset: UInt32
    let vobID: UInt16
    let cellID: UInt8
    /// The VOBU's first and end presentation times (90 kHz).
    let startPTM: UInt32
    let endPTM: UInt32
    /// Time since the start of the cell, BCD with the frame-rate code (`c_eltm`, `e_eltm`).
    let cellElapsed: UInt32
    /// The 42 `VOBU_SRI` entries.
    let searchPointers: [UInt32]
}

/// A re-encoded cell's navigation: what to write into each NV_PCK, and the cell as the IFO
/// tables will see it.
struct DVDVideoCellNavigation: Sendable, Equatable {
    let fields: [DVDVideoNavPackFields]
    let cell: DVDVideoRelinkedCellRange
}

extension DVDVideoIFORelinker {
    // MARK: - Reading Packs

    /// The kind of the pack at `offset`: an NV_PCK (system header first), video, padding, or
    /// something else (audio or subpictures).
    static func packKind(_ bytes: [UInt8], at offset: Int) -> DVDVideoPackKind {
        guard offset + sectorBytes <= bytes.count, bytes[offset] == 0, bytes[offset + 1] == 0,
              bytes[offset + 2] == 1, bytes[offset + 3] == 0xBA else { return .notAPack }
        let first = offset + 14 + Int(bytes[offset + 13] & 0x07)
        guard first + 4 <= offset + sectorBytes, bytes[first] == 0, bytes[first + 1] == 0, bytes[first + 2] == 1 else {
            return .notAPack
        }
        switch bytes[first + 3] {
        case 0xBB: return .navigation
        case 0xE0...0xEF: return .video
        case 0xBE: return .padding
        default: return .other
        }
    }

    /// Whether the pack at `offset` carries MPEG video, and the presentation times of the video
    /// PES packets in it.
    static func videoPresentationTimes(_ bytes: [UInt8], at offset: Int) -> (isVideo: Bool, times: [UInt64]) {
        guard offset + sectorBytes <= bytes.count, bytes[offset] == 0, bytes[offset + 1] == 0,
              bytes[offset + 2] == 1, bytes[offset + 3] == 0xBA else { return (false, []) }
        let end = offset + sectorBytes
        var at = offset + 14 + Int(bytes[offset + 13] & 0x07)
        var isVideo = false
        var times: [UInt64] = []
        while at + 6 <= end, bytes[at] == 0, bytes[at + 1] == 0, bytes[at + 2] == 1 {
            let stream = bytes[at + 3]
            let length = Int(readUInt16BE(bytes, at: at + 4))
            if (0xE0...0xEF).contains(stream) {
                isVideo = true
                // MPEG-2 PES header ('10' marker) with a PTS.
                if at + 14 <= end, bytes[at + 6] & 0xC0 == 0x80, bytes[at + 7] & 0x80 != 0 {
                    times.append(presentationTime(bytes, at: at + 9))
                }
            }
            at += 6 + length
        }
        return (isVideo, times)
    }

    /// The 33-bit PTS in the five bytes at `offset`.
    static func presentationTime(_ bytes: [UInt8], at offset: Int) -> UInt64 {
        let high: UInt64 = (UInt64(bytes[offset] >> 1) & 0x07) << 30
        let middle: UInt64 = UInt64(bytes[offset + 1]) << 22 | UInt64(bytes[offset + 2] >> 1) << 15
        let low: UInt64 = UInt64(bytes[offset + 3]) << 7 | UInt64(bytes[offset + 4] >> 1)
        return high | middle | low
    }

    // MARK: - Writing NV_PCKs

    /// The 42 `VOBU_SRI` entries for the VOBU at `index` of a cell whose VOBUs start at
    /// `vobuStarts`: FWDI Video, FWDI 240 … 1, FWDI Next, BWDI Prev, BWDI 1 … 240, BWDI Video.
    /// A pointer is the distance in sectors with bit 31 set (that VOBU has video);
    /// 0x3FFF_FFFF means the search would leave the cell.
    public static func searchPointers(vobuStarts starts: [UInt32], index: Int) -> [UInt32] {
        let none: UInt32 = 0x3FFF_FFFF
        guard starts.indices.contains(index) else { return [UInt32](repeating: none, count: 42) }
        let here = starts[index]
        func forward(_ step: Int) -> UInt32 {
            index + step < starts.count ? 0x8000_0000 | (starts[index + step] - here) : none
        }
        func backward(_ step: Int) -> UInt32 {
            index - step >= 0 ? 0x8000_0000 | (here - starts[index - step]) : none
        }
        let steps = [240, 120, 60, 20, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3, 2, 1]
        return [forward(1)] + steps.map(forward) + [forward(1), backward(1)] + steps.reversed().map(backward) + [backward(1)]
    }

    /// `seconds` as a DVD BCD time (hours, minutes, seconds, frames), with the frame-rate code
    /// (1 for 25 fps, 3 for 30) in the top two bits of the frames byte.
    static func bcdTime(seconds: Double, frameRateCode: UInt8) -> UInt32 {
        let perSecond = frameRateCode == 1 ? 25 : 30
        let totalFrames = Int((max(0, seconds) * Double(perSecond)).rounded(.down))
        let whole = totalFrames / perSecond
        func bcd(_ value: Int) -> UInt32 { UInt32((value / 10) << 4 | (value % 10)) }
        let clock: UInt32 = bcd(min(99, whole / 3600)) << 24 | bcd((whole / 60) % 60) << 16 | bcd(whole % 60) << 8
        let frames: UInt32 = UInt32(frameRateCode & 0x03) << 6 | bcd(totalFrames % perSecond)
        return clock | frames
    }

    /// Fills in an NV_PCK that ffmpeg left empty: PCI and DSI addresses, presentation times,
    /// cell elapsed time, the VOB and cell it belongs to, and the search pointers. Reference
    /// frame end addresses are kept inside the VOBU.
    static func patchNavigationPack(_ bytes: inout [UInt8], at base: Int, with fields: DVDVideoNavPackFields) {
        guard base >= 0, base + sectorBytes <= bytes.count else { return }
        // PCI general information, from 0x2D.
        writeUInt32BE(fields.sector, into: &bytes, at: base + 0x2D)        // nv_pck_lbn
        writeUInt32BE(fields.startPTM, into: &bytes, at: base + 0x39)      // vobu_s_ptm
        writeUInt32BE(fields.endPTM, into: &bytes, at: base + 0x3D)        // vobu_e_ptm
        writeUInt32BE(fields.cellElapsed, into: &bytes, at: base + 0x45)   // e_eltm
        // DSI general information, from 0x407.
        writeUInt32BE(fields.sector, into: &bytes, at: base + 0x40B)       // nv_pck_lbn
        writeUInt32BE(fields.lastSectorOffset, into: &bytes, at: base + 0x40F) // vobu_ea
        for reference in [0x413, 0x417, 0x41B] where readUInt32BE(bytes, at: base + reference) > fields.lastSectorOffset {
            writeUInt32BE(fields.lastSectorOffset, into: &bytes, at: base + reference)
        }
        writeUInt16BE(fields.vobID, into: &bytes, at: base + 0x41F)        // vobu_vob_idn
        bytes[base + 0x422] = fields.cellID                                // vobu_c_idn
        writeUInt32BE(fields.cellElapsed, into: &bytes, at: base + 0x423)  // c_eltm
        for (index, pointer) in fields.searchPointers.prefix(42).enumerated() {
            writeUInt32BE(pointer, into: &bytes, at: base + 0x4F1 + index * 4) // VOBU_SRI
        }
    }

    /// The navigation of a re-encoded cell of `sectorCount` sectors whose VOBUs are `vobus`,
    /// written from sector `cellStart` of the title VOBs as cell `key`. `frameTicks` is one
    /// frame in 90 kHz ticks (0: from `frameRateCode`).
    static func cellNavigation(
        vobus: [DVDVideoVOBU],
        sectorCount: UInt32,
        cellStart: UInt32,
        key: DVDVideoCellKey,
        frameRateCode: UInt8,
        frameTicks: UInt64
    ) -> DVDVideoCellNavigation {
        let ticks = frameTicks > 0 ? frameTicks : (frameRateCode == 1 ? 3600 : 3003)
        let origin = vobus.compactMap(\.firstPTS).min() ?? 0
        let localStarts = vobus.map(\.sector)
        var fields: [DVDVideoNavPackFields] = []
        var seconds: [Double] = []
        var previousEnd = origin
        for (index, vobu) in vobus.enumerated() {
            let first = max(origin, vobu.firstPTS ?? previousEnd)
            let endPTS = max(first, vobu.lastPTS ?? first) + ticks
            previousEnd = endPTS
            let next = index + 1 < vobus.count ? vobus[index + 1].sector : sectorCount
            let elapsed = Double(first - origin) / 90_000
            seconds.append(elapsed)
            fields.append(DVDVideoNavPackFields(
                sector: cellStart + vobu.sector,
                lastSectorOffset: next > vobu.sector ? next - vobu.sector - 1 : 0,
                vobID: key.vobID,
                cellID: key.cellID,
                startPTM: UInt32(truncatingIfNeeded: first),
                endPTM: UInt32(truncatingIfNeeded: endPTS),
                cellElapsed: bcdTime(seconds: elapsed, frameRateCode: frameRateCode),
                searchPointers: searchPointers(vobuStarts: localStarts, index: index)
            ))
        }
        let cell = DVDVideoRelinkedCellRange(
            vobID: key.vobID,
            cellID: key.cellID,
            startSector: cellStart,
            endSector: cellStart + max(1, sectorCount) - 1,
            vobuStarts: localStarts.map { cellStart + $0 },
            vobuSeconds: seconds,
            seconds: Double(previousEnd - origin) / 90_000
        )
        return DVDVideoCellNavigation(fields: fields, cell: cell)
    }
}
