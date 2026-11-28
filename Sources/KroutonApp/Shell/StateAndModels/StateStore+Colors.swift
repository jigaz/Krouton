import SwiftUI

// MARK: - StateStore — Second Accent
extension StateStore {
    private static func p3Color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> Color {
        if let space = CGColorSpace(name: CGColorSpace.displayP3),
           let cg = CGColor(colorSpace: space, components: [r, g, b, 1.0]) {
            return Color(cgColor: cg)
        }
        return Color(red: r, green: g, blue: b)
    }

    var resolvedColorScheme: ColorScheme {
        switch self.appearanceMode {
        case .light: return .light
        case .dark:  return .dark
        case .auto:
            let isDark = OSDesktopBridge.isSystemDarkMode()
            return isDark ? .dark : .light
        }
    }

    static func secondaryHarmonyForPresetID(_ id: Int, scheme: ColorScheme = .dark) -> Color {
        if scheme == .light {
            switch id {
            case 0:  return p3Color(0.50, 0.16, 0.84)
            case 1:  return p3Color(0.28, 0.54, 0.00)
            case 2:  return p3Color(0.14, 0.42, 0.82)
            case 3:  return p3Color(0.00, 0.44, 0.78)
            case 4:  return p3Color(0.64, 0.44, 0.00)
            case 5:  return p3Color(0.82, 0.30, 0.00)
            case 6:  return p3Color(0.76, 0.10, 0.48)
            case 7:  return p3Color(0.00, 0.54, 0.46)
            case 8:  return p3Color(0.56, 0.34, 0.10)
            case 9:  return p3Color(0.22, 0.26, 0.32)
            default: return p3Color(0.76, 0.10, 0.48)
            }
        }

        switch id {
        case 0:  return p3Color(0.78, 0.50, 1.00)
        case 1:  return p3Color(0.72, 1.00, 0.18)
        case 2:  return p3Color(0.56, 0.78, 1.00)
        case 3:  return p3Color(0.20, 0.68, 1.00)
        case 4:  return p3Color(0.98, 0.94, 0.32)
        case 5:  return p3Color(1.00, 0.48, 0.08)
        case 6:  return p3Color(0.98, 0.36, 0.76)
        case 7:  return p3Color(0.26, 0.99, 0.88)
        case 8:  return p3Color(0.98, 0.87, 0.68)
        case 9:  return p3Color(0.98, 0.99, 1.00)
        default: return p3Color(0.98, 0.36, 0.76)
        }
    }

    var activeSecondaryAccent: Color {
        let scheme = resolvedColorScheme
        if self.selectedAccentIndex >= 0 && self.selectedAccentIndex <= 9 {
            return Self.secondaryHarmonyForPresetID(self.selectedAccentIndex, scheme: scheme)
        }
        let pid = multicolorPresetID(forTaskID: selectedTaskID, category: selectedCategory)
        return Self.secondaryHarmonyForPresetID(pid, scheme: scheme)
    }

    var uiSecondaryAccent: Color {
        self.enableSecondaryAccentUITints ? activeSecondaryAccent : activeAccent
    }

    var mainPanelTintOverlay: Color {
        guard self.enableSecondaryAccentUITints else { return Color.clear }
        return activeAccent.opacity(resolvedColorScheme == .light ? 0.085 : 0.11)
    }

    var sidebarTintOverlay: Color {
        guard self.enableSecondaryAccentUITints else { return Color.clear }
        return activeAccent.opacity(resolvedColorScheme == .light ? 0.065 : 0.085)
    }

    var harmonizedCardFill: Color {
        self.enableSecondaryAccentUITints ? activeAccent.opacity(0.07) : Color.primary.opacity(0.04)
    }

    var harmonizedCardBorder: Color {
        self.enableSecondaryAccentUITints ? activeSecondaryAccent.opacity(resolvedColorScheme == .light ? 0.42 : 0.28) : Color.primary.opacity(0.08)
    }
}
