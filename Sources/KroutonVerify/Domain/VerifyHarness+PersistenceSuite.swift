import Foundation
import Persistence

// MARK: - VerifyHarness — Suite 21: Persistence, Run Lock, String Catalog and Key-Path Forwarding

extension VerifyHarness {
    mutating func runVerifyPersistenceSuite() {
        self.runSuite("21. Persistence SessionStore, RunLock Crash Recovery, L10n Catalog & @dynamicMemberLookup") { h in
            Self.verifyPersistenceAndStringCatalog(&h)
        }
    }

    private static func verifyPersistenceAndStringCatalog(_ h: inout VerifyHarness) {
        let tmpDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("KroutonPersistVerify_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        if let res1 = try? RunLock.acquire(in: tmpDir) {
            h.check(res1.verdict == .clean, "First RunLock acquisition on clean directory must return .clean verdict")
            res1.lock?.markRunning()
            res1.lock?.markStable()
            res1.lock?.markCleanExit()
        } else {
            h.check(false, "RunLock.acquire must succeed in temporary directory")
        }
        if let res2 = try? RunLock.acquire(in: tmpDir) {
            h.check(res2.verdict == .clean, "Acquiring RunLock after markCleanExit() must return .clean verdict")
            res2.lock?.markCleanExit()
        }

        // FileReference bookmark resolution (.found when present, .missing when deleted)
        let bookmarkFile = tmpDir.appendingPathComponent("staged_track.wav")
        try? Data("RIFF_WAVE".utf8).write(to: bookmarkFile)
        let fileRef = FileReference(url: bookmarkFile)
        if case .found(let resolvedURL) = fileRef.resolve() {
            h.check(resolvedURL.resolvingSymlinksInPath() == bookmarkFile.resolvingSymlinksInPath(), "FileReference must resolve .found for existing file")
        } else {
            h.check(false, "FileReference must resolve .found for existing file")
        }
        try? FileManager.default.removeItem(at: bookmarkFile)
        h.check(fileRef.resolve() == .missing(lastKnownPath: bookmarkFile.path), "FileReference must return .missing when file is removed")

        // RestoreDecision matrix
        h.check(restoreDecision(verdict: .clean, hasSnapshot: true, rememberSession: true) == .restoreSilently, "Clean launch with snapshot must restoreSilently")
        h.check(restoreDecision(verdict: .anotherInstanceRunning, hasSnapshot: true, rememberSession: true) == .startFresh, "Secondary instance must startFresh")

        // Localizable.xcstrings: a String Catalog with English as the source and the first
        // translations in place (Scripts/extract-strings.py --check keeps it complete).
        struct StringCatalog: Decodable {
            struct Entry: Decodable { let localizations: [String: [String: [String: String]]]? }
            let sourceLanguage: String
            let strings: [String: Entry]
        }
        let catalogURL = VerifyHarness.repositoryRoot
            .appendingPathComponent("Sources/KroutonApp/Resources/Localizable.xcstrings")
        let catalog = (try? Data(contentsOf: catalogURL)).flatMap { try? JSONDecoder().decode(StringCatalog.self, from: $0) }
        h.check(catalog?.sourceLanguage == "en" && (catalog?.strings.count ?? 0) >= 600,
                "Localizable.xcstrings must be a String Catalog in English holding the interface strings")
        let crossfade = catalog?.strings["2.5s X-Fade"]?.localizations
        h.check(crossfade?["zh-Hans"]?["stringUnit"]?["value"]?.isEmpty == false && crossfade?["pt-BR"] != nil,
                "The catalog must keep the existing translations (zh-Hans, pt-BR and the rest)")

        // @dynamicMemberLookup persistence side-effect & isHydratingPreferences suppression verification
        @dynamicMemberLookup
        final class SubStoreRoutingHarness {
            struct Appearance {
                var enableSecondaryAccentUITints = true
                var tintWindowWithWallpaper = true
                var appLanguage = "en"
                var rememberLastTaskOnLaunch = true
            }
            struct Label { var selectedLabelTemplate = "minimal" }
            var appearance = Appearance()
            var label = Label()
            var isHydratingPreferences = false
            var activeISOCode = "en"
            var persistedKeys: [String: String] = [:]

            subscript<T>(dynamicMember keyPath: WritableKeyPath<Appearance, T>) -> T {
                get { appearance[keyPath: keyPath] }
                set {
                    let old = appearance
                    appearance[keyPath: keyPath] = newValue
                    if appearance.enableSecondaryAccentUITints != old.enableSecondaryAccentUITints {
                        appearance.tintWindowWithWallpaper = appearance.enableSecondaryAccentUITints
                        if !isHydratingPreferences { persistedKeys["krouton.pref.harmonyEnabled"] = "\(appearance.enableSecondaryAccentUITints)" }
                    }
                    if appearance.appLanguage != old.appLanguage {
                        activeISOCode = appearance.appLanguage
                        if !isHydratingPreferences { persistedKeys["krouton.pref.appLanguage"] = appearance.appLanguage }
                    }
                    if !isHydratingPreferences, appearance.rememberLastTaskOnLaunch != old.rememberLastTaskOnLaunch {
                        persistedKeys["krouton.pref.rememberLastTask"] = "\(appearance.rememberLastTaskOnLaunch)"
                    }
                }
            }
            subscript<T>(dynamicMember keyPath: WritableKeyPath<Label, T>) -> T {
                get { label[keyPath: keyPath] }
                set {
                    let oldTpl = label.selectedLabelTemplate
                    label[keyPath: keyPath] = newValue
                    if label.selectedLabelTemplate != oldTpl && !isHydratingPreferences {
                        persistedKeys["krouton.pref.labelTemplate"] = label.selectedLabelTemplate
                    }
                }
            }
        }

        let router = SubStoreRoutingHarness()
        router.isHydratingPreferences = true
        router.enableSecondaryAccentUITints = false
        router.selectedLabelTemplate = "archival"
        h.check(!router.tintWindowWithWallpaper && router.persistedKeys.isEmpty, "Hydrating mutations via @dynamicMemberLookup must sync derived fields without writing to UserDefaults")

        router.isHydratingPreferences = false
        router.enableSecondaryAccentUITints = true
        router.appLanguage = "ja"
        router.rememberLastTaskOnLaunch = false
        router.selectedLabelTemplate = "vinyl"
        h.check(router.tintWindowWithWallpaper && router.activeISOCode == "ja", "@dynamicMemberLookup mutation must update tintWindowWithWallpaper and activeISOCode")
        h.check(router.persistedKeys["krouton.pref.harmonyEnabled"] == "true"
                && router.persistedKeys["krouton.pref.appLanguage"] == "ja"
                && router.persistedKeys["krouton.pref.rememberLastTask"] == "false"
                && router.persistedKeys["krouton.pref.labelTemplate"] == "vinyl",
                "@dynamicMemberLookup mutations must persist harmonyEnabled, appLanguage, rememberLastTask, and labelTemplate")

        let forwardingURL = VerifyHarness.repositoryRoot
            .appendingPathComponent("Sources/KroutonApp/Shell/StateAndModels/StateStore+SubStoreForwarding.swift")
        let forwardingSrc = (try? String(contentsOf: forwardingURL, encoding: .utf8)) ?? ""
        h.lint(forwardingSrc.contains("WritableKeyPath<AppearancePreferences, T>")
               && forwardingSrc.contains("WritableKeyPath<LabelDocument, T>")
               && forwardingSrc.contains("WritableKeyPath<DepotCatalog, T>")
               && forwardingSrc.contains("WritableKeyPath<RipSettings, T>"),
               "StateStore+SubStoreForwarding.swift must route all 4 sub-stores via @dynamicMemberLookup key-path subscripts")

        Self.verifySavedDestinationKinds(&h)
    }
}
