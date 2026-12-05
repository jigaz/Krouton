import Foundation
import OpticalCore
import XCTest
@testable import DriveKit

/// Staged files: inspecting a folder or a file, which staged image burns as an image, and folder staging.
final class StagedFileTests: XCTestCase {
    private func makeFolder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("DriveKitHelpersTests_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @MainActor
    func testInspectingAFolderAddsUpItsVisibleFiles() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let content = root.appendingPathComponent("Content", isDirectory: true)
        try FileManager.default.createDirectory(at: content.appendingPathComponent("Sub"), withIntermediateDirectories: true)
        try Data(count: 1000).write(to: content.appendingPathComponent("a.bin"))
        try Data(count: 500).write(to: content.appendingPathComponent("Sub/b.bin"))
        try Data(count: 99).write(to: content.appendingPathComponent(".hidden"))

        let entry = DriveController.inspectFileOrFolder(url: content)
        XCTAssertTrue(entry.isDirectory)
        XCTAssertEqual(entry.itemCount, 2)
        XCTAssertEqual(entry.byteSize, 1500)
        XCTAssertEqual(entry.name, "Content")
    }

    @MainActor
    func testInspectingAFileReadsItsSizeAndPermissions() throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("notes.txt")
        try Data(count: 42).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)

        let entry = DriveController.inspectFileOrFolder(url: file)
        XCTAssertFalse(entry.isDirectory)
        XCTAssertEqual(entry.itemCount, 1)
        XCTAssertEqual(entry.byteSize, 42)
        XCTAssertEqual(entry.posixPermissions, "0644")
        XCTAssertTrue(entry.showOnMac)
        XCTAssertTrue(entry.showOnPC)
    }

    @MainActor
    func testWindowsAndFinderFilesStartHiddenOnTheOtherSide() {
        let folder = URL(fileURLWithPath: "/nonexistent-\(UUID().uuidString)")
        XCTAssertFalse(DriveController.inspectFileOrFolder(url: folder.appendingPathComponent("autorun.inf")).showOnMac)
        XCTAssertFalse(DriveController.inspectFileOrFolder(url: folder.appendingPathComponent("SETUP.EXE")).showOnMac)
        XCTAssertFalse(DriveController.inspectFileOrFolder(url: folder.appendingPathComponent(".DS_Store")).showOnPC)
        XCTAssertTrue(DriveController.inspectFileOrFolder(url: folder.appendingPathComponent(".DS_Store")).showOnMac)
    }

    @MainActor
    func testOnlyASingleBurnableImageBurnsAsAnImage() {
        func entry(_ name: String, folder: Bool = false) -> StagedFileEntry {
            StagedFileEntry(url: URL(fileURLWithPath: "/tmp/\(name)"), name: name, isDirectory: folder, byteSize: 1,
                            itemCount: 1, posixPermissions: "0644", modifiedDate: Date())
        }
        XCTAssertEqual(DriveController.soleDiscImage(in: [entry("Game.ISO")])?.lastPathComponent, "Game.ISO")
        XCTAssertNotNil(DriveController.soleDiscImage(in: [entry("disc.cue")]))
        XCTAssertNotNil(DriveController.soleDiscImage(in: [entry("dreamcast.cdi")]))
        XCTAssertNil(DriveController.soleDiscImage(in: [entry("a.iso"), entry("b.iso")]))
        XCTAssertNil(DriveController.soleDiscImage(in: [entry("folder.iso", folder: true)]))
        XCTAssertNil(DriveController.soleDiscImage(in: [entry("game.gdi")]))
        XCTAssertNil(DriveController.soleDiscImage(in: []))
        XCTAssertNotNil(DriveController.unburnableImageExtensions["gdi"])
        XCTAssertTrue(DriveController.burnableImageExtensions.isDisjoint(with: DriveController.unburnableImageExtensions.keys))
    }

    func testStagingCopiesAFolderWithEverythingInIt() async throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Photos", isDirectory: true)
        try FileManager.default.createDirectory(at: source.appendingPathComponent("2026"), withIntermediateDirectories: true)
        try Data("jpeg".utf8).write(to: source.appendingPathComponent("2026/one.jpg"))

        let stage = root.appendingPathComponent("stage")
        let failure = await BurnFolderStager.stage([BurnStageItem(source: source, name: "Holiday")], into: stage)
        XCTAssertNil(failure)
        let copied = stage.appendingPathComponent("Holiday/2026/one.jpg")
        XCTAssertEqual(try Data(contentsOf: copied), Data("jpeg".utf8))
        // The stage is a copy: the source is untouched.
        XCTAssertTrue(FileManager.default.fileExists(atPath: source.appendingPathComponent("2026/one.jpg").path))
    }

    func testStagingNothingMakesAnEmptyStage() async throws {
        let root = try makeFolder()
        defer { try? FileManager.default.removeItem(at: root) }
        let stage = root.appendingPathComponent("empty-stage")
        let failure = await BurnFolderStager.stage([], into: stage)
        XCTAssertNil(failure)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: stage.path), [])
    }
}
