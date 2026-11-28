import AudioKit
import Observation
import SwiftUI

// MARK: - Track Montage Editor Window State

/// Whether the Track Montage Editor is in its own window, which transition it shows, and its
/// size and zoom. Shared by the inline editor and the window.
@MainActor
@Observable
final class SpliceWindowState {
    static let shared = SpliceWindowState()
    var isFloatingWindowOpen: Bool = false
    var activeTrackID: UUID? = nil
    /// The pop-out and dock animation's progress: 0 at rest, 1 mid-flight.
    var popOutPhase: Double = 0.0
    /// Vertical height multiplier: 0.50 (50%) ... 2.00 (200%), base height = 174 pt
    var heightScale: Double = 1.0
    /// Horizontal zoom factor: 3.0 (default 11.3s precision span) or 1.0 (Zoom Out 15s extended span)
    var horizontalZoom: Double = 3.0
    static let baseCanvasHeight: CGFloat = 174.0

    var scaledCanvasHeight: CGFloat {
        Self.baseCanvasHeight * CGFloat(max(0.50, min(2.00, heightScale)))
    }
    var miniGhostCanvasHeight: CGFloat {
        Self.baseCanvasHeight * 0.25
    }

    /// Triggers a GPU-composited "foosh" launch or dock animation across the inline & floating views
    func animatePopOut(openingFloating: Bool, action: @escaping @MainActor () -> Void) {
        withAnimation(kroutonMotion(.spring(response: 0.22, dampingFraction: 0.68))) {
            popOutPhase = openingFloating ? 1.0 : -1.0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.13) {
            withAnimation(kroutonMotion(.spring(response: 0.34, dampingFraction: 0.76))) {
                action()
                self.popOutPhase = 0.0
            }
        }
    }
}

/// GPU-backed Metal offscreen (`drawingGroup`) 3D perspective + scale + blur "foosh" transition modifier
struct SplicePopOutTransition: ViewModifier {
    let phase: Double
    let isFloatingSurface: Bool

    func body(content: Content) -> some View {
        let mag = abs(phase)
        let scaleX: CGFloat = 1.0 - CGFloat(mag * 0.14)
        let scaleY: CGFloat = 1.0 - CGFloat(mag * 0.32)
        let yShift: CGFloat = CGFloat(phase) * (isFloatingSurface ? 28.0 : -34.0)
        let tiltDeg: Double = phase * (isFloatingSurface ? -14.0 : 16.0)

        content
            .drawingGroup(opaque: false)
            .scaleEffect(x: max(0.5, scaleX), y: max(0.35, scaleY), anchor: .center)
            .rotation3DEffect(
                .degrees(tiltDeg),
                axis: (x: 1.0, y: 0.0, z: 0.0),
                perspective: 0.45
            )
            .offset(y: yShift)
            .blur(radius: CGFloat(mag * 6.5))
            .opacity(1.0 - mag * 0.42)
    }
}
