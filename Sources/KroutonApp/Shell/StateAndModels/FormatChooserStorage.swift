import Foundation
import OpticalCore

// MARK: - Saved Format Chooser Choices

/// Which formats the owner turned on or off, kept as the differences from the catalog's defaults:
/// a format the catalog adds later keeps its own default, and a format left alone isn't listed.
struct FormatVisibilityOverrides: Codable, Equatable, Sendable {
    /// Formats the catalog hides that the owner chose to show.
    var shown: [String] = []
    /// Formats the catalog shows that the owner chose to hide.
    var hidden: [String] = []

    init() {}

    /// What differs between `formats` (as the owner left them) and the catalog's `defaults`.
    init(formats: [OpticalWorkflowSpec], defaults: [OpticalWorkflowSpec]) {
        let defaultByID = Dictionary(defaults.map { ($0.id, $0.showInTaskChooser) }, uniquingKeysWith: { first, _ in first })
        for format in formats {
            guard let original = defaultByID[format.id], original != format.showInTaskChooser else { continue }
            if format.showInTaskChooser { shown.append(format.id) } else { hidden.append(format.id) }
        }
        shown.sort()
        hidden.sort()
    }

    /// `defaults` with the owner's choices applied. An id the catalog no longer has is ignored.
    func applied(to defaults: [OpticalWorkflowSpec]) -> [OpticalWorkflowSpec] {
        let shownIDs = Set(shown)
        let hiddenIDs = Set(hidden)
        return defaults.map { format in
            var changed = format
            if shownIDs.contains(format.id) { changed.showInTaskChooser = true }
            else if hiddenIDs.contains(format.id) { changed.showInTaskChooser = false }
            return changed
        }
    }
}

extension PreferenceStorage {
    /// The format list with the saved choices of which formats the Format Chooser shows.
    /// Nothing saved, or something unreadable, gives `defaults` as they are.
    func formatVisibility(applyingTo defaults: [OpticalWorkflowSpec]) -> [OpticalWorkflowSpec] {
        guard let text = string(for: .formatChooserVisibility), let data = text.data(using: .utf8),
              let saved = try? JSONDecoder().decode(FormatVisibilityOverrides.self, from: data) else { return defaults }
        return saved.applied(to: defaults)
    }

    func saveFormatVisibility(_ formats: [OpticalWorkflowSpec], defaults: [OpticalWorkflowSpec]) {
        let overrides = FormatVisibilityOverrides(formats: formats, defaults: defaults)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        if let data = try? encoder.encode(overrides) { set(String(decoding: data, as: UTF8.self), for: .formatChooserVisibility) }
    }

    /// The filter chosen in the pane, `.all` when none is saved.
    func formatChooserFilter() -> WorkflowFilterGroup {
        string(for: .formatChooserFilter).flatMap(WorkflowFilterGroup.init(rawValue:)) ?? .all
    }

    func saveFormatChooserFilter(_ filter: WorkflowFilterGroup) {
        set(filter.rawValue, for: .formatChooserFilter)
    }

    /// The sorted column and direction, saved as "column:ascending" or "column:descending";
    /// the Format column, ascending, when none is saved.
    func formatChooserSort() -> (column: FormatChooserColumn, ascending: Bool) {
        let parts = (string(for: .formatChooserSort) ?? "").split(separator: ":").map(String.init)
        guard parts.count == 2, let column = FormatChooserColumn(rawValue: parts[0]),
              parts[1] == "ascending" || parts[1] == "descending" else { return (.format, true) }
        return (column, parts[1] == "ascending")
    }

    func saveFormatChooserSort(column: FormatChooserColumn, ascending: Bool) {
        set("\(column.rawValue):\(ascending ? "ascending" : "descending")", for: .formatChooserSort)
    }

    /// The rows selected in the pane's table, without any id that isn't in `knownIDs`.
    func formatChooserSelection(knownIDs: Set<String>) -> Set<String> {
        guard let text = string(for: .formatChooserSelection), let data = text.data(using: .utf8),
              let ids = try? JSONDecoder().decode([String].self, from: data) else { return [] }
        return Set(ids).intersection(knownIDs)
    }

    func saveFormatChooserSelection(_ ids: Set<String>) {
        if let data = try? JSONEncoder().encode(ids.sorted()) { set(String(decoding: data, as: UTF8.self), for: .formatChooserSelection) }
    }
}

// MARK: - Saved Choices in the App's Own Storage

extension Defaults {
    static func formatVisibility(applyingTo defaults: [OpticalWorkflowSpec]) -> [OpticalWorkflowSpec] {
        PreferenceStorage.standard.formatVisibility(applyingTo: defaults)
    }

    static func saveFormatVisibility(_ formats: [OpticalWorkflowSpec], defaults: [OpticalWorkflowSpec]) {
        PreferenceStorage.standard.saveFormatVisibility(formats, defaults: defaults)
    }
}
