import Foundation
import OpticalCore
import SwiftUI
import XCTest
@testable import KroutonApp

/// A preference store in memory, standing in for `UserDefaults` and iCloud's key-value store.
private final class MemoryStore: PreferenceStore {
    var values: [String: Any] = [:]

    func object(forKey key: String) -> Any? { values[key] }
    func set(_ value: Any?, forKey key: String) { values[key] = value }
    func removeObject(forKey key: String) { values[key] = nil }
}

private struct Stores {
    let local = MemoryStore()
    let cloud = MemoryStore()
    var storage: PreferenceStorage { PreferenceStorage(local: local, cloud: { [cloud] in cloud }) }
}

private let catalog = OpticalWorkflowCatalog.defaultFormats

/// One format the catalog shows and one it hides, so a test can flip both.
private let shownByDefault = catalog.first { $0.showInTaskChooser }!.id
private let hiddenByDefault = catalog.first { !$0.showInTaskChooser }!.id

// MARK: - Which Formats Are Shown

final class FormatVisibilityStorageTests: XCTestCase {
    private func flipped(_ ids: [String]) -> [OpticalWorkflowSpec] {
        catalog.map { format in
            var copy = format
            if ids.contains(format.id) { copy.showInTaskChooser.toggle() }
            return copy
        }
    }

    func testNothingSavedGivesTheCatalogsDefaults() {
        XCTAssertEqual(Stores().storage.formatVisibility(applyingTo: catalog), catalog)
    }

    func testShownAndHiddenFormatsRoundTrip() {
        let s = Stores()
        let chosen = flipped([shownByDefault, hiddenByDefault])
        s.storage.saveFormatVisibility(chosen, defaults: catalog)
        let loaded = s.storage.formatVisibility(applyingTo: catalog)
        XCTAssertEqual(loaded, chosen)
        XCTAssertFalse(loaded.first { $0.id == shownByDefault }!.showInTaskChooser)
        XCTAssertTrue(loaded.first { $0.id == hiddenByDefault }!.showInTaskChooser)
    }

    func testOnlyDifferencesFromTheDefaultsAreSaved() {
        let overrides = FormatVisibilityOverrides(formats: flipped([shownByDefault, hiddenByDefault]), defaults: catalog)
        XCTAssertEqual(overrides.hidden, [shownByDefault])
        XCTAssertEqual(overrides.shown, [hiddenByDefault])
        XCTAssertEqual(FormatVisibilityOverrides(formats: catalog, defaults: catalog), FormatVisibilityOverrides())
    }

    func testAFormatChangedBackIsNoLongerSaved() {
        let s = Stores()
        s.storage.saveFormatVisibility(flipped([shownByDefault]), defaults: catalog)
        s.storage.saveFormatVisibility(catalog, defaults: catalog)
        XCTAssertEqual(s.storage.formatVisibility(applyingTo: catalog), catalog)
    }

    func testFormatsTheCatalogNoLongerHasAreIgnoredAndNewOnesKeepTheirDefault() {
        let s = Stores()
        s.local.values[DefaultsKey.formatChooserVisibility.rawValue] = #"{"hidden":["retired-format"],"shown":["\#(hiddenByDefault)"]}"#
        let loaded = s.storage.formatVisibility(applyingTo: catalog)
        XCTAssertEqual(loaded.count, catalog.count)
        XCTAssertTrue(loaded.first { $0.id == hiddenByDefault }!.showInTaskChooser)
        XCTAssertEqual(loaded.filter(\.showInTaskChooser).count, catalog.filter(\.showInTaskChooser).count + 1)
    }

    func testUnreadableSavedChoicesGiveTheDefaults() {
        let s = Stores()
        s.local.values[DefaultsKey.formatChooserVisibility.rawValue] = "not json"
        XCTAssertEqual(s.storage.formatVisibility(applyingTo: catalog), catalog)
    }

    func testOnlyTheShownFormatsTravelThroughICloud() {
        XCTAssertTrue(CloudSettings.syncedKeys.contains(.formatChooserVisibility))
        for key in [DefaultsKey.formatChooserFilter, .formatChooserSort, .formatChooserSelection, .formatChooserColumns] {
            XCTAssertFalse(CloudSettings.syncedKeys.contains(key), key.rawValue)
        }
        let s = Stores()
        s.storage.setLocally(true, for: .syncSettingsWithICloud)
        s.storage.saveFormatVisibility(flipped([shownByDefault]), defaults: catalog)
        s.storage.saveFormatChooserFilter(.audio)
        XCTAssertNotNil(s.cloud.values[DefaultsKey.formatChooserVisibility.rawValue])
        XCTAssertNil(s.cloud.values[DefaultsKey.formatChooserFilter.rawValue])
    }

    func testTheColumnLayoutKeepsTheKeyEarlierVersionsUsed() {
        XCTAssertEqual(DefaultsKey.formatChooserColumns.rawValue, "KroutonFormatTableColumnCustomization")
    }
}

// MARK: - The Pane's Filter, Sort and Selection

final class FormatChooserSortAndFilterStorageTests: XCTestCase {
    func testFilterRoundTripsAndDefaultsToAll() {
        let s = Stores()
        XCTAssertEqual(s.storage.formatChooserFilter(), .all)
        for group in WorkflowFilterGroup.allCases {
            s.storage.saveFormatChooserFilter(group)
            XCTAssertEqual(s.storage.formatChooserFilter(), group)
        }
        s.local.values[DefaultsKey.formatChooserFilter.rawValue] = "Gone"
        XCTAssertEqual(s.storage.formatChooserFilter(), .all)
    }

    func testEveryColumnAndDirectionRoundTrips() {
        let s = Stores()
        for column in FormatChooserColumn.allCases {
            for ascending in [true, false] {
                s.storage.saveFormatChooserSort(column: column, ascending: ascending)
                let sort = s.storage.formatChooserSort()
                XCTAssertEqual(sort.column, column)
                XCTAssertEqual(sort.ascending, ascending)
            }
        }
    }

    func testNoSortOrAnUnreadableOneGivesTheFormatColumnAscending() {
        let s = Stores()
        XCTAssertEqual(s.storage.formatChooserSort().column, .format)
        XCTAssertTrue(s.storage.formatChooserSort().ascending)
        for text in ["", "year", "year:sideways", "nowhere:ascending", "year:ascending:extra"] {
            s.local.values[DefaultsKey.formatChooserSort.rawValue] = text
            XCTAssertEqual(s.storage.formatChooserSort().column, .format, text)
            XCTAssertTrue(s.storage.formatChooserSort().ascending, text)
        }
    }

    func testTheTablesComparatorMapsBackToItsColumn() {
        for column in FormatChooserColumn.allCases {
            for ascending in [true, false] {
                let comparator = column.comparator(ascending: ascending)
                XCTAssertEqual(FormatChooserColumn(comparator: comparator), column)
                XCTAssertEqual(comparator.order == .forward, ascending)
            }
        }
    }

    func testSelectionRoundTripsWithoutFormatsThatAreGone() {
        let s = Stores()
        XCTAssertEqual(s.storage.formatChooserSelection(knownIDs: Set(catalog.map(\.id))), [])
        s.storage.saveFormatChooserSelection([shownByDefault, hiddenByDefault, "retired-format"])
        XCTAssertEqual(s.storage.formatChooserSelection(knownIDs: Set(catalog.map(\.id))), [shownByDefault, hiddenByDefault])
        s.local.values[DefaultsKey.formatChooserSelection.rawValue] = "not json"
        XCTAssertEqual(s.storage.formatChooserSelection(knownIDs: Set(catalog.map(\.id))), [])
    }
}

// MARK: - The Pane's State Across a Relaunch

@MainActor
final class FormatChooserPreferencesTests: XCTestCase {
    private let known = Set(catalog.map(\.id))

    func testChoicesAreSavedAsTheyAreMadeAndLoadedByTheNextLaunch() {
        let s = Stores()
        let first = FormatChooserPreferences(storage: s.storage)
        first.load(knownIDs: known)
        first.filter = .video
        first.sortColumn = .capacity
        first.sortAscending = false
        first.selectedIDs = [shownByDefault]

        let relaunched = FormatChooserPreferences(storage: s.storage)
        relaunched.load(knownIDs: known)
        XCTAssertEqual(relaunched.filter, .video)
        XCTAssertEqual(relaunched.sortColumn, .capacity)
        XCTAssertFalse(relaunched.sortAscending)
        XCTAssertEqual(relaunched.selectedIDs, [shownByDefault])
    }

    func testTheFirstLaunchHasTheDefaults() {
        let prefs = FormatChooserPreferences(storage: Stores().storage)
        prefs.load(knownIDs: known)
        XCTAssertEqual(prefs.filter, .all)
        XCTAssertEqual(prefs.sortColumn, .format)
        XCTAssertTrue(prefs.sortAscending)
        XCTAssertTrue(prefs.selectedIDs.isEmpty)
    }

    func testLoadingSavesNothing() {
        let s = Stores()
        let prefs = FormatChooserPreferences(storage: s.storage)
        prefs.load(knownIDs: known)
        XCTAssertTrue(s.local.values.isEmpty)
    }

    func testLoadingAfterAResetBringsBackTheDefaults() {
        let s = Stores()
        let prefs = FormatChooserPreferences(storage: s.storage)
        prefs.filter = .console
        prefs.sortColumn = .year
        prefs.selectedIDs = [shownByDefault]
        s.storage.removeAll()
        prefs.load(knownIDs: known)
        XCTAssertEqual(prefs.filter, .all)
        XCTAssertEqual(prefs.sortColumn, .format)
        XCTAssertTrue(prefs.selectedIDs.isEmpty)
    }

    func testAHeaderClickIsSavedAsTheSort() {
        let s = Stores()
        let prefs = FormatChooserPreferences(storage: s.storage)
        prefs.setSort(from: [FormatChooserColumn.platform.comparator(ascending: false)])
        XCTAssertEqual(prefs.sortColumn, .platform)
        XCTAssertFalse(prefs.sortAscending)
        XCTAssertEqual(s.storage.formatChooserSort().column, .platform)
        XCTAssertFalse(s.storage.formatChooserSort().ascending)
        XCTAssertEqual(prefs.sortComparators.count, 1)
    }

    func testAnUnknownSortIsIgnored() {
        let prefs = FormatChooserPreferences(storage: Stores().storage)
        prefs.setSort(from: [KeyPathComparator(\OpticalWorkflowSpec.id, order: .reverse)])
        XCTAssertEqual(prefs.sortColumn, .format)
        prefs.setSort(from: [])
        XCTAssertTrue(prefs.sortAscending)
    }
}
