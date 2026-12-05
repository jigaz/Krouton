import AudioKit
import SwiftUI

// MARK: - Montage Drag Modifier

struct MontageDragModifier: ViewModifier {
    let spec: TrackTransitionSpec
    @Binding var hoverPoint: CGPoint?
    @Binding var activeTarget: MontageDragTarget?
    @Binding var hoveredHiddenHandle: MontageDragTarget?
    let geometry: MontageCanvasGeometry
    @Binding var rubberBandSpan: Double?
    let onPreview: (TrackTransitionSpec) -> Void
    let onCommit: (_ old: TrackTransitionSpec, _ new: TrackTransitionSpec) -> Void

    @State private var session: MontageDragSession?
    @State private var hovered: MontageDragTarget?
    @State private var fineControl = false

    func body(content: Content) -> some View {
        let base = content
            .contentShape(Rectangle())
            .gesture(dragGesture)
            .simultaneousGesture(doubleTapResetGesture)
            .simultaneousGesture(tapToShowHandleGesture)
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point):
                    hoverPoint = point
                    let hit = geometry.hitTest(point)
                    hovered = hit
                    activeTarget = session?.target ?? hit
                    hoveredHiddenHandle = (spec.isCrossfading && hit == .curveBody)
                        ? geometry.hiddenHandle(near: point)
                        : nil
                case .ended:
                    hoverPoint = nil
                    hovered = nil
                    activeTarget = session?.target
                    hoveredHiddenHandle = nil
                }
            }
        if #available(macOS 15.0, *) {
            base
                .onModifierKeysChanged(mask: .option) { _, new in fineControl = new.contains(.option) }
                .pointerStyle(pointerStyle(for: session?.target ?? hovered ?? hoveredHiddenHandle))
        } else {
            base
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .local)
            .onChanged { value in
                hoverPoint = value.location
                if session == nil {
                    session = MontageDragSession(start: value.startLocation, spec: spec, geometry: geometry)
                    if let t = session?.target, (t == .fadeOutRail || t == .fadeInRail) {
                        rubberBandSpan = max(0.75, spec.overlapSeconds)
                    }
                    activeTarget = session?.target
                }
                guard var active = session else { return }
                let updated = active.spec(location: value.location, translation: value.translation, fine: fineControl)
                session = active
                onPreview(updated)
            }
            .onEnded { _ in
                if let finished = session, finished.startSpec != spec {
                    onCommit(finished.startSpec, spec)
                }
                withAnimation(kroutonMotion(.spring(response: 0.38, dampingFraction: 0.68))) {
                    rubberBandSpan = nil
                }
                session = nil
                activeTarget = hovered
            }
    }

    /// Single-click in the hidden vicinity of the Fade-Out (t=0.25) or Fade-In (t=0.75) curve midpoint spawns that handle.
    private var tapToShowHandleGesture: some Gesture {
        SpatialTapGesture(count: 1, coordinateSpace: .local)
            .onEnded { event in
                guard spec.isCrossfading,
                      let hiddenTarget = geometry.hiddenHandle(near: event.location) else { return }
                let old = spec
                var updated = spec
                switch hiddenTarget {
                case .fadeOutQuarterHandle:
                    if updated.fadeOutQuarterTrim == nil { updated.fadeOutQuarterTrim = 0.0 }
                case .fadeOutThreeQuarterHandle:
                    if updated.fadeOutThreeQuarterTrim == nil { updated.fadeOutThreeQuarterTrim = 0.0 }
                case .fadeInQuarterHandle:
                    if updated.fadeInQuarterTrim == nil { updated.fadeInQuarterTrim = 0.0 }
                case .fadeInThreeQuarterHandle:
                    if updated.fadeInThreeQuarterTrim == nil { updated.fadeInThreeQuarterTrim = 0.0 }
                default:
                    break
                }
                if updated != old {
                    onCommit(old, updated)
                }
            }
    }

    /// Double-clicking an added mid-curve handle removes ONLY that handle and snaps that curve back to normal.
    private var doubleTapResetGesture: some Gesture {
        SpatialTapGesture(count: 2, coordinateSpace: .local)
            .onEnded { event in
                let old = spec
                var updated = spec
                switch geometry.hitTest(event.location) {
                case .fadeOutQuarterHandle?:
                    updated.fadeOutQuarterTrim = nil
                case .fadeOutThreeQuarterHandle?:
                    updated.fadeOutThreeQuarterTrim = nil
                case .fadeInQuarterHandle?:
                    updated.fadeInQuarterTrim = nil
                case .fadeInThreeQuarterHandle?:
                    updated.fadeInThreeQuarterTrim = nil
                case .indexFlag?:
                    updated.index01Ratio = 0.50
                case .subIndexFlag(let idx)?:
                    if updated.subIndexRatios.indices.contains(idx) {
                        updated.subIndexRatios.remove(at: idx)
                    }
                case .fadeOutRail?, .fadeInRail?:
                    if updated.isCrossfading { updated.overlapSeconds = 2.5 }
                    else if updated.pregapSeconds > 0.01 { updated.pregapSeconds = 2.0 }
                case .curveBody?, nil:
                    updated.curveTension = 0.0
                    updated.index01Ratio = 0.50
                }
                if updated != old {
                    onCommit(old, updated)
                }
            }
    }

    @available(macOS 15.0, *)
    private func pointerStyle(for target: MontageDragTarget?) -> PointerStyle? {
        switch target {
        case .indexFlag?, .subIndexFlag?, .fadeOutRail?, .fadeInRail?: return .columnResize
        case .fadeOutQuarterHandle?, .fadeOutThreeQuarterHandle?, .fadeInQuarterHandle?, .fadeInThreeQuarterHandle?: return .rowResize
        case .curveBody?: return session == nil ? .grabIdle : .grabActive
        case nil: return nil
        }
    }
}
