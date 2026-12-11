import AudioKit
import SwiftUI

// MARK: - MontageLoudnessBar

/// The crossfade's loudness row in the montage editor: Match Loudness (measure, apply, show the
/// figure, turn off) and the warning when the summed overlap would clip, with a one-click trim of
/// both sides. Each change goes through `onCommit`, so it is one undo step.
struct MontageLoudnessBar: View {
    let spec: TrackTransitionSpec
    let outgoingURL: URL?
    let incomingURL: URL?
    /// The transition as it is now in the project, read when a measurement returns, so edits
    /// made while it ran are kept.
    let currentSpec: () -> TrackTransitionSpec
    let onCommit: (TrackTransitionSpec) -> Void

    @State private var model = MontageLoudnessModel()

    /// What the clip check depends on; a new value starts a new prediction. Compared whole, so
    /// its fields are never read one by one (hence the Periphery ignores).
    private struct PeakInputs: Hashable {
        // periphery:ignore - part of a key compared whole.
        let spec: TrackTransitionSpec
        // periphery:ignore - part of a key compared whole.
        let outgoing: URL?
        // periphery:ignore - part of a key compared whole.
        let incoming: URL?
    }

    var body: some View {
        HStack(spacing: 8) {
            TogglePill(title: KroutonL10n.tr("Match Loudness"), isOn: spec.gainMatchOffsetDB != nil) {
                if spec.gainMatchOffsetDB != nil {
                    var updated = spec
                    updated.gainMatchOffsetDB = nil
                    model.clearNote()
                    onCommit(updated)
                } else {
                    measureAndApply()
                }
            }
            .disabled(model.isMeasuring)
            .help("Measure the loudness (ITU-R BS.1770) of the outgoing track's end and the incoming track's start, and raise or lower the incoming track in the crossfade to match")

            if model.isMeasuring {
                ProgressView()
                    .controlSize(.small)
                Text("Measuring…")
                    .kroutonReadout()
            } else if let offset = spec.gainMatchOffsetDB {
                Text(verbatim: String(format: KroutonL10n.tr("Incoming %+.1f dB to match"), offset))
                    .kroutonReadout(emphasized: true)
                Button("Measure Again") { measureAndApply() }
                    .buttonStyle(PillButtonStyle(isOn: false))
                    .help("Measure again, for example after changing the crossfade's length")
            }

            if let note = model.note {
                Text(verbatim: note)
                    .kroutonReadout()
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if let trim = model.clipTrimDB {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text(verbatim: String(format: KroutonL10n.tr("Overlap clips by +%.1f dB"), trim))
                }
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(Color.orange)
                .help("The two tracks summed in the overlap go over -0.2 dBFS with the gains as set. Nothing is lowered unless you trim")

                Button {
                    onCommit(spec.trimmingBothSides(byDB: trim))
                } label: {
                    Text(verbatim: String(format: KroutonL10n.tr("Trim Both −%.1f dB"), trim))
                }
                .buttonStyle(PillButtonStyle(isOn: true))
                .help("Lower both tracks' gain in the overlap by this much, so the sum no longer clips")
            }
        }
        .task(id: PeakInputs(spec: spec, outgoing: outgoingURL, incoming: incomingURL)) {
            // Wait for a drag to settle before predicting the peak again.
            try? await Task.sleep(for: .milliseconds(200))
            guard !Task.isCancelled else { return }
            await model.refreshPeak(spec, outgoing: outgoingURL, incoming: incomingURL)
        }
    }

    /// Measures and applies the match to the transition as it is when the measurement returns,
    /// keeping edits made meanwhile. If the crossfade's length changed, the figure was measured
    /// for another overlap, so it measures again (the decoded audio is kept, so that is quick).
    private func measureAndApply() {
        let read = currentSpec
        Task { @MainActor in
            var measured = read()
            for _ in 0..<3 {
                guard let updated = await model.match(measured, outgoing: outgoingURL, incoming: incomingURL) else { return }
                let latest = read()
                if let applied = MontageLoudnessModel.applyingMatch(
                    updated.gainMatchOffsetDB, measuredFor: measured, to: latest) {
                    onCommit(applied)
                    return
                }
                measured = latest
            }
        }
    }
}
