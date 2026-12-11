import Foundation
import ImageKit
import OpticalCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - DiscImageInspectorWorkspaceView

struct DiscImageInspectorWorkspaceView: View {
    var store: StateStore
    @Binding var isDropTargeted: Bool
    let onPromptToAddFiles: () -> Void
    let onHandleFinderDrop: ([NSItemProvider]) -> Bool

    // There is no write-mode picker: `DRBurn.layout(forImageFile:)` picks the mode the image
    // needs. Verifying after the burn is the destination card's Verify switch.
    @State private var selectedDepotEntryID: UUID? = nil
    @State private var inspectedImageLBA: Int = 16
    @State private var customLBAText: String = "16"
    @State private var computedImageSHA256: String = ""
    @State private var imageActionStatusBanner: String = ""
    @State private var inspectionReport: DiscImageInspectionReport? = nil

    private var activeEntry: StagedFileEntry? {
        if let selID = selectedDepotEntryID,
           let matched = store.stagedFiles.first(where: { $0.id == selID }) {
            return matched
        }
        return store.stagedFiles.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            MasteringDeckCard(store: store) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "opticaldisc.fill").foregroundStyle(store.activeAccent)
                        Text(verbatim: store.showsExpertDetail ? KroutonL10n.tr("DISC IMAGE DEPOT • BOOT INSPECTOR, CONVERTER & SECTOR VIEWER") : KroutonL10n.tr("BURN A DISC IMAGE"))
                            .font(.system(size: 10, weight: .heavy, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
                        Spacer(minLength: 4)
                        Text(verbatim: imageActionStatusBanner.isEmpty ? (store.showsExpertDetail ? ".ISO • .DMG • .CDR • .BIN/.CUE • .IMG" : "") : "[ \(imageActionStatusBanner) ]")
                            .font(.system(size: 9, weight: .bold, design: .monospaced))
                            .foregroundStyle(imageActionStatusBanner.isEmpty ? .secondary : store.activeAccent).lineLimit(1)
                    }
                    if store.showsExpertDetail {
                        Text("Burned as it is: DiscRecording picks the write mode the image needs (disc-at-once for .cue/.bin).")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }

            ZStack {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.kroutonControlSurface)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10).strokeBorder(
                            isDropTargeted ? store.activeAccent : Color.primary.opacity(0.08),
                            style: StrokeStyle(lineWidth: isDropTargeted ? 2.5 : 1.0, dash: store.stagedFiles.isEmpty ? [6, 4] : [])
                        )
                    )

                if let entry = activeEntry {
                    VStack(alignment: .leading, spacing: 10) {
                        if store.stagedFiles.count > 1 {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(store.stagedFiles) { item in
                                        Button(verbatim: item.name) {
                                            selectedDepotEntryID = item.id
                                            computedImageSHA256 = ""
                                            refreshInspection(for: item)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                        .tint(item.id == entry.id ? store.activeAccent : .secondary)
                                    }
                                }
                            }
                        }

                        // The image's name, then its buttons, which wrap below it when the
                        // workspace is narrow.
                        FlowRow(spacing: 10, lineSpacing: 8) {
                            HStack(spacing: 10) {
                                Image(systemName: "opticaldisc.fill").font(.title2).foregroundStyle(store.activeAccent)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: entry.name).font(.headline).lineLimit(1).truncationMode(.middle)
                                    Text(verbatim: store.showsExpertDetail
                                         ? String(format: KroutonL10n.tr("%@ • %lld LBA (%@)"), entry.url.path, Int64(entry.dataSectorCount), ByteCountFormatter.string(fromByteCount: entry.byteSize, countStyle: .file))
                                         : String(format: KroutonL10n.tr("%@ • %@"), entry.url.path, ByteCountFormatter.string(fromByteCount: entry.byteSize, countStyle: .file)))
                                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                }
                            }
                            .frame(minWidth: 0, idealWidth: 260, alignment: .leading)
                            Button(verbatim: conversionButtonLabel(for: entry)) {
                                store.convertStagedBinOrIso(id: entry.id)
                                imageActionStatusBanner = String(format: KroutonL10n.tr("Converting %@…"), entry.name)
                            }
                            .buttonStyle(.borderedProminent).tint(store.activeAccent).controlSize(.small)

                            Button(KroutonL10n.tr("Mount")) {
                                // hdiutil attach runs off the main actor, as drive work Abort can stop.
                                let imageURL = inspectionReport?.resolvedBinURL ?? entry.url
                                imageActionStatusBanner = "Mounting \(entry.name)..."
                                Task { imageActionStatusBanner = await store.mountImageInFinder(imageURL) }
                            }
                            .buttonStyle(.bordered).controlSize(.small)

                            Button(KroutonL10n.tr("Verify")) {
                                // hdiutil and hashing a multi-GB image take a while: off the main actor.
                                let imageURL = entry.url
                                let hashURL = inspectionReport?.resolvedBinURL ?? entry.url
                                computedImageSHA256 = ""
                                imageActionStatusBanner = "Verifying \(entry.name)..."
                                Task {
                                    let (summary, digest) = await Task.detached(priority: .userInitiated) {
                                        (DiscImageInspector.verifyDiskImageIntegrity(url: imageURL).summary,
                                         SectorInspector.computeSHA256Hex(url: hashURL))
                                    }.value
                                    computedImageSHA256 = digest ?? ""
                                    imageActionStatusBanner = digest == nil ? "\(summary). Couldn't read the image to compute its SHA-256." : summary
                                }
                            }
                            .buttonStyle(.bordered).controlSize(.small)

                            Button(KroutonL10n.tr("Add Image...")) { onPromptToAddFiles() }.buttonStyle(.bordered).controlSize(.small)
                        }

                        if let report = inspectionReport {
                            FlowRow(spacing: 8, lineSpacing: 6) {
                                // File systems, boot standard and sector count are Expert Mode detail.
                                if store.showsExpertDetail {
                                    depotBadge(report.classification.detectedFilesystems.joined(separator: " + "), color: store.activeAccent)
                                    depotBadge(report.classification.isBootable ? String(format: KroutonL10n.tr("BOOTABLE: %@"), report.classification.bootStandard) : report.classification.bootStandard,
                                               color: report.classification.isBootable ? .green : .secondary)
                                }
                                depotBadge(String(format: KroutonL10n.tr("Target: %@"), report.classification.recommendedMediaBadge), color: .blue)
                                if store.showsExpertDetail {
                                    depotBadge(String(format: KroutonL10n.tr("%lld Sectors (2048B)"), report.classification.totalSectors2048), color: .secondary)
                                }
                            }

                            if store.showsExpertDetail, !report.cueTracks.isEmpty { cueTrackTable(report) }
                        }

                        if store.showsExpertDetail, !computedImageSHA256.isEmpty {
                            Text("SHA-256: \(computedImageSHA256)")
                                .font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(.green)
                        }

                        if store.showsExpertDetail {
                            Divider()
                            sectorHexInspector(entry)
                        } else {
                            Spacer(minLength: 0) // keeps the details at the top without the sector viewer
                        }
                    }
                    .padding(14)
                    .onAppear { refreshInspection(for: entry) }
                    .onChange(of: entry.id) { _, _ in refreshInspection(for: entry) }
                    .onChange(of: entry.name) { _, _ in refreshInspection(for: entry) }
                } else {
                    EmptyDropZoneView(
                        store: store,
                        isDropTargeted: isDropTargeted,
                        sfSymbol: "opticaldisc.fill",
                        headline: KroutonL10n.tr(store.showsExpertDetail ? "Drop .ISO, .BIN/.CUE, .DMG, .CDR, or .IMG Disc Images into the Depot" : "Drop a Disc Image to Burn"),
                        subtitle: store.showsExpertDetail ? KroutonL10n.tr("Classify ISO-9660/UDF/El Torito bootability, parse .CUE tracks, convert .BIN/.DMG/.ISO, mount in Finder, and inspect 2,048B/2,352B LBA sectors.") : KroutonL10n.tr(".iso, .dmg, .cdr, .img or .cue/.bin")
                    )
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted, perform: onHandleFinderDrop)
        }
    }

    // MARK: - Expert Mode Sections

    /// The cue sheet's tracks with their modes and start sectors (Expert Mode).
    private func cueTrackTable(_ report: DiscImageInspectionReport) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("CUE SHEET TRACK TABLE (\(report.cueTracks.count) TRACKS)")
                .font(.system(size: 9.5, weight: .bold, design: .monospaced)).foregroundStyle(.secondary)
            ForEach(report.cueTracks) { trk in
                HStack(spacing: 10) {
                    Text(verbatim: String(format: KroutonL10n.tr("Track %02d"), trk.trackNumber))
                        .font(.system(size: 10, weight: .bold, design: .monospaced))
                    Text(verbatim: trk.mode.rawValue) // A cue sheet keyword (MODE1/2352, AUDIO), the same in every language.
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(store.activeAccent)
                    Text(verbatim: trk.title).font(.caption).lineLimit(1)
                    Spacer()
                    Text("INDEX 01 LBA \(trk.index01LBA)")
                        .font(.system(size: 10, design: .monospaced)).foregroundStyle(.secondary)
                }
            }
        }
        .padding(8)
        .background(Color.black.opacity(0.16))
        .clipShape(RoundedRectangle(cornerRadius: 6))
    }

    /// Hex dumps of the image's key sectors, or any sector by number (Expert Mode).
    @ViewBuilder
    private func sectorHexInspector(_ entry: StagedFileEntry) -> some View {
        // Wraps rather than running off when the workspace is narrow.
        FlowRow(spacing: 8, lineSpacing: 6) {
            Text("Sector Hex Inspector:").font(.caption.bold())
            ForEach([(0, KroutonL10n.tr("LBA 0 (System)")), (16, KroutonL10n.tr("LBA 16 (PVD)")), (17, KroutonL10n.tr("LBA 17 (El Torito)")), (256, KroutonL10n.tr("LBA 256 (UDF)"))], id: \.0) { lba, title in
                Button(verbatim: title) {
                    inspectedImageLBA = lba
                    customLBAText = "\(lba)"
                }
                .buttonStyle(.bordered).controlSize(.mini)
                .tint(inspectedImageLBA == lba ? store.activeAccent : .secondary)
            }
            TextField("LBA", text: $customLBAText)
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 10, design: .monospaced))
                .frame(width: 72)
                .onSubmit {
                    if let val = Int(customLBAText.trimmingCharacters(in: .whitespaces)), val >= 0 {
                        inspectedImageLBA = val
                    }
                }
        }

        ScrollView {
            let dumpURL = inspectionReport?.resolvedBinURL ?? entry.url
            let rows = SectorInspector.readSectorHexDump(url: dumpURL, lba: inspectedImageLBA)
            let unavailable = SectorInspector.sectorDumpUnavailableReason(url: dumpURL, lba: inspectedImageLBA)
                ?? "Nothing could be read at LBA \(inspectedImageLBA)."
            Text(verbatim: rows.isEmpty ? unavailable : rows.map { "\($0.offsetHex)  \($0.hexBytes)  |\($0.asciiText)|" }.joined(separator: "\n"))
                .font(.system(size: 10.5, design: .monospaced))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .background(Color.black.opacity(0.28))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    private func refreshInspection(for entry: StagedFileEntry) {
        inspectionReport = DiscImageInspector.inspectImageFile(at: entry.url)
    }

    private func conversionButtonLabel(for entry: StagedFileEntry) -> String {
        let lower = entry.name.lowercased()
        if lower.hasSuffix(".bin") || lower.hasSuffix(".cue") { return KroutonL10n.tr("Extract .ISO (2048B)") }
        if lower.hasSuffix(".dmg") { return KroutonL10n.tr("Convert to .ISO") }
        return KroutonL10n.tr("Convert to .DMG")
    }

    private func depotBadge(_ text: String, color: Color) -> some View {
        Text(verbatim: text)
            .font(.system(size: 9.5, weight: .bold, design: .monospaced))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(color.opacity(0.14))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}
