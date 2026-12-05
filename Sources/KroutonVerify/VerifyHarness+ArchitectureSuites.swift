import AudioKit
import BurnKit
import CoreImage
import CryptoKit
import DriveKit
import Foundation
import ImageKit
import LabelKit
import NetworkSpool
import OpticalCore
import Persistence
import RescueKit
import VideoKit

// MARK: - VerifyHarness — Architecture, Hygiene & Catalog Suites

extension VerifyHarness {
    mutating func runVerifyArchitectureAndShellSuites() {
        let fm = FileManager.default
        let rootURL = VerifyHarness.repositoryRoot
        let sourcesURL = rootURL.appendingPathComponent("Sources")

        var allSwiftFiles: [URL] = []
        if let enumerator = fm.enumerator(at: sourcesURL, includingPropertiesForKeys: nil) {
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                allSwiftFiles.append(fileURL)
            }
        }
        allSwiftFiles.sort { $0.path < $1.path }
        self.lint(allSwiftFiles.count > 50, "Source tree not found under \(sourcesURL.path)")

        // -------------------------------------------------------------------------
        // SUITE 1: 11-Target Clean Modular Architecture, DriveKit Hardware Isolation & Zero Banned Symbols
        // -------------------------------------------------------------------------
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

        self.runSuite2ModularHygiene(allSwiftFiles: allSwiftFiles, rootURL: rootURL, sourcesURL: sourcesURL, fm: fm)
        self.runSuite3CatalogRouting()
    }

    private mutating func runSuite2ModularHygiene(allSwiftFiles: [URL], rootURL: URL, sourcesURL: URL, fm: FileManager) {
        // -------------------------------------------------------------------------
        // SUITE 2: Dynamic Cluster Discovery, 400/500-LOC Ceilings, +Role Pairing & Member-Order Hygiene
        // -------------------------------------------------------------------------
        self.runSuite("2. Shell/ & Features/ Modularization, 400/500-LOC File Ceilings, +Role Extension Naming & 200-LOC Function Gate") { h in
            let shellURL = sourcesURL.appendingPathComponent("KroutonApp/Shell")
            let featuresURL = sourcesURL.appendingPathComponent("KroutonApp/Features")
            let shellSubdirs = (try? fm.contentsOfDirectory(atPath: shellURL.path))?.filter { !($0.hasPrefix(".")) } ?? []
            h.lint(shellSubdirs.count == 10 && !shellSubdirs.contains("ThemeAndChrome") && !shellSubdirs.contains("ModalsAndSettings") && !shellSubdirs.contains("NavigationAndRack"), "KroutonApp/Shell must maintain its 10 canonical subdirectories without legacy folders")

            let topPrimaryDeclRegex = try! NSRegularExpression(pattern: #"(?m)^(?:@[A-Za-z0-9_().,\s]+\s+)*(?:public\s+|internal\s+|private\s+|fileprivate\s+|final\s+)*(?:struct|class|enum|actor|protocol)\s+[A-Za-z0-9_]+"#)
            let topExtDeclRegex = try! NSRegularExpression(pattern: #"(?m)^(?:@[A-Za-z0-9_().,\s]+\s+)*(?:public\s+|internal\s+|private\s+|fileprivate\s+)*extension\s+[A-Za-z0-9_.]+"#)

            var filesByDir: [String: Set<String>] = [:]
            var clusterSourceByPrefix: [String: String] = [:]
            for fileURL in allSwiftFiles {
                let dirPath = fileURL.deletingLastPathComponent().path
                let fileName = fileURL.lastPathComponent
                filesByDir[dirPath, default: []].insert(fileName)
                let baseStem = fileName.replacingOccurrences(of: ".swift", with: "").components(separatedBy: "+")[0]
                let clusterKey = dirPath + "/" + baseStem
                let src = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                clusterSourceByPrefix[clusterKey, default: ""] += "\n" + src
            }

            // Dynamic Feature Cluster Discovery: every top-level feature directory must declare a Workspace view,
            // and any feature cluster that stages files (`store.stagedFiles`) must adopt the shared Deck & EmptyDropZone components.
            let topFeatureDirs = (try? fm.contentsOfDirectory(at: featuresURL, includingPropertiesForKeys: [.isDirectoryKey]))?.filter {
                (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            } ?? []
            h.lint(topFeatureDirs.count >= 7, "Expected at least 7 modular feature domains under KroutonApp/Features")
            for fDir in topFeatureDirs {
                // Subfolders count: Features/AudioCD keeps its workspace view in AudioCD/RedBook.
                let dirFiles = filesByDir.filter { $0.key == fDir.path || $0.key.hasPrefix(fDir.path + "/") }.flatMap { $0.value }
                h.lint(dirFiles.contains { $0.contains("Workspace") }, "Feature domain \(fDir.lastPathComponent) must contain at least one primary *Workspace*.swift file")
            }
            // Pure-SwiftUI Gate: Features/ and Shell/ use SwiftUI only. The one exception is
            // Shell/App/AppKitBridge.swift, for what SwiftUI on macOS has no API for. Looking
            // AppKit classes up by name at runtime counts as using AppKit.
            let appKitTokens = ["import AppKit", "import Cocoa", "NSColor", "NSView", "NSImage", "NSApplication.shared",
                                "NSWorkspace", "NSPasteboard", "NSClassFromString", "NSSelectorFromString"]
            for fileURL in allSwiftFiles {
                let relPath = fileURL.path.replacingOccurrences(of: rootURL.path + "/", with: "")
                guard relPath.hasPrefix("Sources/KroutonApp/Features/") || relPath.hasPrefix("Sources/KroutonApp/Shell/"),
                      relPath != "Sources/KroutonApp/Shell/App/AppKitBridge.swift" else { continue }
                let src = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let found = appKitTokens.filter { src.contains($0) }
                h.check(found.isEmpty, "\(relPath) must use pure SwiftUI; AppKit goes in Shell/App/AppKitBridge.swift (found \(found.joined(separator: ", ")))")
            }

            for (clusterKey, combinedSrc) in clusterSourceByPrefix where clusterKey.contains("/KroutonApp/Features/") {
                let shortCluster = URL(fileURLWithPath: clusterKey).lastPathComponent
                let isAuthoringWorkspaceCluster = shortCluster.contains("Workspace")
                    && !clusterKey.contains("/Features/Depot/")
                    && !clusterKey.contains("/Features/Copy/")
                    && !clusterKey.contains("/Features/Label/")
                    && !clusterKey.contains("/Splice/")
                if isAuthoringWorkspaceCluster && combinedSrc.contains(": View") {
                    h.lint(combinedSrc.contains("MasteringDeckCard"), "Authoring workspace cluster \(shortCluster) must adopt MasteringDeckCard")
                    h.lint(combinedSrc.contains("EmptyDropZoneView"), "Authoring workspace cluster \(shortCluster) must adopt EmptyDropZoneView")
                }
            }

            for fileURL in allSwiftFiles {
                let src = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let lines = src.components(separatedBy: .newlines)
                let relPath = fileURL.path.replacingOccurrences(of: rootURL.path + "/", with: "")
                let fileName = fileURL.lastPathComponent
                let dirPath = fileURL.deletingLastPathComponent().path

                // 1. Strict 400-LOC ceiling for KroutonApp & KroutonVerify, 500-LOC ceiling for all Kit/Core targets
                let maxLOC = (relPath.hasPrefix("Sources/KroutonApp/") || relPath.hasPrefix("Sources/KroutonVerify/")) ? 400 : 500
                h.lint(lines.count <= maxLOC, "\(relPath) (\(lines.count) LOC) exceeds strict \(maxLOC)-LOC target ceiling")

                // 2. 200-LOC function gate
                let longFunctions = VerifyFunctionLengthScanner.functions(in: src).filter { $0.lineCount > 200 }
                let described = longFunctions.map { "\($0.name) at line \($0.startLine) (\($0.lineCount) lines)" }.joined(separator: ", ")
                h.lint(longFunctions.isEmpty, "\(relPath) has functions over the 200-line ceiling: \(described)")

                // 3. Canonical <BaseFile>+<Role>.swift pairing & extension naming law
                let fullRange = NSRange(src.startIndex..<src.endIndex, in: src)
                let hasPrimaryType = topPrimaryDeclRegex.firstMatch(in: src, options: [], range: fullRange) != nil
                let hasExtension = topExtDeclRegex.firstMatch(in: src, options: [], range: fullRange) != nil

                if !hasPrimaryType && hasExtension && fileName != "main.swift" {
                    h.lint(fileName.contains("+"), "\(relPath) contains only extensions and must follow <BaseFile>+<Role>.swift naming")
                }
                if fileName.contains("+") {
                    h.lint(hasExtension, "\(relPath) uses '+' extension naming and must declare at least one extension")
                    let baseFile = fileName.components(separatedBy: "+")[0] + ".swift"
                    // The base file sits in the same directory or in an ancestor one, so the subject
                    // folders under Shell/StateAndModels can hold StateStore extensions next to their subject.
                    var searchDir = fileURL.deletingLastPathComponent()
                    var foundBase = false
                    while searchDir.path.count >= sourcesURL.path.count {
                        if filesByDir[searchDir.path]?.contains(baseFile) == true { foundBase = true; break }
                        searchDir = searchDir.deletingLastPathComponent()
                    }
                    h.lint(foundBase, "\(relPath) must pair with base file \(baseFile) in the same directory or one above it")
                }

                // 4. Alphabetical & deduplicated import headers
                let importLines = lines.compactMap { line -> String? in
                    let t = line.trimmingCharacters(in: .whitespaces)
                    guard t.hasPrefix("import ") || t.hasPrefix("@preconcurrency import ") else { return nil }
                    return t
                }
                let sortedUniqueImports = Array(Set(importLines)).sorted { a, b in
                    let modA = a.replacingOccurrences(of: "@preconcurrency import ", with: "").replacingOccurrences(of: "import ", with: "")
                    let modB = b.replacingOccurrences(of: "@preconcurrency import ", with: "").replacingOccurrences(of: "import ", with: "")
                    return modA < modB
                }
                h.lint(importLines == sortedUniqueImports, "\(relPath) must keep top-level imports alphabetical and deduplicated")

                // 5. Canonical '// MARK: - ' section header discipline
                let markPrefix = "// " + "MARK:"
                let canonicalMark = markPrefix + " - "
                let hasMalformedMark = lines.contains { $0.contains(markPrefix) && !$0.contains(canonicalMark) }
                h.lint(!hasMalformedMark, "\(relPath) contains malformed MARK header without hyphen")
                if lines.count > 120 {
                    h.lint(lines.contains { $0.contains(canonicalMark) }, "\(relPath) (>120 LOC) must include canonical MARK section headers")
                }

                // 6. Whitespace discipline (zero trailing spaces, zero triple blank lines)
                let hasTrailingSpace = lines.contains { $0.hasSuffix(" ") || $0.hasSuffix("\t") }
                h.lint(!hasTrailingSpace, "\(relPath) must not contain trailing whitespace")
                h.lint(!src.contains("\n\n\n\n"), "\(relPath) must not contain 3+ consecutive blank lines")

                // 7. Intra-type member ordering: reactive state before methods/body
                var seenBodyOrFuncInCurrentType = false
                var reactiveOrderViolation: String? = nil
                for (idx, line) in lines.enumerated() {
                    if line.range(of: #"^(?:@[A-Za-z0-9_()]+\s+)*(?:public\s+|internal\s+|private\s+|final\s+)*(?:struct|class|enum|actor|extension)\b"#, options: .regularExpression) != nil {
                        seenBodyOrFuncInCurrentType = false
                    } else if line.range(of: #"^    (?:@\w+\s+)*(?:public\s+|private\s+|internal\s+)?(?:var\s+body\b|func\s+\w+|var\s+\w+\s*:\s*some\s+View)"#, options: .regularExpression) != nil {
                        seenBodyOrFuncInCurrentType = true
                    } else if seenBodyOrFuncInCurrentType && line.range(of: #"^    @(?:State|ObservedObject|StateObject|Environment|Binding|AppStorage|Published)\b"#, options: .regularExpression) != nil {
                        reactiveOrderViolation = "line \(idx + 1): \(line.trimmingCharacters(in: .whitespaces))"
                        break
                    }
                }
                h.lint(reactiveOrderViolation == nil, "\(relPath) declares reactive property wrapper after body/methods (\(reactiveOrderViolation ?? ""))")

                // 8. Access-control law: zero redundant `public` declarations in the leaf targets (KroutonApp & KroutonVerify).
                // KroutonApp is a library only so the Xcode app target can start it: the entry point and the App
                // Intents package that target names are its only public symbols.
                let publicEntryFiles = ["Sources/KroutonApp/Shell/CLI/CLIRunner.swift",
                                        "Sources/KroutonApp/Shell/Services/SystemSurfaces/KroutonAppIntents.swift"]
                if (relPath.hasPrefix("Sources/KroutonApp/") && !publicEntryFiles.contains(relPath)) || relPath.hasPrefix("Sources/KroutonVerify/") {
                    let hasPublicDecl = lines.contains {
                        $0.range(of: #"^\s*(?:@[A-Za-z0-9_()]+\s+)*public\s+(?:final\s+|static\s+|class\s+|override\s+|mutating\s+|nonisolated\s+)*(?:struct|class|enum|actor|protocol|extension|func|var|let|init|typealias)\b"#, options: .regularExpression) != nil
                    }
                    h.lint(!hasPublicDecl, "\(relPath) is in an executable target and must not declare redundant public symbols")
                }
            }

            for fileURL in allSwiftFiles {
                let relPath = fileURL.path.replacingOccurrences(of: VerifyHarness.repositoryRoot.path + "/", with: "")
                let src = (try? String(contentsOf: fileURL, encoding: .utf8)) ?? ""
                let lines = src.components(separatedBy: .newlines)

                // 9. Typed Preferences Gate (zero raw UserDefaults.standard or krouton.pref.* outside AppearancePreferences)
                if relPath.hasPrefix("Sources/KroutonApp/")
                    && relPath != "Sources/KroutonApp/Shell/StateAndModels/Preferences/AppearancePreferences.swift"
                    && relPath != "Sources/KroutonApp/Shell/DestinationQueue/BurnSetSheetView.swift"
                    && relPath != "Sources/KroutonApp/Shell/Services/Sound/NotificationPoster.swift"
                    && relPath != "Sources/KroutonApp/Shell/Services/System/OSDesktopBridge.swift" {
                    let hasRawDefaults = lines.contains { $0.contains("UserDefaults.standard") || $0.contains("krouton.pref.") }
                    h.lint(!hasRawDefaults, "\(relPath) must route preferences through typed Defaults")
                }

                // 11. Modern @Observable Gate (zero legacy ObservableObject / @Published / @ObservedObject / @StateObject regressions)
                if relPath.hasPrefix("Sources/") && !relPath.hasPrefix("Sources/KroutonVerify/") {
                    let hasLegacyObs = lines.contains { line in
                        let trimmed = line.trimmingCharacters(in: .whitespaces)
                        guard !trimmed.hasPrefix("//") else { return false }
                        return trimmed.contains("ObservableObject")
                            || trimmed.contains("@Published")
                            || trimmed.contains("@ObservedObject")
                            || trimmed.contains("@StateObject")
                    }
                    h.lint(!hasLegacyObs, "\(relPath) must use Swift @Observable instead of legacy ObservableObject/@Published/@ObservedObject")
                }

                // 10. Boundary check: UI target must delegate ISO-9660 synthesis to ImageKit
                if relPath == "Sources/KroutonApp/Shell/StateAndModels/Depot/StateStore+InternetArchive.swift" {
                    h.lint(!src.contains("Primary Volume Descriptor"), "StateStore+InternetArchive must delegate raw ISO synthesis to ImageKit")
                }
            }

            Self.verifyDynamicMenuAndShortcutContracts(&h, allSwiftFiles: allSwiftFiles, clusterSourceByPrefix: clusterSourceByPrefix)
        }
    }

    private mutating func runSuite3CatalogRouting() {
    self.runSuite("3. Functional Kit Modules & Type-Safe Optical Workflow Catalog Routing") { h in
    h.check(RedBookAudio.version == "0.1.0-alpha.1", "AudioKit version")
    h.check(VideoDiscPlanner.version == "0.1.0-alpha.1", "VideoKit version")
    h.check(HybridImagePlanner.version == "0.1.0-alpha.1", "ImageKit Hybrid Planner version")
    h.check(DiscImageClassifier.version == "0.1.0-alpha.1", "ImageKit Depot version")
    h.check(LabelGeometry.version == "0.1.0-alpha.1", "LabelKit version")
    let autoTrack = TrackAutoIdentifier.identifyTrack(url: URL(fileURLWithPath: "/tmp/01 - Solar Echoes.wav"), trackNumber: 1, fallbackPerformer: "Krouton Studio")
    h.check(!autoTrack.title.isEmpty && !autoTrack.performer.isEmpty, "TrackAutoIdentifier must parse track metadata conservatively")
    let pyramid = PeakPyramid(mono: [Float](repeating: 0.42, count: 1176))
    h.check(!pyramid.levels.isEmpty && pyramid.levels[0].maxima.count == 2, "PeakPyramid must compute 588-sample Red Book frame peaks")
    h.check(SpoolHostCheck.isAllowedLANEndpoint("http://192.168.1.50:7420") && !SpoolHostCheck.isAllowedLANEndpoint("https://example.com:7420"), "SpoolHostCheck must enforce RFC-1918 / mDNS LAN boundary")

    let formats = OpticalWorkflowCatalog.defaultFormats
    h.check(formats.count == 29, "Expected 29 canonical optical recipes, found \(formats.count)")

    for spec in formats {
        h.check(spec.formatID != nil, "Recipe '\(spec.id)' must map to a valid FormatID enum case")
        h.check(!spec.exactShortDisplayName.isEmpty, "Recipe '\(spec.id)' must have a non-empty exactShortDisplayName")

        if spec.filterGroup == .console {
            h.check(spec.workspaceKind == .retroConsole, "Console format '\(spec.id)' must route to .retroConsole workspace")
            h.check(!spec.allowedFileExtensions.isEmpty, "Console format '\(spec.id)' must restrict allowedFileExtensions")
            h.check(!spec.allowsDirectorySelection, "Console format '\(spec.id)' must disallow directory selection")
        }
        if spec.filterGroup == .video {
            h.check(spec.workspaceKind == .videoAuthoring, "Video format '\(spec.id)' must route to .videoAuthoring workspace")
            h.check(!spec.allowedFileExtensions.contains("iso"), "Video authoring format '\(spec.id)' must never allow .iso images")
        }
    }

    // Verify per-console specialized extensions
    let wii = formats.first { $0.id == FormatID.consoleWii.rawValue }!
    h.check(wii.allowedFileExtensions.contains("rvz") && wii.allowedFileExtensions.contains("wbfs"), "Wii must allow .rvz and .wbfs")
    h.check(!wii.allowedFileExtensions.contains("ccd"), "Wii must not allow PS1 .ccd")

    let ps1 = formats.first { $0.id == FormatID.consolePS1.rawValue }!
    h.check(ps1.allowedFileExtensions.contains("cue") && ps1.allowedFileExtensions.contains("ccd"), "PS1 must allow .cue and .ccd")
    h.check(!ps1.allowedFileExtensions.contains("wbfs"), "PS1 must not allow Wii .wbfs")

    // Verify Copy Task IDs
    h.check(CopyTaskID.allCases.count == 4, "Expected 4 canonical CopyTaskID cases")
    h.check(FormatID.cdDA.usesRawCueBinImage && FormatID.consolePS1.usesRawCueBinImage && !FormatID.dvdVideo.usesRawCueBinImage, "FormatID.usesRawCueBinImage must classify raw .cue/.bin formats")
    h.check(FormatID.dataAppleAPFS.usesAppleDiskImage && FormatID.macos9HFS.usesAppleDiskImage && !FormatID.dataHybrid.usesAppleDiskImage, "FormatID.usesAppleDiskImage must classify Apple .dmg formats")
    }
    }

    private static func verifyDynamicMenuAndShortcutContracts(
        _ h: inout VerifyHarness,
        allSwiftFiles: [URL],
        clusterSourceByPrefix: [String: String]
    ) {
        let menuClusterText = clusterSourceByPrefix.first { $0.key.hasSuffix("/WorkspaceCommands") }?.value ?? ""
        h.lint(menuClusterText.contains("CommandGroup(replacing: .appSettings)"), "WorkspaceCommands cluster must register canonical .appSettings CommandGroup")
        h.lint(menuClusterText.contains("func selectBurnFormat(_ format: FormatID)") && !menuClusterText.contains("selectBurnFormat(\""), "WorkspaceCommands must dispatch burn formats via typed FormatID")

        // Dynamically discover all Notification.Name.kroutonMenu* definitions and verify end-to-end Publisher + Subscriber wiring
        let notifRegex = try! NSRegularExpression(pattern: #"static\s+let\s+(kroutonMenu[A-Za-z0-9_]+)\s*=\s*Notification\.Name"#)
        let menuRange = NSRange(menuClusterText.startIndex..<menuClusterText.endIndex, in: menuClusterText)
        let notifMatches = notifRegex.matches(in: menuClusterText, options: [], range: menuRange)
        let discoveredNotifs = notifMatches.compactMap { match -> String? in
            guard let r = Range(match.range(at: 1), in: menuClusterText) else { return nil }
            return String(menuClusterText[r])
        }
        // Five since View › Inspect Hybrid ISO/UDF LBA Layout opens a sheet through WindowRouter.
        h.lint(discoveredNotifs.count >= 5, "Expected at least 5 canonical kroutonMenu* Notification.Name definitions in WorkspaceCommands")

        let nonMenuAppText = allSwiftFiles
            .filter { $0.path.contains("/KroutonApp/") && !$0.lastPathComponent.hasPrefix("WorkspaceCommands") }
            .compactMap { try? String(contentsOf: $0, encoding: .utf8) }
            .joined(separator: "\n")

        for notif in discoveredNotifs {
            h.lint(menuClusterText.contains("NotificationCenter.default.post(name: .\(notif)"), "WorkspaceCommands must post .\(notif)")
            h.lint(nonMenuAppText.contains(".onReceive(NotificationCenter.default.publisher(for: .\(notif)))"), "At least one workspace view cluster must subscribe to .onReceive(.\(notif))")
        }

        // Verify that every interactive workspace / rack cluster with contextual menus includes keyboardShortcut badges
        let contextMenuClusters = clusterSourceByPrefix.filter { key, src in
            (key.contains("/KroutonApp/Features/") || key.contains("/KroutonApp/Shell/DestinationQueue/") || key.contains("/KroutonApp/Shell/Workspace/")) && src.contains(".contextMenu")
        }
        h.lint(contextMenuClusters.count >= 6, "Expected at least 6 workspace/rack view clusters providing contextual menus")
        // Verify zero duplicate .keyboardShortcut(...) bindings across WorkspaceCommands cluster
        let shortcutRegex = try! NSRegularExpression(pattern: #"\.keyboardShortcut\(([^\)]+)\)"#)
        let scMatches = shortcutRegex.matches(in: menuClusterText, options: [], range: menuRange)
        var seenShortcuts = Set<String>()
        var duplicateMenuShortcuts: [String] = []
        for m in scMatches {
            if let r = Range(m.range(at: 1), in: menuClusterText) {
                let sig = String(menuClusterText[r]).replacingOccurrences(of: " ", with: "")
                if !seenShortcuts.insert(sig).inserted {
                    duplicateMenuShortcuts.append(sig)
                }
            }
        }
        h.lint(duplicateMenuShortcuts.isEmpty, "Menu bar commands must have zero duplicate keyboard shortcuts (found: \(duplicateMenuShortcuts))")
    }
}
