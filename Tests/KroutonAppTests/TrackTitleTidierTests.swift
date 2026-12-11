import Foundation
import XCTest
@testable import KroutonApp

/// Track titles made from file names.
final class TrackTitleTidierTests: XCTestCase {
    @MainActor func testTrackNumbersAndUnderscoresGo() {
        let proposal = TrackTitleTidier.tidy(fileStems: ["01 - song_one", "02 - song_two", "03. third song"])
        XCTAssertEqual(proposal.titles, ["song one", "song two", "third song"])
        XCTAssertEqual(proposal.performer, "")
    }

    @MainActor func testSharedArtistAndAlbumAreFoundOnce() {
        let proposal = TrackTitleTidier.tidy(fileStems: ["01 - Beatles - Help", "02 - Beatles - Yesterday"])
        XCTAssertEqual(proposal.titles, ["Help", "Yesterday"])
        XCTAssertEqual(proposal.performer, "Beatles")

        let both = TrackTitleTidier.tidy(fileStems: ["Artist - Album - 01 - One", "Artist - Album - 02 - Two"])
        XCTAssertEqual(both.titles, ["One", "Two"])
        XCTAssertEqual(both.performer, "Artist")
        XCTAssertEqual(both.album, "Album")
    }

    @MainActor func testNumbersThatArePartOfTheTitleStay() {
        XCTAssertEqual(TrackTitleTidier.tidy(fileStems: ["99 Luftballons"]).titles, ["99 Luftballons"])
        XCTAssertEqual(TrackTitleTidier.tidy(fileStems: ["1-800-273-8255"]).titles, ["1-800-273-8255"])
        XCTAssertEqual(TrackTitleTidier.tidy(fileStems: ["07 99 Luftballons", "08 Nein"]).titles, ["99 Luftballons", "Nein"])
        XCTAssertEqual(TrackTitleTidier.tidy(fileStems: ["1989", "1999"]).titles, ["1989", "1999"])
    }

    @MainActor func testAYearIsNotAnArtist() {
        let proposal = TrackTitleTidier.tidy(fileStems: ["2024 - Spring", "2024 - Summer"])
        XCTAssertEqual(proposal.performer, "")
        XCTAssertEqual(proposal.titles, ["2024 - Spring", "2024 - Summer"])
    }

    @MainActor func testDifferentArtistsAreKept() {
        let proposal = TrackTitleTidier.tidy(fileStems: ["01 - ABBA - Waterloo", "02 - Queen - Bohemian Rhapsody"])
        XCTAssertEqual(proposal.performer, "")
        XCTAssertEqual(proposal.titles, ["ABBA - Waterloo", "Queen - Bohemian Rhapsody"])
    }

    @MainActor func testANameThatIsOnlyANumberKeepsIt() {
        XCTAssertEqual(TrackTitleTidier.tidy(fileStems: ["01", "02"]).titles, ["01", "02"])
    }

    @MainActor func testWhichTitlesNeedTidying() {
        XCTAssertTrue(TrackTitleTidier.needsTidying(title: "", fileStem: "01 song"))
        XCTAssertTrue(TrackTitleTidier.needsTidying(title: "01 song", fileStem: "01 song"))
        XCTAssertTrue(TrackTitleTidier.needsTidying(title: "song_one", fileStem: "x"))
        XCTAssertFalse(TrackTitleTidier.needsTidying(title: "Yesterday", fileStem: "01 yesterday"))
    }

    @MainActor func testOnlyTitlesWithoutCapitalsGoToTheModel() {
        XCTAssertTrue(TrackTitleTidier.needsCapitalizing("the long and winding road"))
        XCTAssertFalse(TrackTitleTidier.needsCapitalizing("ABBA"))
        XCTAssertFalse(TrackTitleTidier.needsCapitalizing("Yesterday"))
        XCTAssertFalse(TrackTitleTidier.needsCapitalizing("1989"))
    }

    @MainActor func testModelAnswersMustKeepTheWords() {
        let originals = ["the long and winding road", "dont stop"]
        let answers = ["The Long and Winding Road", "Don't Stop Me Now"]
        XCTAssertEqual(TrackTitleTidier.accepted(answers, for: originals), ["The Long and Winding Road", "dont stop"])
        XCTAssertEqual(TrackTitleTidier.accepted(["Café del Mar"], for: ["cafe del mar"]), ["Café del Mar"])
        XCTAssertEqual(TrackTitleTidier.accepted(["  "], for: ["x y"]), ["x y"])
    }

    @MainActor func testAnAnswerWithTheWrongCountIsIgnored() {
        XCTAssertEqual(TrackTitleTidier.accepted(["One"], for: ["one", "two"]), ["one", "two"])
    }

    @MainActor func testPromptNumbersAndListsTheTitles() {
        let prompt = TrackTitleTidier.prompt(["one", "two"])
        XCTAssertTrue(prompt.contains("these 2 song titles"))
        XCTAssertTrue(prompt.hasSuffix("- one\n- two"))
    }
}
