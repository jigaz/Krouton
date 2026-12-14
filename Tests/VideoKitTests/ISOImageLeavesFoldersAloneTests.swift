#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import VideoKit

/// Duplicate Disc, the DVD shrink, the command line and Shortcuts build an .iso with
/// `buildOpticalISOImage`: a folder at the image's path is refused before hdiutil runs and left alone.
final class ISOImageLeavesFoldersAloneTests: XCTestCase {
    func testAFolderAtTheImagePathIsLeftAlone() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ISOFolders_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let source = base.appendingPathComponent("source")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let taken = base.appendingPathComponent("Backup.iso", isDirectory: true)
        try FileManager.default.createDirectory(at: taken, withIntermediateDirectories: false)
        try Data("keep".utf8).write(to: taken.appendingPathComponent("photo.jpg"))

        XCTAssertThrowsError(try OpticalDiscVolumeScanner.buildOpticalISOImage(
            sourceDirectory: source, outputISOURL: taken, volumeLabel: "BACKUP"))
        XCTAssertEqual(try Data(contentsOf: taken.appendingPathComponent("photo.jpg")), Data("keep".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: base.path).sorted(), ["Backup.iso", "source"])
    }
}
