#if canImport(XCTest)
import XCTest
#endif
import Foundation
import AudioKit

/// Rip cards keep their format as text; these are the strings earlier versions saved.
final class RipCodecTests: XCTestCase {
    func testRawValuesRoundTrip() {
        for codec in RipCodec.allCases {
            XCTAssertEqual(RipCodec(savedLabel: codec.rawValue), codec)
            XCTAssertEqual(RipCodec(savedLabel: codec.title), codec)
        }
    }

    func testLabelsSavedBefore20261127() {
        XCTAssertEqual(RipCodec(savedLabel: "FLAC (Lossless) + AccurateRip"), .flac)
        XCTAssertEqual(RipCodec(savedLabel: "Apple Lossless (ALAC)"), .alac)
        XCTAssertEqual(RipCodec(savedLabel: "WAV (Uncompressed PCM)"), .wav)
        XCTAssertEqual(RipCodec(savedLabel: "AIFF (1:1 Red Book PCM)"), .aiff)
    }

    func testTextNamingNoFormatKroutonWrites() {
        // An "MP3" card used to write AIFF files without saying so.
        XCTAssertTrue(RipCodec(savedLabel: "MP3 (320 kbps CBR)") == nil)
        XCTAssertTrue(RipCodec(savedLabel: "Max Safe (Auto)") == nil)
        XCTAssertTrue(RipCodec(savedLabel: "") == nil)
    }

    func testFileExtensionsAreDistinct() {
        XCTAssertEqual(Set(RipCodec.allCases.map(\.fileExtension)).count, RipCodec.allCases.count)
        XCTAssertEqual(Set(RipCodec.allCases.map(\.defaultFolderName)).count, RipCodec.allCases.count)
    }
}
