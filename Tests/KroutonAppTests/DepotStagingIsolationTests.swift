import AudioKit
import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

/// Depot's staged bar shows and clears only the Burn Image slot, and a Depot download finishing
/// while another deck is active leaves the active deck, title, and options alone (FEAT-05).
@MainActor
final class DepotStagingIsolationTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("krouton-feat05-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private var sampleDepotItem: DepotCatalogItem {
        DepotCatalogItem(
            id: "alpine-standard-3.20",
            title: "Alpine Linux Standard",
            subtitle: "Minimal live image",
            channel: "Linux",
            version: "3.20",
            sizeDisplay: "200 MB",
            architecture: "x86_64",
            bootStandard: "El Torito",
            sha256Short: "abcd1234",
            sfSymbol: "opticaldisc",
            isDownloaded: true
        )
    }

    func testDepotDownloadFinishingOnDataDeckLeavesDataDeckTitleAndOptionsIntact() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let isoURL = dir.appendingPathComponent("alpine.iso")
        let dataURL = dir.appendingPathComponent("backup.tar")
        try Data(repeating: 0, count: 2048).write(to: isoURL)
        try Data(repeating: 0, count: 2048).write(to: dataURL)

        let store = StateStore()
        store.isHydratingPreferences = true
        store.selectedCategory = .burn
        store.selectedTaskID = FormatID.dataHybrid.rawValue
        store.activeContentKind = .data
        store.discVolumeTitle = "BACKUP_2027"
        store.leaveDiscOpenForMoreSessions = true
        store.stagedFiles = [
            StagedFileEntry(
                url: dataURL, name: "backup.tar", isDirectory: false,
                byteSize: 2048, itemCount: 1, posixPermissions: "0644", modifiedDate: Date())
        ]

        await store.stageDepotImage(isoURL, for: sampleDepotItem, jumpToInspector: true)

        XCTAssertEqual(store.selectedCategory, .burn)
        XCTAssertEqual(store.selectedTaskID, FormatID.dataHybrid.rawValue)
        XCTAssertEqual(store.activeContentKind, .data)
        XCTAssertEqual(store.stagedFiles.map(\.name), ["backup.tar"])
        XCTAssertEqual(store.discVolumeTitle, "BACKUP_2027")
        XCTAssertTrue(store.leaveDiscOpenForMoreSessions)
        XCTAssertEqual(
            store.otherKindFiles[.single(.imageBurn)]?.first?.url.standardizedFileURL,
            isoURL.standardizedFileURL
        )
        XCTAssertEqual(store.stagedDepotItemID, sampleDepotItem.id)
    }

    func testDepotBarIgnoresAudioProjectAndClearLeavesAudioTracksIntact() async throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let track1URL = dir.appendingPathComponent("01.wav")
        let track2URL = dir.appendingPathComponent("02.wav")
        let isoURL = dir.appendingPathComponent("alpine.iso")
        try WAVFixtures.writeTone(to: track1URL, seconds: 4)
        try WAVFixtures.writeTone(to: track2URL, seconds: 4)
        try Data(repeating: 0, count: 2048).write(to: isoURL)

        let store = StateStore()
        store.isHydratingPreferences = true
        store.selectedCategory = .depot
        store.selectedTaskID = "audio-cd"
        store.activeContentKind = .audio
        var project = AudioProject(albumTitle: "My Mix")
        _ = project.append([track1URL, track2URL])
        store.audioController.restore(project)
        store.stagedFiles = [
            StagedFileEntry(
                url: track1URL, name: "01.wav", isDirectory: false,
                byteSize: 2048, itemCount: 1, posixPermissions: "0644", modifiedDate: Date()),
            StagedFileEntry(
                url: track2URL, name: "02.wav", isDirectory: false,
                byteSize: 2048, itemCount: 1, posixPermissions: "0644", modifiedDate: Date())
        ]

        // With only audio tracks loaded, Depot's staged image bar has nothing to show.
        XCTAssertNil(store.stagedImageDeckEntry)

        // Staging a Depot image (without jumping) puts it into the image slot only.
        await store.stageDepotImage(isoURL, for: sampleDepotItem, jumpToInspector: false)
        XCTAssertEqual(store.stagedImageDeckEntry?.name, "alpine.iso")
        XCTAssertEqual(store.activeContentKind, .audio)
        XCTAssertEqual(store.audioController.project.tracks.count, 2)

        // Clicking Depot's X clears only the image slot and leaves the audio project intact.
        store.clearStagedImageDeck()
        XCTAssertNil(store.stagedImageDeckEntry)
        XCTAssertNil(store.stagedDepotItemID)
        XCTAssertEqual(store.audioController.project.tracks.count, 2)
        XCTAssertEqual(store.audioController.project.albumTitle, "My Mix")
        XCTAssertEqual(store.stagedFiles.map(\.name), ["01.wav", "02.wav"])
    }
}
