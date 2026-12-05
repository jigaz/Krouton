import DriveKit
import Foundation
import OpticalCore
import SwiftUI

// MARK: - Format Chooser Sidebar

/// The left-hand column: every task Krouton offers, grouped as Burn, Disc Image Depot, Copy
/// and Label. Choosing a row sets the store's `selectedCategory` and `selectedTaskID`, which
/// pick the workspace in the middle and the default destination cards on the right.
struct FormatChooserColumnView: View {
    var store: StateStore
    var driveController: DriveController
    @Environment(\.kroutonLayout) var windowLayout
    var isLeftSidebarUltraSkinny: Bool { windowLayout.sidebar == .narrow }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Label(isLeftSidebarUltraSkinny ? KroutonL10n.tr("FORMATS") : KroutonL10n.tr("FORMAT CHOOSER"), systemImage: "list.bullet.rectangle")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(store.enableSecondaryAccentUITints ? store.activeSecondaryAccent : Color.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    WindowRouter.shared.openSettingsWindow(store: store, pane: .formatChooser)
                } label: {
                    Image(systemName: "slider.horizontal.3").foregroundStyle(store.uiSecondaryAccent)
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .help("Choose which formats are listed (Settings › Format Chooser)")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(KroutonL10n.tr("BURN"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(store.enableSecondaryAccentUITints ? store.activeSecondaryAccent.opacity(0.90) : Color.secondary)
                            .padding(.horizontal, 10)

                        ForEach(store.discFormats.filter { $0.showInTaskChooser }) { fmt in
                            taskRowButton(
                                id: fmt.id,
                                category: .burn,
                                title: fmt.technicalName,
                                shortTitle: fmt.exactShortDisplayName,
                                colloquial: fmt.colloquialName,
                                badge: fmt.sourceSupport,
                                sfSymbol: fmt.sfSymbol
                            )
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(KroutonL10n.tr("DISC IMAGE DEPOT"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(store.enableSecondaryAccentUITints ? store.activeSecondaryAccent.opacity(0.90) : Color.secondary)
                            .padding(.horizontal, 10)

                        taskRowButton(
                            id: "depot-all",
                            category: .depot,
                            title: KroutonL10n.tr("Everything in the Depot"),
                            shortTitle: KroutonL10n.tr("Everything"),
                            colloquial: KroutonL10n.tr("Disc images from depot.krouton.app"),
                            sfSymbol: "square.grid.2x2.fill"
                        )
                        taskRowButton(
                            id: "depot-shelf",
                            category: .depot,
                            title: KroutonL10n.tr("The Shelf, 1998–2010"),
                            shortTitle: KroutonL10n.tr("The Shelf"),
                            colloquial: KroutonL10n.tr("Warty, Knoppix, DSL, FreeDOS, Haiku"),
                            sfSymbol: "opticaldisc.fill"
                        )
                        taskRowButton(
                            id: "depot-odd",
                            category: .depot,
                            title: KroutonL10n.tr("Strange and Wonderful"),
                            shortTitle: KroutonL10n.tr("Strange"),
                            colloquial: KroutonL10n.tr("Puppy multisession, KolibriOS, Tiny Core"),
                            sfSymbol: "sparkles"
                        )
                        taskRowButton(
                            id: "depot-rescue",
                            category: .depot,
                            title: KroutonL10n.tr("Fix-It Discs"),
                            shortTitle: KroutonL10n.tr("Fix-It"),
                            colloquial: KroutonL10n.tr("SystemRescue, GParted, Memtest86+, ShredOS"),
                            sfSymbol: "cross.case.fill"
                        )
                        taskRowButton(
                            id: "depot-homebrew",
                            category: .depot,
                            title: KroutonL10n.tr("Console Homebrew"),
                            shortTitle: KroutonL10n.tr("Homebrew"),
                            colloquial: KroutonL10n.tr("Swiss, Unirom, DreamShell, CleanRip"),
                            sfSymbol: "gamecontroller.fill"
                        )
                    }

                    Divider().padding(.vertical, 2)

                    VStack(alignment: .leading, spacing: 4) {
                        Text(KroutonL10n.tr("COPY"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(store.enableSecondaryAccentUITints ? store.activeSecondaryAccent.opacity(0.90) : Color.secondary)
                            .padding(.horizontal, 10)

                        taskRowButton(
                            id: "copy-duplicate",
                            category: .copy,
                            title: KroutonL10n.tr("Duplicate Disc"),
                            shortTitle: KroutonL10n.tr("Duplicate"),
                            colloquial: KroutonL10n.tr("1:1 copy, or a DVD-9 shrunk to fit a DVD-5"),
                            badge: "1:1 / Fit",
                            sfSymbol: "doc.on.doc.fill"
                        )
                        taskRowButton(
                            id: "copy-rip-audio",
                            category: .copy,
                            title: KroutonL10n.tr("Rip Audio CD"),
                            shortTitle: KroutonL10n.tr("Rip Audio"),
                            colloquial: KroutonL10n.tr("FLAC, ALAC, WAV or AIFF, checked with AccurateRip"),
                            badge: "Extract",
                            sfSymbol: "waveform.badge.plus"
                        )
                        taskRowButton(
                            id: "copy-rip-video",
                            category: .copy,
                            title: KroutonL10n.tr("Extract Video Disc"),
                            shortTitle: KroutonL10n.tr("Rip Video"),
                            colloquial: KroutonL10n.tr("Titles to MKV or MPEG, without re-encoding"),
                            badge: "MKV",
                            sfSymbol: "film.stack"
                        )
                        taskRowButton(
                            id: "copy-rescue",
                            category: .copy,
                            title: KroutonL10n.tr("Rescue a Damaged Disc"),
                            shortTitle: KroutonL10n.tr("Rescue"),
                            colloquial: KroutonL10n.tr("Copy what reads, retry the rest"),
                            badge: "ddrescue",
                            sfSymbol: "lifepreserver.fill"
                        )
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text(KroutonL10n.tr("LABEL"))
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 10)

                        taskRowButton(
                            id: "label-auto",
                            category: .label,
                            title: KroutonL10n.tr("Automatic Disc Label"),
                            shortTitle: KroutonL10n.tr("Auto Label"),
                            colloquial: KroutonL10n.tr("Title and artist filled in for you"),
                            badge: "120mm",
                            sfSymbol: "wand.and.stars"
                        )
                        taskRowButton(
                            id: "label-manual",
                            category: .label,
                            title: KroutonL10n.tr("Manual Disc Label"),
                            shortTitle: KroutonL10n.tr("Manual Label"),
                            colloquial: KroutonL10n.tr("Design the label yourself"),
                            badge: "Custom",
                            sfSymbol: "printer.dotmatrix.fill"
                        )
                    }
                }
                .padding(10)
            }
        }
        .background(store.enableSecondaryAccentUITints ? store.activeAccent.opacity(0.11) : Color.clear)
        .background(Color.kroutonControlSurface)
    }

    // MARK: - Task Rows

    /// One row of the chooser. `title`, `shortTitle` and `colloquial` are shown as given, so
    /// callers pass interface text through `KroutonL10n.tr`; a burn format's catalog names are
    /// passed as they are.

    func taskRowButton(id: String, category: SidebarGroup, title: String,
        shortTitle: String? = nil, colloquial: String, badge: String = "", sfSymbol: String) -> some View {
        let isSelected = (store.selectedTaskID == id)
        return Button {
            select(taskID: id, in: category)
        } label: {
            HStack(spacing: 9) {
                let rowColor = store.effectiveColorForTask(id: id, category: category)
                StyledIconBadge(
                    sfSymbol: sfSymbol,
                    tintColor: rowColor,
                    style: store.iconWidgetStyle,
                    isSelectedRow: isSelected,
                    onAccentText: store.activeOnAccentText,
                    size: store.sidebarIconSize.iconFontSize + 11,
                    symbolSize: store.sidebarIconSize.iconFontSize - 1
                )

                VStack(alignment: .leading, spacing: 1) {
                    ViewThatFits(in: .horizontal) {
                        Text(verbatim: title)
                            .font(.system(size: store.sidebarIconSize.titleFontSize, weight: .semibold))
                            .foregroundStyle(isSelected ? store.activeOnAccentText : .primary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                        Text(verbatim: shortTitle ?? title)
                            .font(.system(size: store.sidebarIconSize.titleFontSize, weight: .semibold))
                            .foregroundStyle(isSelected ? store.activeOnAccentText : .primary)
                            .lineLimit(1)
                    }
                    if !isLeftSidebarUltraSkinny {
                        Text(verbatim: colloquial)
                            .font(.system(size: max(9.5, store.sidebarIconSize.titleFontSize - 2.0)))
                            .foregroundStyle(isSelected ? store.activeOnAccentText.opacity(0.82) : .secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, store.sidebarIconSize.rowVerticalPadding)
            .background(
                RoundedRectangle(cornerRadius: 7)
                    .fill(isSelected ? store.activeAccent : Color.clear)
            )
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(store.a11yIncreaseContrast && isSelected ? Color.primary : Color.clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(colloquial)")
        .contextMenu {
            Button(String(format: KroutonL10n.tr("Open %@ Workspace"), title)) {
                select(taskID: id, in: category)
            }
            Button(KroutonL10n.tr("Add Destination Card")) {
                store.appendContextAwareDestination(driveController: driveController)
            }.keyboardShortcut("d", modifiers: [.command, .shift])
            Button(KroutonL10n.tr("Copy Format Specification")) {
                OSDesktopBridge.copyTextToClipboard("\(title) — \(colloquial) \(badge)")
            }
            if category == .burn {
                Divider()
                Button(KroutonL10n.tr("Hide Format from Sidebar")) {
                    store.toggleFormatVisibility(id: id)
                }
            }
        }
    }

    /// Opens a task's workspace: what a row tap and its "Open … Workspace" menu item both do.
    /// Keeps the old task's destinations, clears a stale drop notice and drops staged files the
    /// new task can't use.
    private func select(taskID id: String, in category: SidebarGroup) {
        store.snapshotCurrentDestinationQueue()
        store.selectedCategory = category
        store.selectedTaskID = id
        store.rejectedDropNotice = nil
        store.purgeIncompatibleStagedFilesForCurrentTask()
        store.syncDefaultDestinationForCategory(category, taskID: id, driveController: driveController)
    }
}
