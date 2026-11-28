import AudioKit
import SwiftUI

// MARK: - Splice Drag Modifier

struct SpliceDragModifier: ViewModifier {
    let spec: TrackTransitionSpec
    @Binding var hoverPoint: CGPoint?
    @Binding var activeTarget: SpliceDragTarget?
    @Binding var hoveredHiddenMidTarget: SpliceDragTarget?
    let geometry: SpliceCanvasGeometry
    @Binding var rubberBandSpan: Double?
    let onPreview: (TrackTransitionSpec) -> Void
    let onCommit: (_ old: TrackTransitionSpec, _ new: TrackTransitionSpec) -> Void

    @State private var session: SpliceDragSession?
    @State private var hovered: SpliceDragTarget?
    @State private var fineControl = false

    func body(content: Content) -> some View {
        let base = content
            .contentShape(Rectangle())
            .gesture(dragGesture)
            .simultaneousGesture(doubleTapResetGesture)
            .simultaneousGesture(singleTapSpawnMidHandleGesture)
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let point):
                    hoverPoint = point
                    let hit = geometry.hitTest(point)
                    hovered = hit
                    activeTarget = session?.target ?? hit
                    hoveredHiddenMidTarget = (spec.isCrossfading && hit == .curveBody)
                        ? geometry.hitTestHiddenMidCurveVicinity(point)
                        : nil
                case .ended:
                    hoverPoint = nil
                    hovered = nil
                    activeTarget = session?.target
                    hoveredHiddenMidTarget = nil
                }
            }
        if #available(macOS 15.0, *) {
            base
                .onModifierKeysChanged(mask: .option) { _, new in fineControl = new.contains(.option) }
                .pointerStyle(pointerStyle(for: session?.target ?? hovered ?? hoveredHiddenMidTarget))
        } else {
            base
        }
    }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 2, coordinateSpace: .local)
            .onChanged { value in
                hoverPoint = value.location
                if session == nil {
                    session = SpliceDragSession(start: value.startLocation, spec: spec, geometry: geometry)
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
    private var singleTapSpawnMidHandleGesture: some Gesture {
        SpatialTapGesture(count: 1, coordinateSpace: .local)
            .onEnded { event in
                guard spec.isCrossfading,
                      let hiddenTarget = geometry.hitTestHiddenMidCurveVicinity(event.location) else { return }
                let old = spec
                var updated = spec
                switch hiddenTarget {
                case .fadeOutMidHandle:
                    if updated.fadeOutMidTrim == nil { updated.fadeOutMidTrim = 0.0 }
                case .fadeOutQ3Handle:
                    if updated.fadeOutThreeQuarterTrim == nil { updated.fadeOutThreeQuarterTrim = 0.0 }
                case .fadeInQ1Handle:
                    if updated.fadeInQuarterTrim == nil { updated.fadeInQuarterTrim = 0.0 }
                case .fadeInMidHandle:
                    if updated.fadeInMidTrim == nil { updated.fadeInMidTrim = 0.0 }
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
                case .fadeOutMidHandle?:
                    updated.fadeOutMidTrim = nil
                case .fadeOutQ3Handle?:
                    updated.fadeOutThreeQuarterTrim = nil
                case .fadeInQ1Handle?:
                    updated.fadeInQuarterTrim = nil
                case .fadeInMidHandle?:
                    updated.fadeInMidTrim = nil
                case .indexFlag?:
                    updated.spliceIndex01Ratio = 0.50
                case .subIndexFlag(let idx)?:
                    if updated.subIndexRatios.indices.contains(idx) {
                        updated.subIndexRatios.remove(at: idx)
                    }
                case .fadeOutRail?, .fadeInRail?:
                    if updated.isCrossfading { updated.overlapSeconds = 2.5 }
                    else if updated.preGapSeconds > 0.01 { updated.preGapSeconds = 2.0 }
                case .curveBody?, nil:
                    updated.curveTension = 0.0
                    updated.spliceIndex01Ratio = 0.50
                }
                if updated != old {
                    onCommit(old, updated)
                }
            }
    }

    @available(macOS 15.0, *)
    private func pointerStyle(for target: SpliceDragTarget?) -> PointerStyle? {
        switch target {
        case .indexFlag?, .subIndexFlag?, .fadeOutRail?, .fadeInRail?: return .columnResize
        case .fadeOutMidHandle?, .fadeOutQ3Handle?, .fadeInQ1Handle?, .fadeInMidHandle?: return .rowResize
        case .curveBody?: return session == nil ? .grabIdle : .grabActive
        case nil: return nil
        }
    }
}
