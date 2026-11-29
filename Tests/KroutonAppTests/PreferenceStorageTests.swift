import Foundation
import XCTest
@testable import KroutonApp

/// A preference store in memory, standing in for `UserDefaults` and iCloud's key-value store.
private final class MemoryPreferenceStore: PreferenceStore {
    var values: [String: Any] = [:]

    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func removeObject(forKey key: String) { values[key] = nil }
}

// MARK: - Saved Notifications

final class SavedNotificationTests: XCTestCase {
    private let local = MemoryPreferenceStore()
    private let cloud = MemoryPreferenceStore()
    private var storage: PreferenceStorage { PreferenceStorage(local: local, cloud: { [cloud] in cloud }) }

    private func row(_ id: String, banner: Bool = true, sound: Bool = true, source: String = "toaster-ding") -> NotificationEventSetting {
        NotificationEventSetting(id: id, eventTitle: id.uppercased(), eventSubtitle: "about \(id)", bannerEnabled: banner,
                                 soundEnabled: sound, sound: NotificationSound(source: source))
    }

    func testNothingSavedGivesTheDefaults() {
        let defaults = [row("done"), row("failed")]
        XCTAssertEqual(storage.notificationEvents(defaults: defaults), defaults)
    }

    func testSavedRowsRoundTrip() {
        let rows = [row("done", banner: false, source: "servo-thud"), row("failed", sound: false)]
        storage.saveNotificationEvents(rows)
        XCTAssertEqual(storage.notificationEvents(defaults: [row("done"), row("failed")]), rows)
    }

    func testSavedRowsKeepTheTitlesFromTheCode() {
        storage.saveNotificationEvents([NotificationEventSetting(id: "done", eventTitle: "Old title", eventSubtitle: "Old",
                                                                 bannerEnabled: false, soundEnabled: true,
                                                                 sound: NotificationSound(source: "servo-thud"))])
        let merged = storage.notificationEvents(defaults: [row("done")])
        XCTAssertEqual(merged.map(\.eventTitle), ["DONE"])
        XCTAssertEqual(merged.map(\.eventSubtitle), ["about done"])
        XCTAssertFalse(merged[0].bannerEnabled)
        XCTAssertEqual(merged[0].sound, NotificationSound(source: "servo-thud"))
    }

    func testEventsKroutonNoLongerHasAreIgnoredAndNewOnesKeepTheirDefaults() {
        storage.saveNotificationEvents([row("retired", banner: false), row("done", sound: false)])
        let merged = storage.notificationEvents(defaults: [row("done"), row("new")])
        XCTAssertEqual(merged.map(\.id), ["done", "new"])
        XCTAssertFalse(merged[0].soundEnabled)
        XCTAssertEqual(merged[1], row("new"))
    }

    func testTheFirstOfTwoSavedRowsForOneEventWins() {
        storage.saveNotificationEvents([row("done", banner: false), row("done", banner: true)])
        XCTAssertFalse(storage.notificationEvents(defaults: [row("done")])[0].bannerEnabled)
    }

    func testUnreadableSavedRowsGiveTheDefaults() {
        let defaults = [row("done")]
        local.values[DefaultsKey.notificationEvents.rawValue] = "not json"
        XCTAssertEqual(storage.notificationEvents(defaults: defaults), defaults)
        local.values[DefaultsKey.notificationEvents.rawValue] = #"[{"id":"done"}]"#
        XCTAssertEqual(storage.notificationEvents(defaults: defaults), defaults)
    }
}

// MARK: - Mirroring to iCloud

@MainActor
final class CloudMirrorTests: XCTestCase {
    private let local = MemoryPreferenceStore()
    private let cloud = MemoryPreferenceStore()
    private var storage: PreferenceStorage { PreferenceStorage(local: local, cloud: { [cloud] in cloud }) }

    private func cloudValue(_ key: DefaultsKey) -> Any? { cloud.values[key.rawValue] }

    func testChangesStayHereWhileSyncIsOff() {
        storage.set(3, for: .selectedAccentIndex)
        XCTAssertEqual(storage.integer(for: .selectedAccentIndex), 3)
        XCTAssertTrue(cloud.values.isEmpty)
    }

    func testSyncedChangesGoToICloudWithAStamp() {
        storage.setLocally(true, for: .syncSettingsWithICloud)
        storage.set(3, for: .selectedAccentIndex)
        XCTAssertEqual(cloudValue(.selectedAccentIndex) as? Int, 3)
        XCTAssertGreaterThan(CloudSettings.savedAtSeconds(in: cloud), 0)
    }

    func testThisMacsOwnChoicesNeverGoToICloud() {
        storage.setLocally(true, for: .syncSettingsWithICloud)
        storage.set("de", for: .appLanguage)
        storage.set(false, for: .syncSettingsWithICloud)
        XCTAssertTrue(cloud.values.isEmpty)
    }

    func testPushAllMakesICloudMatchThisMacDefaultsIncluded() {
        storage.setLocally(4, for: .selectedAccentIndex)
        storage.setLocally("Never", for: .menuBarStatus)
        storage.setLocally("de", for: .appLanguage)
        cloud.values[DefaultsKey.harmonyEnabled.rawValue] = true
        CloudSettings.pushAll(in: storage)
        XCTAssertEqual(cloudValue(.selectedAccentIndex) as? Int, 4)
        XCTAssertEqual(cloudValue(.menuBarStatus) as? String, "Never")
        XCTAssertNil(cloudValue(.harmonyEnabled), "a setting at its default is a missing key")
        XCTAssertNil(cloudValue(.appLanguage))
        XCTAssertGreaterThan(CloudSettings.savedAtSeconds(in: cloud), 0)
    }

    func testPullTakesICloudsValues() {
        cloud.values[DefaultsKey.selectedAccentIndex.rawValue] = 2
        cloud.values[DefaultsKey.appearanceMode.rawValue] = "dark"
        cloud.values[CloudSettings.stampKey] = 1_000.0
        CloudSettings.pullValues(in: storage)
        XCTAssertEqual(storage.integer(for: .selectedAccentIndex), 2)
        XCTAssertEqual(storage.string(for: .appearanceMode), "dark")
        XCTAssertTrue(cloud.values.count == 3, "pulling sends nothing back")
    }

    func testAMissingKeyMeansTheDefaultOnceAMacHasSaved() {
        storage.setLocally(5, for: .selectedAccentIndex)
        storage.setLocally("de", for: .appLanguage)
        cloud.values[CloudSettings.stampKey] = 1_000.0
        CloudSettings.pullValues(in: storage)
        XCTAssertFalse(storage.has(.selectedAccentIndex))
        XCTAssertEqual(storage.string(for: .appLanguage), "de", "settings that don't travel stay")
    }

    func testAMissingKeySaysNothingBeforeAnyMacHasSaved() {
        storage.setLocally(5, for: .selectedAccentIndex)
        CloudSettings.pullValues(in: storage)
        XCTAssertEqual(storage.integer(for: .selectedAccentIndex), 5)
    }

    func testPullCanTakeOnlyTheKeysThatChanged() {
        storage.setLocally(5, for: .selectedAccentIndex)
        cloud.values[DefaultsKey.menuBarStatus.rawValue] = "Always"
        cloud.values[CloudSettings.stampKey] = 1_000.0
        CloudSettings.pullValues(keys: [DefaultsKey.menuBarStatus.rawValue, "someone.elses.key"], in: storage)
        XCTAssertEqual(storage.string(for: .menuBarStatus), "Always")
        XCTAssertEqual(storage.integer(for: .selectedAccentIndex), 5)
    }

    func testResettingTheCloudCopyLeavesOnlyTheStamp() {
        cloud.values[DefaultsKey.selectedAccentIndex.rawValue] = 2
        cloud.values["someone.elses.key"] = 1
        CloudSettings.resetCloudCopy(in: storage)
        XCTAssertNil(cloudValue(.selectedAccentIndex))
        XCTAssertNotNil(cloud.values["someone.elses.key"])
        XCTAssertGreaterThan(CloudSettings.savedAtSeconds(in: cloud), 0)
    }
}

// MARK: - What the Menu Bar Lists

@MainActor
final class LiveStatusItemsTests: XCTestCase {
    func testNothingRunningListsNothing() {
        XCTAssertEqual(LiveStatus.items(LiveStatus.Inputs()), [])
    }

    func testABurnShowsItsPhaseAndProgress() {
        let items = LiveStatus.items(LiveStatus.Inputs(burn: .init(phase: "Writing track 2", detail: "8x", progress: 0.4)))
        XCTAssertEqual(items, [LiveStatus.Item(id: "burn", title: "Writing track 2", detail: "8x", fraction: 0.4, symbol: "opticaldisc")])
    }

    func testABurnWithNoPhaseOrProgressYet() {
        let item = LiveStatus.items(LiveStatus.Inputs(burn: .init(phase: "", detail: "", progress: 0)))[0]
        XCTAssertEqual(item.title, KroutonL10n.tr("Burning"))
        XCTAssertNil(item.fraction)
        XCTAssertEqual(LiveStatus.items(LiveStatus.Inputs(burn: .init(phase: "", detail: "", progress: 1.7)))[0].fraction, 1)
    }

    func testARescueShowsHowFarItHasRead() {
        let items = LiveStatus.items(LiveStatus.Inputs(rescue: .init(status: "Pass 1", position: 250, totalBytes: 1_000)))
        XCTAssertEqual(items.map(\.id), ["rescue"])
        XCTAssertEqual(items[0].detail, "Pass 1")
        XCTAssertEqual(items[0].fraction, 0.25)
        XCTAssertNil(LiveStatus.items(LiveStatus.Inputs(rescue: .init(status: "", position: 0, totalBytes: 0)))[0].fraction)
    }

    func testEveryTaskIsListedInOrderWithDownloadsByID() {
        let inputs = LiveStatus.Inputs(burn: .init(phase: "Burning", detail: "", progress: 0.5),
                                       rescue: .init(status: "", position: 1, totalBytes: 2),
                                       avchd: .init(status: "Muxing", fraction: 0),
                                       downloads: ["b": 0.2, "a": 0.9], downloadTitles: ["a": "Debian"])
        let items = LiveStatus.items(inputs)
        XCTAssertEqual(items.map(\.id), ["burn", "rescue", "avchd", "depot-a", "depot-b"])
        XCTAssertNil(items[2].fraction, "an AVCHD build that hasn't started has no length")
        XCTAssertEqual(items[3].title, String(format: KroutonL10n.tr("Downloading %@"), "Debian"))
        XCTAssertEqual(items[4].title, String(format: KroutonL10n.tr("Downloading %@"), "b"), "an item not in the catalog shows its id")
        XCTAssertEqual(LiveStatus.labelText(items), "20%")
    }
}
