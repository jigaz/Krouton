import Foundation
@testable import VideoKit

// MARK: - Synthetic Title Set IFOs and Packs

/// Builds the small DVD-Video structures the shrink tests read, byte by byte.
enum DVDShrinkFixtures {
    /// One cell of a synthetic title set: its VOB and number, its sectors in the source title
    /// VOBs, how long it plays (whole seconds) and its playback flags.
    struct Cell {
        var vob: UInt16 = 1
        var cell: UInt8
        var start: UInt32
        var end: UInt32
        var seconds: Int
        var flags: UInt8 = 0
    }

    static func bcd(_ value: Int) -> UInt8 { UInt8((value / 10) << 4 | (value % 10)) }

    /// A five-sector `VTS_xx_0.IFO`: VTSI_MAT, then one program chain with `cells` in order
    /// (sector 1), a time map with `timeMap` entries of `timeUnit` seconds (sector 2),
    /// `VTS_C_ADT` (sector 3) and an empty `VTS_VOBU_ADMAP` (sector 4).
    static func titleSetIFO(cells: [Cell], timeUnit: UInt8 = 1, timeMap: [UInt32] = []) -> [UInt8] {
        var ifo = [UInt8](repeating: 0, count: 5 * 2048)
        ifo.replaceSubrange(0..<12, with: Array("DVDVIDEO-VTS".utf8))
        DVDVideoIFORelinker.writeUInt32BE(1, into: &ifo, at: 0x00CC)   // VTS_PGCITI
        DVDVideoIFORelinker.writeUInt32BE(2, into: &ifo, at: 0x00D4)   // VTS_TMAPTI
        DVDVideoIFORelinker.writeUInt32BE(3, into: &ifo, at: 0x00E0)   // VTS_C_ADT
        DVDVideoIFORelinker.writeUInt32BE(4, into: &ifo, at: 0x00E4)   // VTS_VOBU_ADMAP

        let table = 2048, pgc = table + 16
        DVDVideoIFORelinker.writeUInt16BE(1, into: &ifo, at: table)
        ifo[table + 8] = 0x81
        DVDVideoIFORelinker.writeUInt32BE(16, into: &ifo, at: table + 12)
        ifo[pgc + 2] = UInt8(cells.count)
        ifo[pgc + 3] = UInt8(cells.count)
        let playback = 0xEC, position = 0xEC + 24 * cells.count
        DVDVideoIFORelinker.writeUInt16BE(UInt16(playback), into: &ifo, at: pgc + 0xE8)
        DVDVideoIFORelinker.writeUInt16BE(UInt16(position), into: &ifo, at: pgc + 0xEA)

        let cAdt = 3 * 2048
        DVDVideoIFORelinker.writeUInt16BE(1, into: &ifo, at: cAdt)
        DVDVideoIFORelinker.writeUInt32BE(UInt32(8 + 12 * cells.count - 1), into: &ifo, at: cAdt + 4)
        for (index, cell) in cells.enumerated() {
            let entry = pgc + playback + index * 24
            ifo[entry] = cell.flags
            ifo[entry + 4] = bcd(cell.seconds / 3600)
            ifo[entry + 5] = bcd((cell.seconds / 60) % 60)
            ifo[entry + 6] = bcd(cell.seconds % 60)
            ifo[entry + 7] = 0xC0                                       // 29.97 fps, frame 0
            DVDVideoIFORelinker.writeUInt32BE(cell.start, into: &ifo, at: entry + 0x08)
            DVDVideoIFORelinker.writeUInt32BE(cell.end, into: &ifo, at: entry + 0x0C)
            DVDVideoIFORelinker.writeUInt32BE(cell.start, into: &ifo, at: entry + 0x10)
            DVDVideoIFORelinker.writeUInt32BE(cell.end, into: &ifo, at: entry + 0x14)
            DVDVideoIFORelinker.writeUInt16BE(cell.vob, into: &ifo, at: pgc + position + index * 4)
            ifo[pgc + position + index * 4 + 3] = cell.cell

            let address = cAdt + 8 + index * 12
            DVDVideoIFORelinker.writeUInt16BE(cell.vob, into: &ifo, at: address)
            ifo[address + 2] = cell.cell
            DVDVideoIFORelinker.writeUInt32BE(cell.start, into: &ifo, at: address + 4)
            DVDVideoIFORelinker.writeUInt32BE(cell.end, into: &ifo, at: address + 8)
        }

        let tmapti = 2 * 2048
        DVDVideoIFORelinker.writeUInt16BE(1, into: &ifo, at: tmapti)
        DVDVideoIFORelinker.writeUInt32BE(UInt32(12 + 4 + timeMap.count * 4 - 1), into: &ifo, at: tmapti + 4)
        DVDVideoIFORelinker.writeUInt32BE(12, into: &ifo, at: tmapti + 8)
        ifo[tmapti + 12] = timeUnit
        DVDVideoIFORelinker.writeUInt16BE(UInt16(timeMap.count), into: &ifo, at: tmapti + 14)
        for (index, value) in timeMap.enumerated() {
            DVDVideoIFORelinker.writeUInt32BE(value, into: &ifo, at: tmapti + 16 + index * 4)
        }
        DVDVideoIFORelinker.writeUInt32BE(3, into: &ifo, at: 4 * 2048)
        return ifo
    }

    // MARK: - Packs

    /// A 2,048-byte MPEG-2 pack header with no stuffing.
    static func packHeader() -> [UInt8] {
        var pack = [UInt8](repeating: 0, count: 2048)
        pack[2] = 0x01
        pack[3] = 0xBA
        pack[4] = 0x44
        pack[13] = 0xF8
        return pack
    }

    /// An empty NV_PCK, as ffmpeg's `dvd` muxer writes it.
    static func navigationPack() -> [UInt8] {
        var pack = packHeader()
        for (at, stream) in [(14, UInt8(0xBB)), (38, 0xBF), (0x400, 0xBF)] {
            pack[at + 2] = 0x01
            pack[at + 3] = stream
        }
        pack[0x2C] = 0x00
        pack[0x406] = 0x01
        return pack
    }

    /// A pack holding one PES packet of `stream` with presentation time `pts`, if any.
    static func pesPack(stream: UInt8, pts: UInt64?) -> [UInt8] {
        var pack = packHeader()
        pack[16] = 0x01
        pack[17] = stream
        DVDVideoIFORelinker.writeUInt16BE(UInt16(2048 - 14 - 6), into: &pack, at: 18)
        pack[20] = 0x81
        if let pts {
            pack[21] = 0x80
            pack[22] = 5
            pack[23] = 0x21 | UInt8((pts >> 29) & 0x0E)
            pack[24] = UInt8((pts >> 22) & 0xFF)
            pack[25] = UInt8((pts >> 14) & 0xFE) | 1
            pack[26] = UInt8((pts >> 7) & 0xFF)
            pack[27] = UInt8((pts << 1) & 0xFE) | 1
        }
        return pack
    }

    /// A temporary folder for one test.
    static func temporaryFolder(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
