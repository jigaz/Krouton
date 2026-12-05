import Foundation
import XCTest
@testable import KroutonApp

/// Settings kept in iCloud.
final class CloudSettingsTests: XCTestCase {
    func testOnlySharedSettingsTravel() {
        let synced = Set(CloudSettings.syncedKeys)
        XCTAssertEqual(synced.count, CloudSettings.syncedKeys.count, "a key is listed twice")
        // This Mac's own choices stay here.
        for key in [DefaultsKey.syncSettingsWithICloud, .appLanguage, .appleLanguages, .labelTemplate,
                    .lastCategory, .lastTaskID, .rememberLastTask, .projectsInICloudDrive, .burnSetMedium] {
            XCTAssertFalse(synced.contains(key), key.rawValue)
        }
        for key in [DefaultsKey.selectedAccentIndex, .appearanceMode, .notificationEvents, .menuBarStatus, .expertMode] {
            XCTAssertTrue(synced.contains(key), key.rawValue)
        }
    }

    func testTheSaveStampCannotBeMistakenForASetting() {
        XCTAssertFalse(DefaultsKey.allCases.map(\.rawValue).contains(CloudSettings.stampKey))
    }
}
