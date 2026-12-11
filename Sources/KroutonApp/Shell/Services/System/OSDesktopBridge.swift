import Foundation
import SwiftUI
import os

// MARK: - OSDesktopBridge (desktop services; AppKit calls go through AppKitBridge)

enum OSDesktopBridge {
    /// Brings Krouton in front of other apps, as clicking its Dock icon does.
    @MainActor
    static func bringKroutonForward() {
        AppKitBridge.activate()
    }

    static func playAcousticCue(_ cue: SoundCue = .warning) {
        SoundCuePlayer.shared.play(cue)
        let role = cue.hapticRole
        Task { @MainActor in HapticPulse.shared.fire(role) }
    }

    @MainActor
    static func copyTextToClipboard(_ text: String) {
        AppKitBridge.copyToClipboard(text)
    }

    @MainActor
    static func revealInFinder(url: URL) {
        revealURLsInFinder([url])
    }

    @MainActor
    static func revealURLsInFinder(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        AppKitBridge.selectInFinder(urls)
    }

    /// Opens the folder itself in Finder (SwiftUI's openURL does this for a folder).
    @MainActor
    static func revealFolderInFinder(path: String) {
        EnvironmentValues().openURL(URL(fileURLWithPath: path, isDirectory: true))
    }

    /// Opens a file in the app macOS has set to open it (SwiftUI's openURL, as double-clicking
    /// it in Finder would), such as an audio track in the default player.
    @MainActor
    static func openInDefaultApp(url: URL) {
        EnvironmentValues().openURL(url)
    }

    static func isSystemDarkMode() -> Bool {
        UserDefaults.standard.string(forKey: "AppleInterfaceStyle") == "Dark"
    }

    static func postVoiceOverAnnouncement(_ message: String) {
        Task { @MainActor in AccessibilityNotification.Announcement(message).post() }
    }

    static var didBecomeActiveNotification: Notification.Name { Notification.Name("KroutonDidBecomeActive") }
    static var didResignActiveNotification: Notification.Name { Notification.Name("KroutonDidResignActive") }

}
