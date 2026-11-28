import Foundation

// MARK: - Title Set Cells

/// A cell's key: its VOB and its number in that VOB, as `VTS_C_ADT` and the cell position
/// tables name it.
struct DVDVideoCellKey: Hashable, Sendable {
    let vobID: UInt16
    let cellID: UInt8
}

/// One `VTS_C_ADT` entry: where a cell's sectors are in the source title VOBs (end inclusive).
struct DVDVideoCellAddress: Sendable, Equatable {
    let key: DVDVideoCellKey
    let startSector: UInt32
    let endSector: UInt32
}

/// What the shrink reads from a `VTS_xx_0.IFO` before it re-encodes anything.
struct DVDVideoTitleSetCells: Sendable, Equatable {
    /// `VTS_C_ADT`, in table order.
    let addresses: [DVDVideoCellAddress]
    /// Each cell's play time in seconds, from the program chains' cell playback tables.
    let secondsByCell: [DVDVideoCellKey: Double]
    /// The frame-rate code of the play times: 1 for 25 fps, 3 for 29.97 fps.
    let frameRateCode: UInt8

    /// How long all the cells play, each counted once.
    var totalSeconds: Double {
        addresses.reduce(0) { $0 + (secondsByCell[$1.key] ?? 0) }
    }
}

/// One program chain of `VTS_PGCI`: the byte offsets of its cell playback entries (24 bytes
/// each) and cell position entries (4 bytes each). Empty for a chain without cells.
struct DVDVideoProgramChainCells: Sendable, Equatable {
    let playback: [Int]
    let position: [Int]
}

extension DVDVideoIFORelinker {
    // MARK: - Reading a Title Set

    /// The program chains of a title set IFO, one per `VTS_PGCI` search pointer, in order.
    static func programChainCells(_ bytes: [UInt8]) -> [DVDVideoProgramChainCells] {
        let table = Int(readUInt32BE(bytes, at: 0x00CC)) * sectorBytes
        guard table > 0, table + 8 <= bytes.count else { return [] }
        let count = Int(readUInt16BE(bytes, at: table))
        var chains: [DVDVideoProgramChainCells] = []
        for index in 0..<count {
            let entry = table + 8 + index * 8
            guard entry + 8 <= bytes.count else { break }
            let pgc = table + Int(readUInt32BE(bytes, at: entry + 4))
            let empty = DVDVideoProgramChainCells(playback: [], position: [])
            guard pgc + 0xEC <= bytes.count else { chains.append(empty); continue }
            let cells = Int(bytes[pgc + 0x03])
            let playback = pgc + Int(readUInt16BE(bytes, at: pgc + 0xE8))
            let position = pgc + Int(readUInt16BE(bytes, at: pgc + 0xEA))
            guard cells > 0, playback > pgc, position > pgc,
                  playback + cells * 24 <= bytes.count, position + cells * 4 <= bytes.count
            else { chains.append(empty); continue }
            chains.append(DVDVideoProgramChainCells(
                playback: (0..<cells).map { playback + $0 * 24 },
                position: (0..<cells).map { position + $0 * 4 }
            ))
        }
        return chains
    }

    /// The cell a cell position entry names.
    static func cellKey(_ bytes: [UInt8], position: Int) -> DVDVideoCellKey {
        DVDVideoCellKey(vobID: readUInt16BE(bytes, at: position), cellID: bytes[position + 3])
    }

    /// Seconds in a BCD play time (hours, minutes, seconds, then the frame-rate code in the top
    /// two bits of the frames byte).
    static func bcdSeconds(_ bytes: [UInt8], at offset: Int) -> Double {
        guard offset + 4 <= bytes.count else { return 0 }
        func bcd(_ byte: UInt8) -> Double { Double(Int(byte >> 4) * 10 + Int(byte & 0x0F)) }
        let rate: Double = (bytes[offset + 3] >> 6) == 1 ? 25 : 30_000.0 / 1001.0
        return bcd(bytes[offset]) * 3600 + bcd(bytes[offset + 1]) * 60 + bcd(bytes[offset + 2])
            + bcd(bytes[offset + 3] & 0x3F) / rate
    }

    /// Reads the cells of title set `vts` and refuses what the shrink can't rebuild: an IFO
    /// that isn't a title set, tables after `VTS_C_ADT` other than `VTS_VOBU_ADMAP`, a cell in
    /// several pieces or cells that overlap (angle blocks and interleaved video), and a program
    /// chain that names a cell the address table doesn't have.
    static func readTitleSetCells(_ bytes: [UInt8], vts: Int) throws -> DVDVideoTitleSetCells {
        func refuse(_ reason: String) -> VideoShrinkError { .unsupportedTitleSet(vts: vts, reason: reason) }
        guard bytes.count >= sectorBytes, bytes.starts(with: Array("DVDVIDEO-VTS".utf8)) else {
            throw refuse("its IFO isn't a DVD-Video title set")
        }
        let ifoSectors = UInt32(bytes.count / sectorBytes)
        let cAdtSector = readUInt32BE(bytes, at: 0x00E0)
        let admapSector = readUInt32BE(bytes, at: 0x00E4)
        guard cAdtSector > 0, cAdtSector < ifoSectors, admapSector > cAdtSector, admapSector < ifoSectors else {
            throw refuse("its cell address table is missing")
        }
        // PTT_SRPT, PGCI, menu PGCI_UT, TMAPTI, menu C_ADT and menu VOBU_ADMAP must come first,
        // so the rebuilt cell tables can replace the end of the IFO.
        for pointer in [0x00C8, 0x00CC, 0x00D0, 0x00D4, 0x00D8, 0x00DC] where readUInt32BE(bytes, at: pointer) >= cAdtSector {
            throw refuse("its tables are in an order the shrink can't rewrite")
        }

        let base = Int(cAdtSector) * sectorBytes
        let count = (Int(readUInt32BE(bytes, at: base + 4)) + 1 - 8) / 12
        guard count > 0, base + 8 + count * 12 <= bytes.count else { throw refuse("its cell address table is empty") }
        var addresses: [DVDVideoCellAddress] = []
        var seen = Set<DVDVideoCellKey>()
        for index in 0..<count {
            let entry = base + 8 + index * 12
            let address = DVDVideoCellAddress(
                key: DVDVideoCellKey(vobID: readUInt16BE(bytes, at: entry), cellID: bytes[entry + 2]),
                startSector: readUInt32BE(bytes, at: entry + 4),
                endSector: readUInt32BE(bytes, at: entry + 8)
            )
            guard address.startSector <= address.endSector else { throw refuse("a cell ends before it starts") }
            guard seen.insert(address.key).inserted else {
                throw refuse("a cell is stored in pieces (multi-angle or interleaved video), which the shrink can't re-encode")
            }
            addresses.append(address)
        }
        let sorted = addresses.sorted { $0.startSector < $1.startSector }
        for (previous, next) in zip(sorted, sorted.dropFirst()) where next.startSector <= previous.endSector {
            throw refuse("two cells share sectors")
        }

        var seconds: [DVDVideoCellKey: Double] = [:]
        var frameRateCode: UInt8?
        for chain in programChainCells(bytes) {
            for (playback, position) in zip(chain.playback, chain.position) {
                let flags = bytes[playback]
                guard flags & 0x04 == 0, (flags >> 4) & 0x03 == 0 else {
                    throw refuse("it has a multi-angle title, which the shrink can't re-encode")
                }
                let key = cellKey(bytes, position: position)
                guard seen.contains(key) else { throw refuse("a program chain names a cell that isn't in the cell address table") }
                if seconds[key] == nil { seconds[key] = bcdSeconds(bytes, at: playback + 4) }
                if frameRateCode == nil { frameRateCode = bytes[playback + 7] >> 6 }
            }
        }
        return DVDVideoTitleSetCells(addresses: addresses, secondsByCell: seconds, frameRateCode: frameRateCode ?? 3)
    }

    // MARK: - Rebuilding a Title Set

    /// Rebuilds a `VTS_xx_0.IFO` (written the same to `.IFO` and `.BUP`) for re-encoded cells:
    /// - `VTS_C_ADT` keeps its order and VOB count, with each cell's new sectors;
    /// - `VTS_VOBU_ADMAP` lists every new VOBU;
    /// - each program chain's cell playback entries get the new first VOBU, last VOBU and end,
    ///   and are marked as starting a new clock (STC discontinuity 0x02 set, seamless 0x08
    ///   clear), as each cell was encoded on its own; the cell position entries, program maps
    ///   and chapter table are unchanged, as the cells keep their numbers;
    /// - `VTS_TMAPTI` keeps its time unit, entry count and discontinuity bits, each entry now
    ///   pointing at the new VOBU playing at that time;
    /// - `VTSI_MAT` gets the new sizes and table addresses.
    /// The IFO must have passed `readTitleSetCells`; a cell missing from `cells` keeps its old
    /// sectors.
    public static func relinkVTSIFO(
        _ ifo: [UInt8],
        cells: [DVDVideoRelinkedCellRange],
        menuVobSectors: UInt32,
        titleVobSectors: UInt32
    ) -> [UInt8] {
        let ifoSectors = UInt32(ifo.count / sectorBytes)
        let cAdtSector = readUInt32BE(ifo, at: 0x00E0)
        guard ifo.count >= sectorBytes, cAdtSector > 0, cAdtSector < ifoSectors else { return ifo }
        let byKey = Dictionary(cells.map { (DVDVideoCellKey(vobID: $0.vobID, cellID: $0.cellID), $0) },
                               uniquingKeysWith: { first, _ in first })

        let cAdt = padded(cellAddressTable(ifo, at: Int(cAdtSector) * sectorBytes, cells: byKey))
        let admap = padded(vobuAddressMap(cells.flatMap(\.vobuStarts).sorted()))
        var bytes = Array(ifo[0..<Int(cAdtSector) * sectorBytes])
        bytes.append(contentsOf: cAdt)
        bytes.append(contentsOf: admap)

        let admapSector = cAdtSector + UInt32(cAdt.count / sectorBytes)
        let newIfoSectors = UInt32(bytes.count / sectorBytes)
        writeUInt32BE(newIfoSectors * 2 + menuVobSectors + titleVobSectors - 1, into: &bytes, at: 0x000C) // VTS_EA
        writeUInt32BE(newIfoSectors - 1, into: &bytes, at: 0x001C)                                         // VTSI_EA
        writeUInt32BE(menuVobSectors > 0 ? newIfoSectors : 0, into: &bytes, at: 0x00C0)                    // VTSM_VOBS
        writeUInt32BE(titleVobSectors > 0 ? newIfoSectors + menuVobSectors : 0, into: &bytes, at: 0x00C4)  // VTSTT_VOBS
        writeUInt32BE(cAdtSector, into: &bytes, at: 0x00E0)                                                // VTS_C_ADT
        writeUInt32BE(admapSector, into: &bytes, at: 0x00E4)                                               // VTS_VOBU_ADMAP

        let chains = programChainCells(bytes)
        for chain in chains {
            for (playback, position) in zip(chain.playback, chain.position) {
                guard let cell = byKey[cellKey(bytes, position: position)] else { continue }
                bytes[playback] = (bytes[playback] & ~UInt8(0x08)) | 0x02
                writeUInt32BE(cell.startSector, into: &bytes, at: playback + 0x08)       // first VOBU
                if readUInt32BE(bytes, at: playback + 0x0C) != 0 {
                    writeUInt32BE(cell.endSector, into: &bytes, at: playback + 0x0C)     // first ILVU end
                }
                writeUInt32BE(cell.vobuStarts.last ?? cell.startSector, into: &bytes, at: playback + 0x10) // last VOBU
                writeUInt32BE(cell.endSector, into: &bytes, at: playback + 0x14)         // last sector
            }
        }
        rebuildTimeMaps(&bytes, chains: chains, cells: byKey)
        return bytes
    }

    /// `VTS_C_ADT` with the source's entries, order and VOB count, and the new sectors.
    static func cellAddressTable(_ ifo: [UInt8], at base: Int, cells: [DVDVideoCellKey: DVDVideoRelinkedCellRange]) -> [UInt8] {
        let count = max(0, (Int(readUInt32BE(ifo, at: base + 4)) + 1 - 8) / 12)
        var table = [UInt8](repeating: 0, count: 8 + count * 12)
        writeUInt16BE(readUInt16BE(ifo, at: base), into: &table, at: 0)
        writeUInt32BE(UInt32(table.count - 1), into: &table, at: 4)
        for index in 0..<count {
            let source = base + 8 + index * 12
            let target = 8 + index * 12
            guard source + 12 <= ifo.count else { break }
            table.replaceSubrange(target..<target + 12, with: ifo[source..<source + 12])
            if let cell = cells[DVDVideoCellKey(vobID: readUInt16BE(ifo, at: source), cellID: ifo[source + 2])] {
                writeUInt32BE(cell.startSector, into: &table, at: target + 4)
                writeUInt32BE(cell.endSector, into: &table, at: target + 8)
            }
        }
        return table
    }

    /// `VTS_VOBU_ADMAP`: its last byte, then the first sector of every VOBU.
    static func vobuAddressMap(_ starts: [UInt32]) -> [UInt8] {
        var table = [UInt8](repeating: 0, count: 4 + starts.count * 4)
        writeUInt32BE(UInt32(table.count - 1), into: &table, at: 0)
        for (index, start) in starts.enumerated() {
            writeUInt32BE(start, into: &table, at: 4 + index * 4)
        }
        return table
    }

    /// `table` with zeros up to a whole number of sectors.
    static func padded(_ table: [UInt8]) -> [UInt8] {
        let remainder = table.count % sectorBytes
        return remainder == 0 ? table : table + [UInt8](repeating: 0, count: sectorBytes - remainder)
    }

    // MARK: - Time Maps

    /// Points each `VTS_TMAPTI` entry (one map per program chain; entry `n` is the VOBU playing
    /// `(n + 1) × time unit` seconds into the chain) at the new VOBU, keeping its discontinuity bit.
    static func rebuildTimeMaps(_ bytes: inout [UInt8], chains: [DVDVideoProgramChainCells],
                                cells: [DVDVideoCellKey: DVDVideoRelinkedCellRange]) {
        let table = Int(readUInt32BE(bytes, at: 0x00D4)) * sectorBytes
        guard table > 0, table + 8 <= bytes.count else { return }
        let count = Int(readUInt16BE(bytes, at: table))
        for index in 0..<min(count, chains.count) {
            let pointer = table + 8 + index * 4
            guard pointer + 4 <= bytes.count else { break }
            let map = table + Int(readUInt32BE(bytes, at: pointer))
            guard map + 4 <= bytes.count else { continue }
            let unit = Double(bytes[map])
            let entries = Int(readUInt16BE(bytes, at: map + 2))
            let order = chains[index].position.compactMap { cells[cellKey(bytes, position: $0)] }
            guard unit > 0, !order.isEmpty else { continue }
            for entry in 0..<entries {
                let at = map + 4 + entry * 4
                guard at + 4 <= bytes.count else { break }
                let sector = vobuSector(at: Double(entry + 1) * unit, in: order)
                let discontinuity = readUInt32BE(bytes, at: at) & 0x8000_0000
                writeUInt32BE(discontinuity | (sector & 0x7FFF_FFFF), into: &bytes, at: at)
            }
        }
    }

    /// The first sector of the VOBU playing `seconds` into a chain of `cells`, played in order;
    /// past the end, the last cell's last VOBU.
    static func vobuSector(at seconds: Double, in cells: [DVDVideoRelinkedCellRange]) -> UInt32 {
        var remaining = seconds
        for (index, cell) in cells.enumerated() {
            guard remaining < cell.seconds || index == cells.count - 1 else {
                remaining -= cell.seconds
                continue
            }
            var chosen = cell.vobuStarts.first ?? cell.startSector
            for (start, time) in zip(cell.vobuStarts, cell.vobuSeconds) where time <= remaining {
                chosen = start
            }
            return chosen
        }
        return 0
    }
}
