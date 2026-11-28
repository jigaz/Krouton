import SwiftUI

// MARK: - Reduce Motion

/// Every animation in Krouton goes through `kroutonMotion`, so Reduce Motion (System Settings ›
/// Accessibility › Display) turns them all off: the change still happens, just without
/// movement. The setting is read from SwiftUI's environment by `ReduceMotionReader`,
/// which every window carries.
@MainActor
enum MotionPreference {
    static var reduceMotion = false
}

@MainActor
func kroutonMotion(_ animation: Animation) -> Animation? {
    MotionPreference.reduceMotion ? nil : animation
}

struct ReduceMotionReader: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .onAppear { MotionPreference.reduceMotion = reduceMotion }
            .onChange(of: reduceMotion) { _, value in MotionPreference.reduceMotion = value }
    }
}
