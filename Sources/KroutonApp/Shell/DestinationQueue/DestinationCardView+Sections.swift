import Foundation
import OpticalCore
import SwiftUI

// MARK: - DestinationCardView — Sections

extension DestinationCardView {
    @ViewBuilder
    var destinationCardTopHeaderBar: some View {
        let cardID = item.id

        // Drives that other cards in the queue have claimed.
        let otherUsedDriveIDs = Set(
            store.destinationQueue
                .filter { $0.id != cardID && $0.kind == .physicalBurner && !$0.targetDriveID.isEmpty }
                .map { $0.targetDriveID }
        )

        // This card's drive comes only from the unclaimed ones, never from another card.
        let hasUnclaimedPhysicalBurner = driveController.availableDrives.contains(where: { !otherUsedDriveIDs.contains($0.id) })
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

        let isDriveBusy = driveController.isBusy || (scopeTel?.isActive == true)
        let canEject = (cardDrive?.isMediaPresent == true) && !isDriveBusy && driveActionsAllowed(on: activeCardDriveID)
        HStack(spacing: 5) {
                if let discNum = item.spannedDiscNumber {
                    Text("DISC \(discNum)")
                        .font(.system(size: 9, weight: .heavy, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(store.uiSecondaryAccent.opacity(0.22))
                        .foregroundStyle(store.uiSecondaryAccent)
                        .clipShape(Capsule())
                }
                Menu {
                    ForEach(store.allowedDestinationsForCurrentCategory) { kind in
                        let isUSBAlreadyExhausted = (kind == .physicalBurner && item.kind != .physicalBurner && !hasUnclaimedPhysicalBurner)
                        Button {
                            guard !isUSBAlreadyExhausted else { return }
                            store.updateQueueItem(cardID) { qItem in
                                qItem.kind = kind
                                switch kind {
                                case .physicalBurner:
                                    if let freeDrive = driveController.availableDrives.first(where: { !otherUsedDriveIDs.contains($0.id) }) {
                                        qItem.targetDriveID = freeDrive.id
                                        qItem.hardwareOrPath = freeDrive.displayName
                                    }
                                case .networkBurner:
                                    qItem.targetDriveID = ""
                                    if spoolClient.server(withID: qItem.hardwareOrPath) == nil {
                                        qItem.hardwareOrPath = spoolClient.pairedServers.first?.nodeID ?? ""
                                    }
                                case .discImage:
                                    qItem.targetDriveID = ""
                                    qItem.hardwareOrPath = store.defaultDiscImagePath
                                case .audioRip:
                                    qItem.becomeAudioRip()
                                case .videoExtract, .discPrinter, .pdfVector:
                                    let preset = kind == .videoExtract ? DestinationCard.videoExtract() : DestinationCard.label(kind)
                                    qItem.targetDriveID = ""
                                    qItem.hardwareOrPath = preset.hardwareOrPath
                                }
                            }
                            store.reconcileUniqueDriveAssignments(driveController: driveController)
                        } label: {
                            HStack {
                                if item.kind == kind { Image(systemName: "checkmark") }
                                Text(
                                    verbatim: kind == .physicalBurner
                                        ? (isUSBAlreadyExhausted ? KroutonL10n.tr("USB Burner — In Use") : KroutonL10n.tr("USB Burner"))
                                        : kind.title
                                )
                            }
                        }
                        .disabled(isUSBAlreadyExhausted)
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: item.kind.sfSymbol)
                            .foregroundStyle(store.uiSecondaryAccent)
                        Text(
                            verbatim: isRightQueueCompact ? item.kind.compactBadgeTitle : (item.kind == .physicalBurner ? KroutonL10n.tr("USB Burner") : item.kind.title)
                        )
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 4)
                    .background(Color.primary.opacity(0.06))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                }
                .buttonStyle(.plain)
                .disabled(item.isPoolTicketClaimed)

                Spacer(minLength: 2)

                if item.kind == .physicalBurner {
                    // The Phase Scope is an Expert Mode tool.
                    if store.showsExpertDetail {
                        Button {
                            withAnimation(kroutonMotion(.spring(response: 0.28, dampingFraction: 0.82))) {
                                if isFloatingOpen {
                                    WindowRouter.shared.closeFloatingPhaseScopeWindow(driveID: activeCardDriveID, suckIntoMiniGraph: true)
                                } else if isInlineVisible {
                                    driveController.setManualInlinePin(for: activeCardDriveID, isPinned: false)
                                    if var t = driveController.driveTelemetry[activeCardDriveID] {
                                        t.isActive = false
                                        driveController.driveTelemetry[activeCardDriveID] = t
                                    }
                                } else {
                                    driveController.setManualInlinePin(for: activeCardDriveID, isPinned: true)
                                    driveController.runPhaseScopeTestSweep(for: activeCardDriveID, keepPinnedAfterSweep: true)
                                }
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: isFloatingOpen ? "arrow.down.right.and.arrow.up.left" : "waveform.path.ecg")
                                if !isRightQueueCompact { Text(isFloatingOpen ? "Dock" : "Scope").lineLimit(1) }
                            }
                            .font(.system(size: 10, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .background(
                                isFloatingOpen
                                    ? (store.enableSecondaryAccentUITints ? store.activeSecondaryAccent : store.uiSecondaryAccent)
                                    : (isInlineVisible ? store.uiSecondaryAccent : store.uiSecondaryAccent.opacity(0.18))
                            )
                            .foregroundStyle((isFloatingOpen || isInlineVisible) ? Color.black.opacity(0.9) : store.uiSecondaryAccent)
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .accessibilityLabel(isFloatingOpen ? "Dock Phase Scope Inline" : "Toggle Phase Scope")
                        .help(isFloatingOpen ? "Pull Floating Phase Scope window back into inline mini graph" : "Toggle inline Phase Scope mini graph")
                    }

                    if canEject {
                        Button {
                            driveController.ejectDrive(id: activeCardDriveID)
                        } label: {
                            Group {
                                if isRightQueueCompact {
                                    Image(systemName: "eject.fill")
                                        .font(.system(size: 10, weight: .semibold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 4)
                                } else {
                                    HStack(spacing: 4) {
                                        Image(systemName: "eject.fill")
                                        Text(KroutonL10n.tr("Eject")).lineLimit(1)
                                    }
                                    .font(.system(size: 10, weight: .semibold))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                }
                            }
                            .background(Color.secondary.opacity(0.15))
                            .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                        .fixedSize()
                        .accessibilityLabel("Eject \(cardDrive?.displayName ?? "Disc")")
                        .help("Eject \(cardDrive?.displayName ?? "Disc")")
                    }
                }

                if store.destinationQueue.count > 1 {
                    Button {
                        store.destinationQueue.removeAll { $0.id == cardID }
                        store.reconcileUniqueDriveAssignments(driveController: driveController)
                    } label: {
                        Image(systemName: "minus.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .disabled(item.isPoolTicketClaimed)
                    .accessibilityLabel(KroutonL10n.tr("Remove Destination Card"))
                    .help(KroutonL10n.tr("Remove Destination Card"))
                }
            }
    }
}
