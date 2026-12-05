import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

/// The small corrections the model makes to a track list read from a photo, and the prompt it is given.
final class CasePhotoCorrectionTests: XCTestCase {
    @MainActor func testOnlySmallCorrectionsAreKept() {
        XCTAssertEqual(CasePhotoReader.editDistance("kitten", "sitting"), 3)
        let originals = ["Yesterdav", "Come Toqether", "Help"]
        let answers = ["Yesterday", "Come Together", "A Completely Different Song"]
        XCTAssertEqual(CasePhotoReader.acceptedCorrections(answers, for: originals), ["Yesterday", "Come Together", "Help"])
        // A different number of titles: none is used.
        XCTAssertEqual(CasePhotoReader.acceptedCorrections(["Yesterday"], for: originals), originals)
        XCTAssertFalse(CasePhotoReader.isSmallCorrection("", of: "Help"))
    }

    @MainActor func testPromptListsTheTitlesInOrder() {
        let prompt = CasePhotoReader.prompt(["One", "Two"])
        XCTAssertTrue(prompt.contains("Answer with 2 titles"))
        XCTAssertTrue(prompt.hasSuffix("- One\n- Two"))
    }
}
