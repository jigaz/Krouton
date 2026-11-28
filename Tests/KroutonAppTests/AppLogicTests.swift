import Foundation
import XCTest
@testable import KroutonApp

// MARK: - Menu Bar Status

final class LiveStatusTests: XCTestCase {
    @MainActor private func item(_ id: String, _ fraction: Double?) -> LiveStatus.Item {
        LiveStatus.Item(id: id, title: id, detail: "", fraction: fraction, symbol: "opticaldisc")
    }

    @MainActor func testNothingRunningShowsNoLabel() {
        XCTAssertEqual(LiveStatus.labelText([]), "")
    }

    @MainActor func testUnknownLengthsShowHowManyTasksThereAre() {
        XCTAssertEqual(LiveStatus.labelText([item("burn", nil)]), "")
        XCTAssertEqual(LiveStatus.labelText([item("burn", nil), item("rescue", nil)]), "2")
    }

    @MainActor func testTheFurthestBehindTaskGivesThePercentage() {
        XCTAssertEqual(LiveStatus.labelText([item("burn", 0.5), item("depot-a", 0.257)]), "26%")
        XCTAssertEqual(LiveStatus.labelText([item("burn", nil), item("avchd", 0.9)]), "90%")
        XCTAssertEqual(LiveStatus.labelText([item("burn", 1)]), "100%")
        XCTAssertEqual(LiveStatus.labelText([item("burn", 0)]), "0%")
    }

    @MainActor func testMenuBarChoiceReadsItsSavedValues() {
        XCTAssertEqual(LiveStatus.MenuBarMode(rawValue: "While Krouton is working"), .whileWorking)
        XCTAssertEqual(LiveStatus.MenuBarMode(rawValue: "Always"), .always)
        XCTAssertEqual(LiveStatus.MenuBarMode(rawValue: "Never"), .never)
        XCTAssertNil(LiveStatus.MenuBarMode(rawValue: "Sometimes"))
    }
}

// MARK: - Label Suggestions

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

// MARK: - Settings in iCloud

final class CloudSettingsTests: XCTestCase {
    func testOnlySharedSettingsTravel() {
        let synced = Set(CloudSettings.syncedKeys)
        XCTAssertEqual(synced.count, CloudSettings.syncedKeys.count, "a key is listed twice")
        // This Mac's own choices stay here.
        for key in [DefaultsKey.syncSettingsWithICloud, .appLanguage, .appleLanguages, .labelTemplate,
                    .lastCategory, .lastTaskID, .rememberLastTask, .projectsInICloudDrive, .burnSetMedium] {
            XCTAssertFalse(synced.contains(key), key.rawValue)
        }
        for key in [DefaultsKey.selectedAccentIndex, .appearanceMode, .notificationEvents, .menuBarStatus] {
            XCTAssertTrue(synced.contains(key), key.rawValue)
        }
    }

    func testTheSaveStampCannotBeMistakenForASetting() {
        XCTAssertFalse(DefaultsKey.allCases.map(\.rawValue).contains(CloudSettings.stampKey))
    }
}

// MARK: - Destination Kinds

final class DestinationKindTests: XCTestCase {
    func testCurrentValuesReadBack() {
        for kind in DestinationKind.allCases {
            XCTAssertEqual(DestinationKind(storedValue: kind.rawValue), kind)
        }
    }

    func testValuesSavedBefore20261127StillRead() {
        let old: [String: DestinationKind] = [
            "Physical Burner": .physicalBurner,
            "Network Server Burner": .networkBurner,
            "Disc Image File": .discImage,
            "Audio Rip (ALAC / AAC / FLAC)": .audioRip,
            "Video Transcode (H.265 / HEVC)": .videoExtract,
            "Disc Printer (Epson ET-8550)": .discPrinter,
            "Vector PDF Label": .pdfVector,
        ]
        for (stored, kind) in old {
            XCTAssertEqual(DestinationKind(storedValue: stored), kind, stored)
        }
    }

    func testUnknownValuesAreNotGuessed() {
        XCTAssertNil(DestinationKind(storedValue: "Holographic Burner"))
        XCTAssertNil(DestinationKind(storedValue: ""))
        XCTAssertNil(DestinationKind(storedValue: "physical burner"))
    }

    func testDecodingAcceptsOldValuesAndEncodingWritesNewOnes() throws {
        let decoded = try JSONDecoder().decode([DestinationKind].self, from: Data(#"["Physical Burner","disc-image"]"#.utf8))
        XCTAssertEqual(decoded, [.physicalBurner, .discImage])
        let encoded = try JSONEncoder().encode(decoded)
        XCTAssertEqual(String(decoding: encoded, as: UTF8.self), #"["physical-burner","disc-image"]"#)
        XCTAssertThrowsError(try JSONDecoder().decode([DestinationKind].self, from: Data(#"["Holographic Burner"]"#.utf8)))
    }
}
