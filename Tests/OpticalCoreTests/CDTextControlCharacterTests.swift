#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

// MARK: - CD-Text Drops Control Characters

/// A line break or another control character in a title (from a file name or a saved session)
/// must not reach the burner or split the TITLE line of a saved .cue.
final class CDTextControlCharacterTests: XCTestCase {
    func testControlCharactersAreDropped() {
        XCTAssertEqual(CDTextSanitizer.sanitize("Night\nDrive"), "NightDrive")
        XCTAssertEqual(CDTextSanitizer.sanitize("A\r\nB\tC\u{0007}D\u{001B}E\u{007F}F"), "ABCDEF")
        XCTAssertEqual(CDTextSanitizer.sanitize("Caf\u{0085}é"), "Cafe")
    }

    func testOtherTextIsUnchanged() {
        XCTAssertEqual(CDTextSanitizer.sanitize("Café — Live"), "Cafe -- Live")
        XCTAssertEqual(CDTextSanitizer.sanitize("Plain Title 1976"), "Plain Title 1976")
    }
}
