import Foundation
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Burn Workspace

/// The Burn workspace: a header for the chosen format, the pre-burn checks, and the
/// format's own deck (data, audio CD, MP3 CD, video, console, disc image), picked by the
/// format's `workspaceKind`.
struct BurnWorkspaceView: View {
    var store: StateStore
    let primarySelectedDrive: OpticalDriveInfo?
    @Environment(\.kroutonLayout) var windowLayout
    var isCenterWorkspaceNarrow: Bool { windowLayout.workspace == .narrow }
    @Binding var isDropTargeted: Bool
    let onPromptToAddFiles: () -> Void
    let onHandleFinderDrop: ([NSItemProvider]) -> Bool

    var body: some View {
        let activeSpec = store.discFormats.first(where: { $0.id == store.selectedTaskID }) ?? store.discFormats[0]
        return VStack(alignment: .leading, spacing: 12) {
            // The format's header, with an Add button that fits the format. One row while it
            // fits (the spec line truncates); otherwise the controls go below the title and wrap.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    formatTitleBlock(activeSpec)
                        .frame(minWidth: 0, idealWidth: 240, maxWidth: .infinity, alignment: .leading)
                    headerControls(activeSpec)
                }
                VStack(alignment: .leading, spacing: 8) {
                    formatTitleBlock(activeSpec)
                    FlowRow(spacing: 10) {
                        headerControls(activeSpec)
                    }
                }
            }

            Divider()

            // Pre-Flight Sanity Banner (Always active across all formats)
            if let sanityWarning = currentPreFlightSanityWarning(for: activeSpec) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.shield.fill")
                        .foregroundStyle(.orange)
                    Text(verbatim: sanityWarning)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.primary)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(Color.orange.opacity(0.14))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.orange.opacity(0.4), lineWidth: 1))
            }

            // FORMAT-ADAPTIVE WORKSPACE ROUTER (Exhaustive Switch on Canonical workspaceKind)
            switch activeSpec.workspaceKind {
            case .redBookAudio:
                RedBookAudioWorkspaceView(
                    store: store,
                    spec: activeSpec,
                    isDropTargeted: $isDropTargeted,
                    onHandleFinderDrop: onHandleFinderDrop
                )
            case .carSafeMP3Audio:
                CarSafeAudioWorkspaceView(
                    store: store,
                    spec: activeSpec,
                    isDropTargeted: $isDropTargeted,
                    onHandleFinderDrop: onHandleFinderDrop
                )
            case .videoAuthoring:
                VideoAuthoringWorkspaceView(
                    store: store,
                    spec: activeSpec,
                    isDropTargeted: $isDropTargeted,
                    onHandleFinderDrop: onHandleFinderDrop
                )
            case .discImageInspector:
                DiscImageInspectorWorkspaceView(
                    store: store,
                    isDropTargeted: $isDropTargeted,
                    onPromptToAddFiles: onPromptToAddFiles,
                    onHandleFinderDrop: onHandleFinderDrop
                )
            case .retroConsole:
                RetroConsoleWorkspaceView(
                    store: store,
                    spec: activeSpec,
                    isDropTargeted: $isDropTargeted,
                    onHandleFinderDrop: onHandleFinderDrop
                )
            case .dataAndArchival:
                DataAndArchivalWorkspaceView(
                    store: store,
                    activeSpec: activeSpec,
                    isDropTargeted: $isDropTargeted,
                    onHandleFinderDrop: onHandleFinderDrop
                )
            }
        }
    }

    // MARK: - Format Header

    @ViewBuilder
    func formatTitleBlock(_ activeSpec: OpticalWorkflowSpec) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                StyledIconBadge(
                    sfSymbol: activeSpec.sfSymbol,
                    tintColor: store.activeAccent,
                    style: store.iconWidgetStyle,
                    size: 28,
                    symbolSize: 15
                )
                let isCDDA = (activeSpec.id == "cd-da")
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        Text(verbatim: isCDDA ? KroutonL10n.tr("Audio CD") : (isCenterWorkspaceNarrow || !store.showsExpertDetail ? activeSpec.exactShortDisplayName : activeSpec.technicalName))
                            .font(.title3.bold())
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                        if store.showsExpertDetail && !isCenterWorkspaceNarrow && !isCDDA && !activeSpec.colloquialName.isEmpty {
                            Text(verbatim: activeSpec.colloquialName)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(store.enableSecondaryAccentUITints ? store.activeSecondaryAccent : Color.secondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                    Text(verbatim: isCDDA ? KroutonL10n.tr("Audio CD") : (isCenterWorkspaceNarrow || !store.showsExpertDetail ? activeSpec.exactShortDisplayName : activeSpec.technicalName))
                        .font(.title3.bold())
                        .lineLimit(1)
                        .minimumScaleFactor(0.82)
                }
            }
            // The format's description and spec line are Expert Mode detail.
            if store.showsExpertDetail && !isCenterWorkspaceNarrow {
                Text("Spec: \(activeSpec.bookOrFileSystem) • Laser: \(activeSpec.laserType) • Source: \(activeSpec.sourceSupport)")
                    .font(.caption)
                    .foregroundStyle(store.enableSecondaryAccentUITints ? store.activeSecondaryAccent.opacity(0.82) : Color.secondary)
                    .lineLimit(1)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(activeSpec.technicalName), \(activeSpec.colloquialName)")
        .accessibilityValue("Spec: \(activeSpec.bookOrFileSystem), Laser: \(activeSpec.laserType), Source: \(activeSpec.sourceSupport)")
    }

    /// The disc size picker, Clear All and the Add button: an `HStack`'s or a `FlowRow`'s items.
    @ViewBuilder
    func headerControls(_ activeSpec: OpticalWorkflowSpec) -> some View {
        if SpanningDiscMedium.supportsTargetDiscSizeSelection(forFormatID: activeSpec.id) {
            HStack(spacing: 5) {
                Image(systemName: "opticaldisc")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(store.activeAccent)
                if !isCenterWorkspaceNarrow {
                    Text(KroutonL10n.tr("Disc Size:"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
                Picker("", selection: store.targetDiscMediumBinding(forFormatID: activeSpec.id)) {
                    ForEach(SpanningDiscMedium.allowedMedia(forFormatID: activeSpec.id)) { med in
                        Text(verbatim: med.title).tag(med)
                    }
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: isCenterWorkspaceNarrow ? 145 : 190)
                .help("Select target optical disc storage size for this task — automatically recalculates multi-disc spanning")
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Color.kroutonControlSurface)
            .clipShape(Capsule())
            .overlay(Capsule().stroke(Color.primary.opacity(0.10), lineWidth: 1))
            .fixedSize(horizontal: true, vertical: false)
        }

        if !store.stagedFiles.isEmpty {
            Button {
                store.clearStagedFiles()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "trash")
                    if !isCenterWorkspaceNarrow {
                        Text(KroutonL10n.tr("Clear All"))
                            .lineLimit(1)
                    }
                }
                .font(.system(size: 11, weight: .medium))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.kroutonControlSurface)
                .clipShape(Capsule())
                .fixedSize(horizontal: true, vertical: false)
            }
            .buttonStyle(.plain)
        }

        Button {
            onPromptToAddFiles()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: addButtonSymbol(for: activeSpec))
                Text(verbatim: isCenterWorkspaceNarrow ? KroutonL10n.tr("Add Files...") : addButtonTitle(for: activeSpec))
                    .lineLimit(1)
            }
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(store.activeAccent)
            .foregroundStyle(store.activeOnAccentText)
            .clipShape(Capsule())
            .fixedSize(horizontal: true, vertical: false)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Subviews

    func addButtonTitle(for spec: OpticalWorkflowSpec) -> String {
        switch spec.workspaceKind {
        case .redBookAudio:       return KroutonL10n.tr("Add Audio Tracks...")
        case .carSafeMP3Audio:    return KroutonL10n.tr("Add Audio or Folders...")
        case .videoAuthoring:     return KroutonL10n.tr("Add Video Titles...")
        case .discImageInspector: return KroutonL10n.tr("Select Disc Image...")
        case .retroConsole:       return KroutonL10n.tr("Select Disc Image...")
        case .dataAndArchival:    return KroutonL10n.tr("Add Files or Folders...")
        }
    }

    func addButtonSymbol(for spec: OpticalWorkflowSpec) -> String {
        if spec.workspaceKind == .redBookAudio || spec.workspaceKind == .carSafeMP3Audio {
            return "waveform.badge.plus"
        } else if spec.workspaceKind == .videoAuthoring {
            return "film.stack.fill"
        } else if spec.workspaceKind == .discImageInspector {
            return "opticaldisc.fill"
        } else if (spec.filterGroup == .console || spec.id.hasPrefix("console-")) {
            return "gamecontroller.fill"
        } else {
            return "plus.rectangle.on.folder.fill"
        }
    }

    // MARK: - Game Console Deck and Pre-Burn Checks

    /// A warning before the burn: in Expert Mode with the standards behind it, otherwise in plain words.
    func currentPreFlightSanityWarning(for spec: OpticalWorkflowSpec) -> String? {
        let expert = store.showsExpertDetail
        if (spec.filterGroup == .console || spec.id.hasPrefix("console-")), let drive = primarySelectedDrive, drive.isMediaPresent && drive.isMediaErasable {
            if !expert {
                return String(format: KroutonL10n.tr("%@ has a rewritable disc in it. Older game consoles can't read rewritable discs: use a blank CD-R or DVD-R."), drive.displayName)
            }
            return String(format: KroutonL10n.tr("Retro Console Pickup Warning: %@ has rewritable %@ loaded (~20%% reflectivity). Vintage PS1/PS2/GameCube/Dreamcast optical pickups require high-reflectivity write-once CD-R or DVD-R media at 4x–8x."),
                          drive.displayName, drive.mediaType)
        }
        if spec.id == "console-ps1" && !store.stagedFiles.isEmpty {
            let hasBin = store.stagedFiles.contains { $0.name.lowercased().hasSuffix(".bin") }
            let hasCue = store.stagedFiles.contains { $0.name.lowercased().hasSuffix(".cue") || $0.name.lowercased().hasSuffix(".ccd") }
            if hasBin && !hasCue {
                if !expert { return KroutonL10n.tr("Add the .cue file that goes with the .bin file, or the game's music tracks will be lost.") }
                return KroutonL10n.tr("Missing .CUE Descriptor: A raw .BIN track is staged without its companion .CUE sheet. Add the .CUE file to preserve Red Book audio tracks and 2-second pre-gap offsets.")
            }
        }
        if let hugeFile = store.stagedFiles.first(where: { $0.exceedsISO9660FourGiBLimit }) {
            if !expert { return String(format: KroutonL10n.tr("'%@' is over 4 GB: Macs and recent PCs can open it from the disc, older computers won't see it."), hugeFile.name) }
            return String(format: KroutonL10n.tr("4 GiB File Limit Notice: '%@' is over 4 GiB, which ISO 9660 can't hold: Macs and recent PCs read it from the disc's UDF and HFS+ sides, older systems won't see it."), hugeFile.name)
        }
        if let longFile = store.stagedFiles.first(where: { $0.exceedsJoliet64CharLimit }) {
            if !expert { return String(format: KroutonL10n.tr("'%@' has a long name: older Windows PCs will show it shortened."), longFile.name) }
            return String(format: KroutonL10n.tr("Joliet 64-Char Notice: '%@' is %lld characters long. Full name is preserved on Mac (HFS+) and UDF, and safely truncated in legacy Windows Joliet tables."),
                          longFile.name, Int64(longFile.name.count))
        }
        return nil
    }
}
