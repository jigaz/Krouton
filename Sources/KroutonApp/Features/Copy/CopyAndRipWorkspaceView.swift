import AudioKit
import Foundation
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers
import VideoKit
import os

// MARK: - CopyAndRipWorkspaceView

/// Lets the Stop buttons cancel a rip that runs off the main actor: the whole rip, or single tracks.
final class RipCancelToken: Sendable {
    private struct State: Sendable {
        var isCancelled: Bool = false
        var canceledTracks: Set<Int> = []
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    var isCancelled: Bool {
        get { state.withLock { $0.isCancelled } }
        set { state.withLock { $0.isCancelled = newValue } }
    }

    var canceledTracks: Set<Int> {
        get { state.withLock { $0.canceledTracks } }
        set { state.withLock { $0.canceledTracks = newValue } }
    }

    init() {}
}

/// The Copy workspace: Duplicate Disc, Rip Audio CD, Extract Video Disc and Rescue a Damaged
/// Disc, chosen by `store.selectedCopyTaskID`.
struct CopyAndRipWorkspaceView: View {
    var store: StateStore
    let primarySelectedDrive: OpticalDriveInfo?

    @State var audioRipCodec: RipCodec = .flac
    @State var audioRipGenerateCueLog: Bool = true
    // No error-correction switch: rips read the AIFF files macOS mounts for an audio CD, and
    // the drive's own error correction is all there is on that path.
    @State var audioRipSelectedTracks: Set<Int> = Set(1...99)
    @State var videoExtractMode: String = "Lossless MKV Remux"
    @State var videoExtractMinSeconds: Int = 120
    @State var videoExtractSelectedTitles: Set<String> = ["TITLE_01", "TITLE_02"]
    @State var copySourceOverrideLabel: String = ""
    @State var copyOutputFolderPath: String = "~/Music/Krouton Rips"
    @State var copyStatusBanner: String = ""
    @State var audioRipTracks: [RipTrackItem] = []
    @State var mountedCDSnapshot: MountedAudioCDSnapshot? = nil
    @State var scannedVideoDisc: ScannedOpticalVideoDisc? = nil
    @State var isRippingCD: Bool = false
    @State var isScanningTOC: Bool = false
    @State var ripProgressFraction: Double = 0.0
    @State var activeRippingTrackNum: Int? = nil
    @State var perTrackProgress: [Int: Double] = [:]
    @State var ripCancelToken = RipCancelToken()
    @State var showCDInfoPopover: Bool = false
    // These album fields, with the album title and artist and each track's name, are written
    // into every ripped file after it is saved (`AudioTagWriter`: Vorbis comments in FLAC,
    // iTunes metadata in M4A, LIST/INFO in WAV, NAME/AUTH/ANNO in AIFF).
    @State var cdInfoComposer: String = ""
    @State var cdInfoGenre: String = ""
    @State var cdInfoYear: String = ""
    @State var cdInfoDiscNumber: String = "1"
    @State var cdInfoDiscTotal: String = "1"
    @State var cdInfoIsCompilation: Bool = false
    @State var videoExtractTitles: [VideoExtractTitleItem] = []
    /// A lower video bitrate to offer after a shrink came out larger than a DVD-5.
    @State var shrinkRetryKbps: Int? = nil

    var body: some View {
        let isShrinkTask = (store.selectedCopyTaskID == .duplicateDisc)
        let isAudioRipTask = (store.selectedCopyTaskID == .ripAudioCD)
        let isRescueTask = (store.selectedCopyTaskID == .rescueDisc)
        let sourceDescription = mountedCDSnapshot != nil
            ? "Mounted CD: \(mountedCDSnapshot!.mountPath) • \(mountedCDSnapshot!.tracks.count) Audio Tracks (\(ByteCountFormatter.string(fromByteCount: mountedCDSnapshot!.totalPCMBytes, countStyle: .file))) • DiscID: \(mountedCDSnapshot!.musicBrainzDiscID)"
            : "Source Drive: \(primarySelectedDrive?.displayName ?? "Optical Drive") — Status: \(primarySelectedDrive?.statusBadgeText ?? "Ready")"

        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    headerTitleBlock(isAudioRipTask: isAudioRipTask, isShrinkTask: isShrinkTask, subtitle: sourceDescription)
                    Spacer(minLength: 8)
                    headerActionButtons(isAudioRipTask: isAudioRipTask, isShrinkTask: isShrinkTask, compact: false)
                }
                VStack(alignment: .leading, spacing: 8) {
                    headerTitleBlock(isAudioRipTask: isAudioRipTask, isShrinkTask: isShrinkTask, subtitle: sourceDescription)
                    headerActionButtons(isAudioRipTask: isAudioRipTask, isShrinkTask: isShrinkTask, compact: true)
                }
            }

            if !copyStatusBanner.isEmpty {
                HStack(spacing: 10) {
                    if isScanningTOC {
                        ProgressView().controlSize(.small)
                    }
                    // A sector copy reports through the rescue engine that does it.
                    Text(verbatim: isShrinkTask && store.rescue.isRunning ? store.rescue.status : copyStatusBanner)
                        .font(.system(size: 11, weight: .semibold, design: .monospaced))
                        .foregroundStyle(store.activeAccent)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 4)
                    if isRippingCD {
                        ProgressView(value: ripProgressFraction)
                            .frame(width: 120)
                        Text("\(Int(ripProgressFraction * 100))%")
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(store.activeAccent)
                        Button {
                            ripCancelToken.isCancelled = true
                            copyStatusBanner = "Stopping optical extraction..."
                        } label: {
                            Label("Stop", systemImage: "stop.circle.fill")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.red)
                        }.buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                .background(store.activeAccent.opacity(0.12)).clipShape(RoundedRectangle(cornerRadius: 6))
            }

            if isRescueTask {
                rescueWorkspaceDeck
            } else {
                unifiedOpticalRescueMapCard(showVideoHandoff: !isAudioRipTask)
            }
            if isRescueTask {
                EmptyView()
            } else if isAudioRipTask {
                audioCDRipWorkspaceDeck
            } else if isShrinkTask {
                shrinkDVDVideoWorkspaceDeck
            } else {
                videoDiscExtractWorkspaceDeck
            }
        }
        .onAppear {
            if isAudioRipTask && audioRipTracks.isEmpty {
                rescanOpticalDiscForCopyTask(isAudioRipTask: true, fetchMetadata: false)
            } else if !isAudioRipTask && !isRescueTask && scannedVideoDisc == nil {
                rescanOpticalDiscForCopyTask(isAudioRipTask: false, fetchMetadata: false)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .kroutonMenuScanTOC)) { _ in
            rescanOpticalDiscForCopyTask(isAudioRipTask: true, fetchMetadata: true)
        }
        .onReceive(NotificationCenter.default.publisher(for: .kroutonMenuRipSelected)) { _ in
            startHardwareAudioCDExtraction(onlyTrackNumber: nil)
        }
        .onReceive(NotificationCenter.default.publisher(for: .kroutonMenuShowCDInfo)) { _ in
            showCDInfoPopover = true
        }
    }

    @ViewBuilder
    func headerTitleBlock(isAudioRipTask: Bool, isShrinkTask: Bool, subtitle: String) -> some View {
        let isRescueTask = store.selectedCopyTaskID == .rescueDisc
        HStack(spacing: 8) {
            StyledIconBadge(
                sfSymbol: isRescueTask ? "lifepreserver.fill" : (isAudioRipTask ? "waveform.circle.fill" : (isShrinkTask ? "doc.on.doc.fill" : "film.stack.fill")),
                tintColor: store.activeAccent, style: store.iconWidgetStyle, size: 28, symbolSize: 14
            )
            VStack(alignment: .leading, spacing: 1) {
                Group {
                    if store.showsExpertDetail {
                        Text(KroutonL10n.tr(isRescueTask ? "Rescue a Damaged Disc" : (isAudioRipTask ? "Audio CD Ripper & AccurateRip Archiver" : (isShrinkTask ? "Duplicate Disc & Fit-to-Disc Requantizer" : "Video Disc Extractor (MKV Remux)"))))
                    } else {
                        Text(KroutonL10n.tr(isRescueTask ? "Rescue a Damaged Disc" : (isAudioRipTask ? "Rip an Audio CD" : (isShrinkTask ? "Copy a Disc" : "Copy Videos from a Disc"))))
                    }
                }
                    .font(.title3.bold()).lineLimit(1).minimumScaleFactor(0.8)
                Text(verbatim: subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
        }
    }

    @ViewBuilder
    func headerActionButtons(isAudioRipTask: Bool, isShrinkTask: Bool, compact: Bool) -> some View {
        HStack(spacing: 6) {
            Button {
                rescanOpticalDiscForCopyTask(isAudioRipTask: isAudioRipTask, fetchMetadata: true)
            } label: {
                Label(isScanningTOC ? "Scanning..." : (store.showsExpertDetail && (compact || isAudioRipTask) ? "Scan TOC" : "Scan Disc"), systemImage: "arrow.clockwise.circle.fill")
                    .font(.system(size: 11, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(store.uiSecondaryAccent.opacity(0.18)).foregroundStyle(store.uiSecondaryAccent).clipShape(Capsule())
            }.buttonStyle(.plain).fixedSize()

            if isAudioRipTask {
                Button {
                    showCDInfoPopover.toggle()
                } label: {
                    Label(KroutonL10n.tr("CD Info"), systemImage: "info.circle.fill")
                        .font(.system(size: 11, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                        .background(Color.primary.opacity(0.10)).clipShape(Capsule())
                }
                .buttonStyle(.plain).fixedSize()
                .popover(isPresented: $showCDInfoPopover) {
                    cdInfoEditorPopoverView
                }

                if isRippingCD {
                    Button {
                        ripCancelToken.isCancelled = true
                        copyStatusBanner = "Stopping optical extraction..."
                    } label: {
                        Label(KroutonL10n.tr("Stop Ripping"), systemImage: "xmark.octagon.fill")
                            .font(.system(size: 11, weight: .bold)).padding(.horizontal, 12).padding(.vertical, 6)
                            .background(Color.red).foregroundStyle(.white).clipShape(Capsule())
                    }.buttonStyle(.plain).fixedSize()
                } else {
                    Button {
                        startHardwareAudioCDExtraction(onlyTrackNumber: nil)
                    } label: {
                        Label(KroutonL10n.tr(compact ? "Import CD" : "Rip Selected"), systemImage: "waveform.badge.plus")
                            .font(.system(size: 11, weight: .bold)).padding(.horizontal, 12).padding(.vertical, 6)
                            .background(store.activeAccent).foregroundStyle(store.activeOnAccentText).clipShape(Capsule())
                    }.buttonStyle(.plain).fixedSize()
                }
            } else {
                Button {
                    startVideoOrDiscExtraction(isShrinkTask: isShrinkTask)
                } label: {
                    Label(isShrinkTask ? (compact ? "Build .ISO" : "Duplicate to .ISO") : (compact ? "Extract" : "Extract Selected"), systemImage: isShrinkTask ? "opticaldisc.fill" : "film.stack.fill")
                        .font(.system(size: 11, weight: .bold)).padding(.horizontal, 12).padding(.vertical, 6)
                        .background(store.activeAccent).foregroundStyle(store.activeOnAccentText).clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .fixedSize()
                .disabled(isRippingCD)
            }

            Button {
                promptForCopySourceOrFolder(isAudioRipTask: isAudioRipTask)
            } label: {
                Label(KroutonL10n.tr("Folder..."), systemImage: "folder.fill.badge.gearshape")
                    .font(.system(size: 11, weight: .semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Color.primary.opacity(0.10)).clipShape(Capsule())
            }.buttonStyle(.plain).fixedSize()

            Button {
                let refusal = WindowRouter.shared.driveController.ejectDrive(id: primarySelectedDrive?.id)
                copyStatusBanner = refusal.map { KroutonL10n.text(for: $0) } ?? "Sent optical tray eject command to \(primarySelectedDrive?.displayName ?? "drive")."
            } label: {
                Image(systemName: "eject.fill")
                    .font(.system(size: 11, weight: .bold)).padding(.horizontal, 8).padding(.vertical, 6)
                    .background(Color.primary.opacity(0.10)).clipShape(Capsule())
            }.buttonStyle(.plain).help(KroutonL10n.tr("Eject Optical Disc")).accessibilityLabel(KroutonL10n.tr("Eject Optical Disc")).disabled(WindowRouter.shared.driveController.driveActionRefusal(for: primarySelectedDrive?.id) != nil)
        }
    }

    var videoDiscExtractWorkspaceDeck: some View {
        VStack(alignment: .leading, spacing: 10) {
            MasteringDeckCard(store: store) {
                HStack(spacing: 14) {
                    Picker(KroutonL10n.tr("Mode:"), selection: $videoExtractMode) {
                        Text("MKV, all audio and subtitles (needs ffmpeg)").tag("Lossless MKV Remux")
                        Text("MPEG file, copied as it is").tag("MPEG Program Stream")
                    }.font(.caption.bold())
                    Text(KroutonL10n.tr("Unprotected discs only: Krouton doesn't remove copy protection."))
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                }
            }
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(videoExtractTitles.filter { $0.seconds >= videoExtractMinSeconds }) { (item: VideoExtractTitleItem) in
                        HStack(spacing: 10) {
                            Toggle("", isOn: Binding(
                                get: { videoExtractSelectedTitles.contains(item.id) },
                                set: { if $0 { videoExtractSelectedTitles.insert(item.id) } else { videoExtractSelectedTitles.remove(item.id) } }
                            )).labelsHidden().toggleStyle(.checkbox)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(verbatim: item.name).font(.system(size: 12, weight: .semibold))
                                Text(verbatim: store.showsExpertDetail ? "\(item.streamInfo) • \(item.sizeLabel)" : item.sizeLabel).font(.system(size: 10)).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(verbatim: item.duration).font(.system(size: 10, weight: .bold, design: .monospaced)).foregroundStyle(store.activeAccent)
                            Text("\(item.seconds / 60) min").font(.system(size: 11, design: .monospaced)).foregroundStyle(.secondary)
                        }.padding(.horizontal, 12).padding(.vertical, 8)
                        Divider()
                    }
                }
            }.background(Color.kroutonControlSurface).clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }

    var shrinkDVDVideoWorkspaceDeck: some View {
        let sourceBytes = max(store.totalStagedBytes, scannedVideoDisc?.totalBytes ?? 0)
        let plan = VideoDiscPlanner.planDVD9ToDVD5Shrink(mainFeatureBytes: sourceBytes, menusAndExtrasBytes: 0, preserveMenusAndExtras: store.preserveMenusAndExtras)
        return VStack(alignment: .leading, spacing: 10) {
            MasteringDeckCard(store: store) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 14) {
                        Toggle(KroutonL10n.tr(store.showsExpertDetail ? "Fit Dual-Layer DVD-9 (8.5 GB) onto Single-Layer DVD-5 (4.7 GB)" : "Shrink to Fit a 4.7 GB DVD"), isOn: Bindable(store).fitToDiscDVD9Shrink).toggleStyle(.checkbox).font(.caption.bold())
                        Toggle(KroutonL10n.tr("Keep the DVD menus (off: the disc plays every title in order)"), isOn: Bindable(store).preserveMenusAndExtras).toggleStyle(.checkbox).font(.caption)
                        Spacer()
                    }
                    Text("Each chapter is re-encoded on its own, so a player may pause briefly between chapters. Titles with several camera angles can't be shrunk. Play the image in a player before burning a stack.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let kbps = shrinkRetryKbps {
                        Button("Shrink Again at \(kbps) kbps") { startVideoOrDiscExtraction(isShrinkTask: true) }
                            .buttonStyle(.bordered).controlSize(.small).disabled(isRippingCD)
                    }
                    if store.showsExpertDetail {
                        Text(verbatim: String(format: KroutonL10n.tr("VideoKit Requantizer Ratio: %.1f%% • Output: %.2f GB • Requantize: %@"), plan.requantizationRatio * 100.0, Double(plan.estimatedOutputBytes) / 1_000_000_000.0, plan.requiresRequantization ? KroutonL10n.tr("ACTIVE") : KroutonL10n.tr("PASSTHROUGH")))
                            .font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(store.activeAccent)
                    } else {
                        Text(verbatim: String(format: KroutonL10n.tr("About %.1f GB once copied"), Double(plan.estimatedOutputBytes) / 1_000_000_000.0))
                            .font(.system(size: 10, weight: .semibold)).foregroundStyle(store.activeAccent)
                    }
                }
            }
        }
    }

    /// What actually happened to each track in the last rip. Audio rips read through the mounted
    /// volume; sector-level rescue of data discs is its own task (CopyAndRipWorkspaceView+RescueUX).
    @ViewBuilder
    func unifiedOpticalRescueMapCard(showVideoHandoff: Bool) -> some View {
        let outcomes = audioRipTracks.map { RipTrackOutcome(status: $0.arStatus) }
        let ripped = outcomes.filter { $0 == .ripped }.count
        let failed = outcomes.filter { $0 == .readError }.count
        let canceled = outcomes.filter { $0 == .canceled }.count
        let waiting = outcomes.filter { $0 == .notRipped }.count
        MasteringDeckCard(store: store) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Image(systemName: "lifepreserver.fill").foregroundStyle(store.activeAccent)
                    Text("TRACK RIP RESULTS")
                        .font(.system(size: 9.5, weight: .heavy, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                    Spacer(minLength: 4)
                    Button(KroutonL10n.tr("Copy Results")) {
                        let lines = audioRipTracks.map { String(format: "Track %02d: %@", $0.num, $0.arStatus) }
                        OSDesktopBridge.copyTextToClipboard(lines.joined(separator: "\n"))
                        copyStatusBanner = "Copied Track Rip Results to Clipboard"
                    }.buttonStyle(.bordered).controlSize(.mini).fixedSize().disabled(audioRipTracks.isEmpty)
                    if showVideoHandoff {
                        Button(KroutonL10n.tr("Send to Video Author ->")) {
                            store.selectedTaskID = FormatID.dvdVideo.rawValue
                            copyStatusBanner = "Routed Extracted Stream to DVD/BDMV Authoring Deck"
                        }.buttonStyle(.borderedProminent).tint(store.uiSecondaryAccent).controlSize(.mini).fixedSize()
                    }
                }
                if outcomes.isEmpty {
                    Text("Per-track results appear here after an Audio CD rip. A track with a read error is reported as failed; for a damaged data disc, use Rescue a Damaged Disc.")
                        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                } else {
                    HStack(spacing: 2) {
                        ForEach(Array(outcomes.enumerated()), id: \.offset) { _, outcome in
                            RoundedRectangle(cornerRadius: 1.5).fill(outcome.color.opacity(0.85)).frame(height: 8)
                        }
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Track rip results")
                    .accessibilityValue("\(ripped) ripped, \(failed) read errors, \(canceled) canceled, \(waiting) not ripped")
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), alignment: .leading)], spacing: 4) {
                        Label("Ripped: \(ripped)/\(outcomes.count)", systemImage: "checkmark.circle.fill").foregroundStyle(.green).lineLimit(1)
                        Label("Read Errors: \(failed)", systemImage: "exclamationmark.octagon.fill").foregroundStyle(.red).lineLimit(1)
                        Label("Canceled: \(canceled)", systemImage: "xmark.circle").foregroundStyle(.orange).lineLimit(1)
                        Label("Not Ripped: \(waiting)", systemImage: "circle").foregroundStyle(.secondary).lineLimit(1)
                    }.font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                }
            }
        }
    }
}

/// A track's rip outcome, read from the status text the ripper writes for it.
enum RipTrackOutcome: Equatable {
    case ripped
    case readError
    case canceled
    case notRipped

    init(status: String) {
        if status.contains("Read Error") {
            self = .readError
        } else if status.contains("Canceled") {
            self = .canceled
        } else if status.hasPrefix("CRC ") {
            self = .ripped
        } else {
            self = .notRipped
        }
    }

    var color: Color {
        switch self {
        case .ripped: return .green
        case .readError: return .red
        case .canceled: return .orange
        case .notRipped: return .gray
        }
    }
}
