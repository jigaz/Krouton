import Foundation
import XCTest
@testable import AudioKit

/// One folder per disc: another disc's rip with the same album name is never touched, and the
/// cue sheet and log keep what earlier rips of the same disc put there.
final class RipFolderTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("RipFolder_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func put(_ text: String, at path: String) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func open(_ disc: String, _ album: String) throws -> String {
        try RipFolder.open(forDisc: disc, album: album, in: root).url.lastPathComponent
    }

    // MARK: - Choosing the Folder

    func testTheSameDiscGetsItsFolderAgainAndAnotherDiscItsOwn() throws {
        XCTAssertEqual(try open("AAA", "Hits"), "Hits")
        try put("audio", at: "Hits/01.flac")
        XCTAssertEqual(try open("BBB", "Hits"), "Hits 2")
        try put("audio", at: "Hits 2/01.flac")
        XCTAssertEqual(try open("AAA", "Hits"), "Hits")
        XCTAssertEqual(try open("BBB", "Hits"), "Hits 2")
        XCTAssertEqual(try open("CCC", "Hits"), "Hits 3")
    }

    func testADiscKeepsItsNumberedFolderWhenTheFirstIsGone() throws {
        try put("REM DISCID BBB\n", at: "Hits 2/Album.cue")
        XCTAssertEqual(try open("BBB", "Hits"), "Hits 2")
        XCTAssertEqual(try open("AAA", "Hits"), "Hits")
    }

    func testFoldersMadeBeforeAreKnownByTheirCueSheetOrLog() throws {
        try put("REM DISCID AAA\nPERFORMER \"X\"", at: "Cue/Album.cue")
        try put("LOG\nSource Mount: /Volumes/Audio CD | DiscID: AAA | Leadout LBA: 1", at: "Log/Extraction.log")
        XCTAssertEqual(try open("AAA", "Cue"), "Cue")
        XCTAssertEqual(try open("AAA", "Log"), "Log")
        try put("REM DISCID AAA\n", at: "Other/Album.cue")
        XCTAssertEqual(try open("BBB", "Other"), "Other 2")
    }

    func testAFolderOfUnknownFilesIsLeftAlone() throws {
        try put("mine", at: "Mix/song.flac")
        XCTAssertEqual(try open("AAA", "Mix"), "Mix 2")
        try put("x", at: "Finder/.DS_Store")
        XCTAssertEqual(try open("AAA", "Finder"), "Finder")
        try put("a file", at: "File")
        XCTAssertEqual(try open("AAA", "File"), "File 2")
    }

    func testAlbumNamesThatArentFolderNames() throws {
        XCTAssertEqual(try open("AAA", "AC/DC Live"), "AC-DC Live")
        XCTAssertEqual(try open("AAA", "  "), "Audio CD Rip")
        try put("x", at: "Audio CD Rip/a.flac")
        XCTAssertEqual(try open("BBB", ".."), "Audio CD Rip 2")
        try put("x", at: "Vol. 2/a.flac")
        XCTAssertEqual(try open("AAA", "Vol. 2"), "Vol. 2 2")
    }

    // MARK: - File Names

    func testTracksWithTheSameFileNameGetTheirNumber() {
        XCTAssertEqual(
            RipFolder.distinctStems([1: "Interlude", 2: "Song", 3: "interlude", 4: "Interlude 03"]),
            [1: "Interlude 01", 2: "Song", 3: "interlude 03 03", 4: "Interlude 03 04"])
        XCTAssertEqual(RipFolder.distinctStems([1: "Weiß", 2: "WEISS"]), [1: "Weiß 01", 2: "WEISS 02"])
        XCTAssertEqual(RipFolder.distinctStems([1: "01 - A", 2: "02 - A"]), [1: "01 - A", 2: "02 - A"])
        XCTAssertEqual(RipFolder.distinctStems([1: "X/A", 2: "Y/A"]), [1: "X/A", 2: "Y/A"])
        XCTAssertEqual(RipFolder.distinctStems([1: "..", 2: ""]), [1: "", 2: ""])
    }

    // MARK: - Album.cue and Extraction.log

    private func rip(_ folder: RipFolder, _ tracks: [Int], title: String = "T", log: String = "run") throws {
        let saved = try tracks.map { number -> RipFolder.SavedTrack in
            let file = folder.url.appendingPathComponent("\(number).wav")
            try Data("audio".utf8).write(to: file)
            return RipFolder.SavedTrack(number: number, title: "\(title)\(number)", file: file)
        }
        try folder.record(album: "Hits", performer: "The \"X\"", tracks: saved, log: [log])
    }

    private func entry(_ number: Int, _ title: String) -> String {
        "FILE \"\(number).wav\" WAVE\n  TRACK 0\(number) AUDIO\n    TITLE \"\(title)\"\n    INDEX 01 00:00:00"
    }

    func testRippingOneTrackAgainKeepsTheOthersInTheCueSheetAndLog() throws {
        let folder = try RipFolder.open(forDisc: "AAA", album: "Hits", in: root)
        try rip(folder, [1, 2, 3], log: "first")
        try rip(folder, [2], title: "Again", log: "second")
        XCTAssertEqual(try text("Hits/Album.cue"), [
            "REM DISCID AAA\nPERFORMER \"The 'X'\"\nTITLE \"Hits\"", entry(1, "T1"), entry(2, "Again2"), entry(3, "T3"),
        ].joined(separator: "\n"))
        XCTAssertEqual(try text("Hits/Extraction.log"), "first\n\nsecond")
    }

    func testATrackWhoseFileIsGoneLeavesTheCueSheet() throws {
        let folder = try RipFolder.open(forDisc: "AAA", album: "Hits", in: root)
        try rip(folder, [1, 2])
        try FileManager.default.removeItem(at: folder.url.appendingPathComponent("1.wav"))
        try rip(folder, [3])
        let cue = try text("Hits/Album.cue")
        XCTAssertFalse(cue.contains("1.wav"))
        XCTAssertTrue(cue.contains(entry(2, "T2") + "\n" + entry(3, "T3")))
    }

    func testACueSheetThatIsntOursIsKept() throws {
        let folder = try RipFolder.open(forDisc: "AAA", album: "Hits", in: root)
        let own = "FILE \"album.wav\" WAVE\n  TRACK 01 AUDIO\n  TRACK 02 AUDIO"
        try put(own, at: "Hits/Album.cue")
        try rip(folder, [1])
        XCTAssertEqual(try text("Hits/Album.cue"), own)
        try rip(folder, [2])
        XCTAssertTrue(try text("Hits/Album 2.cue").contains(entry(1, "T1") + "\n" + entry(2, "T2")))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.url.appendingPathComponent("Album 3.cue").path))
    }

    func testLineBreaksInATitleDontBreakTheCueSheet() throws {
        let folder = try RipFolder.open(forDisc: "AAA", album: "Hits", in: root)
        try rip(folder, [1], title: "A\nFILE \"x\"\r\n")
        XCTAssertTrue(try text("Hits/Album.cue").contains(entry(1, "A FILE 'x' 1")))
    }
}
