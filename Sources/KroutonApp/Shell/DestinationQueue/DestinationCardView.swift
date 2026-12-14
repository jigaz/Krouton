import AudioKit
import DriveKit
import Foundation
import NetworkSpool
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Destination Card

/// One card in the destination queue (the right-hand column): where the deck goes, such as a
/// burner on this Mac, a Krouton Server, a disc image file, a rip folder or a label export.
/// The card's settings live in its `DestinationCard`; every change goes through
/// `store.updateQueueItem`, keyed by the card's `id`.
struct DestinationCardView: View {
    var store: StateStore
    var driveController: DriveController
    var spoolClient: SpoolServerClient = .shared
    let item: DestinationCard
    @Environment(\.kroutonLayout) var windowLayout
    var isRightQueueCompact: Bool { windowLayout.queue == .narrow }
    let primarySelectedDrive: OpticalDriveInfo?

    @State var activeDiscPopoverCardID: UUID? = nil

    /// Whether Erase and Eject are offered for `driveID`: the drive controller's own gate, which
    /// refuses a card with no drive, a drive that is away, and a drive a burn, a set or a rescue uses.
    func driveActionsAllowed(on driveID: String) -> Bool {
        driveController.driveActionRefusal(for: driveID) == nil
    }

    var body: some View {
        let cardID = item.id

        // Drives that other cards in the queue have claimed.
        let otherUsedDriveIDs = Set(
            store.destinationQueue
                .filter { $0.id != cardID && $0.kind == .physicalBurner && !$0.targetDriveID.isEmpty }
                .map { $0.targetDriveID }
        )

        // This card's drive comes only from the unclaimed ones, never from another card.
        let cardDrive: OpticalDriveInfo? = {
            if let exact = driveController.availableDrives.first(where: { $0.id == item.targetDriveID && !otherUsedDriveIDs.contains($0.id) }) {
                return exact
            }
            return driveController.availableDrives.first(where: { !otherUsedDriveIDs.contains($0.id) })
        }()

        let activeCardDriveID = (item.kind == .networkBurner) ? "network-spool-drive" : (cardDrive?.id ?? "")

        let scopeTel = driveController.telemetryForDrive(activeCardDriveID)
        let isFloatingOpen = scopeTel?.isFloatingWindowOpen ?? false
        let isInlineVisible = ((scopeTel?.isActive ?? false) || (scopeTel?.isManuallyPinnedInline ?? false)) && !isFloatingOpen

        return VStack(alignment: .leading, spacing: 10) {
            // Top row: the kind of card, the Phase Scope button, eject and remove.
            destinationCardTopHeaderBar

            if item.kind == .physicalBurner {
                activePoolTicketSlotBanner
                physicalBurnerDriveAndSpeedSection
                physicalBurnerBatchAndOptionsSection
            } else if item.kind == .networkBurner {
                ServerDriveSectionView(
                    store: store,
                    driveController: driveController,
                    item: item,
                    activeCardDriveID: activeCardDriveID,
                    isFloatingOpen: isFloatingOpen,
                    isInlineVisible: isInlineVisible,
                    onUpdateHost: { newHost in
                        store.updateQueueItem(cardID) { $0.hardwareOrPath = newHost }
                    },
                    onUpdateDrive: { driveID in
                        store.updateQueueItem(cardID) { $0.targetDriveID = driveID }
                    }
                )
            } else if item.kind == .discImage {
                DiscImageTargetRowView(
                    defaultVolumeTitle: store.discVolumeTitle,
                    pathText: Binding(
                        get: { item.hardwareOrPath },
                        set: { newPath in store.updateQueueItem(cardID) { $0.hardwareOrPath = newPath } }
                    )
                )
                if store.selectedCategory == .burn {
                    // A folder or a path with no file name is refused before any work; say so here.
                    if let refusal = store.discImagePathRefusal(for: item) {
                        Label {
                            Text(verbatim: refusal).font(.system(size: 10.5, weight: .medium))
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    // A deck that needs several discs: this one card saves an image of each.
                    let jobs = store.discImageJobs(for: item)
                    if jobs.count > 1 {
                        DiscImageSetSummaryView(jobs: jobs, showsExpertDetail: store.showsExpertDetail,
                                                accent: store.uiSecondaryAccent)
                    }
                }
            } else if item.kind == .audioRip || item.kind == .discPrinter || item.kind == .pdfVector {
                DestinationFolderRowView(
                    folderPath: item.kind == .audioRip ? item.ripFolderURL.path : item.labelExportFolderURL.path,
                    onChoose: { folder in store.updateQueueItem(cardID) { $0.hardwareOrPath = folder.path } }
                )
                if item.kind == .audioRip {
                    RipCodecPickerView(codec: Binding(
                        get: { item.ripCodec },
                        set: { codec in store.updateQueueItem(cardID) { $0.setRipCodec(codec) } }
                    ))
                    .fixedSize()
                    .help("The format this card rips to. Each album gets its own folder inside the one shown.")
                }
            } else {
                Text(verbatim: item.hardwareOrPath)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
            }

            // Bottom row: options on the left, this card's own action button on the right.
            HStack(spacing: 10) {
                if item.kind == .discImage {
                    Toggle(KroutonL10n.tr("Compress Image"), isOn: Binding(
                        get: { item.compressAfterCreation },
                        set: { val in store.updateQueueItem(cardID) { $0.compressAfterCreation = val } }
                    ))
                    .font(.caption)
                }

                Spacer(minLength: 4)

                // Only with two or more cards: with one, it would repeat the column's main button.
                if store.destinationQueue.count > 1 {
                    Button {
                        store.executeSingleDestination(item, driveController: driveController, primarySelectedDrive: primarySelectedDrive)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: store.cardActionSymbol(for: item.kind))
                                .font(.system(size: 10, weight: .bold))
                            if !isRightQueueCompact {
                                Text(verbatim: store.cardActionTitle(for: item.kind))
                                    .font(.system(size: 11, weight: .bold, design: .rounded))
                                    .lineLimit(1)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(store.uiSecondaryAccent)
                        .foregroundStyle(store.activeOnAccentText)
                        .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize()
                    .disabled(driveController.isBusy)
                    .help("Run only this card (\(item.kind.title))")
                }
            }

            // The small Phase Scope: shown while the drive works or when pinned with the Scope
            // button, unless it is open in its own window.
            // Expert Mode only: the progress bar under the queue is what a normal user follows.
            if store.showsExpertDetail, (item.kind == .physicalBurner || item.kind == .networkBurner),
               let scopeTel = scopeTel,
               isInlineVisible {
                MiniPhaseScopeView(telemetry: scopeTel, accent: store.uiSecondaryAccent) {
                    WindowRouter.shared.openFloatingPhaseScopeWindow(driveID: activeCardDriveID)
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(12)
        .background(store.enableSecondaryAccentUITints ? store.uiSecondaryAccent.opacity(0.11) : Color.clear)
            .background(Color.kroutonWindowSurface)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(store.uiSecondaryAccent.opacity(0.35), lineWidth: 1))
        .contextMenu {
            Button(KroutonL10n.tr("Run This Card Only")) {
                store.executeSingleDestination(item, driveController: driveController, primarySelectedDrive: primarySelectedDrive)
            }
            .disabled(driveController.isBusy)
            if item.kind == .physicalBurner || item.kind == .networkBurner {
                if store.showsExpertDetail {
                    Button(KroutonL10n.tr("Phase Scope Window")) {
                        WindowRouter.shared.openFloatingPhaseScopeWindow(driveID: activeCardDriveID)
                    }.keyboardShortcut("p", modifiers: [.command, .option])
                    Button(KroutonL10n.tr("Reset Phase Scope")) {
                        driveController.runPhaseScopeTestSweep(for: activeCardDriveID, keepPinnedAfterSweep: true)
                    }
                }
                // The drive controller asks the same gate again when clicked: the menu may have
                // been opened before a set started.
                Button(KroutonL10n.tr("Eject Disc")) {
                    driveController.ejectDrive(id: activeCardDriveID)
                }
                .keyboardShortcut("e", modifiers: .command)
                .disabled(!driveActionsAllowed(on: activeCardDriveID))
                Menu(KroutonL10n.tr("Erase Rewritable Disc")) {
                    Button(KroutonL10n.tr("Quick Erase")) {
                        driveController.eraseRewritableDisc(driveID: activeCardDriveID, fullErase: false) { _ in }
                    }
                    Button(KroutonL10n.tr("Full Erase")) {
                        driveController.eraseRewritableDisc(driveID: activeCardDriveID, fullErase: true) { _ in }
                    }
                }
                .disabled(!driveActionsAllowed(on: activeCardDriveID))
            }
            Divider()
            Button(KroutonL10n.tr("Copy Drive or Path")) {
                OSDesktopBridge.copyTextToClipboard(item.hardwareOrPath)
            }
            if store.destinationQueue.count > 1 {
                Divider()
                Button(role: .destructive) {
                    store.destinationQueue.removeAll { $0.id == cardID }
                } label: {
                    Text(KroutonL10n.tr("Remove Destination Card"))
                }
            }
        }
    }

}

// MARK: - Disc Image Card's Path Row

/// An empty document for the Save As panel, which only picks a path: the file the panel
/// creates is deleted at once, and the image is written there when the card runs.
struct DiscImagePlaceholderDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data, .diskImage] }
    init() {}
    init(configuration: ReadConfiguration) throws {}
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data())
    }
}

struct DiscImageTargetRowView: View {
    let defaultVolumeTitle: String
    @Binding var pathText: String
    var onSaveAsURLSelected: ((URL) -> Void)? = nil
    @State private var isShowingSaveExporter: Bool = false

    private var resolvedDefaultFilename: String {
        let ext = URL(fileURLWithPath: (pathText as NSString).expandingTildeInPath).pathExtension.lowercased()
        let activeExt = ["dmg", "iso", "cue"].contains(ext) ? ext : "dmg"
        let cleanBase = defaultVolumeTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Krouton_Master" : defaultVolumeTitle
        return "\(cleanBase).\(activeExt)"
    }

    var body: some View {
        HStack(spacing: 6) {
            TextField("~/Desktop/Krouton_Master.dmg", text: $pathText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 11, design: .monospaced))
            Button(KroutonL10n.tr("Save As...")) {
                isShowingSaveExporter = true
            }
            .controlSize(.small)
            .fileExporter(
                isPresented: $isShowingSaveExporter,
                document: DiscImagePlaceholderDocument(),
                contentType: .diskImage,
                defaultFilename: resolvedDefaultFilename
            ) { result in
                if case .success(let savedURL) = result {
                    try? FileManager.default.removeItem(at: savedURL)
                    pathText = savedURL.path
                    onSaveAsURLSelected?(savedURL)
                }
            }
        }
    }

}

extension DestinationCardView {
    @ViewBuilder
    func speedPickerMenu(cardID: UUID, offeredSpeeds: [BurnSpeed], activeSpeed: BurnSpeed) -> some View {
        Menu {
            ForEach(offeredSpeeds, id: \.self) { speed in
                Button { store.updateQueueItem(cardID) { $0.burnSpeed = speed } } label: {
                    HStack { if activeSpeed == speed { Image(systemName: "checkmark") }; Text(verbatim: speed.title) }
                }
            }
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "gauge.with.dots.needle.67percent").font(.system(size: 9.5)).foregroundStyle(store.uiSecondaryAccent)
                Text(verbatim: activeSpeed.shortTitle).font(.system(size: 10.5, weight: .semibold, design: .monospaced)).foregroundStyle(.primary).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Color.primary.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Write Speed")
        .accessibilityValue(activeSpeed.title)
        .help(String(format: KroutonL10n.tr("Write Speed: %@"), activeSpeed.title))
    }

    @ViewBuilder
    func simCheckboxToggle(cardID: UUID, label: String) -> some View {
        Toggle(isOn: Binding(get: { item.simulationMode }, set: { val in store.updateQueueItem(cardID) { $0.simulationMode = val } })) {
            Text(verbatim: label).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
        }
        .toggleStyle(.checkbox).controlSize(.small)
        .accessibilityLabel(KroutonL10n.tr("Simulate Burn"))
        .help("Go through the burn without writing to the disc, to test the drive and settings")
    }

    @ViewBuilder
    func verifyCheckboxToggle(cardID: UUID) -> some View {
        Toggle(isOn: Binding(get: { item.verifyAfterBurn }, set: { val in store.updateQueueItem(cardID) { $0.verifyAfterBurn = val } })) {
            Text(KroutonL10n.tr("Verify")).font(.system(size: 10.5, weight: .medium)).lineLimit(1)
        }
        .toggleStyle(.checkbox).controlSize(.small)
        .help("After the burn, read the disc back and compare it with the source")
    }

    @ViewBuilder
    func copiesStepperView() -> some View {
        Stepper(value: Binding(
            get: { max(item.copiesToBurn, store.poolTotalCopies) },
            set: { n in store.setPoolTotalCopies(n, driveController: driveController) }
        ), in: 1...99) {
            let count = max(item.copiesToBurn, store.poolTotalCopies)
            Text("\(count)×").font(.system(size: 10.5, weight: count > 1 ? .bold : .semibold, design: .monospaced)).lineLimit(1)
        }
        .controlSize(.small)
        .help("Total copies in burn pool: \(max(item.copiesToBurn, store.poolTotalCopies))")
    }
}
