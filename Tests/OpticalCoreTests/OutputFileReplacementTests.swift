#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// USE-10: a save that fails or is stopped keeps the file saved earlier at that path; a finished
/// save replaces it; a folder in the way is refused and left alone; nothing is left behind.
final class OutputFileReplacementTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("OutputFileReplacement_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func contents() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    private func text(_ url: URL) throws -> String {
        try String(contentsOf: url, encoding: .utf8)
    }

    private struct WriteFailed: Error {}

    // MARK: - Failure and Abort

    func testAnEarlierFileSurvivesAFailedWrite() throws {
        let image = folder.appendingPathComponent("Album.iso")
        try "old".write(to: image, atomically: true, encoding: .utf8)
        let output = try OutputFileReplacement.begin(replacing: [image])
        do {
            try "half".write(to: output.stagedURL(for: image), atomically: false, encoding: .utf8)
            throw WriteFailed()
        } catch {
            output.discard()
        }
        XCTAssertEqual(try text(image), "old")
        XCTAssertEqual(try contents(), ["Album.iso"], "nothing is left behind")
    }

    func testAnEarlierCueAndBinSurviveAnAbortedWrite() throws {
        let cue = folder.appendingPathComponent("Album.cue")
        let bin = folder.appendingPathComponent("Album.bin")
        try "old cue".write(to: cue, atomically: true, encoding: .utf8)
        try "old bin".write(to: bin, atomically: true, encoding: .utf8)
        let output = try OutputFileReplacement.begin(replacing: [cue, bin])
        do {
            try "partial".write(to: output.stagedURL(for: bin), atomically: false, encoding: .utf8)
            throw CancellationError()
        } catch {
            XCTAssertTrue(error is CancellationError)
            output.discard()
        }
        XCTAssertEqual(try text(cue), "old cue")
        XCTAssertEqual(try text(bin), "old bin")
        XCTAssertEqual(try contents(), ["Album.bin", "Album.cue"])
    }

    // MARK: - A Finished Write

    func testAFinishedWriteReplacesTheEarlierFile() throws {
        let image = folder.appendingPathComponent("Album.iso")
        try "old".write(to: image, atomically: true, encoding: .utf8)
        let output = try OutputFileReplacement.begin(replacing: [image])
        XCTAssertEqual(output.stagedURL(for: image).lastPathComponent, "Album.iso", "staged under its final name")
        XCTAssertEqual(output.stagingFolder.deletingLastPathComponent().standardizedFileURL.path, folder.standardizedFileURL.path,
                       "staged in the same folder, so the move is a rename")
        try "new".write(to: output.stagedURL(for: image), atomically: false, encoding: .utf8)
        let placed = try output.commit()
        XCTAssertEqual(placed.map(\.lastPathComponent), ["Album.iso"])
        XCTAssertEqual(try text(image), "new")
        XCTAssertEqual(try contents(), ["Album.iso"])
    }

    func testACueIsPlacedAfterItsBinAndNamesItsFinalName() throws {
        let cue = folder.appendingPathComponent("Album.cue")
        let bin = folder.appendingPathComponent("Album.bin")
        let output = try OutputFileReplacement.begin(replacing: [cue, bin])
        try "FILE \"\(output.stagedURL(for: bin).lastPathComponent)\" BINARY".write(
            to: output.stagedURL(for: cue), atomically: false, encoding: .utf8)
        try "pcm".write(to: output.stagedURL(for: bin), atomically: false, encoding: .utf8)
        let placed = try output.commit()
        XCTAssertEqual(placed.map(\.lastPathComponent), ["Album.bin", "Album.cue"])
        XCTAssertEqual(try text(cue), "FILE \"Album.bin\" BINARY")
        XCTAssertEqual(try contents(), ["Album.bin", "Album.cue"])
    }

    func testAFileAToolNamedItselfIsPlacedToo() throws {
        // hdiutil can add ".cdr" or ".dmg" to the name it was given.
        let image = folder.appendingPathComponent("Backup.img")
        let output = try OutputFileReplacement.begin(replacing: [image])
        let added = URL(fileURLWithPath: output.stagedURL(for: image).path + ".dmg")
        try "dmg".write(to: added, atomically: false, encoding: .utf8)
        XCTAssertEqual(try output.commit().map(\.lastPathComponent), ["Backup.img.dmg"])
        XCTAssertEqual(try contents(), ["Backup.img.dmg"])
    }

    // MARK: - Folders

    func testAFolderAtTheTargetIsRefusedAndLeftAlone() throws {
        let taken = folder.appendingPathComponent("Album.iso", isDirectory: true)
        try FileManager.default.createDirectory(at: taken, withIntermediateDirectories: false)
        try "keep".write(to: taken.appendingPathComponent("photo.jpg"), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try OutputFileReplacement.begin(replacing: [taken]))
        XCTAssertEqual(try text(taken.appendingPathComponent("photo.jpg")), "keep")
        XCTAssertEqual(try contents(), ["Album.iso"], "no staging folder is created")
    }

    func testAFolderThatAppearsBeforeTheMoveIsLeftAlone() throws {
        let image = folder.appendingPathComponent("Album.iso")
        let output = try OutputFileReplacement.begin(replacing: [image])
        try "new".write(to: output.stagedURL(for: image), atomically: false, encoding: .utf8)
        try FileManager.default.createDirectory(at: image, withIntermediateDirectories: false)
        try "keep".write(to: image.appendingPathComponent("photo.jpg"), atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try output.commit())
        output.discard()
        XCTAssertEqual(try text(image.appendingPathComponent("photo.jpg")), "keep")
        XCTAssertEqual(try contents(), ["Album.iso"])
    }

    func testAMissingFolderOrTwoFoldersAreRefused() throws {
        let missing = folder.appendingPathComponent("No Such Folder/Album.iso")
        XCTAssertThrowsError(try OutputFileReplacement.begin(replacing: [missing]))
        let other = FileManager.default.temporaryDirectory.appendingPathComponent("Album.bin")
        XCTAssertThrowsError(try OutputFileReplacement.begin(replacing: [folder.appendingPathComponent("Album.cue"), other]))
        XCTAssertThrowsError(try OutputFileReplacement.begin(replacing: []))
        XCTAssertEqual(try contents(), [])
    }
    // MARK: - Replacing Nothing

    func testAFileThatAppearsDuringTheBuildIsKept() throws {
        let image = folder.appendingPathComponent("MOVIE.iso")
        let output = try OutputFileReplacement.begin(replacing: [image])
        try Data("new".utf8).write(to: output.stagedURL(for: image))
        try Data("someone else's".utf8).write(to: image)
        XCTAssertEqual(try output.commitReplacingNothing().map(\.lastPathComponent), ["MOVIE 2.iso"])
        XCTAssertEqual(try String(contentsOf: image, encoding: .utf8), "someone else's")
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("MOVIE 2.iso"), encoding: .utf8), "new")
        XCTAssertFalse(FileManager.default.fileExists(atPath: output.stagingFolder.path))
    }

    func testAFreeNameIsKeptAsItIs() throws {
        let image = folder.appendingPathComponent("Backup.iso")
        let output = try OutputFileReplacement.begin(replacing: [image])
        try Data("new".utf8).write(to: output.stagedURL(for: image))
        XCTAssertEqual(try output.commitReplacingNothing().map(\.lastPathComponent), ["Backup.iso"])
    }

    func testACueAndItsBinGetOneNumberAndStillMatch() throws {
        let cue = folder.appendingPathComponent("Album.cue"), bin = folder.appendingPathComponent("Album.bin")
        let output = try OutputFileReplacement.begin(replacing: [cue, bin])
        try Data("TITLE \"Album.bin\"\nFILE \"Album.bin\" BINARY\n".utf8).write(to: output.stagedURL(for: cue))
        try Data("new".utf8).write(to: output.stagedURL(for: bin))
        try Data("old".utf8).write(to: bin)
        XCTAssertEqual(try output.commitReplacingNothing().map(\.lastPathComponent), ["Album 2.bin", "Album 2.cue"])
        XCTAssertEqual(try String(contentsOf: folder.appendingPathComponent("Album 2.cue"), encoding: .utf8),
                       "TITLE \"Album.bin\"\nFILE \"Album 2.bin\" BINARY\n")
        XCTAssertEqual(try String(contentsOf: bin, encoding: .utf8), "old")
    }

    func testAWriterCanStageInsideTheStagingFolder() throws {
        let image = folder.appendingPathComponent("Backup.iso")
        let output = try OutputFileReplacement.begin(replacing: [image])
        let staged = output.stagedURL(for: image)
        let inner = try OutputFileReplacement.begin(replacing: [staged])
        try Data("new".utf8).write(to: inner.stagedURL(for: staged))
        try inner.commit()
        XCTAssertEqual(try output.commitReplacingNothing().map(\.lastPathComponent), ["Backup.iso"])
    }
    func testAnAttributesCompanionIsNotAnOutput() throws {
        let image = folder.appendingPathComponent("Backup.iso")
        let output = try OutputFileReplacement.begin(replacing: [image])
        try Data("new".utf8).write(to: output.stagedURL(for: image))
        try Data().write(to: output.stagingFolder.appendingPathComponent("._Backup.iso"))
        XCTAssertEqual(try output.commitReplacingNothing().map(\.lastPathComponent), ["Backup.iso"])
    }
}
