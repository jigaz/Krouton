import Foundation
import XCTest
@testable import KroutonApp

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
