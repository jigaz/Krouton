import Foundation
import XCTest
@testable import KroutonApp

/// Mirroring the shared settings to iCloud and back.
@MainActor
final class CloudMirrorTests: XCTestCase {
    func testChangesStayHereWhileSyncIsOff() {
        let s = LocalAndCloudStores()
        s.storage.set(3, for: .selectedAccentIndex)
        XCTAssertEqual(s.storage.integer(for: .selectedAccentIndex), 3)
        XCTAssertTrue(s.cloud.values.isEmpty)
    }

    func testSyncedChangesGoToICloudWithAStamp() {
        let s = LocalAndCloudStores()
        s.storage.setLocally(true, for: .syncSettingsWithICloud)
        s.storage.set(3, for: .selectedAccentIndex)
        XCTAssertEqual(s.cloudValue(.selectedAccentIndex) as? Int, 3)
        XCTAssertGreaterThan(CloudSettings.savedAtSeconds(in: s.cloud), 0)
    }

    func testThisMacsOwnChoicesNeverGoToICloud() {
        let s = LocalAndCloudStores()
        s.storage.setLocally(true, for: .syncSettingsWithICloud)
        s.storage.set("de", for: .appLanguage)
        s.storage.set(false, for: .syncSettingsWithICloud)
        XCTAssertTrue(s.cloud.values.isEmpty)
    }

    func testPushAllMakesICloudMatchThisMacDefaultsIncluded() {
        let s = LocalAndCloudStores()
        s.storage.setLocally(4, for: .selectedAccentIndex)
        s.storage.setLocally("Never", for: .menuBarStatus)
        s.storage.setLocally("de", for: .appLanguage)
        s.cloud.values[DefaultsKey.harmonyEnabled.rawValue] = true
        CloudSettings.pushAll(in: s.storage)
        XCTAssertEqual(s.cloudValue(.selectedAccentIndex) as? Int, 4)
        XCTAssertEqual(s.cloudValue(.menuBarStatus) as? String, "Never")
        XCTAssertNil(s.cloudValue(.harmonyEnabled), "a setting at its default is a missing key")
        XCTAssertNil(s.cloudValue(.appLanguage))
        XCTAssertGreaterThan(CloudSettings.savedAtSeconds(in: s.cloud), 0)
    }

    func testPullTakesICloudsValues() {
        let s = LocalAndCloudStores()
        s.cloud.values[DefaultsKey.selectedAccentIndex.rawValue] = 2
        s.cloud.values[DefaultsKey.appearanceMode.rawValue] = "dark"
        s.cloud.values[CloudSettings.stampKey] = 1_000.0
        CloudSettings.pullValues(in: s.storage)
        XCTAssertEqual(s.storage.integer(for: .selectedAccentIndex), 2)
        XCTAssertEqual(s.storage.string(for: .appearanceMode), "dark")
        XCTAssertTrue(s.cloud.values.count == 3, "pulling sends nothing back")
    }

    func testAMissingKeyMeansTheDefaultOnceAMacHasSaved() {
        let s = LocalAndCloudStores()
        s.storage.setLocally(5, for: .selectedAccentIndex)
        s.storage.setLocally("de", for: .appLanguage)
        s.cloud.values[CloudSettings.stampKey] = 1_000.0
        CloudSettings.pullValues(in: s.storage)
        XCTAssertFalse(s.storage.has(.selectedAccentIndex))
        XCTAssertEqual(s.storage.string(for: .appLanguage), "de", "settings that don't travel stay")
    }

    func testAMissingKeySaysNothingBeforeAnyMacHasSaved() {
        let s = LocalAndCloudStores()
        s.storage.setLocally(5, for: .selectedAccentIndex)
        CloudSettings.pullValues(in: s.storage)
        XCTAssertEqual(s.storage.integer(for: .selectedAccentIndex), 5)
    }

    func testPullCanTakeOnlyTheKeysThatChanged() {
        let s = LocalAndCloudStores()
        s.storage.setLocally(5, for: .selectedAccentIndex)
        s.cloud.values[DefaultsKey.menuBarStatus.rawValue] = "Always"
        s.cloud.values[CloudSettings.stampKey] = 1_000.0
        CloudSettings.pullValues(keys: [DefaultsKey.menuBarStatus.rawValue, "someone.elses.key"], in: s.storage)
        XCTAssertEqual(s.storage.string(for: .menuBarStatus), "Always")
        XCTAssertEqual(s.storage.integer(for: .selectedAccentIndex), 5)
    }

    func testResettingTheCloudCopyLeavesOnlyTheStamp() {
        let s = LocalAndCloudStores()
        s.cloud.values[DefaultsKey.selectedAccentIndex.rawValue] = 2
        s.cloud.values["someone.elses.key"] = 1
        CloudSettings.resetCloudCopy(in: s.storage)
        XCTAssertNil(s.cloudValue(.selectedAccentIndex))
        XCTAssertNotNil(s.cloud.values["someone.elses.key"])
        XCTAssertGreaterThan(CloudSettings.savedAtSeconds(in: s.cloud), 0)
    }
}
