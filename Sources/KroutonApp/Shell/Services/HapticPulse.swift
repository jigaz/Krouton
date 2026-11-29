import Observation
import SwiftUI

// MARK: - Trackpad Haptics

/// The trackpad haptic that goes with the sound Krouton just played. `OSDesktopBridge`
/// bumps `event` when it plays a cue; the main window plays it with `.sensoryFeedback`, which a
/// Force Touch trackpad gives while a finger rests on it. Off with Settings › Notifications ›
/// **Tap the trackpad with each sound**.
@Observable
@MainActor
final class HapticPulse {
    static let shared = HapticPulse()

    /// The last haptic asked for; `count` changes every time, so the same role plays again.
    struct Event: Equatable {
        var role: SoundCue.HapticRole
        var count: Int
    }

    private(set) var event = Event(role: .impact, count: 0)
    /// Follows `StateStore.trackpadHaptics`.
    var isEnabled = true

    private init() {}

    /// Asks the main window to play `role`'s haptic.
    func fire(_ role: SoundCue.HapticRole) {
        guard isEnabled else { return }
        event = Event(role: role, count: event.count + 1)
    }

    /// The Mac's trackpad has two haptics: a sharp tap for staging and notices, and a firmer one
    /// for a burn that finished or failed.
    static func feedback(for role: SoundCue.HapticRole) -> SensoryFeedback {
        switch role {
        case .impact: return .alignment
        case .success, .warning: return .levelChange
        }
    }
}
