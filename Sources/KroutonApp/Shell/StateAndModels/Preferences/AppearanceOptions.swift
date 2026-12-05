import Foundation
import SwiftUI

// MARK: - Appearance Options

/// One accent colour in Settings › General, with its shades for dark and light mode and the
/// text colour that reads on it. `id` is what the preference stores; -1 is Multicolor, which
/// follows the system accent.
struct AccentColorPreset: Identifiable, Hashable, Sendable {
    let id: Int
    let swatchColor: Color
    let darkAccent: Color
    let lightAccent: Color
    let darkOnAccentText: Color
    let lightOnAccentText: Color
    let isMonochrome: Bool

    func effectiveAccent(for scheme: ColorScheme?) -> Color {
        scheme == .light ? lightAccent : darkAccent
    }

    func effectiveOnAccentText(for scheme: ColorScheme?) -> Color {
        scheme == .light ? lightOnAccentText : darkOnAccentText
    }

    static let allPresets: [AccentColorPreset] = [
        // -1: Multicolor (macOS System Settings Rainbow Wheel)
        AccentColorPreset(id: -1, swatchColor: Color.blue, darkAccent: Color(red: 0.32, green: 0.62, blue: 0.98), lightAccent: Color(red: 0.0, green: 0.44, blue: 0.92), darkOnAccentText: .white, lightOnAccentText: .white, isMonochrome: false),
        // 0: Red
        AccentColorPreset(id: 0, swatchColor: Color(red: 0.90, green: 0.23, blue: 0.23), darkAccent: Color(red: 0.92, green: 0.26, blue: 0.26), lightAccent: Color(red: 0.82, green: 0.16, blue: 0.16), darkOnAccentText: .white, lightOnAccentText: .white, isMonochrome: false),
        // 1: Orange
        AccentColorPreset(id: 1, swatchColor: Color.orange, darkAccent: Color.orange, lightAccent: Color(red: 0.88, green: 0.44, blue: 0.04), darkOnAccentText: .white, lightOnAccentText: .white, isMonochrome: false),
        // 2: High-Contrast Gold / Yellow (Dark text on bright amber-gold in Dark mode; deep warm gold in Light mode)
        AccentColorPreset(id: 2, swatchColor: Color(red: 0.96, green: 0.78, blue: 0.12), darkAccent: Color(red: 0.95, green: 0.76, blue: 0.14), lightAccent: Color(red: 0.76, green: 0.53, blue: 0.02), darkOnAccentText: Color.black.opacity(0.88), lightOnAccentText: .white, isMonochrome: false),
        // 3: Green
        AccentColorPreset(id: 3, swatchColor: Color.green, darkAccent: Color(red: 0.18, green: 0.78, blue: 0.36), lightAccent: Color(red: 0.12, green: 0.62, blue: 0.26), darkOnAccentText: .white, lightOnAccentText: .white, isMonochrome: false),
        // 4: Cyan / Teal
        AccentColorPreset(id: 4, swatchColor: Color(red: 0.08, green: 0.82, blue: 0.68), darkAccent: Color(red: 0.08, green: 0.82, blue: 0.68), lightAccent: Color(red: 0.05, green: 0.68, blue: 0.55), darkOnAccentText: Color.black.opacity(0.88), lightOnAccentText: .white, isMonochrome: false),
        // 5: 405nm Laser Blue
        AccentColorPreset(id: 5, swatchColor: Color.blue, darkAccent: Color.blue, lightAccent: Color(red: 0.0, green: 0.40, blue: 0.88), darkOnAccentText: .white, lightOnAccentText: .white, isMonochrome: false),
        // 6: Slate Blue
        AccentColorPreset(id: 6, swatchColor: Color(red: 0.35, green: 0.52, blue: 0.78), darkAccent: Color(red: 0.38, green: 0.56, blue: 0.84), lightAccent: Color(red: 0.24, green: 0.42, blue: 0.68), darkOnAccentText: .white, lightOnAccentText: .white, isMonochrome: false),
        // 7: Indigo / Violet
        AccentColorPreset(id: 7, swatchColor: Color.indigo, darkAccent: Color(red: 0.46, green: 0.42, blue: 0.92), lightAccent: Color.indigo, darkOnAccentText: .white, lightOnAccentText: .white, isMonochrome: false),
        // 8: Krouton Brown (the default)
        AccentColorPreset(id: 8, swatchColor: Color(red: 0.64, green: 0.42, blue: 0.24), darkAccent: Color(red: 0.72, green: 0.49, blue: 0.30), lightAccent: Color(red: 0.52, green: 0.32, blue: 0.16), darkOnAccentText: .white, lightOnAccentText: .white, isMonochrome: false),
        // 9: High-Contrast Black & White Monochrome (Silver-White w/ Black text in Dark mode; Graphite-Black w/ White text in Light mode)
        AccentColorPreset(id: 9, swatchColor: Color.primary, darkAccent: Color(white: 0.86), lightAccent: Color(white: 0.18), darkOnAccentText: Color.black.opacity(0.92), lightOnAccentText: .white, isMonochrome: true)
    ]
}

/// Light, dark, or following the system. The raw values are saved; `title` is what is shown.
enum AppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case auto = "Auto"
    case dark = "Dark"
    case light = "Light"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return KroutonL10n.tr("Auto")
        case .dark: return KroutonL10n.tr("Dark")
        case .light: return KroutonL10n.tr("Light")
        }
    }

    var sfSymbol: String {
        switch self {
        case .auto: return "circle.lefthalf.filled"
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

/// How icons are drawn (Settings › General › Icon & widget style), matching macOS's icon
/// styles. Also picks the Dock icon variant. The raw values are saved (and name the Dock icon
/// files); `title` is what is shown.
enum IconStyle: String, CaseIterable, Identifiable, Sendable {
    case defaultStyle = "Default"
    case dark = "Dark"
    case clear = "Clear"
    case tinted = "Tinted"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .defaultStyle: return KroutonL10n.tr("Default")
        case .dark: return KroutonL10n.tr("Dark")
        case .clear: return KroutonL10n.tr("Clear")
        case .tinted: return KroutonL10n.tr("Tinted")
        }
    }
}

/// The Format Chooser's row size (Settings › General › Sidebar icon size). The raw values are
/// saved; `title` is what is shown.
enum TrackIconSizeMode: String, CaseIterable, Identifiable, Sendable {
    case small = "Small"
    case medium = "Medium"
    case large = "Large"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .small: return KroutonL10n.tr("Small")
        case .medium: return KroutonL10n.tr("Medium")
        case .large: return KroutonL10n.tr("Large")
        }
    }

    var iconFontSize: CGFloat {
        switch self {
        case .small: return 12
        case .medium: return 15
        case .large: return 18
        }
    }

    var titleFontSize: CGFloat {
        switch self {
        case .small: return 11.5
        case .medium: return 12.5
        case .large: return 14.0
        }
    }

    var rowVerticalPadding: CGFloat {
        switch self {
        case .small: return 4
        case .medium: return 6
        case .large: return 9
        }
    }
}

/// The color of folder icons on the deck (Settings › General › Folder color). The raw values
/// are saved; `title` is what is shown.
enum StageFolderColorMode: String, CaseIterable, Identifiable, Sendable {
    case automatic = "Automatic"
    case classicAqua = "Classic Aqua Blue"
    case accentTinted = "Theme Accent"
    case secondaryHarmony = "Secondary Harmony"
    case amberGold = "Amber Gold"
    case graphite = "Space Gray"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return KroutonL10n.tr("Automatic")
        case .classicAqua: return KroutonL10n.tr("Classic Aqua Blue")
        case .accentTinted: return KroutonL10n.tr("Theme Accent")
        case .secondaryHarmony: return KroutonL10n.tr("Second Accent Color")
        case .amberGold: return KroutonL10n.tr("Amber Gold")
        case .graphite: return KroutonL10n.tr("Space Gray")
        }
    }

    @MainActor
    func resolvedFolderColor(accent: Color) -> Color {
        let store = StateStore.shared
        switch self {
        case .automatic:
            if let store, store.enableSecondaryAccentUITints {
                return store.activeSecondaryAccent
            }
            return accent
        case .accentTinted:
            return accent
        case .secondaryHarmony:
            return store?.activeSecondaryAccent ?? accent.perceptualSplitComplement
        case .classicAqua:
            return Color(red: 0.22, green: 0.64, blue: 0.96)
        case .amberGold:
            return Color.orange
        case .graphite:
            return Color.secondary
        }
    }
}

/// The disc label's background template. The raw values are saved in preferences and projects,
/// and never shown: no control lists the templates by name.
enum LabelTemplate: String, CaseIterable, Identifiable, Sendable {
    case synthGrid     = "Synth Technical Grid"
    case vinylGrooves  = "Concentric Workspace Rings"
    case dualHalftone  = "Split-Harmony Radial"
    case archivalSpec  = "Minimalist Archival Spec"
    var id: String { rawValue }
}

/// The languages offered in Settings › Accessibility & Language. The raw values are saved;
/// `title` is what the picker shows: each language's own name, then its name in the interface
/// language.
enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = "System Default (Auto)"
    case english = "English (US)"
    case japanese = "日本語 (Japanese)"
    case german = "Deutsch (German)"
    case french = "Français (French)"
    case spanish = "Español (Spanish)"
    case italian = "Italiano (Italian)"
    case portuguese = "Português (Brasil)"
    case dutch = "Nederlands (Dutch)"
    case chineseSimplified = "简体中文 (Chinese)"
    case korean = "한국어 (Korean)"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: return KroutonL10n.tr("System Default")
        case .english: return "English (" + KroutonL10n.tr("US") + ")"
        case .japanese: return "日本語 (" + KroutonL10n.tr("Japanese") + ")"
        case .german: return "Deutsch (" + KroutonL10n.tr("German") + ")"
        case .french: return "Français (" + KroutonL10n.tr("French") + ")"
        case .spanish: return "Español (" + KroutonL10n.tr("Spanish") + ")"
        case .italian: return "Italiano (" + KroutonL10n.tr("Italian") + ")"
        case .portuguese: return "Português (" + KroutonL10n.tr("Brazil") + ")"
        case .dutch: return "Nederlands (" + KroutonL10n.tr("Dutch") + ")"
        case .chineseSimplified: return "简体中文 (" + KroutonL10n.tr("Chinese") + ")"
        case .korean: return "한국어 (" + KroutonL10n.tr("Korean") + ")"
        }
    }

    var isoCode: String {
        switch self {
        case .system: return Locale.preferredLanguages.first?.prefix(2).lowercased() ?? "en"
        case .english: return "en"
        case .japanese: return "ja"
        case .german: return "de"
        case .french: return "fr"
        case .spanish: return "es"
        case .italian: return "it"
        case .portuguese: return "pt-BR"
        case .dutch: return "nl"
        case .chineseSimplified: return "zh-Hans"
        case .korean: return "ko"
        }
    }
}
