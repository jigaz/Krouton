import Foundation
import Observation
import SwiftUI

// MARK: - Preference Keys

/// Every key Krouton stores in `UserDefaults`. Code reads and writes them only through
/// `Defaults`, never with a string of its own, so iCloud sync and Reset Settings
/// see every one. The raw values are stored on disk: don't change them.
enum DefaultsKey: String, CaseIterable, Sendable {
    case selectedAccentIndex = "krouton.pref.selectedAccentIndex"
    case harmonyEnabled = "krouton.pref.harmonyEnabled"
    case appearanceMode = "krouton.pref.appearanceMode"
    case iconWidgetStyle = "krouton.pref.iconWidgetStyle"
    case folderColorMode = "krouton.pref.folderColorMode"
    case sidebarIconSize = "krouton.pref.sidebarIconSize"
    case appLanguage = "krouton.pref.appLanguage"
    case useBase10Units = "krouton.pref.useBase10Units"
    case rememberLastTask = "krouton.pref.rememberLastTask"
    case labelTemplate = "krouton.pref.labelTemplate"
    case lastCategory = "krouton.pref.lastCategory"
    case lastTaskID = "krouton.pref.lastTaskID"
    case burnSetMedium = "krouton.pref.burnSetMedium"
    case notificationEvents = "krouton.pref.notificationEvents"
    case distinctDriveVoices = "krouton.pref.distinctDriveVoices"
    case menuBarStatus = "krouton.pref.menuBarStatus"
    case labelSuggestions = "krouton.pref.labelSuggestions"
    case labelPresets = "krouton.pref.labelPresets"
    /// Open and save projects in Krouton's iCloud Drive folder by default.
    case projectsInICloudDrive = "krouton.pref.projectsInICloudDrive"
    /// Whether this Mac keeps its settings in iCloud. Never synced itself.
    case syncSettingsWithICloud = "krouton.pref.syncSettingsWithICloud"
    /// macOS's own per-app language list, read when the app opens (`KroutonL10n`).
    case appleLanguages = "AppleLanguages"
}

/// Typed access to the saved preferences. `set` also hands the change to
/// `KroutonCloudSettings`, which sends it to iCloud when settings sync is on.
enum Defaults {
    static func string(for key: DefaultsKey) -> String? {
        UserDefaults.standard.string(forKey: key.rawValue)
    }
    static func bool(for key: DefaultsKey, default defaultValue: Bool = false) -> Bool {
        UserDefaults.standard.object(forKey: key.rawValue) != nil
            ? UserDefaults.standard.bool(forKey: key.rawValue)
            : defaultValue
    }
    static func integer(for key: DefaultsKey) -> Int? {
        UserDefaults.standard.object(forKey: key.rawValue) != nil
            ? UserDefaults.standard.integer(forKey: key.rawValue)
            : nil
    }
    static func set(_ value: Any?, for key: DefaultsKey) {
        UserDefaults.standard.set(value, forKey: key.rawValue)
        KroutonCloudSettings.didChange(key, to: value)
    }
    /// A value from iCloud: stored here without being sent back.
    static func setLocally(_ value: Any?, for key: DefaultsKey) {
        UserDefaults.standard.set(value, forKey: key.rawValue)
    }
    static func object(for key: DefaultsKey) -> Any? {
        UserDefaults.standard.object(forKey: key.rawValue)
    }
    static func has(_ key: DefaultsKey) -> Bool {
        UserDefaults.standard.object(forKey: key.rawValue) != nil
    }
    /// Removes every Krouton preference, so each one reads as its default again. The app's own
    /// language list goes too, which means following the system's languages from the next launch.
    static func removeAll() {
        for key in DefaultsKey.allCases { UserDefaults.standard.removeObject(forKey: key.rawValue) }
    }
}

// MARK: - AppearancePreferences

/// The sub-store for Settings › General and Accessibility & Language: appearance, accent
/// colour, icon style, language, units, VoiceOver and contrast, and whether the last session
/// reopens at launch. Loaded from and saved to `Defaults`.
@Observable
@MainActor
final class AppearancePreferences {
    var enableSecondaryAccentUITints: Bool = false
    var appearanceMode: AppearanceMode = .auto
    var selectedAccentIndex: Int = 8
    var iconWidgetStyle: IconStyle = .defaultStyle
    var folderColorMode: KroutonStageFolderColorMode = .automatic
    var sidebarIconSize: KroutonTrackIconSizeMode = .medium
    var appLanguage: AppLanguage = .english
    var voiceOverSpokenTelemetry: Bool = true
    var a11yIncreaseContrast: Bool = false
    var rememberLastTaskOnLaunch: Bool = true
    var useBase10Units: Bool = true

    init() {}

    /// Single source of truth for SwiftUI `.preferredColorScheme(...)` (`nil` when `.auto`).
    var resolvedColorScheme: ColorScheme? {
        appearanceMode.colorScheme
    }

    /// Single source of truth for concrete `.light` / `.dark` accent evaluation.
    @MainActor
    var effectiveColorScheme: ColorScheme {
        if let explicit = appearanceMode.colorScheme {
            return explicit
        }
        return KroutonOSDesktopBridge.isSystemDarkMode() ? .dark : .light
    }

    var activeLocale: Locale {
        Locale(identifier: appLanguage.isoCode)
    }

    func load() {
        if let acc = Defaults.integer(for: .selectedAccentIndex) {
            selectedAccentIndex = acc
        }
        if Defaults.has(.harmonyEnabled) {
            enableSecondaryAccentUITints = Defaults.bool(for: .harmonyEnabled)
        }
        if let rawApp = Defaults.string(for: .appearanceMode),
           let mode = AppearanceMode(rawValue: rawApp) {
            appearanceMode = mode
        }
        if let rawStyle = Defaults.string(for: .iconWidgetStyle),
           let style = IconStyle(rawValue: rawStyle) {
            iconWidgetStyle = style
        }
        if let rawFolder = Defaults.string(for: .folderColorMode),
           let fMode = KroutonStageFolderColorMode(rawValue: rawFolder) {
            folderColorMode = fMode
        }
        if let rawSize = Defaults.string(for: .sidebarIconSize),
           let sSize = KroutonTrackIconSizeMode(rawValue: rawSize) {
            sidebarIconSize = sSize
        }
        if let rawLang = Defaults.string(for: .appLanguage),
           let lang = AppLanguage(rawValue: rawLang) {
            appLanguage = lang
        }
        if Defaults.has(.useBase10Units) {
            useBase10Units = Defaults.bool(for: .useBase10Units)
        }
        if Defaults.has(.rememberLastTask) {
            rememberLastTaskOnLaunch = Defaults.bool(for: .rememberLastTask)
        }
    }

    /// Every appearance setting back to what a first launch shows.
    func resetToDefaults() {
        let fresh = AppearancePreferences()
        enableSecondaryAccentUITints = fresh.enableSecondaryAccentUITints
        appearanceMode = fresh.appearanceMode
        selectedAccentIndex = fresh.selectedAccentIndex
        iconWidgetStyle = fresh.iconWidgetStyle
        folderColorMode = fresh.folderColorMode
        sidebarIconSize = fresh.sidebarIconSize
        // The saved choice is removed, so from the next launch the app follows the system.
        appLanguage = .system
        voiceOverSpokenTelemetry = fresh.voiceOverSpokenTelemetry
        a11yIncreaseContrast = fresh.a11yIncreaseContrast
        rememberLastTaskOnLaunch = fresh.rememberLastTaskOnLaunch
        useBase10Units = fresh.useBase10Units
    }
}
