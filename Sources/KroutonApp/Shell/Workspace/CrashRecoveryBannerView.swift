import Foundation
import Persistence
import SwiftUI

// MARK: - Crash Recovery Banner

struct CrashRecoveryBannerView: View {
    var store: StateStore
    var recovery = CrashRecoveryController.shared

    init(store: StateStore) {
        self.store = store
    }

    var body: some View {
        VStack(spacing: 0) {
            if recovery.showCrashRecoveryPrompt {
                HStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(KroutonL10n.tr("Krouton Didn't Quit Normally"))
                            .font(.system(size: 12, weight: .bold))
                        Text(verbatim: recovery.crashReasonText.isEmpty
                             ? KroutonL10n.tr("Restore what was open last time, or start with an empty workspace?")
                             : recovery.crashReasonText)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        recovery.restoreCrashedSession(store: store)
                    } label: {
                        Label(KroutonL10n.tr("Restore Session"), systemImage: "arrow.counterclockwise.circle.fill")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .controlSize(.small)

                    Button(role: .destructive) {
                        recovery.startEmptySession(store: store)
                    } label: {
                        Label(KroutonL10n.tr("Start Empty"), systemImage: "trash.slash.fill")
                            .font(.system(size: 11, weight: .bold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.14))
                .overlay(Rectangle().fill(Color.orange.opacity(0.45)).frame(height: 1), alignment: .bottom)
            }

            if !recovery.missingStagedFilePaths.isEmpty {
                HStack(spacing: 10) {
                    Image(systemName: "folder.badge.questionmark")
                        .foregroundStyle(.yellow)
                    Text("Files from the last session that are no longer there: \(recovery.missingStagedFilePaths.map { URL(fileURLWithPath: $0).lastPathComponent }.joined(separator: ", "))")
                        .font(.system(size: 11, weight: .medium))
                    Spacer()
                    Button(KroutonL10n.tr("Dismiss")) {
                        recovery.missingStagedFilePaths.removeAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .background(Color.yellow.opacity(0.12))
            }

            if let unfinished = recovery.interruptedBurns.first {
                interruptedBurnRow(unfinished, othersWaiting: recovery.interruptedBurns.count - 1)
            }
        }
    }

    // MARK: - Interrupted Burns

    /// One burn the last run started and never finished. Dismiss closes its journal entry and
    /// shows the next one.
    private func interruptedBurnRow(_ unfinished: BurnJournalRecord, othersWaiting: Int) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "opticaldisc.fill")
                .foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 2) {
                Text("Krouton stopped while burning '\(unfinished.projectTitle)' (\(unfinished.mediaDescription)), started \(unfinished.startedText). The disc in \(unfinished.deviceName) may be incomplete.")
                    .font(.system(size: 11, weight: .semibold))
                Text(unfinished.isRewritable
                     ? KroutonL10n.tr("Erase it before using it again.")
                     : KroutonL10n.tr("A write-once disc that was cut short usually can't be used. A rewritable one can be erased and used again."))
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if othersWaiting > 0 {
                Text("\(othersWaiting) more")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            Button(KroutonL10n.tr("Dismiss")) {
                recovery.acknowledgeInterruptedBurn(unfinished)
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color.red.opacity(0.14))
    }
}

// MARK: - Journal Record Display

private extension BurnJournalRecord {
    /// When the burn started, such as "28 Nov 2026 at 14:05".
    var startedText: String { at.formatted(date: .abbreviated, time: .shortened) }
}
