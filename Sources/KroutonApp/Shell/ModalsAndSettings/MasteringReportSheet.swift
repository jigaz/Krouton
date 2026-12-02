import Foundation
import OpticalCore
import RescueKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - MasteringReportSheet

/// The report shown after a destination card runs: the drive, the disc, what was written,
/// the speed and the time taken. For a disc image save (`report.savedImageFiles`), the files
/// written instead, with no drive, speed or archival rows.
struct MasteringReportSheet: View {
    let report: BurnSessionReport
    let accent: Color
    /// Expert Mode: firmware, sectors, speeds, the archival grade and the copy buttons.
    var showsExpertDetail: Bool = true
    let onDismiss: () -> Void

    /// What a normal user needs: the drive, the disc, how much was written and how long it took.
    private var plainRows: [(String, String)] {
        [
            (KroutonL10n.tr("Drive"), report.driveModel),
            (KroutonL10n.tr("Disc"), "\(report.mediaFormattedName) • \(report.volumeName)"),
            (KroutonL10n.tr("Data Written"), ByteCountFormatter.string(fromByteCount: report.bytesWritten, countStyle: .file)),
            (KroutonL10n.tr("Time Taken"), report.elapsedDurationText),
        ]
    }

    var body: some View {
        // The drive, media and speed texts come from the drive (DriveKit) and RescueKit and stay
        // as they are (open question #13); the labels and the sentences around them are translated.
        let rows: [(String, String)] = !showsExpertDetail ? plainRows : [
            (KroutonL10n.tr("Optical Drive & Firmware"), String(format: KroutonL10n.tr("%@ (FW %@)"), report.driveModel, report.firmwareRevision)),
            (KroutonL10n.tr("Media Format & Volume"), "\(report.mediaFormattedName) • \(report.volumeName)"),
            (KroutonL10n.tr("Sectors & Data Written"), String(format: KroutonL10n.tr("%lld LBA (%@)"), Int64(report.sectorsWrittenLBA),
                                                              ByteCountFormatter.string(fromByteCount: report.bytesWritten, countStyle: .file))),
            (KroutonL10n.tr("Transfer Rate (Avg / Peak)"), String(format: KroutonL10n.tr("%@ • Peak %@"), report.averageSpeedText, report.peakSpeedText)),
            (KroutonL10n.tr("Time Taken"), report.elapsedDurationText),
            (KroutonL10n.tr("Archival Quality Grade"), RescuePolicy.evaluateArchivalDiscGrade(driveModel: report.driveModel, mediaType: report.mediaFormattedName, sectorsWrittenLBA: report.sectorsWrittenLBA).summaryLine)
        ]
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: report.isSuccess ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 34)).foregroundStyle(report.isSuccess ? .green : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: report.title).font(.title2.bold())
                    Text(verbatim: report.summary).font(.body).foregroundStyle(.secondary)
                }
                Spacer()
            }
            if let files = report.savedImageFiles {
                savedFilesList(files)
            } else {
                telemetryRows(rows)
            }
            Label(verbatim: report.diagnosticAdvice, systemImage: "info.circle.fill").font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            HStack {
                if let files = report.savedImageFiles {
                    if !files.isEmpty {
                        Button(KroutonL10n.tr("Show in Finder")) { OSDesktopBridge.revealURLsInFinder(files.map(\.url)) }
                    }
                } else if showsExpertDetail {
                    expertCopyButtons
                }
                Spacer()
                Button(KroutonL10n.tr("Done")) { onDismiss() }.buttonStyle(.borderedProminent).tint(accent).keyboardShortcut(.defaultAction)
            }
        }
        // At least 400 pt tall, and taller when a long summary or advice needs it, rather than
        // squeezing the rows.
        .padding(24).frame(width: 580).frame(minHeight: 400).background(Color.kroutonWindowSurface)
    }

    // MARK: - Rows

    /// The drive, disc, speed and time rows of a burn.
    private func telemetryRows(_ rows: [(String, String)]) -> some View {
        VStack(spacing: 6) {
            ForEach(rows, id: \.0) { label, val in
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: label).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        .fixedSize()
                    Spacer(minLength: 12)
                    Text(verbatim: val).font(.system(size: 12, weight: .semibold, design: .monospaced))
                        .multilineTextAlignment(.trailing)
                }
            }
        }.padding(14).background(Color.kroutonControlSurface).clipShape(RoundedRectangle(cornerRadius: 10))
    }

    /// The files an image save wrote, with their sizes and the folder they are in.
    @ViewBuilder
    private func savedFilesList(_ files: [SavedImageFile]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if files.isEmpty {
                Text(KroutonL10n.tr("No image was written."))
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            } else {
                ForEach(files, id: \.url) { file in
                    HStack(alignment: .firstTextBaseline) {
                        Image(systemName: "doc").font(.system(size: 11)).foregroundStyle(.secondary)
                        Text(verbatim: file.name).font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 12)
                        Text(verbatim: ByteCountFormatter.string(fromByteCount: file.bytes, countStyle: .file))
                            .font(.system(size: 12, weight: .medium, design: .monospaced)).foregroundStyle(.secondary)
                    }
                }
                let folders = Set(files.map { $0.url.deletingLastPathComponent().path })
                if folders.count == 1, let folder = folders.first {
                    Text(verbatim: String(format: KroutonL10n.tr("In %@"), (folder as NSString).abbreviatingWithTildeInPath))
                        .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14).background(Color.kroutonControlSurface).clipShape(RoundedRectangle(cornerRadius: 10))
    }

    // MARK: - Expert Mode

    @ViewBuilder
    private var expertCopyButtons: some View {
        let cert = RescuePolicy.evaluateArchivalDiscGrade(driveModel: report.driveModel, mediaType: report.mediaFormattedName, sectorsWrittenLBA: report.sectorsWrittenLBA)
        Button(KroutonL10n.tr("Copy Archival Certificate")) {
            OSDesktopBridge.copyTextToClipboard(cert.certificateText)
        }
        .disabled(cert.gradeBadge == "NOT MEASURED") // no error scan yet (open question 6)
        Button(KroutonL10n.tr("Copy Telemetry Log")) {
            OSDesktopBridge.copyTextToClipboard("\(report.title)\n\(report.summary)\nSectors: \(report.sectorsWrittenLBA) LBA")
        }
    }
}
