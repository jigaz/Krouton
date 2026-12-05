import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

/// The typed settings a destination card keeps and saves.
final class DestinationCardSettingsTests: XCTestCase {
    func testACardKeepsItsTypedSettingsWhenSaved() throws {
        var card = DestinationCard.physicalBurner(driveID: "drive-1", driveName: "Pioneer")
        card.burnSpeed = .fixed(multiplier: 16, kilobytesPerSecond: 22160)
        let decoded = try JSONDecoder().decode(DestinationCard.self, from: JSONEncoder().encode(card))
        XCTAssertEqual(decoded.burnSpeed, card.burnSpeed)
        XCTAssertEqual(decoded.kind, .physicalBurner)

        let rip = DestinationCard.audioRip(.alac)
        XCTAssertEqual(try JSONDecoder().decode(DestinationCard.self, from: JSONEncoder().encode(rip)).ripCodec, .alac)
    }

    func testAProjectSavesOnlyTheSettingTheKindReads() throws {
        var burner = DestinationCard.physicalBurner()
        burner.burnSpeed = .fixed(multiplier: 4, kilobytesPerSecond: 705)
        let burnerRecord = SavedDestinationRecord(from: burner)
        XCTAssertEqual(burnerRecord.burnSpeed, burner.burnSpeed)
        XCTAssertNil(burnerRecord.ripCodec)
        XCTAssertEqual(burnerRecord.toBatchItem()?.burnSpeed, burner.burnSpeed)

        let ripRecord = SavedDestinationRecord(from: .audioRip(.wav))
        XCTAssertNil(ripRecord.burnSpeed)
        XCTAssertEqual(ripRecord.toBatchItem()?.ripCodec, .wav)

        // A burner speed left on a card that became a server card isn't saved, and isn't used.
        var server = burner
        server.kind = .networkBurner
        XCTAssertNil(SavedDestinationRecord(from: server).burnSpeed)
    }

    func testChangingTheRipFormatMovesOnlyASuggestedFolder() {
        var card = DestinationCard.audioRip(.flac)
        card.setRipCodec(.alac)
        XCTAssertEqual(card.hardwareOrPath, DestinationCard.ripFolder(for: .alac))
        card.hardwareOrPath = "/Volumes/Archive/Rips"
        card.setRipCodec(.wav)
        XCTAssertEqual(card.hardwareOrPath, "/Volumes/Archive/Rips")
        XCTAssertEqual(card.ripCodec, .wav)
        XCTAssertEqual(card.ripFolderURL.path, "/Volumes/Archive/Rips")
    }

    func testEveryKindHasATitle() {
        for kind in DestinationKind.allCases {
            XCTAssertFalse(kind.title.isEmpty, "\(kind)")
        }
    }
}
