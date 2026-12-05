import AudioKit
import Foundation
import OpticalCore
import XCTest
@testable import KroutonApp

/// Switching formats keeps each kind's list and puts it back (`StateStore+ContentKinds.swift`).
/// The store never saves a session here (`isHydratingPreferences`), and the files are made in the
/// temporary folder. Which kind each format has is tested in `OpticalCoreTests/ContentKindTests.swift`.
@MainActor
final class ContentKindDeckTests: XCTestCase {
    private var made: [URL] = []

    override func tearDownWithError() throws {
        for url in made { try? FileManager.default.removeItem(at: url) }
        made = []
    }

    private func makeStore() -> StateStore {
        let store = StateStore()
        store.isHydratingPreferences = true
        store.selectedCategory = .burn
        store.selectedTaskID = FormatID.dataHybrid.rawValue
        store.stagedFiles = []
        store.otherKindFiles = [:]
        return store
    }

    private func entry(_ name: String) -> StagedFileEntry {
        StagedFileEntry(url: URL(fileURLWithPath: "/tmp/krouton-deck-" + name), name: name, isDirectory: false,
                        byteSize: 10, itemCount: 1, posixPermissions: "0644", modifiedDate: Date(timeIntervalSince1970: 0))
    }

    private func audioFiles(_ count: Int) throws -> [URL] {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ContentKindDeckTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        made.append(folder)
        return try (1...count).map { index in
            let url = folder.appendingPathComponent("track-\(index).mp3")
            try Data(count: 16).write(to: url)
            return url
        }
    }

    private func names(_ store: StateStore) -> [String] { store.stagedFiles.map(\.name) }

    private func settle(_ store: StateStore) async {
        await store.stagingTask?.value
    }

    // MARK: - Data and Video

    func testFormatsOfOneKindKeepTheList() {
        let store = makeStore()
        store.stagedFiles = [entry("a.txt"), entry("b.txt")]
        store.selectedTaskID = FormatID.dataUDFModern.rawValue
        XCTAssertEqual(names(store), ["a.txt", "b.txt"])
        store.selectedTaskID = FormatID.mdiscVault.rawValue
        XCTAssertEqual(names(store), ["a.txt", "b.txt"])
    }

    func testEachKindIsKeptAndComesBack() {
        let store = makeStore()
        store.stagedFiles = [entry("data.txt")]
        store.selectedTaskID = FormatID.dvdVideo.rawValue
        XCTAssertEqual(names(store), [])
        store.stagedFiles = [entry("movie.mkv")]
        store.selectedTaskID = FormatID.consoleWii.rawValue
        XCTAssertEqual(names(store), [])
        store.stagedFiles = [entry("wii.rvz")]

        store.selectedTaskID = FormatID.bluRayVideo.rawValue
        XCTAssertEqual(names(store), ["movie.mkv"])
        store.selectedTaskID = FormatID.dataHybrid.rawValue
        XCTAssertEqual(names(store), ["data.txt"])
        store.selectedTaskID = FormatID.consoleWii.rawValue
        XCTAssertEqual(names(store), ["wii.rvz"])
    }

    func testTheBluRayDataFormatsShareTheDataList() {
        let store = makeStore()
        store.stagedFiles = [entry("data.txt")]
        store.selectedTaskID = FormatID.bd25.rawValue
        XCTAssertEqual(names(store), ["data.txt"])
        store.selectedTaskID = FormatID.bdUHD.rawValue
        XCTAssertEqual(names(store), ["data.txt"])
        store.selectedTaskID = FormatID.bluRayVideo.rawValue
        XCTAssertEqual(names(store), [])
    }

    func testAVideoDeckSavedForAFormerVideoFormatWaitsForBluRayVideo() {
        // A session or project saved while BD-R SL (then a video format) was selected.
        let placed = StateStore.placeSavedDecks(
            main: [entry("BDMV")], savedKind: .video, activeKind: .data, others: ["data": [entry("data.txt")]])
        XCTAssertEqual(placed.active.map(\.name), ["data.txt"])
        XCTAssertEqual(placed.others["video"]?.map(\.name), ["BDMV"])
        let same = StateStore.placeSavedDecks(main: [entry("a")], savedKind: .data, activeKind: .data, others: [:])
        XCTAssertEqual(same.active.map(\.name), ["a"])
        let older = StateStore.placeSavedDecks(main: [entry("a")], savedKind: nil, activeKind: .data, others: [:])
        XCTAssertEqual(older.active.map(\.name), ["a"])
    }

    func testEachGameFormatKeepsItsOwnSlot() {
        let store = makeStore()
        store.selectedTaskID = FormatID.consolePS1.rawValue
        store.stagedFiles = [entry("game.cue")]
        store.selectedTaskID = FormatID.consolePS2.rawValue
        XCTAssertEqual(names(store), [])
        store.selectedTaskID = FormatID.consolePS1.rawValue
        XCTAssertEqual(names(store), ["game.cue"])
    }

    func testATaskThatIsNotAFormatLeavesTheListAlone() {
        let store = makeStore()
        store.stagedFiles = [entry("data.txt")]
        store.selectedCategory = .copy
        store.selectedTaskID = CopyTaskID.duplicateDisc.rawValue
        XCTAssertEqual(names(store), ["data.txt"])
        store.selectedCategory = .burn
        store.selectedTaskID = FormatID.dataUDFModern.rawValue
        XCTAssertEqual(names(store), ["data.txt"])
    }

    func testClearingADataListLeavesTheAudioListAlone() throws {
        let store = makeStore()
        let files = try audioFiles(2)
        store.audioController.add(files)
        store.stagedFiles = [entry("data.txt")]
        store.clearStagedFiles()
        XCTAssertEqual(store.audioController.project.tracks.count, 2)
        XCTAssertEqual(names(store), [])
    }

    // MARK: - Audio

    func testAudioCDAndMP3CDShareTheTrackList() async throws {
        let store = makeStore()
        let files = try audioFiles(3)
        store.audioController.add(files)
        store.selectedTaskID = FormatID.cdDA.rawValue
        await settle(store)
        XCTAssertEqual(names(store), ["track-1.mp3", "track-2.mp3", "track-3.mp3"])

        store.audioController.moveTrack(from: 2, to: 0)
        store.selectedTaskID = FormatID.mp3CD.rawValue
        await settle(store)
        XCTAssertEqual(names(store), ["track-3.mp3", "track-1.mp3", "track-2.mp3"])
    }

    func testRemovingAFileOnTheMP3CDRemovesTheTrack() async throws {
        let store = makeStore()
        store.audioController.add(try audioFiles(3))
        store.selectedTaskID = FormatID.mp3CD.rawValue
        await settle(store)
        let second = try XCTUnwrap(store.stagedFiles.dropFirst().first)
        store.removeStagedFile(id: second.id)
        XCTAssertEqual(store.audioController.project.tracks.map { $0.source.lastPathComponent }, ["track-1.mp3", "track-3.mp3"])
        XCTAssertEqual(names(store), ["track-1.mp3", "track-3.mp3"])
    }

    func testAudioDataAudioKeepsBothLists() async throws {
        let store = makeStore()
        store.stagedFiles = [entry("data.txt")]
        store.audioController.add(try audioFiles(2))
        store.selectedTaskID = FormatID.cdDA.rawValue
        await settle(store)
        XCTAssertEqual(names(store), ["track-1.mp3", "track-2.mp3"])
        store.selectedTaskID = FormatID.mp3CD.rawValue
        await settle(store)
        store.selectedTaskID = FormatID.dataHybrid.rawValue
        XCTAssertEqual(names(store), ["data.txt"])
        store.selectedTaskID = FormatID.cdDA.rawValue
        await settle(store)
        XCTAssertEqual(names(store), ["track-1.mp3", "track-2.mp3"])
    }

    func testTheAudioTracksCanBeAddedToADataDisc() async throws {
        let store = makeStore()
        store.audioController.add(try audioFiles(2))
        store.stagedFiles = [entry("data.txt")]
        await store.addAudioTracksToDataDeck().value
        XCTAssertEqual(names(store), ["data.txt", "track-1.mp3", "track-2.mp3"])
        XCTAssertEqual(store.audioController.project.tracks.count, 2)
    }

    func testTheMP3DiscFollowsTheOrderOfTheTracks() {
        let deck = [entry("b.mp3"), entry("a.mp3"), entry("c.mp3"), entry("extra.mp3")]
        let sources = [deck[2].url, deck[1].url, deck[0].url]
        let ordered = StateStore.orderedLikeProject(deck, sources: sources)
        XCTAssertEqual(ordered.map(\.name), ["c.mp3", "a.mp3", "b.mp3", "extra.mp3"])
        XCTAssertEqual(StateStore.orderedLikeProject(deck, sources: []).map(\.name), deck.map(\.name))
    }

    // MARK: - Saving

    func testOtherDecksAreSavedExceptTheAudioOne() {
        let store = makeStore()
        store.stagedFiles = [entry("data.txt")]
        store.otherKindFiles = [.audio: [entry("a.mp3")], .video: [entry("m.mkv")], .single(.imageBurn): [entry("d.iso")]]
        let saved = store.otherDecksForSaving
        XCTAssertEqual(saved.map(\.key), ["single:image-burn", "video"])

        let fresh = makeStore()
        fresh.restoreOtherDecks(Dictionary(uniqueKeysWithValues: saved.map { ($0.key, $0.files) }))
        XCTAssertEqual(fresh.otherKindFiles[.video]?.map(\.name), ["m.mkv"])
        XCTAssertEqual(fresh.otherKindFiles[.single(.imageBurn)]?.map(\.name), ["d.iso"])
        XCTAssertTrue(fresh.otherKindFiles[.audio] == nil)
    }

    func testASavedSessionFromBeforeHasNoDecks() throws {
        let snapshot = PersistedSessionSnapshot(
            selectedCategoryRaw: "burn", selectedTaskID: "data-hybrid", discVolumeTitle: "", discPerformer: "",
            discMCNBarcode: "", stagedFilePaths: [], destinationQueue: [])
        let data = try JSONEncoder().encode(snapshot)
        let decoded = try JSONDecoder().decode(PersistedSessionSnapshot.self, from: data)
        XCTAssertTrue(decoded.otherDecks == nil)
        XCTAssertTrue(decoded.activeContentKindKey == nil)
    }

    func testAProjectKeepsEveryList() throws {
        let store = makeStore()
        store.stagedFiles = [entry("data.txt")]
        store.otherKindFiles = [.video: [entry("m.mkv")]]
        let manifest = store.buildProjectManifest()
        XCTAssertEqual(manifest.activeContentKindKey, "data")
        XCTAssertEqual(manifest.otherDeckSources?["video"]?.map(\.name), ["m.mkv"])
        let decoded = try ProjectManifest.decode(from: manifest.encodePrettyJSON())
        XCTAssertEqual(decoded.otherDeckSources?["video"]?.map(\.name), ["m.mkv"])
    }
}
