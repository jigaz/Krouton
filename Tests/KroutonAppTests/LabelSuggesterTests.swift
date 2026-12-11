import Foundation
import XCTest
@testable import KroutonApp

/// Which titles count as placeholders that need a suggestion.
final class LabelSuggesterTests: XCTestCase {
    @MainActor func testRealTitlesAreLeftAlone() {
        for title in ["ABBA", "U2", "AC/DC", "1989", "Mozart K.525", "K.525", "Vol.III", "Summer 2026", "Mr. Brightside"] {
            XCTAssertFalse(LabelSuggester.needsTidying(title), title)
        }
    }

    @MainActor func testPlaceholdersAndFileSystemNamesNeedTidying() {
        for title in ["SUMMER_2026_FINAL", "file.iso", "Track 01.FLAC", "holiday.mp4", "KROUTON_DISC", "untitled",
                      "No Name", "", "   ", "\n"] {
            XCTAssertTrue(LabelSuggester.needsTidying(title), "\"\(title)\"")
        }
    }

    @MainActor func testSurroundingSpaceDoesNotHideAPlaceholder() {
        XCTAssertTrue(LabelSuggester.needsTidying("  UNTITLED  "))
        XCTAssertFalse(LabelSuggester.needsTidying("  ABBA  "))
    }
}
