#if canImport(XCTest)
import XCTest
#endif
import Foundation
import AudioKit

/// Rip cards save their format as a `RipCodec` raw value.
final class RipCodecTests: XCTestCase {
    func testRawValuesRoundTrip() {
        for codec in RipCodec.allCases {
            XCTAssertEqual(RipCodec(rawValue: codec.rawValue), codec)
        }
        // A title is display text, not a saved value.
        XCTAssertNil(RipCodec(rawValue: RipCodec.flac.title))
    }

    func testFileExtensionsAreDistinct() {
        XCTAssertEqual(Set(RipCodec.allCases.map(\.fileExtension)).count, RipCodec.allCases.count)
        XCTAssertEqual(Set(RipCodec.allCases.map(\.defaultFolderName)).count, RipCodec.allCases.count)
    }
}
