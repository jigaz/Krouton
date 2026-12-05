import Foundation
import Observation
import OpticalCore
import SwiftUI

// MARK: - Sortable Columns

/// The columns that can sort Settings › Format Chooser's table. The raw values are saved and
/// never change.
enum FormatChooserColumn: String, CaseIterable, Sendable {
    case show, format, year, capacity, laser, platform, status, standard

    /// The table's comparator for this column.
    func comparator(ascending: Bool) -> KeyPathComparator<OpticalWorkflowSpec> {
        let order: SortOrder = ascending ? .forward : .reverse
        switch self {
        case .show: return KeyPathComparator(\OpticalWorkflowSpec.visibilitySortKey, order: order)
        case .format: return KeyPathComparator(\OpticalWorkflowSpec.technicalName, order: order)
        case .year: return KeyPathComparator(\OpticalWorkflowSpec.launchYear, order: order)
        case .capacity: return KeyPathComparator(\OpticalWorkflowSpec.capacityGB, order: order)
        case .laser: return KeyPathComparator(\OpticalWorkflowSpec.laserType, order: order)
        case .platform: return KeyPathComparator(\OpticalWorkflowSpec.platform, order: order)
        case .status: return KeyPathComparator(\OpticalWorkflowSpec.deprecationStatus, order: order)
        case .standard: return KeyPathComparator(\OpticalWorkflowSpec.bookOrFileSystem, order: order)
        }
    }

    /// The column a comparator from the table sorts, nil for one that isn't a column of the pane.
    init?(comparator: KeyPathComparator<OpticalWorkflowSpec>) {
        let path: AnyKeyPath = comparator.keyPath
        guard let match = Self.allCases.first(where: { $0.comparator(ascending: true).keyPath as AnyKeyPath == path }) else { return nil }
        self = match
    }
}

// MARK: - Format Chooser Pane State

/// What the owner chose in Settings › Format Chooser besides which formats are shown (that is
/// `StateStore.discFormats`): the filter, the sorted column and the selected rows. Each change is
/// saved at once, so closing the window or relaunching Krouton keeps them. `load()` reads them back.
@Observable
@MainActor
final class FormatChooserPreferences {
    var filter: WorkflowFilterGroup = .all {
        didSet { if !isLoading, filter != oldValue { storage.saveFormatChooserFilter(filter) } }
    }
    var sortColumn: FormatChooserColumn = .format {
        didSet { if !isLoading, sortColumn != oldValue { saveSort() } }
    }
    var sortAscending: Bool = true {
        didSet { if !isLoading, sortAscending != oldValue { saveSort() } }
    }
    var selectedIDs: Set<String> = [] {
        didSet { if !isLoading, selectedIDs != oldValue { storage.saveFormatChooserSelection(selectedIDs) } }
    }

    @ObservationIgnored private let storage: PreferenceStorage
    @ObservationIgnored private var isLoading = false

    init(storage: PreferenceStorage = .standard) {
        self.storage = storage
    }

    /// The comparators the table sorts by.
    var sortComparators: [KeyPathComparator<OpticalWorkflowSpec>] {
        [sortColumn.comparator(ascending: sortAscending)]
    }

    /// Takes the sort the table reports after a click on a column header.
    func setSort(from comparators: [KeyPathComparator<OpticalWorkflowSpec>]) {
        guard let first = comparators.first, let column = FormatChooserColumn(comparator: first) else { return }
        sortColumn = column
        sortAscending = first.order == .forward
    }

    /// Reads the saved choices; what isn't saved takes its default. `knownIDs` are the formats
    /// the catalog has, so a selected row for a format that's gone is dropped.
    func load(knownIDs: Set<String>) {
        isLoading = true
        defer { isLoading = false }
        filter = storage.formatChooserFilter()
        let sort = storage.formatChooserSort()
        sortColumn = sort.column
        sortAscending = sort.ascending
        selectedIDs = storage.formatChooserSelection(knownIDs: knownIDs)
    }

    private func saveSort() {
        storage.saveFormatChooserSort(column: sortColumn, ascending: sortAscending)
    }
}
