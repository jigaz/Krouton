#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import VideoKit

// MARK: - Navigation Packs of a Re-encoded Cell

final class DVDNavPackTests: XCTestCase {
    /// VOBUs at sectors 0, 2 and 5 of a cell: the VOBU_SRI of each follows the DVD-Video order
    /// (FWDI Video, FWDI 240 ... 1, FWDI Next, BWDI Prev, BWDI 1 ... 240, BWDI Video) and ends
    /// at the cell's edges.
    func testSearchPointersLandInTheirOwnSlots() {
        let starts: [UInt32] = [0, 2, 5]
        let none: UInt32 = 0x3FFF_FFFF
        let middle = DVDVideoIFORelinker.searchPointers(vobuStarts: starts, index: 1)
        XCTAssertEqual(middle.count, 42)
        XCTAssertEqual(middle[0], 0x8000_0003)     // FWDI Video
        XCTAssertEqual(middle[1], none)            // FWDI 240
        XCTAssertEqual(middle[18], none)           // FWDI 2
        XCTAssertEqual(middle[19], 0x8000_0003)    // FWDI 1
        XCTAssertEqual(middle[20], 0x8000_0003)    // FWDI Next
        XCTAssertEqual(middle[21], 0x8000_0002)    // BWDI Prev
        XCTAssertEqual(middle[22], 0x8000_0002)    // BWDI 1
        XCTAssertEqual(middle[23], none)           // BWDI 2
        XCTAssertEqual(middle[40], none)           // BWDI 240
        XCTAssertEqual(middle[41], 0x8000_0002)    // BWDI Video
        let first = DVDVideoIFORelinker.searchPointers(vobuStarts: starts, index: 0)
        XCTAssertEqual(first[18], 0x8000_0005)     // FWDI 2
        XCTAssertEqual(first[21], none)
        let last = DVDVideoIFORelinker.searchPointers(vobuStarts: starts, index: 2)
        XCTAssertEqual(last[23], 0x8000_0005)      // BWDI 2
        XCTAssertEqual(last[20], none)
    }

    func testPackKindsAndPresentationTimes() {
        XCTAssertEqual(DVDVideoIFORelinker.packKind(DVDShrinkFixtures.navigationPack(), at: 0), .navigation)
        XCTAssertEqual(DVDVideoIFORelinker.packKind(DVDShrinkFixtures.pesPack(stream: 0xE0, pts: nil), at: 0), .video)
        XCTAssertEqual(DVDVideoIFORelinker.packKind(DVDShrinkFixtures.pesPack(stream: 0xBD, pts: 9), at: 0), .other)
        XCTAssertEqual(DVDVideoIFORelinker.packKind(DVDShrinkFixtures.pesPack(stream: 0xBE, pts: nil), at: 0), .padding)
        XCTAssertEqual(DVDVideoIFORelinker.packKind([UInt8](repeating: 0, count: 2048), at: 0), .notAPack)
        let times = DVDVideoIFORelinker.videoPresentationTimes(DVDShrinkFixtures.pesPack(stream: 0xE0, pts: 8_589_934_000), at: 0)
        XCTAssertTrue(times.isVideo)
        XCTAssertEqual(times.times, [8_589_934_000])
        XCTAssertFalse(DVDVideoIFORelinker.videoPresentationTimes(DVDShrinkFixtures.pesPack(stream: 0xBD, pts: 9), at: 0).isVideo)
    }

    func testBCDTimes() {
        XCTAssertEqual(DVDVideoIFORelinker.bcdTime(seconds: 3_725.5, frameRateCode: 3), 0x0102_05D5)
        XCTAssertEqual(DVDVideoIFORelinker.bcdTime(seconds: 0.5, frameRateCode: 1), 0x0000_0052)
        XCTAssertEqual(DVDVideoIFORelinker.bcdTime(seconds: 0, frameRateCode: 3), 0x0000_00C0)
    }

    /// Two VOBUs (sectors 0-2 and 3-5) of a cell written from sector 100 as cell 2 of VOB 1.
    func testScannedCellGetsItsNavigation() {
        let sectors = [
            DVDShrinkFixtures.navigationPack(),
            DVDShrinkFixtures.pesPack(stream: 0xE0, pts: 51_003),
            DVDShrinkFixtures.pesPack(stream: 0xE0, pts: 48_000),
            DVDShrinkFixtures.navigationPack(),
            DVDShrinkFixtures.pesPack(stream: 0xE0, pts: 54_006),
            DVDShrinkFixtures.pesPack(stream: 0xBD, pts: 54_000)
        ]
        let bytes = sectors.flatMap { $0 }
        var scanner = DVDVideoVOBUScanner()
        for sector in 0..<sectors.count { scanner.scan(bytes, at: sector * 2048) }
        scanner.finish()
        XCTAssertEqual(scanner.vobus, [DVDVideoVOBU(sector: 0, firstPTS: 48_000, lastPTS: 51_003),
                                       DVDVideoVOBU(sector: 3, firstPTS: 54_006, lastPTS: 54_006)])
        XCTAssertEqual(scanner.sectorCount, 6)
        XCTAssertEqual(scanner.videoSectors, 3)
        XCTAssertEqual(scanner.frameTicks, 3_003)

        let key = DVDVideoCellKey(vobID: 1, cellID: 2)
        let navigation = DVDVideoIFORelinker.cellNavigation(vobus: scanner.vobus, sectorCount: 6, cellStart: 100, key: key,
                                                            frameRateCode: 3, frameTicks: scanner.frameTicks)
        let first = navigation.fields[0], second = navigation.fields[1]
        XCTAssertEqual([first.sector, first.lastSectorOffset, first.startPTM, first.endPTM], [100, 2, 48_000, 54_006])
        XCTAssertEqual([second.sector, second.lastSectorOffset, second.startPTM, second.endPTM], [103, 2, 54_006, 57_009])
        XCTAssertEqual(first.cellElapsed, 0xC0)
        XCTAssertEqual(second.cellElapsed, 0xC2)
        XCTAssertEqual(second.searchPointers[21], 0x8000_0003)
        XCTAssertEqual(navigation.cell.startSector, 100)
        XCTAssertEqual(navigation.cell.endSector, 105)
        XCTAssertEqual(navigation.cell.vobuStarts, [100, 103])
        XCTAssertEqual(navigation.cell.seconds, 9_009.0 / 90_000, accuracy: 1e-9)

        var patched = bytes
        DVDVideoIFORelinker.patchNavigationPack(&patched, at: 3 * 2048, with: second)
        let base = 3 * 2048
        func u32(_ at: Int) -> UInt32 { DVDVideoIFORelinker.readUInt32BE(patched, at: base + at) }
        XCTAssertEqual([u32(0x2D), u32(0x39), u32(0x3D), u32(0x45)], [103, 54_006, 57_009, 0xC2])
        XCTAssertEqual([u32(0x40B), u32(0x40F), u32(0x423)], [103, 2, 0xC2])
        XCTAssertEqual(DVDVideoIFORelinker.readUInt16BE(patched, at: base + 0x41F), 1)
        XCTAssertEqual(patched[base + 0x422], 2)
        XCTAssertEqual(u32(0x4F1 + 21 * 4), 0x8000_0003)
        XCTAssertEqual(Array(patched[0..<base]), Array(bytes[0..<base]))
    }
}
