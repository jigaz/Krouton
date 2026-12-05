import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 1: Modules, Hardware Isolation and Banned Symbols

extension VerifyHarness {
    mutating func runVerifyModulesAndBannedSymbolsSuite() {
        let fm = FileManager.default
        let rootURL = Self.repositoryRoot
        let sourcesURL = Self.sourcesURL
        let allSwiftFiles = Self.allSwiftSourceFiles()
        self.lint(allSwiftFiles.count > 50, "Source tree not found under \(sourcesURL.path)")

        self.runSuite("1. 11-Target Clean Modular Architecture, DriveKit Hardware Isolation & Zero Banned Symbols") { h in
            h.check(KroutonDomainIdentity.domainName == "krouton.app", "Canonical domain must be krouton.app")
            h.check(KroutonDomainIdentity.reverseDNSPrefix == "app.krouton", "Reverse-DNS prefix must be app.krouton")
            h.check(KroutonDomainIdentity.Module.allCases.count == 11, "KroutonDomainIdentity.Module must enumerate all 11 targets")
            h.check(KroutonDomainIdentity.Module.driveKit.subsystem == "app.krouton.drivekit", "DriveKit subsystem must be app.krouton.drivekit")

            let packageSwiftURL = rootURL.appendingPathComponent("Package.swift")
            let packageSwiftText = (try? String(contentsOf: packageSwiftURL, encoding: .utf8)) ?? ""
            h.lint(packageSwiftText.contains(".swiftLanguageMode(.v6)") && packageSwiftText.contains("-warnings-as-errors"), "Package.swift must enforce .swiftLanguageMode(.v6) and -warnings-as-errors")
            let targetDeclCount = packageSwiftText.components(separatedBy: "Target(").count - 1 + (packageSwiftText.components(separatedBy: ".target(").count - 1)
            let settingsUsageCount = packageSwiftText.components(separatedBy: "swiftSettings: strictSwiftSettings").count - 1
            h.lint(targetDeclCount == 24 && settingsUsageCount == 24, "All 24 targets in Package.swift must adopt strictSwiftSettings")

            let culinaryTypeRegex = try! NSRegularExpression(
                pattern: #"\b(?:struct|enum|class|actor|protocol|typealias)\s+[A-Za-z0-9_]*(?:Toaster|Toast|Loaf|AudioCube|Cube|Recipe|Bakery|Pantry|Crustini|Krustini|Crust|Slice|Dough|Oven|Marmalade|Tartine|Galette|Krumb|Crumb|Baguette|Brioche)[A-Za-z0-9_]*"#,
                options: [.caseInsensitive]
            )
            var culinaryTypeViolations: [String] = []
            for fileURL in allSwiftFiles where !fileURL.path.contains("/KroutonVerify/") {
                let content = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                for line in content.components(separatedBy: .newlines) {
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    if trimmed.hasPrefix("//") { continue }
                    let range = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
                    if culinaryTypeRegex.firstMatch(in: trimmed, options: [], range: range) != nil {
                        culinaryTypeViolations.append("\(fileURL.lastPathComponent): \(trimmed)")
                    }
                }
            }
            h.lint(culinaryTypeViolations.isEmpty, "Zero culinary type declarations allowed across Sources/: \(culinaryTypeViolations.joined(separator: ", "))")

            for mod in KroutonDomainIdentity.Module.allCases {
                let modDir = sourcesURL.appendingPathComponent(mod.rawValue)
                h.lint(fm.fileExists(atPath: modDir.path), "Expected functional module target directory: Sources/\(mod.rawValue)")
            }

            let bannedTokens = ["NS" + "Alert", "NS" + "Panel", "NS" + "Window", "NS" + "ViewRepresentable", "WK" + "WebView", "/Users/" + "used", "/usr/bin/" + "pbcopy", "/usr/bin/" + "open", "LSOpen" + "CFURLRef", "@unchecked" + " Sendable", "nonisolated" + "(unsafe)"]
            for fileURL in allSwiftFiles where !fileURL.path.contains("/KroutonVerify/") {
                let src = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let relPath = fileURL.path.replacingOccurrences(of: rootURL.path + "/", with: "")
                for token in bannedTokens {
                    h.lint(!src.contains(token), "\(relPath) must not reference banned AppKit/WebKit symbol \(token)")
                }
                if !relPath.hasPrefix("Sources/DriveKit/") {
                    let importsDiscRecording = src.range(of: #"^(?:@preconcurrency\s+)?import\s+DiscRecording\b"#, options: .regularExpression) != nil
                    let importsIOKit = src.range(of: #"^import\s+IOKit\b"#, options: .regularExpression) != nil
                    h.lint(!importsDiscRecording, "\(relPath) must not import DiscRecording outside Sources/DriveKit/")
                    h.lint(!importsIOKit, "\(relPath) must not import IOKit outside Sources/DriveKit/")
                }
            }
        }
    }
}
