import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

/// Sector copy cards (where they write) and the files they open.
final class SectorCopyCardTests: XCTestCase {
    func testTheCardsPathGivesTheFolderAndName() {
        let destination = StateStore.sectorCopyDestination(path: "/Users/me/Desktop/MY_DISC.iso", fallbackName: "X")
        XCTAssertEqual(destination.folder.path, "/Users/me/Desktop")
        XCTAssertEqual(destination.name, "MY_DISC")
    }

    func testAnEmptyPathUsesTheDesktopAndTheTitle() {
        let destination = StateStore.sectorCopyDestination(path: "  ", fallbackName: "Photos/2025")
        XCTAssertEqual(destination.folder.lastPathComponent, "Desktop")
        XCTAssertEqual(destination.name, "Photos-2025")
        XCTAssertEqual(StateStore.sectorCopyDestination(path: "", fallbackName: "").name, "Copied Disc")
    }

    func testDiscImagesOpenBurnDiscImage() {
        XCTAssertTrue(StateStore.opensAsDiscImage(URL(fileURLWithPath: "/tmp/a.ISO")))
        XCTAssertTrue(StateStore.opensAsDiscImage(URL(fileURLWithPath: "/tmp/a.cue")))
        XCTAssertFalse(StateStore.opensAsDiscImage(URL(fileURLWithPath: "/tmp/photos")))
    }

    func testOpenedFilesThatDontExistAreLeftOut() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonOpenTest_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("b.txt")
        try Data("hello".utf8).write(to: file)
        let entries = await StateStore.inspectedOffMain(existing: [folder.appendingPathComponent("missing"), file])
        XCTAssertEqual(entries.map(\.name), ["b.txt"])
        XCTAssertEqual(entries.first?.byteSize, 5)
    }
}
