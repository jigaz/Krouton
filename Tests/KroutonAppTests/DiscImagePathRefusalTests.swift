import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Disc Image File Card: A Folder Is Refused Before Any Work

/// USE-1: a card whose path names a folder (`~/Desktop` once the file name is cleared) used to
/// remove that folder. The card now refuses it where its path is turned into jobs.
final class DiscImagePathRefusalTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiscImagePathRefusal_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: folder.appendingPathComponent("notes.txt"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testACardPathThatIsAFolderIsRefused() {
        // `jobs` turns the folder's path into one job whose path is the folder itself.
        XCTAssertEqual(DiscImageSet.jobs(cardPath: folder.path, volumeLabels: []).first?.path, folder.path)
        XCTAssertNotNil(DiscImageSet.pathRefusal(cardPath: folder.path, volumeLabels: [], defaultExtension: "iso"))
        XCTAssertNotNil(DiscImageSet.pathRefusal(cardPath: folder.path + "/", volumeLabels: [], defaultExtension: "iso"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("notes.txt").path))
    }

    func testADiscOfASetWhosePathIsAFolderIsRefused() throws {
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Backup_Disc_2.iso"),
                                                withIntermediateDirectories: false)
        let card = folder.appendingPathComponent("Backup.iso").path
        XCTAssertNil(DiscImageSet.pathRefusal(cardPath: card, volumeLabels: ["A"], defaultExtension: "iso"))
        XCTAssertNotNil(DiscImageSet.pathRefusal(cardPath: card, volumeLabels: ["A", "B"], defaultExtension: "iso"))
    }
}
