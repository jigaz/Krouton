#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import VideoKit

// MARK: - A Real Re-encode With ffmpeg

/// Shrinks a small two-chapter title made with ffmpeg (skipped without ffmpeg; CI's
/// `avchd-real-encode` job has it) and checks that both cells survive with their numbers, that
/// every table points at real NV_PCKs, and that each NV_PCK names its own cell.
final class DVDShrinkRealEncodeTests: XCTestCase {
    private func run(_ ffmpeg: URL, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = ffmpeg
        process.arguments = ["-y", "-nostdin", "-hide_banner", "-loglevel", "error"] + arguments
        try process.run()
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "ffmpeg \(arguments.joined(separator: " "))")
    }

    func testTwoChaptersSurviveTheShrink() throws {
        guard let ffmpeg = DVDVideoIFORelinker.locateFFmpegExecutable() else { throw XCTSkip("ffmpeg isn't installed") }
        let root = try DVDShrinkFixtures.temporaryFolder("DVDShrinkRealEncode")
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("in/VIDEO_TS")
        let output = root.appendingPathComponent("out/VIDEO_TS")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)

        // Two 3-second chapters, each starting with its own NV_PCK.
        var title = Data()
        var chapterSectors: [UInt32] = []
        for (index, tone) in ["440", "660"].enumerated() {
            let clip = root.appendingPathComponent("chapter\(index).mpg")
            try run(ffmpeg, ["-f", "lavfi", "-i", "testsrc2=size=720x480:rate=30000/1001", "-f", "lavfi",
                             "-i", "sine=frequency=\(tone):sample_rate=48000", "-t", "3", "-target", "ntsc-dvd",
                             "-c:a", "ac3", clip.path])
            let data = try Data(contentsOf: clip)
            chapterSectors.append(UInt32(data.count / 2048))
            title.append(data.prefix(data.count / 2048 * 2048))
        }
        try title.write(to: source.appendingPathComponent("VTS_01_1.VOB"))
        let ifo = DVDShrinkFixtures.titleSetIFO(cells: [
            .init(cell: 1, start: 0, end: chapterSectors[0] - 1, seconds: 3),
            .init(cell: 2, start: chapterSectors[0], end: chapterSectors[0] + chapterSectors[1] - 1, seconds: 3)
        ], timeUnit: 1, timeMap: [0, 0, 0, 0, 0])
        try Data(ifo).write(to: source.appendingPathComponent("VTS_01_0.IFO"))
        var vmg = [UInt8](repeating: 0, count: 2048)
        vmg.replaceSubrange(0..<12, with: Array("DVDVIDEO-VMG".utf8))
        try Data(vmg).write(to: source.appendingPathComponent("VIDEO_TS.IFO"))

        let entries = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: [.fileSizeKey])
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        let kbps = try VideoDiscPlanner.requantizeVideoTS(entries: entries, outputVideoTSDirectory: output, preserveMenus: true,
                                                          videoKbps: 1_500, ffmpegURL: ffmpeg,
                                                          capacityBytes: VideoTargetMedium.dvd5SingleLayer.capacityBytes)
        XCTAssertEqual(kbps, 1_500)

        let newIFO = try [UInt8](Data(contentsOf: output.appendingPathComponent("VTS_01_0.IFO")))
        XCTAssertEqual(try Data(contentsOf: output.appendingPathComponent("VTS_01_0.BUP")), Data(newIFO))
        let vob = try [UInt8](Data(contentsOf: output.appendingPathComponent("VTS_01_1.VOB")))
        let cells = try DVDVideoIFORelinker.readTitleSetCells(newIFO, vts: 1)
        XCTAssertEqual(cells.addresses.map(\.key.cellID), [1, 2])
        XCTAssertEqual(cells.addresses.first?.startSector, 0)
        XCTAssertEqual(cells.addresses[1].startSector, cells.addresses[0].endSector + 1)
        XCTAssertEqual(Int(cells.addresses[1].endSector + 1) * 2048, vob.count)

        // Every NV_PCK names its own cell and sector.
        let navSectors = (0..<vob.count / 2048).filter { DVDVideoIFORelinker.isNavigationPack(vob, at: $0 * 2048) }
        XCTAssertGreaterThan(navSectors.count, 2)
        for sector in navSectors {
            let base = sector * 2048
            let cell = cells.addresses.first { UInt32(sector) >= $0.startSector && UInt32(sector) <= $0.endSector }
            XCTAssertEqual(vob[base + 0x422], cell?.key.cellID, "NV_PCK at \(sector)")
            XCTAssertEqual(DVDVideoIFORelinker.readUInt16BE(vob, at: base + 0x41F), 1)
            XCTAssertEqual(DVDVideoIFORelinker.readUInt32BE(vob, at: base + 0x40B), UInt32(sector))
        }
        for address in cells.addresses {
            XCTAssertTrue(navSectors.contains(Int(address.startSector)), "cell \(address.key.cellID) starts at an NV_PCK")
        }

        // VOBU_ADMAP lists exactly those NV_PCKs, and the time map and cell playback point at them.
        let admap = Int(DVDVideoIFORelinker.readUInt32BE(newIFO, at: 0x00E4)) * 2048
        let admapCount = (Int(DVDVideoIFORelinker.readUInt32BE(newIFO, at: admap)) + 1 - 4) / 4
        let listed = (0..<admapCount).map { Int(DVDVideoIFORelinker.readUInt32BE(newIFO, at: admap + 4 + $0 * 4)) }
        XCTAssertEqual(listed, navSectors)
        let map = Int(DVDVideoIFORelinker.readUInt32BE(newIFO, at: 0x00D4)) * 2048 + 12
        let timeMap = (0..<5).map { Int(DVDVideoIFORelinker.readUInt32BE(newIFO, at: map + 4 + $0 * 4) & 0x7FFF_FFFF) }
        XCTAssertTrue(timeMap.allSatisfy { navSectors.contains($0) }, "time map \(timeMap)")
        XCTAssertEqual(timeMap, timeMap.sorted())
        XCTAssertGreaterThanOrEqual(timeMap[3], Int(cells.addresses[1].startSector))
        let second = DVDVideoIFORelinker.programChainCells(newIFO)[0].playback[1]
        XCTAssertEqual(DVDVideoIFORelinker.readUInt32BE(newIFO, at: second + 0x08), cells.addresses[1].startSector)
        XCTAssertTrue(navSectors.contains(Int(DVDVideoIFORelinker.readUInt32BE(newIFO, at: second + 0x10))))
        XCTAssertEqual(DVDVideoIFORelinker.readUInt32BE(newIFO, at: second + 0x14), cells.addresses[1].endSector)
    }
}
