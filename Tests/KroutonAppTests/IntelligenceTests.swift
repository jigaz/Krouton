import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Label Suggestion Prompts

/// The parts of Auto Label's suggestions that don't need the model: what goes into the prompt,
/// and how an answer is cut to fit.
final class LabelSuggesterPromptTests: XCTestCase {
    @MainActor func testPromptCarriesTheNamesInOrder() {
        let prompt = LabelSuggester.prompt(volumeLabel: "SUMMER_2026_FINAL", performer: "",
                                           itemNames: ["01 beach.mp4", "  ", "02 pier.mp4"])
        XCTAssertTrue(prompt.contains("Volume name: SUMMER_2026_FINAL"))
        XCTAssertTrue(prompt.contains("Performer: (unknown)"))
        XCTAssertTrue(prompt.contains("- 01 beach.mp4\n- 02 pier.mp4"), prompt)
    }

    @MainActor func testEmptyVolumeNameIsSaidToBeNone() {
        XCTAssertTrue(LabelSuggester.prompt(volumeLabel: " ", performer: "ABBA", itemNames: []).contains("Volume name: (none)"))
    }

    @MainActor func testPromptItemsStayInsideTheBudget() {
        let many = (1...200).map { "Track \($0) " + String(repeating: "x", count: 100) }
        let items = LabelSuggester.promptItems(many)
        XCTAssertLessThanOrEqual(items.count, LabelSuggester.maxPromptItems)
        XCTAssertTrue(items.allSatisfy { $0.count <= LabelSuggester.maxItemCharacters })
        XCTAssertLessThanOrEqual(items.reduce(0) { $0 + $1.count }, LabelSuggester.itemCharacterBudget)
        XCTAssertEqual(items.first, String(many[0].prefix(LabelSuggester.maxItemCharacters)))
    }

    @MainActor func testShortListsAreKeptWhole() {
        XCTAssertEqual(LabelSuggester.promptItems(["a", "b", "c"]), ["a", "b", "c"])
    }

    @MainActor func testAnswersAreTrimmedAndCut() {
        let suggestion = LabelSuggester.clamped(title: "  Summer 2026 \n", subtitle: String(repeating: "s", count: 90),
                                                artworkQuery: "")
        XCTAssertEqual(suggestion.title, "Summer 2026")
        XCTAssertEqual(suggestion.subtitle.count, 60)
        XCTAssertEqual(suggestion.artworkQuery, "")
    }
}

// MARK: - Model Session Lifetime

final class IntelligenceSessionSlotTests: XCTestCase {
    @MainActor func testClosingLeavesNothingOpen() {
        let slot = IntelligenceSessionSlot(instructions: "Test.")
        XCTAssertFalse(slot.isOpen)
        slot.open(prewarm: false)
        XCTAssertTrue(slot.isOpen)
        slot.close()
        XCTAssertFalse(slot.isOpen)
        // Closing twice, or prewarming while closed, does nothing.
        slot.close()
        slot.prewarm()
        XCTAssertFalse(slot.isOpen)
    }
}

// MARK: - Track Titles from File Names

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
