#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import VideoKit

// MARK: - Title VOBs Read and Written in Pieces

final class DVDVOBSetTests: XCTestCase {
    private let vobs = DVDVideoVOBSet(files: [
        DVDVideoVOBFile(url: URL(fileURLWithPath: "/x/VTS_01_1.VOB"), sectors: 10),
        DVDVideoVOBFile(url: URL(fileURLWithPath: "/x/VTS_01_2.VOB"), sectors: 10)
    ])

    func testACellAcrossTwoFilesBecomesTwoSubfiles() {
        XCTAssertEqual(vobs.sectorCount, 20)
        XCTAssertEqual(vobs.pieces(first: 8, last: 11), [
            DVDVideoVOBPiece(url: URL(fileURLWithPath: "/x/VTS_01_1.VOB"), start: 8 * 2048, end: 10 * 2048),
            DVDVideoVOBPiece(url: URL(fileURLWithPath: "/x/VTS_01_2.VOB"), start: 0, end: 2 * 2048)
        ])
        XCTAssertEqual(vobs.ffmpegInput(first: 8, last: 11),
                       "concat:subfile,,start,16384,end,20480,,:/x/VTS_01_1.VOB|subfile,,start,0,end,4096,,:/x/VTS_01_2.VOB")
        XCTAssertEqual(vobs.ffmpegInput(first: 12, last: 13), "subfile,,start,4096,end,8192,,:/x/VTS_01_2.VOB")
        let awkward = DVDVideoVOBSet(files: [DVDVideoVOBFile(url: URL(fileURLWithPath: "/a|b/VTS_01_1.VOB"), sectors: 4)])
        XCTAssertNil(awkward.ffmpegInput(first: 0, last: 1))
    }

    func testChunksAreWholeSectorsAndStopAtTheEnd() throws {
        let folder = try DVDShrinkFixtures.temporaryFolder("DVDVOBSetTests")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("cell.vob")
        let sectors = DVDVideoVOBSet.chunkSectors * 2 + 6
        try Data((0..<(sectors * 2048 + 100)).map { UInt8($0 % 251) }).write(to: url)
        var total = 0
        var firstBytes: [UInt8] = []
        try DVDVideoVOBSet.forEachChunk(of: url, from: 2048, to: Int64(sectors * 2048)) { bytes in
            XCTAssertEqual(bytes.count % 2048, 0)
            if firstBytes.isEmpty { firstBytes = Array(bytes.prefix(4)) }
            total += bytes.count
        }
        XCTAssertEqual(total, (sectors - 1) * 2048)
        XCTAssertEqual(firstBytes, (2048..<2052).map { UInt8($0 % 251) })
    }

    func testCountsPacksByKind() throws {
        let folder = try DVDShrinkFixtures.temporaryFolder("DVDVOBSetTests")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("VTS_01_1.VOB")
        let packs = [DVDShrinkFixtures.navigationPack(), DVDShrinkFixtures.pesPack(stream: 0xE0, pts: 1),
                     DVDShrinkFixtures.pesPack(stream: 0xBD, pts: 1), DVDShrinkFixtures.pesPack(stream: 0xBD, pts: nil),
                     DVDShrinkFixtures.pesPack(stream: 0xBE, pts: nil)]
        try Data(packs.flatMap { $0 }).write(to: url)
        let counts = try DVDVideoVOBSet(urls: [url]).countPacks(first: 0, last: 4)
        XCTAssertEqual(counts, DVDVideoPackCounts(navigation: 1, video: 1, padding: 1, other: 2))
        XCTAssertEqual(try DVDVideoVOBSet(urls: [url]).countPacks(first: 2, last: 2).other, 1)
    }

    func testWriterStartsTheNextFileAtTheLimit() throws {
        let folder = try DVDShrinkFixtures.temporaryFolder("DVDVOBSetTests")
        defer { try? FileManager.default.removeItem(at: folder) }
        let writer = DVDVideoVOBSetWriter(directory: folder, prefix: "VTS_03", vts: 3, maxFileBytes: 4 * 2048)
        try writer.append([UInt8](repeating: 1, count: 6 * 2048))
        try writer.append([UInt8](repeating: 2, count: 3 * 2048))
        try writer.close()
        XCTAssertEqual(writer.sectorsWritten, 9)
        func size(_ name: String) -> Int {
            (try? folder.appendingPathComponent(name).resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
        }
        XCTAssertEqual([size("VTS_03_1.VOB"), size("VTS_03_2.VOB"), size("VTS_03_3.VOB")], [4 * 2048, 4 * 2048, 2048])
        let second = try Data(contentsOf: folder.appendingPathComponent("VTS_03_2.VOB"))
        XCTAssertEqual(second.first, 1)
        XCTAssertEqual(second.last, 2)
    }
}
