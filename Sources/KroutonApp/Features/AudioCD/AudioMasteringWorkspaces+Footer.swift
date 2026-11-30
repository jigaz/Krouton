import AudioKit
import Foundation
import SwiftUI

// MARK: - Red Book Audio CD Track Table Footer

extension RedBookAudioWorkspaceView {
    /// One line when it fits; otherwise the CD-Text status moves to a second line.
    var bottomTransportFooter: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                footerTrackSummary
                Spacer(minLength: 8)
                footerAuditionButton
                Spacer(minLength: 8)
                footerCDTextStatus
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 12) {
                    footerTrackSummary
                    Spacer(minLength: 8)
                    footerAuditionButton
                }
                footerCDTextStatus
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 6)
        .background(Color.primary.opacity(0.04))
    }

    @ViewBuilder
    var footerTrackSummary: some View {
        let spans = project.discPlan().discs
        HStack(spacing: 12) {
            if let totalFrames = project.totalFrames {
                Text("\(project.tracks.count) Tracks across \(spans.count) Disc\(spans.count == 1 ? "" : "s") • \(RedBookAudio.formatFramesToMMSSFF(totalFrames)) Total")
                    .kroutonReadout(emphasised: spans.count > 1)
            } else {
                Text("\(project.tracks.count) Tracks • Analyzing length…")
                    .kroutonReadout()
            }

            Text("• Drag ≡ to reorder")
                .font(.system(size: 9.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }

    var footerAuditionButton: some View {
        Button {
            guard let first = project.tracks.first else { return }
            let second = project.track(after: first.id)
            auditioner.startTransitionAudition(
                trackID: first.id,
                outgoingURL: first.source,
                incomingURL: second?.source,
                spec: controller.transition(after: first.id),
                suppressedAtDiscBoundary: controller.isTransitionSuppressedByDiscBreak(after: first.id)
            )
        } label: {
            Image(systemName: auditioner.isPlaying ? "stop.fill" : "play.fill")
                .font(.system(size: 10, weight: .bold))
                .frame(width: 26, height: 20)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    @ViewBuilder
    var footerCDTextStatus: some View {
        let cdTextBlock = project.compileCDTextBlock()
        let packCount = cdTextBlock?.packs.count ?? 0
        let warningCount = cdTextBlock?.warnings.count ?? 0
        if project.writeCDText {
            HStack(spacing: 6) {
                Circle()
                    .fill(packCount > 240 ? Color.orange : Color.green)
                    .frame(width: 6, height: 6)
                Text("CD-TEXT: \(packCount)/255 Packs • ISO-8859-1\(warningCount > 0 ? " (\(warningCount) folded)" : "")")
                    .kroutonReadout()
                    .lineLimit(1)
            }
        }
    }
}
