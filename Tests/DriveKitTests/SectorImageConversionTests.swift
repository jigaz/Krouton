import Foundation
import OpticalCore
import XCTest
@testable import DriveKit

/// `DriveController.convertSectorImage`: .iso to Mode 1 .bin/.cue and back, on files in a
/// temporary folder. No drive and no drive controller state are involved.
final class SectorImageConversionTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("SectorImageConversionTests_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func pattern(count: Int, seed: Int = 0) -> Data {
        Data((0..<count).map { UInt8((($0 + seed) % 251) & 0xFF) })
    }

    private func convert(_ url: URL) -> (outputURL: URL?, report: BurnSessionReport) {
        DriveController.convertSectorImage(sourceURL: url, startTime: Date())
    }

    private static let sync: [UInt8] = [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00]

    // MARK: - .iso to .bin/.cue

    func testISOBecomesMode1SectorsWithACueSheet() throws {
        let iso = folder.appendingPathComponent("disc.iso")
        let payload = pattern(count: 5000)
        try payload.write(to: iso)

        let result = convert(iso)
        XCTAssertTrue(result.report.isSuccess)
        XCTAssertEqual(result.outputURL?.lastPathComponent, "disc.cue")
        XCTAssertEqual(result.report.sectorsWritten, 3)
        XCTAssertEqual(result.report.bytesWritten, 3 * 2352)

        let bin = try Data(contentsOf: folder.appendingPathComponent("disc.bin"))
        XCTAssertEqual(bin.count, 3 * 2352)
        for sector in 0..<3 {
            let base = sector * 2352
            XCTAssertEqual(Array(bin[base..<(base + 12)]), Self.sync)
            // MSF in BCD from 00:02:00 (the 150-frame pregap), then mode 1.
            XCTAssertEqual(Array(bin[(base + 12)..<(base + 16)]), [0x00, 0x02, UInt8(sector), 0x01])
            // EDC, the 8 reserved bytes and ECC are left as zeros.
            XCTAssertTrue(bin[(base + 2064)..<(base + 2352)].allSatisfy { $0 == 0 })
        }
        XCTAssertEqual(bin[16..<2064], payload[0..<2048])
        XCTAssertEqual(bin[(2352 + 16)..<(2352 + 2064)], payload[2048..<4096])
        // The last sector holds the 904 bytes left, then zeros.
        let lastPayload = bin[(2 * 2352 + 16)..<(2 * 2352 + 2064)]
        XCTAssertEqual(Data(lastPayload.prefix(904)), payload[4096..<5000])
        XCTAssertTrue(lastPayload.dropFirst(904).allSatisfy { $0 == 0 })

        let cue = try String(contentsOf: folder.appendingPathComponent("disc.cue"), encoding: .utf8)
        XCTAssertEqual(cue, "FILE \"disc.bin\" BINARY\r\n  TRACK 01 MODE1/2352\r\n    INDEX 01 00:00:00\r\n")
    }

    func testSectorAddressesAreBinaryCodedDecimal() throws {
        let iso = folder.appendingPathComponent("long.iso")
        try Data(count: 751 * 2048).write(to: iso)

        XCTAssertTrue(convert(iso).report.isSuccess)
        let bin = try Data(contentsOf: folder.appendingPathComponent("long.bin"))
        XCTAssertEqual(bin.count, 751 * 2352)
        func header(_ sector: Int) -> [UInt8] { Array(bin[(sector * 2352 + 12)..<(sector * 2352 + 16)]) }
        XCTAssertEqual(header(74), [0x00, 0x02, 0x74, 0x01])  // frame 224: 00:02:74
        XCTAssertEqual(header(75), [0x00, 0x03, 0x00, 0x01])
        XCTAssertEqual(header(750), [0x00, 0x12, 0x00, 0x01]) // frame 900: 00:12:00
    }

    func testISOTooLongForCDAddressesIsRefusedBeforeWriting() throws {
        let iso = folder.appendingPathComponent("dvd.iso")
        FileManager.default.createFile(atPath: iso.path, contents: nil)
        let handle = try FileHandle(forWritingTo: iso)
        // A sparse file: 449,850 sectors plus the pregap is one frame past 99:59:74.
        try handle.truncate(atOffset: 449_850 * 2048)
        try handle.close()

        let result = convert(iso)
        XCTAssertNil(result.outputURL)
        XCTAssertFalse(result.report.isSuccess)
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("dvd.bin").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("dvd.cue").path))
    }

    // MARK: - .bin to .iso

    func testRoundTripThroughTheCueGivesTheISOBack() throws {
        let iso = folder.appendingPathComponent("trip.iso")
        let payload = pattern(count: 5000, seed: 7)
        try payload.write(to: iso)
        XCTAssertTrue(convert(iso).report.isSuccess)

        // Choosing the .cue converts the .bin beside it.
        let back = convert(folder.appendingPathComponent("trip.cue"))
        XCTAssertTrue(back.report.isSuccess)
        XCTAssertEqual(back.outputURL?.lastPathComponent, "trip_Converted.iso")
        XCTAssertEqual(back.report.sectorsWritten, 3)

        let restored = try Data(contentsOf: folder.appendingPathComponent("trip_Converted.iso"))
        XCTAssertEqual(restored.count, 3 * 2048)
        XCTAssertEqual(restored.prefix(5000), payload)
        XCTAssertTrue(restored.dropFirst(5000).allSatisfy { $0 == 0 })
    }

    func testMode2Form1SectorsKeepThePayloadAfterTheSubheader() throws {
        var bin = Data()
        for sector in 0..<2 {
            var raw = Data(Self.sync)
            raw.append(contentsOf: [0x00, 0x02, UInt8(sector), 0x02])
            raw.append(Data(repeating: 0xEE, count: 8)) // XA subheader
            raw.append(pattern(count: 2048, seed: sector * 13))
            raw.append(Data(count: 2352 - raw.count))
            bin.append(raw)
        }
        let source = folder.appendingPathComponent("xa.bin")
        try bin.write(to: source)

        let result = convert(source)
        XCTAssertTrue(result.report.isSuccess)
        let iso = try Data(contentsOf: folder.appendingPathComponent("xa_Converted.iso"))
        XCTAssertEqual(iso, pattern(count: 2048) + pattern(count: 2048, seed: 13))
    }

    func testBinThatIsNotWholeRawSectorsIsCopiedUnchanged() throws {
        let source = folder.appendingPathComponent("odd.bin")
        let bytes = pattern(count: 3000)
        try bytes.write(to: source)

        XCTAssertTrue(convert(source).report.isSuccess)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent("odd_Converted.iso")), bytes)
    }

    func testMissingSourceReportsAFailure() {
        let result = convert(folder.appendingPathComponent("gone.bin"))
        XCTAssertNil(result.outputURL)
        XCTAssertFalse(result.report.isSuccess)
        XCTAssertEqual(result.report.bytesWritten, 0)
    }

    // MARK: - Abort

    /// Abort stops the conversion between chunks: no output and no hidden temporary file is left
    /// beside the source, and the report says it was stopped.
    func testStoppedConversionLeavesOnlyTheSource() throws {
        for name in ["stop.iso", "stop.bin"] {
            let source = folder.appendingPathComponent(name)
            try pattern(count: 2352 * 4).write(to: source)
            let result = DriveController.convertSectorImage(sourceURL: source, startTime: Date(), isCancelled: { true })
            XCTAssertNil(result.outputURL)
            XCTAssertFalse(result.report.isSuccess)
            XCTAssertEqual(result.report.title, "Conversion Stopped")
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path), [name])
            try FileManager.default.removeItem(at: source)
        }
    }
}
