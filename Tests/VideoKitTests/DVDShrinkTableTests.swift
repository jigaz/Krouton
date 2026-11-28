#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import VideoKit

// MARK: - Reading and Rebuilding Title Set Tables

final class DVDShrinkTableTests: XCTestCase {
    private typealias Cell = DVDShrinkFixtures.Cell
    private let twoCells = [Cell(cell: 1, start: 0, end: 99, seconds: 10, flags: 0x08),
                            Cell(cell: 2, start: 100, end: 199, seconds: 20, flags: 0x08)]

    func testReadsCellsAndPlayTimes() throws {
        let cells = try DVDVideoIFORelinker.readTitleSetCells(DVDShrinkFixtures.titleSetIFO(cells: twoCells), vts: 1)
        XCTAssertEqual(cells.addresses.map(\.startSector), [0, 100])
        XCTAssertEqual(cells.addresses.map(\.endSector), [99, 199])
        XCTAssertEqual(cells.addresses.map(\.key.cellID), [1, 2])
        XCTAssertEqual(cells.secondsByCell[DVDVideoCellKey(vobID: 1, cellID: 2)] ?? 0, 20, accuracy: 0.001)
        XCTAssertEqual(cells.totalSeconds, 30, accuracy: 0.001)
        XCTAssertEqual(cells.frameRateCode, 3)
    }

    private func assertRefused(_ ifo: [UInt8], file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try DVDVideoIFORelinker.readTitleSetCells(ifo, vts: 2), file: file, line: line) { error in
            guard case .unsupportedTitleSet(let vts, _)? = error as? VideoShrinkError else {
                return XCTFail("unexpected error \(error)", file: file, line: line)
            }
            XCTAssertEqual(vts, 2, file: file, line: line)
        }
    }

    func testRefusesWhatItCannotRebuild() {
        assertRefused([UInt8](repeating: 0x11, count: 4096))                                  // not a title set
        assertRefused(DVDShrinkFixtures.titleSetIFO(cells: [Cell(cell: 1, start: 0, end: 9, seconds: 1, flags: 0x04)])) // interleaved
        assertRefused(DVDShrinkFixtures.titleSetIFO(cells: [Cell(cell: 1, start: 0, end: 9, seconds: 1, flags: 0x10)])) // angle block
        assertRefused(DVDShrinkFixtures.titleSetIFO(cells: [Cell(cell: 1, start: 0, end: 9, seconds: 1),
                                                            Cell(cell: 1, start: 10, end: 19, seconds: 1)])) // one cell in two pieces
        assertRefused(DVDShrinkFixtures.titleSetIFO(cells: [Cell(cell: 1, start: 0, end: 9, seconds: 1),
                                                            Cell(cell: 2, start: 5, end: 19, seconds: 1)]))  // overlapping cells
        var lateTimeMap = DVDShrinkFixtures.titleSetIFO(cells: twoCells)
        DVDVideoIFORelinker.writeUInt32BE(4, into: &lateTimeMap, at: 0x00D4)                  // TMAPTI after C_ADT
        assertRefused(lateTimeMap)
    }

    /// Cells keep their numbers and order; every table that addresses sectors follows them.
    func testRelinkRebuildsCellTablesAndTimeMap() {
        let source = DVDShrinkFixtures.titleSetIFO(cells: twoCells, timeUnit: 10, timeMap: [0x8000_0005, 50, 150])
        let shrunk = [
            DVDVideoRelinkedCellRange(vobID: 1, cellID: 1, startSector: 0, endSector: 39,
                                      vobuStarts: [0, 20], vobuSeconds: [0, 5], seconds: 10),
            DVDVideoRelinkedCellRange(vobID: 1, cellID: 2, startSector: 40, endSector: 59,
                                      vobuStarts: [40, 50], vobuSeconds: [0, 10], seconds: 20)
        ]
        let out = DVDVideoIFORelinker.relinkVTSIFO(source, cells: shrunk, menuVobSectors: 0, titleVobSectors: 60)
        func u32(_ at: Int) -> UInt32 { DVDVideoIFORelinker.readUInt32BE(out, at: at) }

        XCTAssertEqual(out.count, 5 * 2048)
        XCTAssertEqual(u32(0x001C), 4)                        // VTSI_EA
        XCTAssertEqual(u32(0x000C), 5 * 2 + 60 - 1)           // VTS_EA
        XCTAssertEqual(u32(0x00C4), 5)                        // VTSTT_VOBS
        XCTAssertEqual(u32(0x00E0), 3)
        XCTAssertEqual(u32(0x00E4), 4)

        let cAdt = 3 * 2048
        XCTAssertEqual(u32(cAdt + 4), 8 + 24 - 1)
        XCTAssertEqual([u32(cAdt + 12), u32(cAdt + 16), u32(cAdt + 24), u32(cAdt + 28)], [0, 39, 40, 59])
        XCTAssertEqual(out[cAdt + 8 + 12 + 2], 2)

        let admap = 4 * 2048
        XCTAssertEqual(u32(admap), 4 + 16 - 1)
        XCTAssertEqual((0..<4).map { u32(admap + 4 + $0 * 4) }, [0, 20, 40, 50])

        let second = 2048 + 16 + 0xEC + 24
        XCTAssertEqual(out[second], 0x02)                     // new clock, not seamless
        XCTAssertEqual([u32(second + 0x08), u32(second + 0x0C), u32(second + 0x10), u32(second + 0x14)], [40, 59, 50, 59])

        let map = 2 * 2048 + 12
        XCTAssertEqual(out[map], 10)
        XCTAssertEqual((0..<3).map { u32(map + 4 + $0 * 4) }, [0x8000_0000 | 40, 50, 50])
    }

    func testVOBUAtTimeWalksTheChain() {
        let cells = [
            DVDVideoRelinkedCellRange(vobID: 1, cellID: 1, startSector: 0, endSector: 9, vobuStarts: [0, 5], vobuSeconds: [0, 2], seconds: 4),
            DVDVideoRelinkedCellRange(vobID: 1, cellID: 2, startSector: 10, endSector: 19, vobuStarts: [10, 15], vobuSeconds: [0, 2], seconds: 4)
        ]
        XCTAssertEqual(DVDVideoIFORelinker.vobuSector(at: 1, in: cells), 0)
        XCTAssertEqual(DVDVideoIFORelinker.vobuSector(at: 3, in: cells), 5)
        XCTAssertEqual(DVDVideoIFORelinker.vobuSector(at: 4, in: cells), 10)
        XCTAssertEqual(DVDVideoIFORelinker.vobuSector(at: 7, in: cells), 15)
        XCTAssertEqual(DVDVideoIFORelinker.vobuSector(at: 100, in: cells), 15)
    }

    // MARK: - Bitrate

    func testBitrateComesFromPlayTimeAndCopiedStreams() {
        let twoHours = VideoDiscPlanner.shrinkVideoKbps(seconds: 7_200, copiedStreamBytes: 1_000_000_000,
                                                        fixedBytes: 50_000_000, capacityBytes: 4_700_372_992)
        XCTAssertLessThanOrEqual(abs(twoHours - 3_819), 1)
        let moreAudio = VideoDiscPlanner.shrinkVideoKbps(seconds: 7_200, copiedStreamBytes: 2_000_000_000,
                                                         fixedBytes: 50_000_000, capacityBytes: 4_700_372_992)
        XCTAssertLessThan(moreAudio, twoHours)
        XCTAssertEqual(VideoDiscPlanner.shrinkVideoKbps(seconds: 7_200, copiedStreamBytes: 5_000_000_000,
                                                        fixedBytes: 0, capacityBytes: 4_700_372_992), 0)
        XCTAssertEqual(VideoDiscPlanner.shrinkVideoKbps(seconds: 600, copiedStreamBytes: 0, fixedBytes: 0,
                                                        capacityBytes: 4_700_372_992), 8_000)
    }

    func testOversizeResultSuggestsALowerBitrate() {
        XCTAssertEqual(VideoDiscPlanner.suggestedShrinkVideoKbps(usedKbps: 4_000, writtenBytes: 5_000_000_000,
                                                                 videoBytes: 4_000_000_000, limitBytes: 4_680_000_000), 3_606)
        XCTAssertNil(VideoDiscPlanner.suggestedShrinkVideoKbps(usedKbps: 4_000, writtenBytes: 5_000_000_000,
                                                               videoBytes: 100_000_000, limitBytes: 4_680_000_000))
    }
}
