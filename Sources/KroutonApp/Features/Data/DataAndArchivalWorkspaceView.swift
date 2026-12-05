import Combine
import Foundation
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - DataAndArchivalWorkspaceView

struct DataAndArchivalWorkspaceView: View {
    var store: StateStore
    let activeSpec: OpticalWorkflowSpec
    @Binding var isDropTargeted: Bool
    let onHandleFinderDrop: ([NSItemProvider]) -> Bool

    @Environment(\.undoManager) private var undoManager
    @State var showHybridLBAMapPopover: Bool = false
    @State var activeDataWorkspaceTab: Int = 0
    // The M-DISC parity slider is `store.mdiscParityPercent`, applied by `burnInputFiles()`
    // (par2 files written beside the data). The DOS 8.3 format always burns ISO 9660 Level 1.
    // The other labels say what DiscRecording writes; see `FormatID.burnSupport`.

    var body: some View {
        return VStack(alignment: .leading, spacing: 10) {
            MasteringDeckCard(store: store) {
                // The M-DISC parity row stays at every width; the bar below it picks its wide
                // or narrow form itself (the narrow form used to replace the parity row).
                dataDeckTopControlsSection
            }
            dataStagingAndLayoutSection
        }
    }

    @ViewBuilder
    var dataStagingAndLayoutSection: some View {
        let isUniversalHybrid = (activeSpec.id == "data-hybrid" || activeSpec.id == "mdisc-vault")
        let isRetro83 = (activeSpec.id == "data-retro-iso")
        Group {
            if activeDataWorkspaceTab == 1 && store.enableCustomFinderLayoutTab {
                FinderDiscStageView(
                    store: store,
                    blueprint: Bindable(store).finderLayoutBlueprint,
                    isDropTargeted: $isDropTargeted,
                    onHandleFinderDrop: onHandleFinderDrop,
                    onInspectLBA: { showHybridLBAMapPopover = true }
                )
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.kroutonControlSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10)
                                .strokeBorder(
                                    isDropTargeted ? store.activeAccent : Color.primary.opacity(0.08),
                                    style: StrokeStyle(lineWidth: isDropTargeted ? 2.5 : 1.0, dash: store.stagedFiles.isEmpty ? [6, 4] : [])
                                )
                        )

                    if store.stagedFiles.isEmpty {
                        EmptyDropZoneView(
                            store: store,
                            isDropTargeted: isDropTargeted,
                            sfSymbol: "folder.badge.plus",
                            symbolSize: 34,
                            headline: KroutonL10n.tr(store.showsExpertDetail ? "Drag & Drop Files or Folders Here to Author a New Data Disc" : "Drop Files or Folders Here"),
                            subtitle: emptyStageSubtitle(isUniversalHybrid: isUniversalHybrid)
                        )
                    } else {
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                Text(KroutonL10n.tr(store.showsExpertDetail ? "ITEM NAME & PATH" : "NAME"))
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .padding(.leading, 36)
                                Spacer()
                                if isUniversalHybrid {
                                    Text(KroutonL10n.tr(store.showsExpertDetail ? "OS VISIBILITY" : "SHOW ON"))
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 112, alignment: .center)
                                }
                                if store.showsExpertDetail {
                                    Text(KroutonL10n.tr("SECTORS"))
                                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 86, alignment: .trailing)
                                }
                                Text(KroutonL10n.tr("SIZE"))
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 72, alignment: .trailing)
                                Color.clear.frame(width: 22, height: 1)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(ZStack { Color.black.opacity(0.18); store.sidebarTintOverlay })
                            Divider()

                            let plan = store.dataDiscPlan(forFormatID: activeSpec.id)
                            let activeMedium = store.resolvedDataDiscMedium(forFormatID: activeSpec.id)
                            let repackProposal = store.dataRepackProposal(forFormatID: activeSpec.id)
                            let oversizeIDs: Set<UUID> = Set(plan.issues.compactMap { issue in
                                if case .itemExceedsDisc(let id, _, _) = issue { return id }
                                return nil
                            })
                            ScrollView {
                                LazyVStack(spacing: 0) {
                                    ForEach(plan.discs) { disc in
                                        if plan.discs.count > 1 || !oversizeIDs.isEmpty {
                                            DataDiscHeaderBannerView(
                                                store: store,
                                                disc: disc,
                                                totalDiscs: plan.discs.count,
                                                medium: activeMedium,
                                                hasOversizeItem: disc.items.contains { oversizeIDs.contains($0.id) },
                                                showRepackAction: plan.discs.count > 1 && store.allowsDataSpanRepack(forFormatID: activeSpec.id),
                                                repackTargetDiscCount: repackProposal?.discCount,
                                                onRepack: { store.repackDataSpan(forFormatID: activeSpec.id, undoManager: undoManager) }
                                            )
                                        }
                                        ForEach(disc.items) { entry in
                                            stagedFileTableRow(entry: entry, isUniversalHybrid: isUniversalHybrid, isRetro83: isRetro83)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                    onHandleFinderDrop(providers)
                }
                .contextMenu {
                    // The audio list stays as it is; its files are added here as ordinary files.
                    Button("Add Tracks from Audio CD") {
                        store.addAudioTracksToDataDeck()
                    }
                    .disabled(store.audioController.project.tracks.isEmpty)
                }
            }
        }
    }

    /// The empty stage's second line: the file systems in Expert Mode, otherwise only the
    /// Mac / PC switches on a hybrid disc.
    func emptyStageSubtitle(isUniversalHybrid: Bool) -> String {
        if store.showsExpertDetail {
            return isUniversalHybrid
                ? KroutonL10n.tr("One set of files appears in HFS+ (Mac), Joliet and UDF (Windows, Linux) at once. Toggle [Mac] / [PC] to hide platform-specific installers.") : KroutonL10n.tr("Add files and directories from Finder to build the optical volume directory tree.")
        }
        return isUniversalHybrid ? KroutonL10n.tr("The same files open on Macs and Windows PCs. Use Mac and PC on a file to show it on only one.") : ""
    }

    @ViewBuilder
    func stagedFileTableRow(entry: StagedFileEntry, isUniversalHybrid: Bool, isRetro83: Bool) -> some View {
                                        HStack(spacing: 12) {
                                            Image(systemName: entry.isDirectory ? "folder.fill" : "doc.fill")
                                                .foregroundStyle(entry.isDirectory ? store.resolvedFolderIconColor : store.activeAccent)
                                                .font(.system(size: 15))
                                                .frame(width: 24)

                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(verbatim: isRetro83 ? entry.iso9660Level1Name : entry.name)
                                                    .font(.system(size: 12, weight: .semibold, design: isRetro83 ? .monospaced : .default))
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                                Group {
                                                    if store.showsExpertDetail {
                                                        Text("\(entry.url.path) • Perms: \(entry.posixPermissions) • \(entry.isDirectory ? "\(entry.itemCount) items inside" : "Single file")")
                                                    } else {
                                                        Text(verbatim: entry.url.path)
                                                    }
                                                }
                                                .font(.system(size: 10))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            }

                                            Spacer()

                                            if isUniversalHybrid {
                                                HStack(spacing: 5) {
                                                    Button {
                                                        store.toggleMacVisibility(id: entry.id)
                                                    } label: {
                                                        HStack(spacing: 3) {
                                                            Image(systemName: "apple.logo")
                                                                .font(.system(size: 9))
                                                            Text(KroutonL10n.tr("Mac"))
                                                                .font(.system(size: 9, weight: .bold))
                                                        }
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 3)
                                                        .background(entry.showOnMac ? store.activeAccent.opacity(0.22) : Color.secondary.opacity(0.10))
                                                        .foregroundStyle(entry.showOnMac ? store.activeAccent : .secondary.opacity(0.55))
                                                        .clipShape(Capsule())
                                                        .overlay(Capsule().stroke(entry.showOnMac ? store.activeAccent.opacity(0.5) : Color.clear, lineWidth: 1))
                                                    }
                                                    .buttonStyle(.plain)
                                                    .help(entry.showOnMac ? "Visible on macOS Finder (HFS+ Tree) — Click to hide from Mac" : "Hidden on macOS Finder — Click to show on Mac")

                                                    Button {
                                                        store.togglePCVisibility(id: entry.id)
                                                    } label: {
                                                        HStack(spacing: 3) {
                                                            Image(systemName: "pc")
                                                                .font(.system(size: 9))
                                                            Text(KroutonL10n.tr("PC"))
                                                                .font(.system(size: 9, weight: .bold))
                                                        }
                                                        .padding(.horizontal, 7)
                                                        .padding(.vertical, 3)
                                                        .background(entry.showOnPC ? Color.cyan.opacity(0.20) : Color.secondary.opacity(0.10))
                                                        .foregroundStyle(entry.showOnPC ? Color.cyan : .secondary.opacity(0.55))
                                                        .clipShape(Capsule())
                                                        .overlay(Capsule().stroke(entry.showOnPC ? Color.cyan.opacity(0.5) : Color.clear, lineWidth: 1))
                                                    }
                                                    .buttonStyle(.plain)
                                                    .help(entry.showOnPC ? "Visible on Windows Explorer (ISO9660 / Joliet / UDF Tree) — Click to hide from PC" : "Hidden on Windows PC — Click to show on PC")
                                                }
                                                .frame(width: 112, alignment: .center)
                                            }

                                            if store.showsExpertDetail {
                                                Text("\(entry.dataSectorCount) LBA")
                                                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                                                    .foregroundStyle(store.activeAccent)
                                                    .frame(width: 86, alignment: .trailing)
                                            }

                                            Text(verbatim: ByteCountFormatter.string(fromByteCount: entry.byteSize, countStyle: .file))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 72, alignment: .trailing)

                                            Button {
                                                store.removeStagedFile(id: entry.id)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel(KroutonL10n.tr("Remove Item"))
                                            .help(KroutonL10n.tr("Remove Item"))
                                            .frame(width: 18, alignment: .center)
                                        }
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 8)
                                        .contextMenu {
                                            if (store.stagedFiles.firstIndex(where: { $0.id == entry.id }) ?? 0) > 0 {
                                                Button(entry.startsNewDisc ? KroutonL10n.tr("Merge Back With Previous Disc") : KroutonL10n.tr("Start New Disc Here (Disc Break)")) {
                                                    store.toggleDataManualDiscBreak(before: entry.id)
                                                }
                                                Divider()
                                            }
                                            Button(KroutonL10n.tr("Reveal in Finder")) { OSDesktopBridge.revealURLsInFinder([entry.url]) }
                                            if store.showsExpertDetail {
                                                Button(KroutonL10n.tr("Inspect Hybrid ISO/UDF LBA Layout")) { showHybridLBAMapPopover = true }.keyboardShortcut("l", modifiers: [.command, .control])
                                            }
                                            if isUniversalHybrid, store.showsExpertDetail {
                                                Button(KroutonL10n.tr(entry.showOnMac ? "Hide from macOS (HFS+)" : "Show on macOS (HFS+)")) { store.toggleMacVisibility(id: entry.id) }
                                                Button(KroutonL10n.tr(entry.showOnPC ? "Hide from Windows (Joliet/UDF)" : "Show on Windows (Joliet/UDF)")) { store.togglePCVisibility(id: entry.id) }
                                            } else if isUniversalHybrid {
                                                Button(KroutonL10n.tr(entry.showOnMac ? "Hide on Macs" : "Show on Macs")) { store.toggleMacVisibility(id: entry.id) }
                                                Button(KroutonL10n.tr(entry.showOnPC ? "Hide on Windows" : "Show on Windows")) { store.togglePCVisibility(id: entry.id) }
                                            }
                                            if store.showsExpertDetail {
                                                Button(KroutonL10n.tr("Copy File Path & Sector Count")) {
                                                    OSDesktopBridge.copyTextToClipboard("\(entry.url.path) • \(entry.dataSectorCount) LBA (\(entry.byteSize) B)")
                                                }
                                            } else {
                                                Button(KroutonL10n.tr("Copy File Path")) { OSDesktopBridge.copyTextToClipboard(entry.url.path) }
                                            }
                                            Divider()
                                            Button(role: .destructive) { store.removeStagedFile(id: entry.id) } label: { Text(KroutonL10n.tr("Remove from Stage")) }.keyboardShortcut(.delete, modifiers: .command)
                                        }
                                        Divider()
    }
}
