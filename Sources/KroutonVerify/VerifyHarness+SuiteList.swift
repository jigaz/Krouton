import Foundation

// MARK: - Suite List

// The index of every `krouton-verify` suite, in the order they run. `main.swift`
// (`swift run krouton-verify`) and the XCTest bridge (`swift test`) both walk `VerifyHarness.allSuites`,
// so a new suite is added here once, with the next number.
//
// Each suite lives in `VerifyHarness+<Name>Suite.swift` and has a runner `runVerify<Name>Suite()`;
// the full title the suite prints starts with its number. A suite with several steps keeps them in
// `VerifyHarness+<Name><Step>Checks.swift` files beside it. The folders say what a suite reads:
//   - `SourceRules/`   source-text rules (`lint`): no code runs
//   - `Formats/`       disc image and file format checks
//   - `Domain/`        audio, video, label, persistence and layout models
//   - `Burning/`       drives, burn sets, rescue and the coordinator
//   - `KroutonServer/` the client for Krouton Server (suites 27 and 29)
//
// No.  Suite                              File (under `Sources/KroutonVerify/`)
//   1  Modules and Banned Symbols         SourceRules/VerifyHarness+ModulesAndBannedSymbolsSuite.swift
//   2  Shell and Features Hygiene         SourceRules/VerifyHarness+ShellAndFeaturesHygieneSuite.swift
//   3  Kit Versions and Catalog Routing   SourceRules/VerifyHarness+CatalogRoutingSuite.swift
//   4  ISO 9660, Joliet and UDF Limits    Formats/VerifyHarness+DiscFilesystemLimitsSuite.swift
//   5  Hybrid Image LBA Planner           Formats/VerifyHarness+HybridImagePlannerSuite.swift
//   6  Disc Image Inspection              Formats/VerifyHarness+DiscImageInspectionSuite.swift
//   7  Sector Inspector                   Formats/VerifyHarness+SectorInspectorSuite.swift
//   8  Container Stream Probing           Domain/VerifyHarness+MediaProbeSuite.swift
//   9  CD-Text, ISRC and MCN              Domain/VerifyHarness+CDTextSanitizerSuite.swift
//  10  Red Book Frame and PCM Math        Domain/VerifyHarness+RedBookFrameMathSuite.swift
//  11  CUE Sheet Compiler                 Domain/VerifyHarness+CueSheetCompilerSuite.swift
//  12  Optical Bitrate Budget             Domain/VerifyHarness+BitrateBudgetSuite.swift
//  13  DVD-9 to DVD-5 Shrink              Domain/VerifyHarness+DVDShrinkSuite.swift
//  14  Audio Project Spanning             Domain/VerifyHarness+AudioSpanningSuite.swift
//  15  Mastering Domain Models            Domain/VerifyHarness+MasteringDomainModelsSuite.swift
//  16  Rescue Policy                      Burning/VerifyHarness+RescuePolicySuite.swift
//  17  Burn Set State Machine             Burning/VerifyHarness+BurnSetStateMachineSuite.swift
//  18  Shell-Injection Gate               SourceRules/VerifyHarness+ShellInjectionSuite.swift
//  19  Montage Overlap Math                Domain/VerifyHarness+MontageOverlapSuite.swift
//  20  Label Print Sheet                  Domain/VerifyHarness+LabelPrintSheetSuite.swift
//  21  Persistence                        Domain/VerifyHarness+PersistenceSuite.swift
//  22  Disc Spanning                      Domain/VerifyHarness+DiscSpanningSuite.swift
//  23  Burn Claim Ledger                  Burning/VerifyHarness+BurnClaimLedgerSuite.swift
//  24  Observation Forwarding             Domain/VerifyHarness+ObservationForwardingSuite.swift
//  25  Clone Stager                       Burning/VerifyHarness+CloneStagerSuite.swift
//  26  Crossfade Mailbox                  Domain/VerifyHarness+CrossfadeMailboxSuite.swift
//  27  Krouton Server Client              KroutonServer/VerifyHarness+KroutonServerClientSuite.swift
//  28  Integration Reachability           SourceRules/VerifyHarness+IntegrationReachabilitySuite.swift
//  29  KRSP Golden Vectors                KroutonServer/VerifyHarness+KRSPGoldenVectorSuite.swift
//  30  Burn Set Scheduler                 Burning/VerifyHarness+BurnSetSchedulerSuite.swift
//  31  Portable Core                      SourceRules/VerifyHarness+PortableCoreSuite.swift
//  32  Direct Drive                       Burning/VerifyHarness+DirectDriveSuite.swift
//  33  Published Formats                  Formats/VerifyHarness+PublishedFormatsSuite.swift
//  34  Rescue                             Burning/VerifyHarness+RescueSuite.swift
//  35  Console Disc                       Formats/VerifyHarness+ConsoleDiscSuite.swift
//  36  AVCHD                              Formats/VerifyHarness+AVCHDSuite.swift
//  37  Audio Disc                         Formats/VerifyHarness+AudioDiscSuite.swift
//  38  HFS                                Formats/VerifyHarness+HFSSuite.swift
//  39  Window Layout                      Domain/VerifyHarness+WindowLayoutSuite.swift
//  40  Burn Coordinator                   Burning/VerifyHarness+BurnCoordinatorSuite.swift

extension VerifyHarness {
    /// One numbered suite and the function that runs it.
    struct Suite: Sendable {
        let number: Int
        /// A short name for the index and for failure messages; the suite prints its own full title.
        let title: String
        let run: @Sendable (inout VerifyHarness) -> Void

        init(_ number: Int, _ title: String, run: @escaping @Sendable (inout VerifyHarness) -> Void) {
            self.number = number
            self.title = title
            self.run = run
        }
    }

    /// Every suite, in suite-number order.
    static let allSuites: [Suite] = [
        Suite(1, "Modules and Banned Symbols") { $0.runVerifyModulesAndBannedSymbolsSuite() },
        Suite(2, "Shell and Features Hygiene") { $0.runVerifyShellAndFeaturesHygieneSuite() },
        Suite(3, "Kit Versions and Catalog Routing") { $0.runVerifyCatalogRoutingSuite() },
        Suite(4, "ISO 9660, Joliet and UDF Limits") { $0.runVerifyDiscFilesystemLimitsSuite() },
        Suite(5, "Hybrid Image LBA Planner") { $0.runVerifyHybridImagePlannerSuite() },
        Suite(6, "Disc Image Inspection") { $0.runVerifyDiscImageInspectionSuite() },
        Suite(7, "Sector Inspector") { $0.runVerifySectorInspectorSuite() },
        Suite(8, "Container Stream Probing") { $0.runVerifyMediaProbeSuite() },
        Suite(9, "CD-Text, ISRC and MCN") { $0.runVerifyCDTextSanitizerSuite() },
        Suite(10, "Red Book Frame and PCM Math") { $0.runVerifyRedBookFrameMathSuite() },
        Suite(11, "CUE Sheet Compiler") { $0.runVerifyCueSheetCompilerSuite() },
        Suite(12, "Optical Bitrate Budget") { $0.runVerifyBitrateBudgetSuite() },
        Suite(13, "DVD-9 to DVD-5 Shrink") { $0.runVerifyDVDShrinkSuite() },
        Suite(14, "Audio Project Spanning") { $0.runVerifyAudioSpanningSuite() },
        Suite(15, "Mastering Domain Models") { $0.runVerifyMasteringDomainModelsSuite() },
        Suite(16, "Rescue Policy") { $0.runVerifyRescuePolicySuite() },
        Suite(17, "Burn Set State Machine") { $0.runVerifyBurnSetStateMachineSuite() },
        Suite(18, "Shell-Injection Gate") { $0.runVerifyShellInjectionSuite() },
        Suite(19, "Montage Overlap Math") { $0.runVerifyMontageOverlapSuite() },
        Suite(20, "Label Print Sheet") { $0.runVerifyLabelPrintSheetSuite() },
        Suite(21, "Persistence") { $0.runVerifyPersistenceSuite() },
        Suite(22, "Disc Spanning") { $0.runVerifyDiscSpanningSuite() },
        Suite(23, "Burn Claim Ledger") { $0.runVerifyBurnClaimLedgerSuite() },
        Suite(24, "Observation Forwarding") { $0.runVerifyObservationForwardingSuite() },
        Suite(25, "Clone Stager") { $0.runVerifyCloneStagerSuite() },
        Suite(26, "Crossfade Mailbox") { $0.runVerifyCrossfadeMailboxSuite() },
        Suite(27, "Krouton Server Client") { $0.runVerifyKroutonServerClientSuite() },
        Suite(28, "Integration Reachability") { $0.runVerifyIntegrationReachabilitySuite() },
        Suite(29, "KRSP Golden Vectors") { $0.runVerifyKRSPGoldenVectorSuite() },
        Suite(30, "Burn Set Scheduler") { $0.runVerifyBurnSetSchedulerSuite() },
        Suite(31, "Portable Core") { $0.runVerifyPortableCoreSuite() },
        Suite(32, "Direct Drive") { $0.runVerifyDirectDriveSuite() },
        Suite(33, "Published Formats") { $0.runVerifyPublishedFormatsSuite() },
        Suite(34, "Rescue") { $0.runVerifyRescueSuite() },
        Suite(35, "Console Disc") { $0.runVerifyConsoleDiscSuite() },
        Suite(36, "AVCHD") { $0.runVerifyAVCHDSuite() },
        Suite(37, "Audio Disc") { $0.runVerifyAudioDiscSuite() },
        Suite(38, "HFS") { $0.runVerifyHFSSuite() },
        Suite(39, "Window Layout") { $0.runVerifyWindowLayoutSuite() },
        Suite(40, "Burn Coordinator") { $0.runVerifyBurnCoordinatorSuite() },
    ]

    /// Why `--suite` arguments could not be parsed.
    enum SuiteSelectionError: Error, LocalizedError, Equatable {
        case unknownFlag(String)
        case missingValue(String)
        case invalidSuiteNumber(String)
        case unknownSuiteNumber(Int, maxSuite: Int)

        var errorDescription: String? {
            switch self {
            case .unknownFlag(let flag):
                return "Unknown argument '\(flag)'. Usage: krouton-verify [--suite N[,M...]]"
            case .missingValue(let flag):
                return "Missing suite number after '\(flag)'. Usage: krouton-verify [--suite N[,M...]]"
            case .invalidSuiteNumber(let raw):
                return "Invalid suite number '\(raw)'. Expected an integer between 1 and \(VerifyHarness.allSuites.count)."
            case .unknownSuiteNumber(let number, let maxSuite):
                return "Suite \(number) does not exist (valid suites are 1...\(maxSuite))."
            }
        }
    }

    /// Parses CLI arguments (`--suite N`, `--suite=N`, comma-separated or repeated) and returns the
    /// selected suites in canonical suite-number order. With no arguments, returns `allSuites`.
    static func selectSuites(arguments: [String]) throws -> [Suite] {
        guard !arguments.isEmpty else { return allSuites }
        var requested = Set<Int>()
        var index = 0
        while index < arguments.count {
            let arg = arguments[index]
            let rawList: String
            if arg == "--suite" {
                guard index + 1 < arguments.count else { throw SuiteSelectionError.missingValue(arg) }
                rawList = arguments[index + 1]
                index += 2
            } else if arg.hasPrefix("--suite=") {
                rawList = String(arg.dropFirst("--suite=".count))
                guard !rawList.isEmpty else { throw SuiteSelectionError.missingValue("--suite") }
                index += 1
            } else {
                throw SuiteSelectionError.unknownFlag(arg)
            }
            for token in rawList.split(separator: ",", omittingEmptySubsequences: false) {
                let text = String(token)
                guard let number = Int(text) else { throw SuiteSelectionError.invalidSuiteNumber(text) }
                guard (1...allSuites.count).contains(number) else {
                    throw SuiteSelectionError.unknownSuiteNumber(number, maxSuite: allSuites.count)
                }
                requested.insert(number)
            }
        }
        return allSuites.filter { requested.contains($0.number) }
    }
}
