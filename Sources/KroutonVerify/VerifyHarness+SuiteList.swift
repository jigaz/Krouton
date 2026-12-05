import Foundation

// MARK: - Suite List

extension VerifyHarness {
    /// One runner from the list below and the suite numbers it covers.
    struct SuiteGroup: Sendable {
        /// The suite numbers and subject, for failure messages.
        let name: String
        let run: @Sendable (inout VerifyHarness) -> Void
    }

    /// Every suite, in suite-number order. `main.swift` (`swift run krouton-verify`) and the XCTest
    /// bridge (`swift test`) both run exactly this list, so a new suite is added here once.
    static let allSuites: [SuiteGroup] = [
        SuiteGroup(name: "1-3 Architecture and Shell") { $0.runVerifyArchitectureAndShellSuites() },
        SuiteGroup(name: "4-7 Image and Sector") { $0.runVerifyImageAndSectorSuites() },
        SuiteGroup(name: "8-14 Audio and Video") { $0.runVerifyAudioAndVideoSuites() },
        SuiteGroup(name: "15 Mastering Domain Models") { $0.runVerifyMasteringDomainModelsSuite() },
        SuiteGroup(name: "16-18 Hardware and Burn") { $0.runVerifyHardwareAndBurnSuites() },
        SuiteGroup(name: "19-22 Label and Persistence") { $0.runVerifyLabelAndPersistenceSuites() },
        SuiteGroup(name: "23-27 Peer Agent Synthesis and Krouton Server") { $0.runVerifyPeerAgentSynthesisSuites() },
        SuiteGroup(name: "28 Integration Reachability") { $0.runVerifyIntegrationReachabilitySuite() },
        SuiteGroup(name: "29 Krouton Server Golden Vectors") { $0.runVerifySpooldGoldenVectorSuite() },
        SuiteGroup(name: "30 Burn Set Scheduler") { $0.runVerifyBurnSetSchedulerSuite() },
        SuiteGroup(name: "31 Portable Core") { $0.runVerifyPortableCoreSuite() },
        SuiteGroup(name: "32 Direct Drive") { $0.runVerifyDirectDriveSuite() },
        SuiteGroup(name: "33 Published Formats") { $0.runVerifyPublishedFormatsSuite() },
        SuiteGroup(name: "34 Rescue") { $0.runVerifyRescueSuite() },
        SuiteGroup(name: "35 Console Disc") { $0.runVerifyConsoleDiscSuite() },
        SuiteGroup(name: "36 AVCHD") { $0.runVerifyAVCHDSuite() },
        SuiteGroup(name: "37 Audio Disc") { $0.runVerifyAudioDiscSuite() },
        SuiteGroup(name: "38 HFS") { $0.runVerifyHFSSuite() },
        SuiteGroup(name: "39 Window Layout") { $0.runVerifyWindowLayoutSuite() },
        SuiteGroup(name: "40 Burn Coordinator") { $0.runVerifyBurnCoordinatorSuite() },
    ]
}
