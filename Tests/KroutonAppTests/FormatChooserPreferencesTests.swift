import Foundation
import OpticalCore
import SwiftUI
import XCTest
@testable import KroutonApp

/// The pane's state across a relaunch.
@MainActor
final class FormatChooserPreferencesTests: XCTestCase {
    private let known = Set(formatCatalog.map(\.id))

    func testChoicesAreSavedAsTheyAreMadeAndLoadedByTheNextLaunch() {
        let s = LocalAndCloudStores()
        let first = FormatChooserPreferences(storage: s.storage)
        first.load(knownIDs: known)
        first.filter = .video
        first.sortColumn = .capacity
        first.sortAscending = false
        first.selectedIDs = [shownByDefaultFormat]

        let relaunched = FormatChooserPreferences(storage: s.storage)
        relaunched.load(knownIDs: known)
        XCTAssertEqual(relaunched.filter, .video)
        XCTAssertEqual(relaunched.sortColumn, .capacity)
        XCTAssertFalse(relaunched.sortAscending)
        XCTAssertEqual(relaunched.selectedIDs, [shownByDefaultFormat])
    }

    func testTheFirstLaunchHasTheDefaults() {
        let prefs = FormatChooserPreferences(storage: LocalAndCloudStores().storage)
        prefs.load(knownIDs: known)
        XCTAssertEqual(prefs.filter, .all)
        XCTAssertEqual(prefs.sortColumn, .format)
        XCTAssertTrue(prefs.sortAscending)
        XCTAssertTrue(prefs.selectedIDs.isEmpty)
    }

    func testLoadingSavesNothing() {
        let s = LocalAndCloudStores()
        let prefs = FormatChooserPreferences(storage: s.storage)
        prefs.load(knownIDs: known)
        XCTAssertTrue(s.local.values.isEmpty)
    }

    func testLoadingAfterAResetBringsBackTheDefaults() {
        let s = LocalAndCloudStores()
        let prefs = FormatChooserPreferences(storage: s.storage)
        prefs.filter = .console
        prefs.sortColumn = .year
        prefs.selectedIDs = [shownByDefaultFormat]
        s.storage.removeAll()
        prefs.load(knownIDs: known)
        XCTAssertEqual(prefs.filter, .all)
        XCTAssertEqual(prefs.sortColumn, .format)
        XCTAssertTrue(prefs.selectedIDs.isEmpty)
    }

    func testAHeaderClickIsSavedAsTheSort() {
        let s = LocalAndCloudStores()
        let prefs = FormatChooserPreferences(storage: s.storage)
        prefs.setSort(from: [FormatChooserColumn.platform.comparator(ascending: false)])
        XCTAssertEqual(prefs.sortColumn, .platform)
        XCTAssertFalse(prefs.sortAscending)
        XCTAssertEqual(s.storage.formatChooserSort().column, .platform)
        XCTAssertFalse(s.storage.formatChooserSort().ascending)
        XCTAssertEqual(prefs.sortComparators.count, 1)
    }

    func testAnUnknownSortIsIgnored() {
        let prefs = FormatChooserPreferences(storage: LocalAndCloudStores().storage)
        prefs.setSort(from: [KeyPathComparator(\OpticalWorkflowSpec.id, order: .reverse)])
        XCTAssertEqual(prefs.sortColumn, .format)
        prefs.setSort(from: [])
        XCTAssertTrue(prefs.sortAscending)
    }
}
