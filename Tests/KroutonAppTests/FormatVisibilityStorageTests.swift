import Foundation
import OpticalCore
import SwiftUI
import XCTest
@testable import KroutonApp

/// Which formats are shown in the chooser, as saved.
final class FormatVisibilityStorageTests: XCTestCase {
    private func flipped(_ ids: [String]) -> [OpticalWorkflowSpec] {
        formatCatalog.map { format in
            var copy = format
            if ids.contains(format.id) { copy.showInTaskChooser.toggle() }
            return copy
        }
    }

    func testNothingSavedGivesTheCatalogsDefaults() {
        XCTAssertEqual(LocalAndCloudStores().storage.formatVisibility(applyingTo: formatCatalog), formatCatalog)
    }

    func testShownAndHiddenFormatsRoundTrip() {
        let s = LocalAndCloudStores()
        let chosen = flipped([shownByDefaultFormat, hiddenByDefaultFormat])
        s.storage.saveFormatVisibility(chosen, defaults: formatCatalog)
        let loaded = s.storage.formatVisibility(applyingTo: formatCatalog)
        XCTAssertEqual(loaded, chosen)
        XCTAssertFalse(loaded.first { $0.id == shownByDefaultFormat }!.showInTaskChooser)
        XCTAssertTrue(loaded.first { $0.id == hiddenByDefaultFormat }!.showInTaskChooser)
    }

    func testOnlyDifferencesFromTheDefaultsAreSaved() {
        let overrides = FormatVisibilityOverrides(formats: flipped([shownByDefaultFormat, hiddenByDefaultFormat]), defaults: formatCatalog)
        XCTAssertEqual(overrides.hidden, [shownByDefaultFormat])
        XCTAssertEqual(overrides.shown, [hiddenByDefaultFormat])
        XCTAssertEqual(FormatVisibilityOverrides(formats: formatCatalog, defaults: formatCatalog), FormatVisibilityOverrides())
    }

    func testAFormatChangedBackIsNoLongerSaved() {
        let s = LocalAndCloudStores()
        s.storage.saveFormatVisibility(flipped([shownByDefaultFormat]), defaults: formatCatalog)
        s.storage.saveFormatVisibility(formatCatalog, defaults: formatCatalog)
        XCTAssertEqual(s.storage.formatVisibility(applyingTo: formatCatalog), formatCatalog)
    }

    func testFormatsTheCatalogNoLongerHasAreIgnoredAndNewOnesKeepTheirDefault() {
        let s = LocalAndCloudStores()
        s.local.values[DefaultsKey.formatChooserVisibility.rawValue] = #"{"hidden":["retired-format"],"shown":["\#(hiddenByDefaultFormat)"]}"#
        let loaded = s.storage.formatVisibility(applyingTo: formatCatalog)
        XCTAssertEqual(loaded.count, formatCatalog.count)
        XCTAssertTrue(loaded.first { $0.id == hiddenByDefaultFormat }!.showInTaskChooser)
        XCTAssertEqual(loaded.filter(\.showInTaskChooser).count, formatCatalog.filter(\.showInTaskChooser).count + 1)
    }

    func testUnreadableSavedChoicesGiveTheDefaults() {
        let s = LocalAndCloudStores()
        s.local.values[DefaultsKey.formatChooserVisibility.rawValue] = "not json"
        XCTAssertEqual(s.storage.formatVisibility(applyingTo: formatCatalog), formatCatalog)
    }

    func testOnlyTheShownFormatsTravelThroughICloud() {
        XCTAssertTrue(CloudSettings.syncedKeys.contains(.formatChooserVisibility))
        for key in [DefaultsKey.formatChooserFilter, .formatChooserSort, .formatChooserSelection, .formatChooserColumns] {
            XCTAssertFalse(CloudSettings.syncedKeys.contains(key), key.rawValue)
        }
        let s = LocalAndCloudStores()
        s.storage.setLocally(true, for: .syncSettingsWithICloud)
        s.storage.saveFormatVisibility(flipped([shownByDefaultFormat]), defaults: formatCatalog)
        s.storage.saveFormatChooserFilter(.audio)
        XCTAssertNotNil(s.cloud.values[DefaultsKey.formatChooserVisibility.rawValue])
        XCTAssertNil(s.cloud.values[DefaultsKey.formatChooserFilter.rawValue])
    }

    func testTheColumnLayoutKeepsTheKeyEarlierVersionsUsed() {
        XCTAssertEqual(DefaultsKey.formatChooserColumns.rawValue, "KroutonFormatTableColumnCustomization")
    }
}
