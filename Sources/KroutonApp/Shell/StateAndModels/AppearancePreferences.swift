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
    case trackpadHaptics = "krouton.pref.trackpadHaptics"
    case menuBarStatus = "krouton.pref.menuBarStatus"
    case labelSuggestions = "krouton.pref.labelSuggestions"
    case labelPresets = "krouton.pref.labelPresets"
    /// Settings › General › Expert Mode: show the technical detail (standards, encodings, LBA and
    /// pack counts, byte sizes, expert-only controls) that the normal interface leaves out.
    case expertMode = "krouton.pref.expertMode"
    /// Settings › Format Chooser: the formats shown or hidden in the Format Chooser column,
    /// as the differences from the catalog's defaults (`FormatChooserStorage.swift`).
    case formatChooserVisibility = "krouton.pref.formatChooserVisibility"
    /// The pane's filter, its sort (column and direction) and its selected rows. This Mac's own.
    case formatChooserFilter = "krouton.pref.formatChooserFilter"
    case formatChooserSort = "krouton.pref.formatChooserSort"
    case formatChooserSelection = "krouton.pref.formatChooserSelection"
    /// The pane's column order and widths, saved by the table itself (`@AppStorage`). The raw
    /// value is the key earlier versions used, so a saved layout carries over. This Mac's own.
    case formatChooserColumns = "KroutonFormatTableColumnCustomization"
    /// Open and save projects in Krouton's iCloud Drive folder by default.
    case projectsInICloudDrive = "krouton.pref.projectsInICloudDrive"
    /// Whether this Mac keeps its settings in iCloud. Never synced itself.
    case syncSettingsWithICloud = "krouton.pref.syncSettingsWithICloud"
    /// macOS's own per-app language list, read when the app opens (`KroutonL10n`).
    case appleLanguages = "AppleLanguages"
}

// MARK: - Preference Stores

/// A key-value store preferences can live in: `UserDefaults` on this Mac, iCloud's key-value
/// store, or a dictionary in the tests.
protocol PreferenceStore: AnyObject {
    func object(forKey key: String) -> Any?
    func set(_ value: Any?, forKey key: String)
    func removeObject(forKey key: String)
}

extension UserDefaults: PreferenceStore {}
extension NSUbiquitousKeyValueStore: PreferenceStore {}

/// Where `Defaults` reads and writes: this Mac's store, and iCloud's for settings sync. iCloud's
/// store is fetched only when a value goes there, so a copy that never syncs never opens it.
/// The app uses `standard`; the tests pass stores of their own.
struct PreferenceStorage {
    let local: any PreferenceStore
    let cloud: () -> any PreferenceStore

    init(local: any PreferenceStore, cloud: @escaping () -> any PreferenceStore) {
        self.local = local
        self.cloud = cloud
    }

    /// `UserDefaults.standard` and `NSUbiquitousKeyValueStore.default`.
    static var standard: PreferenceStorage {
        PreferenceStorage(local: UserDefaults.standard, cloud: { NSUbiquitousKeyValueStore.default })
    }

    func string(for key: DefaultsKey) -> String? {
        local.object(forKey: key.rawValue) as? String
    }
    func bool(for key: DefaultsKey, default defaultValue: Bool = false) -> Bool {
        guard let value = local.object(forKey: key.rawValue) else { return defaultValue }
        return (value as? NSNumber)?.boolValue ?? defaultValue
    }
    func integer(for key: DefaultsKey) -> Int? {
        (local.object(forKey: key.rawValue) as? NSNumber)?.intValue
    }
    func set(_ value: Any?, for key: DefaultsKey) {
        local.set(value, forKey: key.rawValue)
        CloudSettings.didChange(key, to: value, in: self)
    }
    /// A value from iCloud: stored here without being sent back.
    func setLocally(_ value: Any?, for key: DefaultsKey) {
        local.set(value, forKey: key.rawValue)
    }
    func object(for key: DefaultsKey) -> Any? {
        local.object(forKey: key.rawValue)
    }
    func has(_ key: DefaultsKey) -> Bool {
        local.object(forKey: key.rawValue) != nil
    }
    func removeAll() {
        for key in DefaultsKey.allCases { local.removeObject(forKey: key.rawValue) }
    }
}

/// Typed access to the saved preferences, in `PreferenceStorage.standard`. `set` also hands the
/// change to `CloudSettings`, which sends it to iCloud when settings sync is on.
enum Defaults {
    static func string(for key: DefaultsKey) -> String? {
        PreferenceStorage.standard.string(for: key)
    }
    static func bool(for key: DefaultsKey, default defaultValue: Bool = false) -> Bool {
        PreferenceStorage.standard.bool(for: key, default: defaultValue)
    }
    static func integer(for key: DefaultsKey) -> Int? {
        PreferenceStorage.standard.integer(for: key)
    }
    static func set(_ value: Any?, for key: DefaultsKey) {
        PreferenceStorage.standard.set(value, for: key)
    }
    /// A value from iCloud: stored here without being sent back.
    static func setLocally(_ value: Any?, for key: DefaultsKey) {
        PreferenceStorage.standard.setLocally(value, for: key)
    }
    static func has(_ key: DefaultsKey) -> Bool {
        PreferenceStorage.standard.has(key)
    }
    /// Removes every Krouton preference, so each one reads as its default again. The app's own
    /// language list goes too, which means following the system's languages from the next launch.
    static func removeAll() {
        PreferenceStorage.standard.removeAll()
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
    var folderColorMode: StageFolderColorMode = .automatic
    var sidebarIconSize: TrackIconSizeMode = .medium
    var appLanguage: AppLanguage = .english
    var voiceOverSpokenTelemetry: Bool = true
    var a11yIncreaseContrast: Bool = false
    var rememberLastTaskOnLaunch: Bool = true
    var useBase10Units: Bool = true

    init() {}


    /// Single source of truth for concrete `.light` / `.dark` accent evaluation.
    @MainActor
    var effectiveColorScheme: ColorScheme {
        if let explicit = appearanceMode.colorScheme {
            return explicit
        }
        return OSDesktopBridge.isSystemDarkMode() ? .dark : .light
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
           let fMode = StageFolderColorMode(rawValue: rawFolder) {
            folderColorMode = fMode
        }
        if let rawSize = Defaults.string(for: .sidebarIconSize),
           let sSize = TrackIconSizeMode(rawValue: rawSize) {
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
