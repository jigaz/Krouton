import Foundation
import VideoKit
import XCTest

/// Duplicate Disc scans the volume of the drive it copies, whatever else is mounted.
final class ScanOneVolumeTests: XCTestCase {
    private var volume: URL!

    override func setUpWithError() throws {
        volume = FileManager.default.temporaryDirectory
            .appendingPathComponent("ScanOneVolume_\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("PHOTOS", isDirectory: true)
        try FileManager.default.createDirectory(at: volume, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: volume.deletingLastPathComponent())
    }

    func testADataVolumeKeepsItsOwnName() throws {
        try Data(count: 4_096).write(to: volume.appendingPathComponent("a.jpg"))
        let disc = OpticalDiscVolumeScanner.scanVolume(at: volume)
        XCTAssertEqual(disc.volumeLabel, "PHOTOS")
        XCTAssertEqual(disc.mountPath, volume.path)
        XCTAssertEqual(disc.totalBytes, 4_096)
    }

    func testADVDVideoIsRecognized() throws {
        let videoTS = volume.appendingPathComponent("VIDEO_TS", isDirectory: true)
        try FileManager.default.createDirectory(at: videoTS, withIntermediateDirectories: true)
        try Data(count: 2_048).write(to: videoTS.appendingPathComponent("VTS_01_1.VOB"))
        let disc = OpticalDiscVolumeScanner.scanVolume(at: volume)
        XCTAssertEqual(disc.volumeLabel, "PHOTOS")
        XCTAssertTrue(disc.discKind.contains("VIDEO_TS"), disc.discKind)
    }
}
