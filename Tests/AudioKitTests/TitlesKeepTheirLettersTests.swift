#if canImport(XCTest)
import XCTest
#endif
import AudioKit
import Foundation
import OpticalCore

// MARK: - Titles Are Stored As Typed

/// A title keeps the letters the user typed or the tag held. Only what goes onto the disc is narrowed
/// to what CD-Text can carry.
final class TitlesKeepTheirLettersTests: XCTestCase {
    func testAFieldKeepsLettersOutsideAscii() {
        XCTAssertEqual(AudioProject.sanitizeCDTextField("Ágætis 日本"), "Ágætis 日本")
        XCTAssertEqual(AudioProject.sanitizeCDTextField("Sigur Rós – “Hoppípolla”"), "Sigur Rós – “Hoppípolla”")
    }

    func testAFieldStillLosesControlCharactersAndIsCutAtSixtyCharacters() {
        XCTAssertEqual(AudioProject.sanitizeCDTextField("A\u{0007}B\u{001B}C\u{0085}D"), "ABCD")
        let long = String(repeating: "é", count: 80)
        XCTAssertEqual(AudioProject.sanitizeCDTextField(long), String(repeating: "é", count: 60))
    }

    func testTheTypedTitleStaysInTheProject() {
        var project = AudioProject()
        _ = project.append([URL(fileURLWithPath: "/tmp/one.wav")])
        let id = project.tracks[0].id
        project.update(id) { $0.title = AudioProject.sanitizeCDTextField("Ágætis 日本") }
        XCTAssertEqual(project.track(id)?.title, "Ágætis 日本")
    }

    func testTheDiscStillGetsCDTextNarrowedToAscii() {
        // Narrowing happens where the text goes onto the disc, not where it is stored.
        XCTAssertEqual(CDTextSanitizer.sanitize("Café"), "Cafe")
        XCTAssertFalse(CDTextSanitizer.sanitize("Ágætis 日本").contains("日"))
    }
}
