import Foundation
import XCTest
@testable import KroutonApp

/// Saved notification rows: the defaults, the round trip and unreadable data.
final class SavedNotificationTests: XCTestCase {
    private func row(_ id: String, banner: Bool = true, sound: Bool = true, source: String = "toaster-ding") -> NotificationEventSetting {
        NotificationEventSetting(id: id, eventTitle: id.uppercased(), eventSubtitle: "about \(id)", bannerEnabled: banner,
                                 soundEnabled: sound, sound: NotificationSound(source: source))
    }

    func testNothingSavedGivesTheDefaults() {
        let s = LocalAndCloudStores()
        let defaults = [row("done"), row("failed")]
        XCTAssertEqual(s.storage.notificationEvents(defaults: defaults), defaults)
    }

    func testSavedRowsRoundTrip() {
        let s = LocalAndCloudStores()
        let rows = [row("done", banner: false, source: "servo-thud"), row("failed", sound: false)]
        s.storage.saveNotificationEvents(rows)
        XCTAssertEqual(s.storage.notificationEvents(defaults: [row("done"), row("failed")]), rows)
    }

    func testSavedRowsKeepTheTitlesFromTheCode() {
        let s = LocalAndCloudStores()
        s.storage.saveNotificationEvents([NotificationEventSetting(id: "done", eventTitle: "Old title", eventSubtitle: "Old",
                                                                 bannerEnabled: false, soundEnabled: true,
                                                                 sound: NotificationSound(source: "servo-thud"))])
        let merged = s.storage.notificationEvents(defaults: [row("done")])
        XCTAssertEqual(merged.map(\.eventTitle), ["DONE"])
        XCTAssertEqual(merged.map(\.eventSubtitle), ["about done"])
        XCTAssertFalse(merged[0].bannerEnabled)
        XCTAssertEqual(merged[0].sound, NotificationSound(source: "servo-thud"))
    }

    func testEventsKroutonNoLongerHasAreIgnoredAndNewOnesKeepTheirDefaults() {
        let s = LocalAndCloudStores()
        s.storage.saveNotificationEvents([row("retired", banner: false), row("done", sound: false)])
        let merged = s.storage.notificationEvents(defaults: [row("done"), row("new")])
        XCTAssertEqual(merged.map(\.id), ["done", "new"])
        XCTAssertFalse(merged[0].soundEnabled)
        XCTAssertEqual(merged[1], row("new"))
    }

    func testTheFirstOfTwoSavedRowsForOneEventWins() {
        let s = LocalAndCloudStores()
        s.storage.saveNotificationEvents([row("done", banner: false), row("done", banner: true)])
        XCTAssertFalse(s.storage.notificationEvents(defaults: [row("done")])[0].bannerEnabled)
    }

    func testUnreadableSavedRowsGiveTheDefaults() {
        let s = LocalAndCloudStores()
        let defaults = [row("done")]
        s.local.values[DefaultsKey.notificationEvents.rawValue] = "not json"
        XCTAssertEqual(s.storage.notificationEvents(defaults: defaults), defaults)
        s.local.values[DefaultsKey.notificationEvents.rawValue] = #"[{"id":"done"}]"#
        XCTAssertEqual(s.storage.notificationEvents(defaults: defaults), defaults)
    }
}
