import NetworkSpool
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Settings › Format Chooser

extension SettingsWindowView {
    var filteredAndSortedFormats: [OpticalWorkflowSpec] {
        let q = trimmedSearchQuery.lowercased()
        let filtered = store.discFormats.filter { fmt in
            let groupMatch: Bool = {
                switch store.formatChooser.filter {
                case .all: return true
                case .enabled: return fmt.showInTaskChooser
                default: return fmt.filterGroup == store.formatChooser.filter
                }
            }()
            guard groupMatch else { return false }
            guard !q.isEmpty else { return true }
            let hay = "\(fmt.technicalName) \(fmt.colloquialName) \(fmt.platform) \(fmt.bookOrFileSystem) \(fmt.laserType)".lowercased()
            return q.split(separator: " ").allSatisfy { hay.contains($0) }
        }
        return filtered.sorted(using: store.formatChooser.sortComparators)
    }

    /// The table's selected rows, saved as they change.
    private var formatSelection: Binding<Set<OpticalWorkflowSpec.ID>> {
        Bindable(store.formatChooser).selectedIDs
    }

    /// The table's sort, saved as it changes.
    private var formatSortOrder: Binding<[KeyPathComparator<OpticalWorkflowSpec>]> {
        Binding(
            get: { store.formatChooser.sortComparators },
            set: { store.formatChooser.setSort(from: $0) }
        )
    }

    var formatChooserPane: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsRow {
                VStack(alignment: .leading, spacing: 2) {
                    Text(KroutonL10n.tr("Format Chooser"))
                        .font(.title2.bold())
                    Text(KroutonL10n.tr("Click any column header to sort, drag column dividers to resize width, or drag headers to rearrange columns (just like Finder List View)."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: 420, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } control: {
                HStack(spacing: 8) {
                    pillToggleButton(title: "Enable Current", sfSymbol: "checkmark.circle.badge.plus", isSelected: false) {
                        store.enableCurrentTaskChooserFormat()
                    }
                    pillToggleButton(title: "Enable All", sfSymbol: "checkmark.circle", isSelected: false) {
                        store.enableAllChooserFormats()
                    }
                }
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(WorkflowFilterGroup.allCases) { group in
                        pillToggleButton(
                            verbatim: group.title,
                            sfSymbol: "line.3.horizontal.decrease.circle",
                            isSelected: store.formatChooser.filter == group
                        ) {
                            store.formatChooser.filter = group
                        }
                    }
                }
            }

            Table(of: OpticalWorkflowSpec.self, selection: formatSelection, sortOrder: formatSortOrder, columnCustomization: $columnCustomization) {
                TableColumn(KroutonL10n.tr("Show"), value: \.visibilitySortKey) { fmt in
                    Toggle("", isOn: Binding(
                        get: { fmt.showInTaskChooser },
                        set: { _ in store.toggleFormatVisibility(id: fmt.id) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                }
                .width(min: 46, ideal: 54, max: 64)
                .customizationID("col-show")

                TableColumn(KroutonL10n.tr("Format"), value: \.technicalName) { fmt in
                    HStack(spacing: 8) {
                        Image(systemName: fmt.sfSymbol)
                            .foregroundStyle(store.activeAccent)
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: fmt.technicalName)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.primary)
                            Text(verbatim: fmt.colloquialName)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .width(min: 200, ideal: 265, max: 420)
                .customizationID("col-format")

                TableColumn(KroutonL10n.tr("Year"), value: \.launchYear) { fmt in
                    Text(verbatim: fmt.launchYear)
                        .font(.system(size: 11, design: .monospaced))
                }
                .width(min: 50, ideal: 58, max: 80)
                .customizationID("col-year")

                TableColumn(KroutonL10n.tr("Capacity"), value: \.capacityGB) { fmt in
                    Text(verbatim: fmt.capacity)
                        .font(.system(size: 11, design: .monospaced))
                }
                .width(min: 95, ideal: 115, max: 160)
                .customizationID("col-capacity")

                TableColumn(KroutonL10n.tr("Laser"), value: \.laserType) { fmt in
                    Text(verbatim: fmt.laserType)
                        .font(.system(size: 11, design: .monospaced))
                }
                .width(min: 80, ideal: 95, max: 140)
                .customizationID("col-laser")

                TableColumn(KroutonL10n.tr("Platform / Plays On"), value: \.platform) { fmt in
                    Text(verbatim: fmt.platform)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .width(min: 140, ideal: 185, max: 300)
                .customizationID("col-platform")

                TableColumn(KroutonL10n.tr("Status"), value: \.deprecationStatus) { fmt in
                    Text(verbatim: Self.formatStatusTitle(fmt.deprecationStatus))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(fmt.deprecationStatus == "Current" ? .green : .secondary)
                }
                .width(min: 85, ideal: 105, max: 150)
                .customizationID("col-status")

                TableColumn(KroutonL10n.tr("Standard / Mode"), value: \.bookOrFileSystem) { fmt in
                    Text("\(fmt.sourceSupport) • \(fmt.bookOrFileSystem)")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                .width(min: 170, ideal: 230, max: 380)
                .customizationID("col-standard")
            } rows: {
                ForEach(filteredAndSortedFormats) { fmt in
                    TableRow(fmt)
                }
            }
            .tableStyle(.inset(alternatesRowBackgrounds: true))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(store.enableSecondaryAccentUITints ? store.activeSecondaryAccent.opacity(0.30) : Color.primary.opacity(0.08), lineWidth: 1))
        }
    }
}

// MARK: - Filter Names

extension WorkflowFilterGroup {
    /// The filter's name as the Format Chooser pane shows it.
    var title: String {
        switch self {
        case .all: return KroutonL10n.tr("All Formats")
        case .enabled: return KroutonL10n.tr("Enabled Only")
        case .audio: return KroutonL10n.tr("Audio")
        case .video: return KroutonL10n.tr("Video & BD")
        case .data: return KroutonL10n.tr("Data & Archival")
        case .console: return KroutonL10n.tr("Console ROMs")
        case .legacy: return KroutonL10n.tr("Obsolete / Niche")
        }
    }
}

// MARK: - Format Status Names

extension SettingsWindowView {
    /// A format's status as shown: "Current", "Archival", or the year it faded and why, such
    /// as "2008 (Legacy)". The format catalog's own text is kept for anything not listed here.
    static func formatStatusTitle(_ status: String) -> String {
        let words: [String: String] = [
            "Current": KroutonL10n.tr("Current"),
            "Archival": KroutonL10n.tr("Archival"),
            "Vintage": KroutonL10n.tr("Vintage"),
            "Obsolete": KroutonL10n.tr("Obsolete"),
            "Niche": KroutonL10n.tr("Niche"),
            "Legacy": KroutonL10n.tr("Legacy"),
            "Audiophile": KroutonL10n.tr("Audiophile"),
            "Pro Broadcast": KroutonL10n.tr("Pro Broadcast")
        ]
        if let word = words[status] { return word }
        guard let open = status.firstIndex(of: "("), status.hasSuffix(")") else { return status }
        let year = status[..<open].trimmingCharacters(in: .whitespaces)
        let reason = String(status[status.index(after: open)..<status.index(before: status.endIndex)])
        guard let word = words[reason] else { return status }
        return "\(year) (\(word))"
    }
}
