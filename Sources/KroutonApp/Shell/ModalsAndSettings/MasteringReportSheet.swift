import Foundation
import LabelKit
import OpticalCore
import RescueKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - MasteringReportSheet

/// The report shown after a destination card runs: the drive, the disc, what was written,
/// the speed and the time taken.
struct MasteringReportSheet: View {
    let report: BurnSessionReport
    let accent: Color
    let onDismiss: () -> Void

    var body: some View {
        let rows: [(String, String)] = [
            ("Optical Drive & Firmware", "\(report.driveModel) (FW \(report.firmwareRevision))"),
            ("Media Format & Volume", "\(report.mediaFormattedName) • \(report.volumeName)"),
            ("Sectors & Data Written", "\(report.sectorsWrittenLBA) LBA (\(ByteCountFormatter.string(fromByteCount: report.bytesWritten, countStyle: .file)))"),
            ("Transfer Rate (Avg / Peak)", "\(report.averageSpeedText) • Peak \(report.peakSpeedText)"),
            ("Time Taken", report.elapsedDurationText),
            ("Archival Quality Grade", LabelGeometry.evaluateArchivalDiscGrade(driveModel: report.driveModel, mediaType: report.mediaFormattedName, sectorsWrittenLBA: report.sectorsWrittenLBA).summaryLine)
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
            VStack(spacing: 6) {
                ForEach(rows, id: \.0) { label, val in
                    HStack {
                        Text(verbatim: label).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                        Spacer()
                        Text(verbatim: val).font(.system(size: 12, weight: .semibold, design: .monospaced))
                    }
                }
            }.padding(14).background(Color.kroutonControlSurface).clipShape(RoundedRectangle(cornerRadius: 10))
            Label(report.diagnosticAdvice, systemImage: "info.circle.fill").font(.callout).foregroundStyle(.secondary)
            Spacer()
            HStack {
                let cert = LabelGeometry.evaluateArchivalDiscGrade(driveModel: report.driveModel, mediaType: report.mediaFormattedName, sectorsWrittenLBA: report.sectorsWrittenLBA)
                Button(KroutonL10n.tr("Copy Archival Certificate")) {
                    OSDesktopBridge.copyTextToClipboard(cert.certificateText)
                }
                .disabled(cert.gradeBadge == "NOT MEASURED") // no error scan yet (open question 6)
                Button(KroutonL10n.tr("Copy Telemetry Log")) {
                    OSDesktopBridge.copyTextToClipboard("\(report.title)\n\(report.summary)\nSectors: \(report.sectorsWrittenLBA) LBA")
                }
                Spacer()
                Button(KroutonL10n.tr("Done")) { onDismiss() }.buttonStyle(.borderedProminent).tint(accent).keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 580, height: 400).background(Color.kroutonWindowSurface)
    }
}
