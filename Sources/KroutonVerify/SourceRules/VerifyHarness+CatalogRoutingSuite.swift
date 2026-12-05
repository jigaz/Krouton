import AudioKit
import Foundation
import ImageKit
import LabelKit
import NetworkSpool
import OpticalCore
import VideoKit

// MARK: - VerifyHarness — Suite 3: Kit Versions and Catalog Routing

extension VerifyHarness {
    mutating func runVerifyCatalogRoutingSuite() {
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
}
