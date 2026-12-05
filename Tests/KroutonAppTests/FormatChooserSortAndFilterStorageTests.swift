import Foundation
import OpticalCore
import SwiftUI
import XCTest
@testable import KroutonApp

/// The pane's filter, sort and selection, as saved.
final class FormatChooserSortAndFilterStorageTests: XCTestCase {
    func testFilterRoundTripsAndDefaultsToAll() {
        let s = LocalAndCloudStores()
        XCTAssertEqual(s.storage.formatChooserFilter(), .all)
        for group in WorkflowFilterGroup.allCases {
            s.storage.saveFormatChooserFilter(group)
            XCTAssertEqual(s.storage.formatChooserFilter(), group)
        }
        s.local.values[DefaultsKey.formatChooserFilter.rawValue] = "Gone"
        XCTAssertEqual(s.storage.formatChooserFilter(), .all)
    }

    func testEveryColumnAndDirectionRoundTrips() {
        let s = LocalAndCloudStores()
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
        let s = LocalAndCloudStores()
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
        let s = LocalAndCloudStores()
        XCTAssertEqual(s.storage.formatChooserSelection(knownIDs: Set(formatCatalog.map(\.id))), [])
        s.storage.saveFormatChooserSelection([shownByDefaultFormat, hiddenByDefaultFormat, "retired-format"])
        XCTAssertEqual(s.storage.formatChooserSelection(knownIDs: Set(formatCatalog.map(\.id))), [shownByDefaultFormat, hiddenByDefaultFormat])
        s.local.values[DefaultsKey.formatChooserSelection.rawValue] = "not json"
        XCTAssertEqual(s.storage.formatChooserSelection(knownIDs: Set(formatCatalog.map(\.id))), [])
    }
}
