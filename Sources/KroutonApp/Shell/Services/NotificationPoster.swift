import Foundation
import Observation
import SwiftUI
@preconcurrency import UserNotifications

// MARK: - NotificationPoster

/// Posts the app's notifications: a macOS banner, a sound and a VoiceOver announcement, as
/// Settings › Notifications chooses for each event. There is no iPhone or Apple Watch side:
/// Krouton has no companion app, so those switches were removed.
@Observable
@MainActor
final class NotificationPoster {
    static let shared = NotificationPoster()

    var lastDispatchedBannerText: String = KroutonL10n.tr("No notifications dispatched in this session.")

    private init() {}

    func dispatchEvent(
        id eventID: String,
        title: String,
        subtitle: String,
        resultLine: String? = nil,
        driveName: String = "Optical Drive",
        store: StateStore
    ) {
        // A banner is posted once and never updates, so it carries no progress: the drive's card,
        // the menu bar and the Dock badge show that live. A finished burn adds what it measured.
        let body = resultLine.map { "\(subtitle)\n\($0)" } ?? subtitle
        let matchedRow = store.notificationMatrix.first(where: { $0.id == eventID })
        let bannerOn = matchedRow?.bannerEnabled ?? true
        let soundOn = matchedRow?.soundEnabled ?? false

        let stamp = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        if bannerOn {
            // Title and body are already localized by the caller; only punctuation joins them.
            lastDispatchedBannerText = "[\(stamp)] \(title) — \(body.replacingOccurrences(of: "\n", with: " · "))"
            postSystemNotificationIfBundled(id: eventID, title: title, body: body)
        }
        if soundOn, let sound = matchedRow?.sound {
            // A real drive gets its own pitch; tests and events without a drive don't.
            let voice = store.distinctDriveVoices && driveName != "Optical Drive" ? driveName : nil
            OSDesktopBridge.playAcousticCue(sound.cue(forDrive: voice))
        }
        if store.voiceOverSpokenTelemetry {
            store.announceForVoiceOver("\(title). \(subtitle)")
        }
    }

    private func postSystemNotificationIfBundled(id: String, title: String, body: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = title
            content.body = body
            // No banner sound: Krouton plays the event's own synth sound (dispatchEvent).
            let req = UNNotificationRequest(
                identifier: "krouton.\(id).\(UUID().uuidString)",
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(req)
        }
    }
}
