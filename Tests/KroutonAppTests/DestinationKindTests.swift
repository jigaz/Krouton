import Foundation
import XCTest
@testable import KroutonApp

/// Destination kinds as saved: the JSON round trip, and what is not a kind.
final class DestinationKindTests: XCTestCase {
    func testKindsRoundTripThroughJSON() throws {
        let kinds = DestinationKind.allCases
        let encoded = try JSONEncoder().encode(kinds)
        XCTAssertEqual(try JSONDecoder().decode([DestinationKind].self, from: encoded), kinds)
        XCTAssertEqual(String(decoding: try JSONEncoder().encode([DestinationKind.physicalBurner, .discImage]), as: UTF8.self),
                       #"["physical-burner","disc-image"]"#)
    }

    func testTitlesAndUnknownValuesAreNotKinds() {
        XCTAssertNil(DestinationKind(rawValue: "Physical Burner"))
        XCTAssertNil(DestinationKind(rawValue: DestinationKind.discImage.title))
        XCTAssertNil(DestinationKind(rawValue: ""))
        XCTAssertThrowsError(try JSONDecoder().decode([DestinationKind].self, from: Data(#"["Holographic Burner"]"#.utf8)))
    }
}
