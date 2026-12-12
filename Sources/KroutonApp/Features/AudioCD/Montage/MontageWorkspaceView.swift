import AudioKit
import SwiftUI

// MARK: - MontageWorkspaceView

/// The Track Montage Editor: the end of one track and the start of the next, with the
/// crossfade or pause between them, the curve handles, and audition. Used inline under a
/// track row and in the editor's own window.
struct MontageWorkspaceView: View {
    let trackNumber: Int
    var totalTransitions: Int = 1
    let outgoingTitle: String
    let incomingTitle: String
    let spec: TrackTransitionSpec
    let outgoing: TrackAnalysis?
    let incoming: TrackAnalysis?
    /// The two tracks' files, for Match Loudness and the clip check.
    var outgoingURL: URL? = nil
    var incomingURL: URL? = nil
    var primaryColor: Color = Color(red: 0.38, green: 0.56, blue: 0.84)
    var harmonyColor: Color = Color(red: 0.98, green: 0.36, blue: 0.76)
    var isFloatingWindow: Bool = false
    /// The track this transition follows; A/B compare is kept per transition.
    var trackID: UUID? = nil
    /// The transition as it is now in the project; Match Loudness reads it when its measurement
    /// returns. Without it, the `spec` this view was drawn with.
    var currentSpec: (() -> TrackTransitionSpec)? = nil
    /// The two tracks' files as they are now in the project; Match Loudness checks them when its
    /// measurement returns. Without it, the files this view was drawn with.
    var currentPair: (() -> [URL?])? = nil
    var onStepTransition: (Int) -> Void = { _ in }
    let onPreview: (TrackTransitionSpec) -> Void
    let onCommit: (TrackTransitionSpec) -> Void
    let onAudition: () -> Void

    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var montageState = MontageWindowState.shared

    @State private var comparison = ABComparison()
    @State private var showSum = false
    @State private var superimposed = true
    @State private var highlightLoudFrames = false
    @State private var dragStartHeightScale: Double? = nil
    // periphery:ignore - the canvas's drag handlers write it through the binding.
    @State private var rubberBandSpan: Double? = nil

    /// Which transition A/B compare is comparing: the track it follows, else the spec's own ID.
    private var comparisonKey: UUID { trackID ?? spec.id }

    private var palette: MontagePalette {
        MontagePalette(outgoing: primaryColor, incoming: harmonyColor)
    }

    private var snapshot: MontageCanvasSnapshot {
        MontageCanvasSnapshot(
            spec: spec,
            outgoingTail: outgoing?.tailPeaks,
            incomingHead: incoming?.headPeaks,
            superimposed: superimposed,
            showSum: showSum,
            highlightLoudFrames: highlightLoudFrames,
            horizontalZoom: montageState.horizontalZoom,
            isMiniGhostMode: !isFloatingWindow && montageState.isFloatingWindowOpen
        )
    }

    private var peakReadout: String {
        guard let outgoing, let incoming,
              let bound = MontageOverlapMath.peakUpperBound(outgoingTail: outgoing.tailPeaks, incomingHead: incoming.headPeaks, spec: spec),
              let decibels = MontageOverlapMath.dBFS(bound) else { return "Sum peak: n/a" }
        return String(format: "Sum peak ≤ %+.1f dBFS", decibels)
    }

    private var bpmSummary: String? {
        switch (outgoing?.estimatedBPM, incoming?.estimatedBPM) {
        case let (outBPM?, inBPM?):
            return String(format: "%.0f➔%.0f BPM (Δ%+.1f)", outBPM, inBPM, inBPM - outBPM)
        case let (outBPM?, nil):
            return String(format: "Out %.0f BPM", outBPM)
        case let (nil, inBPM?):
            return String(format: "In %.0f BPM", inBPM)
        case (nil, nil):
            return nil
        }
    }

    var body: some View {
        if !isFloatingWindow && montageState.isFloatingWindowOpen {
            // 25% current height ghosted mini duplicate waveform; clicking focuses the popped-out Track Montage Editor window
            GeometryReader { proxy in
                let miniGeom = MontageCanvasGeometry(
                    size: proxy.size,
                    spec: spec,
                    horizontalZoom: montageState.horizontalZoom
                )
                MontageWaveformCanvas(snapshot: snapshot, geometry: miniGeom, palette: palette)
                    .equatable()
            }
            .frame(height: montageState.miniGhostCanvasHeight)
            .background(Color(red: 0.05, green: 0.06, blue: 0.08).opacity(0.55))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .opacity(0.58)
            .contentShape(Rectangle())
            .onTapGesture {
                openWindow(id: "track-montage")
                NSApp.activate(ignoringOtherApps: true)
            }
            .help("Click to bring the popped-out Track Montage Editor window to the front")
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                MontageHeaderBar(
                    trackNumber: trackNumber,
                    totalTransitions: totalTransitions,
                    snapshot: snapshot,
                    peakReadout: peakReadout,
                    bpmReadout: bpmSummary,
                    activeSlot: comparison.active(for: comparisonKey, incoming: incomingURL),
                    primaryColor: primaryColor,
                    isFloatingWindow: isFloatingWindow,
                    onSelectMode: { mode in
                        if mode == .crossfade {
                            montageState.horizontalZoom = 3.0
                        }
                        onCommit(spec.switched(to: mode))
                    },
                    onReset: {
                        var reset = TrackTransitionSpec()
                        reset.id = spec.id
                        switch snapshot.mode {
                        case .crossfade:
                            reset.overlapSeconds = 2.5
                            reset.pregapSeconds = 0
                        case .gap:
                            reset.overlapSeconds = 0
                            reset.pregapSeconds = 2.0
                        case .gapless:
                            reset.overlapSeconds = 0
                            reset.pregapSeconds = 0
                        }
                        onCommit(reset)
                    },
                    onSelectSlot: {
                        onCommit(comparison.switchSlot(to: $0, current: spec, transition: comparisonKey, incoming: incomingURL))
                    },
                    onAddSubIndex: {
                        var updated = spec
                        let existing = updated.subIndexRatios
                        let candidate = existing.isEmpty ? 0.22 : min(0.92, (existing.last ?? 0.22) + 0.16)
                        updated.subIndexRatios.append(candidate)
                        updated.subIndexRatios.sort()
                        onCommit(updated)
                    },
                    onStepTransition: onStepTransition,
                    onToggleFloatingWindow: {
                        if isFloatingWindow {
                            montageState.animatePopOut(openingFloating: false) {
                                montageState.isFloatingWindowOpen = false
                                dismissWindow(id: "track-montage")
                            }
                        } else {
                            openWindow(id: "track-montage")
                            montageState.animatePopOut(openingFloating: true) {
                                montageState.isFloatingWindowOpen = true
                            }
                        }
                    }
                )

                if isFloatingWindow {
                    MontageCanvasArea(
                        snapshot: snapshot,
                        palette: palette,
                        trackNumber: trackNumber,
                        outgoingTitle: outgoingTitle,
                        incomingTitle: incomingTitle,
                        outgoingBPM: outgoing?.estimatedBPM,
                        incomingBPM: incoming?.estimatedBPM,
                        rubberBandSpan: $rubberBandSpan,
                        onPreview: onPreview,
                        onCommit: onCommit
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .frame(minHeight: 110)
                } else {
                    MontageCanvasArea(
                        snapshot: snapshot,
                        palette: palette,
                        trackNumber: trackNumber,
                        outgoingTitle: outgoingTitle,
                        incomingTitle: incomingTitle,
                        outgoingBPM: outgoing?.estimatedBPM,
                        incomingBPM: incoming?.estimatedBPM,
                        rubberBandSpan: $rubberBandSpan,
                        onPreview: onPreview,
                        onCommit: onCommit
                    )
                    .frame(height: montageState.scaledCanvasHeight)

                    // Inline-only Drag Resizer Handle (50% - 200% vertical height adjustment)
                    HStack {
                        Spacer()
                        Capsule()
                            .fill(Color.secondary.opacity(0.35))
                            .frame(width: 42, height: 4)
                        Spacer()
                    }
                    .frame(height: 8)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 1)
                            .onChanged { val in
                                if dragStartHeightScale == nil {
                                    dragStartHeightScale = montageState.heightScale
                                }
                                let base = dragStartHeightScale ?? 1.0
                                let deltaScale = Double(val.translation.height / MontageWindowState.baseCanvasHeight)
                                montageState.heightScale = min(2.0, max(0.5, base + deltaScale))
                            }
                            .onEnded { _ in
                                dragStartHeightScale = nil
                            }
                    )
                    .help("Drag vertically to resize inline Track Montage Editor height")
                }

                MontageControlsBar(
                    snapshot: snapshot,
                    palette: palette,
                    superimposed: $superimposed,
                    showSum: $showSum,
                    highlightLoudFrames: $highlightLoudFrames,
                    rubberBandSpan: $rubberBandSpan,
                    onPreview: onPreview,
                    onCommit: onCommit,
                    onAudition: onAudition
                )

                if snapshot.mode == .crossfade {
                    MontageLoudnessBar(
                        spec: spec,
                        outgoingURL: outgoingURL,
                        incomingURL: incomingURL,
                        currentSpec: currentSpec ?? { [spec] in spec },
                        currentPair: currentPair ?? { [outgoingURL, incomingURL] in [outgoingURL, incomingURL] },
                        onCommit: onCommit
                    )
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .modifier(MontagePopOutTransition(phase: montageState.popOutPhase, isFloatingSurface: isFloatingWindow))
        }
    }
}

/// A/B compare: two versions of one transition. Stepping to another transition, or a new
/// incoming track after this one, starts a new comparison, so a slot stored for one pair of
/// tracks (with its loudness match) is never written onto another.
struct ABComparison: Equatable {
    enum Slot: String, CaseIterable { case a = "A", b = "B" }
    private var transitionKey: UUID?
    private var incomingKey: URL?
    private var activeSlot: Slot = .a
    private var stored: [Slot: TrackTransitionSpec] = [:]

    /// The slot shown for the transition `key` into `incoming`: A for one not being compared.
    func active(for key: UUID, incoming: URL?) -> Slot {
        key == transitionKey && incoming == incomingKey ? activeSlot : .a
    }

    /// Stores `current` in the slot being left and returns the version in `slot`, for the
    /// transition `key` into `incoming`.
    mutating func switchSlot(
        to slot: Slot, current: TrackTransitionSpec, transition key: UUID, incoming: URL?
    ) -> TrackTransitionSpec {
        if key != transitionKey || incoming != incomingKey {
            transitionKey = key
            incomingKey = incoming
            activeSlot = .a
            stored = [:]
        }
        stored[activeSlot] = current
        activeSlot = slot
        return stored[slot] ?? current
    }
}
