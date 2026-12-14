import AudioKit
import SwiftUI

// MARK: - MontageFloatingWindowView

/// Independent Floating Window View for the Track Montage Editor (Normal Resizable & Fullscreen-Capable Window)
struct MontageFloatingWindowView: View {
    var store: StateStore
    @State private var montageState = MontageWindowState.shared
    @State private var auditioner = MontageAudioAuditioner.shared

    init(store: StateStore) {
        self.store = store
    }

    private var controller: AudioProjectController { store.audioController }
    private var project: AudioProject { controller.project }

    private var resolvedTrackIndex: Int {
        if let id = montageState.activeTrackID,
           let idx = project.tracks.firstIndex(where: { $0.id == id }),
           idx < max(0, project.tracks.count - 1) {
            return idx
        }
        return 0
    }

    var body: some View {
        Group {
            if project.tracks.count >= 2 {
                let idx = resolvedTrackIndex
                let totalTransitions = max(1, project.tracks.count - 1)
                let track = project.tracks[idx]
                let trackID = track.id
                let nextTrack = project.track(after: trackID)
                let outTitle = track.title.isEmpty ? track.source.deletingPathExtension().lastPathComponent : track.title
                let inTitle = nextTrack.map { $0.title.isEmpty ? $0.source.deletingPathExtension().lastPathComponent : $0.title } ?? "Lead-Out"

                MontageWorkspaceView(
                    trackNumber: idx + 1,
                    totalTransitions: totalTransitions,
                    outgoingTitle: outTitle,
                    incomingTitle: inTitle,
                    spec: controller.transition(after: trackID),
                    outgoing: controller.readyAnalysis(trackID),
                    incoming: nextTrack.flatMap { controller.readyAnalysis($0.id) },
                    outgoingURL: track.source,
                    incomingURL: nextTrack?.source,
                    primaryColor: store.activeAccent,
                    harmonyColor: store.uiSecondaryAccent,
                    isFloatingWindow: true,
                    trackID: trackID,
                    currentSpec: { controller.transition(after: trackID) },
                    currentPair: { [controller.project.track(trackID)?.source, controller.project.track(after: trackID)?.source] },
                    onStepTransition: { delta in
                        let nextIdx = min(max(0, idx + delta), totalTransitions - 1)
                        montageState.activeTrackID = project.tracks[nextIdx].id
                    },
                    onPreview: { controller.preview($0, after: trackID) },
                    onCommit: { controller.commitTransition($0, after: trackID) },
                    onAudition: {
                        auditioner.startTransitionAudition(
                            trackID: trackID,
                            outgoingURL: track.source,
                            incomingURL: nextTrack?.source,
                            spec: controller.transition(after: trackID),
                            suppressedAtDiscBoundary: controller.isTransitionSuppressedByDiscBreak(after: trackID)
                        )
                    }
                )
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg.rectangle.fill")
                        .font(.system(size: 32))
                        .foregroundStyle(store.activeAccent)
                    Text("Track Montage Editor")
                        .font(.headline)
                    Text("Stage at least two audio tracks in the Audio CD deck to edit transitions and crossfades.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
            }
        }
        .frame(minWidth: 860, maxWidth: .infinity, minHeight: 220, maxHeight: .infinity)
        .background(Color.kroutonWindowSurface)
        .preferredColorScheme(store.resolvedColorScheme)
        .onAppear {
            montageState.isFloatingWindowOpen = true
        }
        .onDisappear {
            montageState.isFloatingWindowOpen = false
        }
    }
}
