import Foundation
import OpticalCore
import SwiftUI

// MARK: - Destination Card Physical Burner Drive, Speed & Batch Sections

extension DestinationCardView {
    /// Simulate is an Expert Mode control, but a card left simulating shows it anyway, so a
    /// burn never quietly writes nothing.
    var showsSimulate: Bool { store.showsExpertDetail || item.simulationMode }

    @ViewBuilder
    var physicalBurnerDriveAndSpeedSection: some View {
        let cardID = item.id

        // Drives claimed by OTHER destination cards in the queue
        let otherUsedDriveIDs = Set(
            store.destinationQueue
                .filter { $0.id != cardID && $0.kind == .physicalBurner && !$0.targetDriveID.isEmpty }
                .map { $0.targetDriveID }
        )

        // Resolve THIS card's drive strictly from unclaimed drives (never steal a drive in otherUsedDriveIDs!)
        let cardDrive: OpticalDriveInfo? = {
            if let exact = driveController.availableDrives.first(where: { $0.id == item.targetDriveID && !otherUsedDriveIDs.contains($0.id) }) {
                return exact
            }
            return driveController.availableDrives.first(where: { !otherUsedDriveIDs.contains($0.id) })
        }()

        let activeCardDriveID = (item.kind == .networkBurner) ? "network-spool-drive" : (cardDrive?.id ?? "")
        // The speeds the card's drive offers for the disc in it. The card shows the speed it will
        // burn at: a chosen speed the drive doesn't offer now reads as the maximum, here and in
        // the burn (`runPhysicalBurn`).
        let driveSpeedLabels = cardDrive?.availableWriteSpeeds ?? []
        let offeredSpeeds = BurnSpeed.offered(byDriveLabels: driveSpeedLabels)
        let activeSpeed = item.burnSpeed.offered(byDriveLabels: driveSpeedLabels)

        VStack(alignment: .leading, spacing: 10) {
                if driveController.availableDrives.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text(KroutonL10n.tr("No Optical Drive Connected")).font(.system(size: 11, weight: .semibold))
                        }
                        if store.showsExpertDetail {
                            Text("Switch this card to a Disc Image File or a Krouton Server.")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    Menu {
                        ForEach(driveController.availableDrives) { d in
                            let isTakenByOther = otherUsedDriveIDs.contains(d.id)
                            Button {
                                guard !isTakenByOther else { return }
                                store.updateQueueItem(cardID) { qItem in
                                    qItem.targetDriveID = d.id
                                    qItem.hardwareOrPath = d.displayName
                                    driveController.selectedDrive = d
                                }
                            } label: {
                                HStack {
                                    if d.id == activeCardDriveID { Image(systemName: "checkmark") }
                                    Text(verbatim: isTakenByOther ? String(format: KroutonL10n.tr("%@ — In Use"), d.displayName) : d.displayName)
                                }
                            }
                            .disabled(isTakenByOther)
                        }
                    } label: {
                        HStack(spacing: 6) {
                            Text(verbatim: cardDrive?.displayName ?? KroutonL10n.tr("Select Optical Burner"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.up.chevron.down")
                                .font(.system(size: 9.5, weight: .bold))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(store.enableSecondaryAccentUITints ? store.uiSecondaryAccent.opacity(0.11) : Color.clear)
                        .background(Color.kroutonControlSurface)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.plain)

                    if let activeDrive = cardDrive {
                        HStack(spacing: 6) {
                            Button {
                                activeDiscPopoverCardID = (activeDiscPopoverCardID == cardID) ? nil : cardID
                            } label: {
                                HStack(spacing: 4) {
                                    Circle()
                                        .fill(activeDrive.isMediaPresent ? store.uiSecondaryAccent : Color.secondary)
                                        .frame(width: 6, height: 6)
                                    Text(verbatim: activeDrive.statusBadgeText)
                                        .font(.system(size: 10, weight: .semibold))
                                        .lineLimit(1)
                                    Image(systemName: "info.circle")
                                        .font(.system(size: 9))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background((activeDrive.isMediaPresent ? store.uiSecondaryAccent : Color.secondary).opacity(0.15))
                                .foregroundStyle(activeDrive.isMediaPresent ? store.uiSecondaryAccent : .secondary)
                                .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .popover(isPresented: Binding(
                                get: { activeDiscPopoverCardID == cardID },
                                set: { if !$0 { activeDiscPopoverCardID = nil } }
                            ), arrowEdge: .leading) {
                                DiscMediaPopover(drive: activeDrive, accent: store.uiSecondaryAccent)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }

                // Adaptive Single-Row / Two-Row: Speed ('Max') + Sim + Verify + Copies ('1x')

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        speedPickerMenu(cardID: cardID, offeredSpeeds: offeredSpeeds, activeSpeed: activeSpeed).fixedSize()
                        Spacer(minLength: 2)
                        if showsSimulate {
                            simCheckboxToggle(cardID: cardID, label: isRightQueueCompact ? KroutonL10n.tr("Sim") : KroutonL10n.tr("Simulate")).fixedSize()
                            Spacer(minLength: 2)
                        }
                        verifyCheckboxToggle(cardID: cardID).fixedSize()
                        Spacer(minLength: 2)
                        copiesStepperView().fixedSize()
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 6) {
                            speedPickerMenu(cardID: cardID, offeredSpeeds: offeredSpeeds, activeSpeed: activeSpeed)
                            Spacer(minLength: 4)
                            copiesStepperView()
                        }
                        HStack(spacing: 10) {
                            if showsSimulate { simCheckboxToggle(cardID: cardID, label: KroutonL10n.tr("Sim")) }
                            verifyCheckboxToggle(cardID: cardID)
                            Spacer(minLength: 0)
                        }
                    }
                }

                }
        }

    @ViewBuilder
    var physicalBurnerBatchAndOptionsSection: some View {
        let cardID = item.id

        // Drives claimed by OTHER destination cards in the queue
        let otherUsedDriveIDs = Set(
            store.destinationQueue
                .filter { $0.id != cardID && $0.kind == .physicalBurner && !$0.targetDriveID.isEmpty }
                .map { $0.targetDriveID }
        )

        // Resolve THIS card's drive strictly from unclaimed drives (never steal a drive in otherUsedDriveIDs!)
        let cardDrive: OpticalDriveInfo? = {
            if let exact = driveController.availableDrives.first(where: { $0.id == item.targetDriveID && !otherUsedDriveIDs.contains($0.id) }) {
                return exact
            }
            return driveController.availableDrives.first(where: { !otherUsedDriveIDs.contains($0.id) })
        }()

        let activeCardDriveID = (item.kind == .networkBurner) ? "network-spool-drive" : (cardDrive?.id ?? "")

        VStack(alignment: .leading, spacing: 10) {
            if !driveController.availableDrives.isEmpty {
                if item.copiesToBurn > 1 && store.autoLoadNextDiscBatchMode {
                    HStack(spacing: 6) {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                                .font(.system(size: 9))
                            Text("Auto-Load (\(store.autoLoadCountdownSeconds)s)")
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                        }
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(store.uiSecondaryAccent.opacity(0.18))
                        .foregroundStyle(store.uiSecondaryAccent)
                        .clipShape(Capsule())
                        Spacer(minLength: 0)
                    }
                }

                // Live Hands-Free Auto-Load Next Disc Banner (Appears between copies in a batch)
                if let batchSt = driveController.batchStates[activeCardDriveID] {
                    VStack(alignment: .leading, spacing: 6) {
                        // Where the run is: the copy coming next, and whether it waits for a blank.
                        HStack(spacing: 6) {
                            Text("Copy \(batchSt.currentCopyIndex) of \(batchSt.totalCopies)")
                                .font(.system(size: 10.5, weight: .heavy, design: .monospaced))
                            if batchSt.isWaitingForBlankDisc {
                                Text("Waiting for a blank")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(.orange)
                            }
                            Spacer(minLength: 0)
                        }
                        ProgressView(value: Double(max(0, batchSt.currentCopyIndex - 1)), total: Double(max(1, batchSt.totalCopies)))
                            .tint(store.uiSecondaryAccent)
                            .accessibilityLabel(Text("Copies finished"))
                        HStack(spacing: 6) {
                            Image(systemName: batchSt.countdownSecondsRemaining != nil ? "timer" : "opticaldisc.fill")
                                .foregroundStyle(batchSt.countdownSecondsRemaining != nil ? .orange : store.uiSecondaryAccent)
                            Text(verbatim: batchSt.statusMessage)
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                            Spacer()
                        }
                        HStack(spacing: 8) {
                            if batchSt.countdownSecondsRemaining == nil {
                                // For a blank put in without the tray reporting an eject. The
                                // Auto-Load monitor still checks it's blank and starts the copy.
                                Button {
                                    driveController.acceptDiscAlreadyInDrive(for: activeCardDriveID)
                                } label: {
                                    Text("Use the Disc in the Drive")
                                        .font(.system(size: 9, weight: .bold))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(store.uiSecondaryAccent)
                                        .foregroundStyle(store.activeOnAccentText)
                                        .clipShape(Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            Button {
                                driveController.cancelBatchDuplication(for: activeCardDriveID)
                            } label: {
                                Text(KroutonL10n.tr("Cancel Batch"))
                                    .font(.system(size: 9, weight: .semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.red.opacity(0.18))
                                    .foregroundStyle(.red)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            Spacer()
                        }
                    }
                    .padding(8)
                    .background(store.uiSecondaryAccent.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(store.uiSecondaryAccent.opacity(0.38), lineWidth: 1))
                }
        }
        }
    }
}
