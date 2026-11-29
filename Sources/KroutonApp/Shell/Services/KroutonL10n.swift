import Foundation
import SwiftUI

// MARK: - Localization

/// Krouton's interface text lives in `Resources/Localizable.xcstrings`, a String Catalog that
/// Xcode's editor opens and `Scripts/extract-strings.py` keeps in step with the code. SwiftUI
/// literals (`Text("…")`, `Button("…")`) are looked up by SwiftUI itself; `tr` is for text built
/// in code. Both follow the languages macOS gives the app, which Settings can override.
enum KroutonL10n {
    static func tr(_ key: String) -> String {
        Bundle.module.localizedString(forKey: key, value: key, table: "Localizable")
    }

    /// Sets the app's own language list, as System Settings › General › Language & Region ›
    /// Applications does. macOS reads it when the app opens, so it takes effect at the next
    /// launch. `nil` follows the system languages again.
    static func applyLanguagePreference(isoCode: String?) {
        Defaults.set(isoCode.map { [$0] }, for: .appleLanguages)
    }
}

// MARK: - Data as a control's title

/// `Text(verbatim:)` for a control that has no `verbatim:` initialiser of its own: shows a name,
/// a path or text already localized as it is, without a catalog lookup. `extract-strings.py
/// --check` fails on `Button(someString)` and `Label(someString, …)`; write these instead.
extension Button where Label == Text {
    @MainActor
    init(verbatim title: String, role: ButtonRole? = nil, action: @escaping () -> Void) {
        self.init(role: role, action: action) { Text(verbatim: title) }
    }
}

extension SwiftUI.Label where Title == Text, Icon == Image {
    @MainActor
    init(verbatim title: String, systemImage: String) {
        self.init { Text(verbatim: title) } icon: { Image(systemName: systemImage) }
    }
}
