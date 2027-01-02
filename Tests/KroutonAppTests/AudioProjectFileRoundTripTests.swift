import AudioKit
import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

/// Saving a `.krut` project keeps Audio CD edits (titles, performers, ISRC, crossfades, pauses,
/// UPC, manual breaks) and still resolves moved folders on reopen (ARCH-01).
@MainActor
final class AudioProjectFileRoundTripTests: XCTestCase {
    private func makeTempDir(_ name: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("krouton-arch01-\(name)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func makeEditedStore(track1URL: URL, track2URL: URL) -> StateStore {
        let store = StateStore()
        store.isHydratingPreferences = true
        store.selectedCategory = .burn
        store.selectedTaskID = "audio-cd"
        store.activeContentKind = .audio
        store.discVolumeTitle = "Live at Abies"

        var project = AudioProject(
            albumTitle: "Live at Abies",
            albumPerformer: "The Burners",
            upc: "012345678905",
            writeCDText: true
        )
        let added = project.append([track1URL, track2URL])
        project.update(added[0].id) { track in
            track.title = "Opening Night"
            track.performer = "Guest Trio"
            track.setISRC("USRC17607839")
            track.frameCount = 300
            track.transitionToNext = TrackTransitionSpec(overlapSeconds: 3.5, pregapSeconds: 0.0)
            track.userEdited = [.title, .performer, .isrc]
        }
        project.update(added[1].id) { track in
            track.title = "Encore"
            track.performer = "The Burners"
            track.frameCount = 300
            track.startsNewDisc = true
            track.transitionToNext = TrackTransitionSpec(overlapSeconds: 0.0, pregapSeconds: 3.0)
            track.userEdited = [.title, .performer]
        }

        store.audioController.restore(project)
        store.stagedFiles = [
            StagedFileEntry(
                url: track1URL, name: track1URL.lastPathComponent, isDirectory: false,
                byteSize: 1024, itemCount: 1, posixPermissions: "0644", modifiedDate: Date()),
            StagedFileEntry(
                url: track2URL, name: track2URL.lastPathComponent, isDirectory: false,
                byteSize: 1024, itemCount: 1, posixPermissions: "0644", modifiedDate: Date())
        ]
        return store
    }

    func testAudioProjectEditsSurviveSaveAndReopen() async throws {
        let dir = try makeTempDir("roundtrip")
        defer { try? FileManager.default.removeItem(at: dir) }
        let track1URL = dir.appendingPathComponent("01.wav")
        let track2URL = dir.appendingPathComponent("02.wav")
        try WAVFixtures.writeTone(to: track1URL, seconds: 4)
        try WAVFixtures.writeTone(to: track2URL, seconds: 4)
        let projectURL = dir.appendingPathComponent("Album.krut")

        let source = makeEditedStore(track1URL: track1URL, track2URL: track2URL)
        let expected = source.audioController.project
        let data = try source.buildProjectManifest(relativeTo: projectURL).encodePrettyJSON()
        try data.write(to: projectURL)

        let decoded = try ProjectManifest.decode(from: try Data(contentsOf: projectURL))
        let reopened = StateStore()
        reopened.isHydratingPreferences = true
        await reopened.applyProjectManifest(decoded, projectURL: projectURL)

        let restored = reopened.audioController.project
        XCTAssertEqual(restored.albumTitle, expected.albumTitle)
        XCTAssertEqual(restored.albumPerformer, expected.albumPerformer)
        XCTAssertEqual(restored.upc, expected.upc)
        XCTAssertEqual(restored.writeCDText, expected.writeCDText)
        XCTAssertEqual(restored.tracks.count, 2)
        XCTAssertEqual(restored.tracks[0].title, "Opening Night")
        XCTAssertEqual(restored.tracks[0].performer, "Guest Trio")
        XCTAssertEqual(restored.tracks[0].isrc, "USRC17607839")
        XCTAssertEqual(restored.tracks[0].transitionToNext.overlapSeconds, 3.5, accuracy: 0.001)
        XCTAssertEqual(restored.tracks[1].title, "Encore")
        XCTAssertTrue(restored.tracks[1].startsNewDisc)
        XCTAssertEqual(restored.tracks[1].transitionToNext.pregapSeconds, 3.0, accuracy: 0.001)
    }

    func testAudioProjectReopensAfterMovingProjectFolder() async throws {
        let root = try makeTempDir("move")
        defer { try? FileManager.default.removeItem(at: root) }
        let originalDir = root.appendingPathComponent("BeforeMove", isDirectory: true)
        let tracksDir = originalDir.appendingPathComponent("Audio", isDirectory: true)
        try FileManager.default.createDirectory(at: tracksDir, withIntermediateDirectories: true)
        let track1URL = tracksDir.appendingPathComponent("01.wav")
        let track2URL = tracksDir.appendingPathComponent("02.wav")
        try WAVFixtures.writeTone(to: track1URL, seconds: 4)
        try WAVFixtures.writeTone(to: track2URL, seconds: 4)
        let originalProjectURL = originalDir.appendingPathComponent("Album.krut")

        let source = makeEditedStore(track1URL: track1URL, track2URL: track2URL)
        let data = try source.buildProjectManifest(relativeTo: originalProjectURL).encodePrettyJSON()
        try data.write(to: originalProjectURL)

        // Move the entire folder so the original absolute paths no longer exist.
        let movedDir = root.appendingPathComponent("AfterMove", isDirectory: true)
        try FileManager.default.moveItem(at: originalDir, to: movedDir)
        let movedProjectURL = movedDir.appendingPathComponent("Album.krut")

        let decoded = try ProjectManifest.decode(from: try Data(contentsOf: movedProjectURL))
        let reopened = StateStore()
        reopened.isHydratingPreferences = true
        await reopened.applyProjectManifest(decoded, projectURL: movedProjectURL)

        let restored = reopened.audioController.project
        XCTAssertNil(reopened.rejectedDropNotice)
        XCTAssertEqual(restored.albumTitle, "Live at Abies")
        XCTAssertEqual(restored.upc, "012345678905")
        XCTAssertEqual(restored.tracks.count, 2)
        XCTAssertEqual(
            restored.tracks[0].source.standardizedFileURL.resolvingSymlinksInPath(),
            movedDir.appendingPathComponent("Audio/01.wav").standardizedFileURL.resolvingSymlinksInPath()
        )
        XCTAssertEqual(restored.tracks[0].title, "Opening Night")
        XCTAssertEqual(restored.tracks[0].transitionToNext.overlapSeconds, 3.5, accuracy: 0.001)
        XCTAssertTrue(restored.tracks[1].startsNewDisc)
    }

    func testOlderKrutFileWithoutAudioProjectStillOpens() async throws {
        let dir = try makeTempDir("legacy")
        defer { try? FileManager.default.removeItem(at: dir) }
        let track1URL = dir.appendingPathComponent("01.wav")
        let track2URL = dir.appendingPathComponent("02.wav")
        try WAVFixtures.writeTone(to: track1URL, seconds: 4)
        try WAVFixtures.writeTone(to: track2URL, seconds: 4)
        let projectURL = dir.appendingPathComponent("Legacy.krut")

        let source = makeEditedStore(track1URL: track1URL, track2URL: track2URL)
        let rawData = try source.buildProjectManifest(relativeTo: projectURL).encodePrettyJSON()
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: rawData) as? [String: Any])
        json.removeValue(forKey: "audioProject")
        let legacyData = try JSONSerialization.data(withJSONObject: json)

        let decoded = try ProjectManifest.decode(from: legacyData)
        let reopened = StateStore()
        reopened.isHydratingPreferences = true
        await reopened.applyProjectManifest(decoded, projectURL: projectURL)

        XCTAssertEqual(reopened.audioController.project.tracks.count, 2)
    }
}
