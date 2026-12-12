#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// A path typed for an output file that is a folder, or has no file name, is refused, and
/// refusing it reads the file system only.
final class OutputPathRefusalTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("OutputPathRefusal_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("keep".utf8).write(to: folder.appendingPathComponent("photo.jpg"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testAFolderIsRefusedAndLeftAlone() {
        let refusal = OutputFileReplacement.refusal(forOutputPath: folder.path, defaultExtension: "iso")
        XCTAssertNotNil(refusal)
        XCTAssertTrue(refusal?.contains("is a folder") == true)
        XCTAssertTrue(refusal?.contains("Backup.iso") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("photo.jpg").path))
    }

    func testAPathEndingInASlashIsRefused() {
        XCTAssertNotNil(OutputFileReplacement.refusal(forOutputPath: folder.path + "/", defaultExtension: "cue"))
        XCTAssertNotNil(OutputFileReplacement.refusal(forOutputPath: "~/Desktop/", defaultExtension: "cue"))
        XCTAssertNotNil(OutputFileReplacement.refusal(forOutputPath: "/no/such/folder/", defaultExtension: "iso"))
    }

    func testTheHomeFolderAndAnEmptyPathAreRefused() {
        XCTAssertNotNil(OutputFileReplacement.refusal(forOutputPath: "~", defaultExtension: "iso"))
        XCTAssertNotNil(OutputFileReplacement.refusal(forOutputPath: "  ", defaultExtension: "iso"))
        XCTAssertNotNil(OutputFileReplacement.refusal(forOutputPath: "", defaultExtension: ""))
    }

    func testAFileNameIsAccepted() {
        XCTAssertNil(OutputFileReplacement.refusal(forOutputPath: folder.appendingPathComponent("Backup.iso").path,
                                                   defaultExtension: "iso"))
        XCTAssertNil(OutputFileReplacement.refusal(forOutputPath: folder.appendingPathComponent("photo.jpg").path,
                                                   defaultExtension: "iso"))
        XCTAssertNil(OutputFileReplacement.refusal(forOutputPath: "~/Desktop/KROUTON_DISC.iso", defaultExtension: "iso"))
    }
}
