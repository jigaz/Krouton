import AudioKit
import Foundation
import ImageKit
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers
import VideoKit

// The popovers opened from a workspace's Inspect buttons and the View menu: the hybrid
// disc's sector map, the audio CD's cue sheet and CD-Text, and the video bitrate budget.

// MARK: - Inspector Popovers

struct HybridLBAMapPopoverView: View {
    var store: StateStore
    let activeSpec: FormatSpec

    var body: some View {
        let plan = store.planLiveHybridDataLayout(
            volumeLabel: store.discVolumeTitle,
            entries: store.stagedFiles,
            isElToritoBootable: (activeSpec.id == "data-hybrid" || activeSpec.id.contains("boot") || activeSpec.technicalName.localizedCaseInsensitiveContains("El Torito"))
        )
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "memorychip.fill")
                    .foregroundStyle(store.activeAccent)
                Text("HYBRID LBA SECTOR PLANNER • \(plan.volumeIdentifier)")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                Spacer()
                Button {
                    let report = """
                    VOLUME: \(plan.volumeIdentifier)
                    LBA 16: ISO-9660 Primary Volume Descriptor
                    LBA \(plan.elToritoBootRecordLBA ?? -1): El Torito Boot Catalog
                    LBA \(plan.jolietSVDSectorLBA): Joliet UCS-2 SVD
                    LBA \(plan.udfAnchorAVDPLBA): ECMA-167 UDF Anchor (AVDP)
                    TOTAL SECTORS: \(plan.totalSectors) (\(plan.totalBytes) bytes)
                    """
                    OSDesktopBridge.copyTextToClipboard(report)
                } label: {
                    Label("Copy Map", systemImage: "doc.on.doc")
                        .font(.caption.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(store.activeAccent)
            }

            Divider()

            VStack(alignment: .leading, spacing: 4) {
                Text("• LBA 000016 : ISO-9660 Primary Volume Descriptor (CD001)")
                if let bootLBA = plan.elToritoBootRecordLBA {
                    Text(verbatim: String(format: KroutonL10n.tr("• LBA %06lld : El Torito Boot Record Volume Descriptor"), bootLBA))
                        .foregroundStyle(.orange)
                }
                Text(verbatim: String(format: KroutonL10n.tr("• LBA %06lld : Joliet Supplementary Volume Descriptor (UCS-2)"), plan.jolietSVDSectorLBA))
                Text(verbatim: String(format: KroutonL10n.tr("• LBA %06lld : ECMA-167 / UDF Anchor Volume Descriptor (AVDP)"), plan.udfAnchorAVDPLBA))
                Text(verbatim: String(format: KroutonL10n.tr("• LBA %06lld : Shared Hybrid Data Payload Start (%d deduplicated extents)"), plan.dataPayloadStartLBA, plan.sharedHybridExtents.count))
                    .foregroundStyle(store.activeAccent)
            }
            .font(.system(size: 11, design: .monospaced))

            if !plan.sharedHybridExtents.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(plan.sharedHybridExtents) { ext in
                            HStack(spacing: 8) {
                                Text(verbatim: String(format: "LBA %06lld..%06lld", ext.startLBA, ext.startLBA + ext.sectorCount - 1))
                                    .foregroundStyle(store.activeAccent)
                                Text(verbatim: ext.iso9660Name)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .frame(width: 150, alignment: .leading)
                                Spacer()
                                Text(ext.visibleInMacTree ? "[Mac]" : "     ")
                                    .foregroundStyle(.cyan)
                                Text(ext.visibleInPCTree ? "[PC]" : "    ")
                                    .foregroundStyle(.green)
                            }
                            .font(.system(size: 10, design: .monospaced))
                        }
                    }
                }
                .frame(maxHeight: 160)
            }

            if !plan.warnings.isEmpty {
                Divider()
                ForEach(plan.warnings, id: \.self) { warn in
                    Label(verbatim: warn, systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.yellow)
                }
            }
        }
        .padding(14)
        .frame(width: 560)
    }
}

struct AudioCuePopoverView: View {
    var store: StateStore

    private var project: AudioProject { store.audioController.project }

    private func describeIssue(_ issue: AudioProjectIssue) -> String {
        switch issue {
        case .noTracks:
            return KroutonL10n.tr("No tracks in project.")
        case .tooManyTracks(let count):
            return String(format: KroutonL10n.tr("Red Book maximum is 99 tracks (found %lld)."), count)
        case .tooManyTracksOnDisc(let discNumber, let count):
            return String(format: KroutonL10n.tr("Disc %lld exceeds the 99-track Red Book limit (%lld tracks)."), discNumber, count)
        case .notAnalyzed:
            return KroutonL10n.tr("Analyzing track durations and peaks…")
        case .trackTooShort(_, let frames):
            return String(format: KroutonL10n.tr("Track is shorter than the 4-second Red Book minimum (%lld frames)."), frames)
        case .trackExceedsDiscCapacity(_, let frames, let capacity):
            return String(format: KroutonL10n.tr("Single track (%lld frames) exceeds single disc capacity (%lld frames)."), frames, capacity)
        case .overlapTrimmed(_, let requested, let used):
            return String(format: KroutonL10n.tr("Crossfade trimmed from %lldf to %lldf (max 50%% of track length)."), requested, used)
        case .automaticBreakSplitsContinuousRun(let discNumber, _):
            return String(format: KroutonL10n.tr("Automatic break before Disc %lld splits a gapless or crossfaded run."), discNumber)
        case .exceedsCapacity(let frames, let capacity):
            return String(format: KroutonL10n.tr("Total length (%lld frames) exceeds disc capacity (%lld frames)."), frames, capacity)
        }
    }

    var body: some View {
        let (_, issues) = project.layout()
        let cueText = project.compileCueSheet()
        let usage = project.fullestCDTextUsage()
        let packCount = usage?.packs ?? 0

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "waveform.badge.magnifyingglass")
                    .foregroundStyle(store.activeAccent)
                Text("RED BOOK .CUE SHEET & 18-BYTE CD-TEXT INSPECTOR")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                Spacer()
                if let cueText {
                    Button {
                        OSDesktopBridge.copyTextToClipboard(cueText)
                    } label: {
                        Label("Copy .CUE", systemImage: "doc.on.doc")
                            .font(.caption.bold())
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(store.activeAccent)
                }
            }

            HStack(spacing: 12) {
                Label(
                    project.writeCDText ? "\(packCount) × 18-Byte Subchannel Packs (CRC-16 CCITT)" : "CD-TEXT Disabled",
                    systemImage: !project.writeCDText ? "slash.circle"
                        : (usage?.level == .over ? "exclamationmark.triangle.fill" : "checkmark.shield.fill")
                )
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                // Colored as the footer's counter: red over 255 packs, orange above 240.
                .foregroundStyle(project.writeCDText ? (usage?.level ?? .fits).counterColor : Color.secondary)
                Spacer()
                Text("\(project.tracks.count) Audio Tracks • 75 fps (2,352 B/sector)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if !issues.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(Array(issues.enumerated()), id: \.offset) { _, issue in
                        Label(verbatim: describeIssue(issue), systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.orange)
                    }
                }
            }

            Divider()

            ScrollView {
                Text(verbatim: cueText ?? KroutonL10n.tr("Cue sheet unavailable until all tracks have finished audio analysis."))
                    .font(.system(size: 11, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
            }
            .frame(height: 220)
            .padding(8)
            .background(Color.black.opacity(0.22))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(14)
        .frame(width: 560)
    }
}

struct VideoBitratePopoverView: View {
    var store: StateStore
    let isBluRay: Bool
    let isDualLayer: Bool

    var body: some View {
        let medium: VideoTargetMedium = {
            if isBluRay {
                return isDualLayer ? .bd50DualLayer : .bd25SingleLayer
            } else {
                return isDualLayer ? .dvd9DualLayer : .dvd5SingleLayer
            }
        }()
        let stagedBytes = store.stagedFiles.reduce(Int64(0)) { $0 + $1.byteSize }
        // Estimate program duration from staged files (or default to 110-min feature film = 6,600s)
        let estimatedDurationSec: Double = stagedBytes > 0
            ? max(300.0, min(14_400.0, Double(stagedBytes) / 750_000.0))
            : 6_600.0
        let budget = store.computeLiveVideoBitrateBudget(
            durationSeconds: estimatedDurationSec,
            audioKbps: isBluRay ? 1_536 : 448,
            medium: medium
        )
        let mainBytes: Int64 = stagedBytes
        let extrasBytes: Int64 = 0
        let shrinkPlan = VideoDiscPlanner.planDVD9ToDVD5Shrink(
            mainFeatureBytes: mainBytes,
            menusAndExtrasBytes: extrasBytes,
            preserveMenusAndExtras: store.preserveMenusAndExtras
        )

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "film.stack.fill")
                    .foregroundStyle(store.activeAccent)
                Text("VIDEO BITRATE BUDGET")
                    .font(.system(size: 11, weight: .heavy, design: .monospaced))
                Spacer()
                Button {
                    let summary = """
                    MEDIUM: \(medium.rawValue) (\(medium.totalSectors) LBA sectors / \(medium.capacityBytes) B)
                    TARGET VIDEO BITRATE: \(budget.targetVideoKbps) kbps (Max Ceiling: \(budget.maxHardwareCeilingKbps) kbps)
                    VBV BUFFER: \(budget.vbvBufferKilobits) kilobits • Audio: \(budget.audioBitrateKbps) kbps
                    DVD-9 -> DVD-5 SHRINK RATIO: \(String(format: "%.1f%%", shrinkPlan.requantizationRatio * 100.0))
                    ESTIMATED OUTPUT: \(shrinkPlan.estimatedOutputBytes) bytes (Preserve Menus: \(shrinkPlan.preserveMenusAndExtras))
                    """
                    OSDesktopBridge.copyTextToClipboard(summary)
                } label: {
                    Label("Copy Budget", systemImage: "doc.on.doc")
                        .font(.caption.bold())
                }
                .buttonStyle(.borderedProminent)
                .tint(store.activeAccent)
            }

            Divider()

            VStack(alignment: .leading, spacing: 5) {
                Text("• Disc            : \(medium.rawValue) (\(medium.totalSectors) sectors of 2,048 bytes)")
                Text("• Video bitrate   : \(budget.targetVideoKbps) kbps (the format allows up to \(budget.maxHardwareCeilingKbps) kbps)")
                    .foregroundStyle(store.activeAccent)
                Text("• Decoder buffer  : \(budget.vbvBufferKilobits) kilobits • Audio: \(budget.audioBitrateKbps) kbps")
                Text(verbatim: String(format: KroutonL10n.tr("• Room for video  : %.2f GB (about %.1f%% of the disc)"), Double(budget.usableVideoBytes) / 1_000_000_000.0, budget.estimatedDiscFillRatio * 100.0))
                    .foregroundStyle(.green)
            }
            .font(.system(size: 11, design: .monospaced))

            Divider()

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Image(systemName: "arrow.down.right.and.arrow.up.left")
                        .foregroundStyle(.orange)
                    Text("SHRINKING A DVD-9 (8.5 GB) TO FIT A DVD-5 (4.7 GB): ESTIMATE")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.orange)
                }
                Text(verbatim: String(format: KroutonL10n.tr("• Main feature kept at : %.1f%% of its size (shrink %@)"), shrinkPlan.requantizationRatio * 100.0, store.fitToDiscDVD9Shrink ? KroutonL10n.tr("on") : KroutonL10n.tr("off")))
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                Text(verbatim: String(format: KroutonL10n.tr("• Menus and extras     : %@ (%.2f GB on the source)"), shrinkPlan.preserveMenusAndExtras ? KroutonL10n.tr("kept") : KroutonL10n.tr("removed (the disc plays every title in order)"), Double(shrinkPlan.sourceMenusAndExtrasBytes) / 1_000_000_000.0))
                    .font(.system(size: 10, design: .monospaced))
                Text(verbatim: String(format: KroutonL10n.tr("• Shrunk video         : %.3f GB of the %.3f GB a DVD-5 holds"), Double(shrinkPlan.estimatedOutputBytes) / 1_000_000_000.0, Double(shrinkPlan.targetUsableDVD5Bytes) / 1_000_000_000.0))
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.secondary)
            }
            .padding(8)
            .background(Color.black.opacity(0.20))
            .clipShape(RoundedRectangle(cornerRadius: 6))

            let totalSectors = max(0, stagedBytes / 2048)
            let sampleCells: [DVD9CellDescriptor] = store.stagedFiles.enumerated().map { idx, entry in
                let sectors = max(1, entry.byteSize / 2048)
                return DVD9CellDescriptor(cellID: idx + 1, originalStartSectorLBA: 0, originalSectorCount: sectors, hadDualLayerBreakPause: totalSectors > 2_086_912 && idx == 0)
            }
            let blueprint = VideoDiscPlanner.buildDVD9ToDVD5MenuShrinkBlueprint(
                menuVobBytes: extrasBytes,
                preserveMenus: store.preserveMenusAndExtras,
                sourceCells: sampleCells
            )

            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: "menubar.rectangle")
                        .foregroundStyle(.cyan)
                    Text("MENUS, .IFO POINTERS AND THE LAYER BREAK: ESTIMATE")
                        .font(.system(size: 10, weight: .heavy, design: .monospaced))
                        .foregroundStyle(.cyan)
                }
                Text("• Menu buttons and highlights : copied as they are (menu video at \(Int(blueprint.menuVobRetentionRatio * 100))%)")
                    .font(.system(size: 10, weight: .bold, design: .monospaced))
                    .foregroundStyle(.green)
                Text("• VTS_01_0.IFO / .BUP pointers : \(blueprint.relinkedCells.count) cells pointed at their new sectors")
                    .font(.system(size: 10, design: .monospaced))
                Text("• Layer break                  : \(blueprint.layerBreakPauseRemoved ? "its pause is removed, as a DVD-5 has one layer" : "none")")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(store.activeAccent)
            }
            .padding(8)
            .background(Color.black.opacity(0.20))
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .padding(14)
        .frame(width: 575)
    }

}

// MARK: - CD-Text Counter Colors

extension CDTextUsage.Level {
    /// The color of a CD-Text pack count, the same in the deck footer and the cue inspector:
    /// green when it fits, orange when nearly full, red when it doesn't fit.
    var counterColor: Color {
        switch self {
        case .fits: Color.green
        case .nearlyFull: Color.orange
        case .over: Color.red
        }
    }
}
