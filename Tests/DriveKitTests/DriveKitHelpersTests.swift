import Foundation
import OpticalCore
import XCTest
@testable import DriveKit

/// The parts of DriveKit that need no drive: identifiers, media names, staged-file inspection,
/// which staged image burns as an image, and folder staging.
final class DriveKitHelpersTests: XCTestCase {
    // MARK: - Drive identifiers

    func testBaseIDJoinsVendorProductAndFirmware() {
        XCTAssertEqual(DriveIdentity.baseID(vendor: "PIONEER", product: "BD-RW BDR-XD08", firmware: "1.02"),
                       "PIONEER-BD-RW BDR-XD08-1.02")
    }

    func testMissingRegistryPathsStillGiveDistinctIdentifiers() {
        let base = "LG-GP65-1.00"
        let ids = DriveIdentity.uniqueIDs(baseIDs: [base, base, "Other"], registryPaths: [])
        XCTAssertEqual(ids, [base, "\(base)#2", "Other"])
    }

    func testNoDrivesGiveNoIdentifiers() {
        XCTAssertEqual(DriveIdentity.uniqueIDs(baseIDs: [], registryPaths: []), [])
    }

    // MARK: - Media names

    @MainActor
    func testMediaTypesGetTheirFamiliarNames() {
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeCDR"), "CD-R")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeCDRW"), "CD-RW")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRPlusDoubleLayer"), "DVD+R DL")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRDualLayer"), "DVD-R DL")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRWPlus"), "DVD+RW")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRW"), "DVD-RW")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDR"), "DVD-R")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDRAM"), "DVD-RAM")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeBDRE"), "BD-RE")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeBDR"), "BD-R")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeCDROM"), "CD-ROM")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeDVDROM"), "DVD-ROM")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeBDROM"), "BD-ROM")
        XCTAssertEqual(DriveController.formatHumanMediaType("DRDeviceMediaTypeHDDVD"), "HDDVD")
        XCTAssertEqual(DriveController.formatHumanMediaType(""), "Optical Media")
    }

    @MainActor
    func testMediaPhysicsSaysWhatIsNotReadFromTheDisc() {
        let bd = DriveController.deduceMediaPhysics(mediaType: "BD-RE", isErasable: true)
        XCTAssertTrue(bd.book.contains("not read from the disc"))
        XCTAssertTrue(bd.laser.hasPrefix("405 nm"))
        XCTAssertTrue(bd.dye.contains("phase-change"))
        XCTAssertTrue(DriveController.deduceMediaPhysics(mediaType: "DVD+R", isErasable: false).laser.hasPrefix("650 nm"))
        XCTAssertTrue(DriveController.deduceMediaPhysics(mediaType: "CD-R", isErasable: false).block.contains("2,352 raw"))
    }

    // MARK: - Staged files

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

    // MARK: - Folder staging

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
