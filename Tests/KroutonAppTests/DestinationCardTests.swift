import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Burn Speed

final class BurnSpeedTests: XCTestCase {
    func testReadsDriveKitsLabels() {
        XCTAssertEqual(BurnSpeed(driveLabel: "24x (4234 KB/s)"), .fixed(multiplier: 24, kilobytesPerSecond: 4234))
        XCTAssertEqual(BurnSpeed(driveLabel: "Max Safe (Auto)"), .maxSafe)
        XCTAssertEqual(BurnSpeed(driveLabel: "flac"), .maxSafe)
        XCTAssertEqual(BurnSpeed(driveLabel: ""), .maxSafe)
        XCTAssertEqual(BurnSpeed(driveLabel: "0x (0 KB/s)"), .maxSafe)
    }

    func testWritesTheLabelDriveKitReadsBack() {
        let speed = BurnSpeed.fixed(multiplier: 8, kilobytesPerSecond: 11080)
        XCTAssertEqual(speed.driveLabel, "8x (11080 KB/s)")
        XCTAssertEqual(BurnSpeed(driveLabel: speed.driveLabel), speed)
        XCTAssertEqual(BurnSpeed.maxSafe.driveLabel, "Max Safe (Auto)")
        XCTAssertEqual(speed.shortTitle, "8x")
    }

    func testASpeedTheDriveDoesntOfferIsTheMaximum() {
        let labels = ["Max Safe (Auto)", "24x (4234 KB/s)", "10x (1764 KB/s)"]
        XCTAssertEqual(BurnSpeed.fixed(multiplier: 10, kilobytesPerSecond: 1764).offered(byDriveLabels: labels),
                       .fixed(multiplier: 10, kilobytesPerSecond: 1764))
        XCTAssertEqual(BurnSpeed.fixed(multiplier: 8, kilobytesPerSecond: 11080).offered(byDriveLabels: labels), .maxSafe)
        XCTAssertEqual(BurnSpeed.fixed(multiplier: 24, kilobytesPerSecond: 4234).offered(byDriveLabels: []), .maxSafe)
    }

    func testTheMenuListsTheMaximumFirstAndOnce() {
        let offered = BurnSpeed.offered(byDriveLabels: ["Max Safe (Auto)", "24x (4234 KB/s)", "24x (4234 KB/s)"])
        XCTAssertEqual(offered, [.maxSafe, .fixed(multiplier: 24, kilobytesPerSecond: 4234)])
        XCTAssertEqual(BurnSpeed.offered(byDriveLabels: []), [.maxSafe])
    }

    func testSavesAsNumbers() throws {
        let fixed = BurnSpeed.fixed(multiplier: 4, kilobytesPerSecond: 705)
        let data = try JSONEncoder().encode(fixed)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Int])
        XCTAssertEqual(object, ["multiplier": 4, "kilobytesPerSecond": 705])
        XCTAssertEqual(try JSONDecoder().decode(BurnSpeed.self, from: data), fixed)
        let maximum = try JSONEncoder().encode(BurnSpeed.maxSafe)
        XCTAssertEqual(String(decoding: maximum, as: UTF8.self), "{}")
        XCTAssertEqual(try JSONDecoder().decode(BurnSpeed.self, from: maximum), .maxSafe)
    }
}

// MARK: - Destination Cards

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

// MARK: - Sector Copy and Opened Files

final class SectorCopyCardTests: XCTestCase {
    func testTheCardsPathGivesTheFolderAndName() {
        let destination = StateStore.sectorCopyDestination(path: "/Users/me/Desktop/MY_DISC.iso", fallbackName: "X")
        XCTAssertEqual(destination.folder.path, "/Users/me/Desktop")
        XCTAssertEqual(destination.name, "MY_DISC")
    }

    func testAnEmptyPathUsesTheDesktopAndTheTitle() {
        let destination = StateStore.sectorCopyDestination(path: "  ", fallbackName: "Photos/2025")
        XCTAssertEqual(destination.folder.lastPathComponent, "Desktop")
        XCTAssertEqual(destination.name, "Photos-2025")
        XCTAssertEqual(StateStore.sectorCopyDestination(path: "", fallbackName: "").name, "Copied Disc")
    }

    func testDiscImagesOpenBurnDiscImage() {
        XCTAssertTrue(StateStore.opensAsDiscImage(URL(fileURLWithPath: "/tmp/a.ISO")))
        XCTAssertTrue(StateStore.opensAsDiscImage(URL(fileURLWithPath: "/tmp/a.cue")))
        XCTAssertFalse(StateStore.opensAsDiscImage(URL(fileURLWithPath: "/tmp/photos")))
    }

    func testOpenedFilesThatDontExistAreLeftOut() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonOpenTest_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("b.txt")
        try Data("hello".utf8).write(to: file)
        let entries = await StateStore.inspectedOffMain(existing: [folder.appendingPathComponent("missing"), file])
        XCTAssertEqual(entries.map(\.name), ["b.txt"])
        XCTAssertEqual(entries.first?.byteSize, 5)
    }
}
