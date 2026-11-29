import DriveKit
import SwiftUI

// MARK: - Live Progress in the Menu Bar

/// The menu bar item's label: a disc and the progress of what's running.
struct MenuBarStatusLabel: View {
    var store: StateStore
    var driveController: DriveController

    var body: some View {
        let items = LiveStatus.items(store: store, driveController: driveController)
        let text = LiveStatus.labelText(items)
        HStack(spacing: 3) {
            Image(systemName: items.isEmpty ? "opticaldisc" : "opticaldisc.fill")
            if !text.isEmpty { Text(verbatim: text).monospacedDigit() }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(items.isEmpty ? KroutonL10n.tr("Krouton") : String(format: KroutonL10n.tr("Krouton: %@"), items.map(\.title).joined(separator: ", ")))
    }
}

/// What opens from the menu bar item: each task with its progress, and a way back to the window.
struct MenuBarStatusView: View {
    var store: StateStore
    var driveController: DriveController
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let items = LiveStatus.items(store: store, driveController: driveController)
        VStack(alignment: .leading, spacing: 12) {
            if items.isEmpty {
                Label(KroutonL10n.tr("Nothing is running"), systemImage: "checkmark.circle")
                    .foregroundStyle(.secondary)
            }
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Label(verbatim: item.title, systemImage: item.symbol)
                        .font(.headline)
                        .lineLimit(1)
                    if let fraction = item.fraction {
                        ProgressView(value: fraction)
                            .accessibilityValue(Text(verbatim: "\(Int((fraction * 100).rounded()))%"))
                    } else {
                        ProgressView().progressViewStyle(.linear)
                    }
                    if !item.detail.isEmpty {
                        Text(verbatim: item.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .contextMenu {
                    Button(KroutonL10n.tr("Open Krouton")) { openMain() }
                }
            }
            Divider()
            HStack {
                Button(KroutonL10n.tr("Open Krouton")) { openMain() }
                Spacer()
                Button(KroutonL10n.tr("Menu Bar Settings…")) {
                    store.selectedSettingsPane = .notifications
                    openWindow(id: "settings")
                    OSDesktopBridge.bringKroutonForward()
                }
            }
            .buttonStyle(.borderless)
        }
        .padding(14)
        .frame(width: 300)
    }

    private func openMain() {
        openWindow(id: "main")
        OSDesktopBridge.bringKroutonForward()
    }
}
