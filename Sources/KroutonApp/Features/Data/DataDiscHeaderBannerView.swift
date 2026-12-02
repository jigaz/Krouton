import OpticalCore
import SwiftUI

/// Reusable disc boundary header banner for Data & Archival multi-disc spanning,
/// mirroring Audio CD's `AudioDiscHeaderBannerView` visual language.
struct DataDiscHeaderBannerView: View {
    var store: StateStore
    let disc: PlannedDisc<StagedFileEntry>
    let totalDiscs: Int
    let medium: SpanningDiscMedium
    let hasOversizeItem: Bool
    var showRepackAction: Bool = false
    var repackTargetDiscCount: Int? = nil
    var onRepack: (() -> Void)? = nil

    var body: some View {
        let dNum = disc.number
        let usedBytes = disc.usedUnits * 2048
        let capBytes = disc.capacityUnits * 2048
        let usedStr = ByteCountFormatter.string(fromByteCount: usedBytes, countStyle: .file)
        let capStr = ByteCountFormatter.string(fromByteCount: capBytes, countStyle: .file)
        let defaultLabel = DiscVolumeMetadata.resolvedVolumeLabel(
            baseTitle: store.discVolumeTitle,
            customTitle: nil,
            discNumber: dNum,
            totalDiscs: totalDiscs
        )

        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "opticaldisc.fill")
                    .foregroundStyle(store.uiSecondaryAccent)
                Text(verbatim: String(format: KroutonL10n.tr("DISC %d OF %d (%d Items • %@ / %@)"), dNum, totalDiscs, disc.items.count, usedStr, capStr))
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundStyle(store.uiSecondaryAccent)
                Spacer()

                if hasOversizeItem {
                    Label("Exceeds single \(medium.title) capacity", systemImage: "exclamationmark.triangle.fill")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(.orange)
                }

                if disc.startedBecause == .manual, let firstItem = disc.items.first {
                    Button("Merge Into Disc \(dNum - 1)") {
                        store.toggleDataManualDiscBreak(before: firstItem.id)
                    }
                    .buttonStyle(PillButtonStyle(isOn: false))
                } else if dNum > 1 {
                    Text("Auto-Spanned (Disc \(dNum - 1) Full)")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                } else {
                    Text(verbatim: medium.title)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                Text("Disc \(dNum) Volume:").font(.caption.bold()).fixedSize()
                TextField(defaultLabel, text: store.dataDiscVolumeBinding(forDisc: dNum))
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 230)

                if dNum == 1 {
                    let secondItem = disc.items.dropFirst().first
                    if showRepackAction || secondItem != nil { Spacer() }
                    if showRepackAction {
                        Button {
                            onRepack?()
                        } label: {
                            Label(
                                verbatim: repackTargetDiscCount.map { String(format: KroutonL10n.tr("Repack to %lld Discs"), Int64($0)) }
                                    ?? KroutonL10n.tr("Repack to Use Fewer Discs"),
                                systemImage: "rectangle.compress.vertical"
                            )
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                        }
                        .buttonStyle(PillButtonStyle(isOn: false))
                        .disabled(repackTargetDiscCount == nil || onRepack == nil)
                        .help(
                            repackTargetDiscCount.map {
                                String(format: KroutonL10n.tr("Reorder staged files to fit on %lld discs"), Int64($0))
                            } ?? KroutonL10n.tr("Files already use the fewest discs possible")
                        )
                    }
                    if let secondItem {
                        Button {
                            store.toggleDataManualDiscBreak(before: secondItem.id)
                        } label: {
                            Label("Insert Disc Break", systemImage: "scissors")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .buttonStyle(PillButtonStyle(isOn: false))
                        .help("Split subsequent staged items onto Disc 2")
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            ZStack {
                Color.black.opacity(0.30)
                store.uiSecondaryAccent.opacity(0.11)
            }
        )
        .overlay(alignment: .top) {
            Rectangle().fill(store.uiSecondaryAccent.opacity(0.65)).frame(height: 1.5)
        }
        .overlay(alignment: .bottom) {
            Rectangle().fill(store.uiSecondaryAccent.opacity(0.35)).frame(height: 1)
        }
    }
}

// MARK: - Disc Size Names

extension SpanningDiscMedium {
    /// The disc size's name as shown; the raw values are saved in projects.
    var title: String {
        switch self {
        case .cd74Min650MB: return KroutonL10n.tr("CD-R 74 min / 650 MB")
        case .cd80Min700MB: return KroutonL10n.tr("CD-R 80 min / 700 MB")
        case .cd90Min800MB: return KroutonL10n.tr("CD-R 90 min / 800 MB (Overburn)")
        case .miniDVD80mm: return KroutonL10n.tr("Mini-DVD 80mm (1.46 GB)")
        case .dvd5Single: return KroutonL10n.tr("DVD-5 Single-Layer (4.7 GB)")
        case .dvd9Dual: return KroutonL10n.tr("DVD-9 Dual-Layer (8.54 GB)")
        case .bd25Single: return KroutonL10n.tr("BD-R 25 GB Single-Layer")
        case .bd50Dual: return KroutonL10n.tr("BD-R 50 GB Dual-Layer")
        case .bdxl100Triple: return KroutonL10n.tr("BDXL 100 GB Triple-Layer")
        case .bdxl128Quad: return KroutonL10n.tr("BDXL 128 GB Quad-Layer")
        }
    }
}
