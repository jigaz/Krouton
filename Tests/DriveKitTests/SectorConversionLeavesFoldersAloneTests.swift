import Foundation
import OpticalCore
import XCTest
@testable import DriveKit

/// The sector converter moves its finished file into place without removing what was there
/// first: a folder with the output's name is refused and left alone, and no temporary file stays.
final class SectorConversionLeavesFoldersAloneTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SectorConversionFolders_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testAFolderNamedLikeTheConvertedImageIsLeftAlone() throws {
        let iso = folder.appendingPathComponent("disc.iso")
        try Data(repeating: 0x41, count: 4096).write(to: iso)
        let taken = folder.appendingPathComponent("disc.bin", isDirectory: true)
        try FileManager.default.createDirectory(at: taken, withIntermediateDirectories: false)
        try Data("keep".utf8).write(to: taken.appendingPathComponent("photo.jpg"))

        let result = DriveController.convertSectorImage(sourceURL: iso, startTime: Date())
        XCTAssertFalse(result.report.isSuccess)
        XCTAssertEqual(try Data(contentsOf: taken.appendingPathComponent("photo.jpg")), Data("keep".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["disc.bin", "disc.iso"])
    }

    func testAnEarlierConvertedImageIsReplaced() throws {
        let iso = folder.appendingPathComponent("disc.iso")
        try Data(repeating: 0x41, count: 4096).write(to: iso)
        try Data("earlier".utf8).write(to: folder.appendingPathComponent("disc.bin"))

        let result = DriveController.convertSectorImage(sourceURL: iso, startTime: Date())
        XCTAssertTrue(result.report.isSuccess)
        let bin = try Data(contentsOf: folder.appendingPathComponent("disc.bin"))
        XCTAssertEqual(bin.count, 2 * 2352)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["disc.bin", "disc.cue", "disc.iso"])
    }
}
