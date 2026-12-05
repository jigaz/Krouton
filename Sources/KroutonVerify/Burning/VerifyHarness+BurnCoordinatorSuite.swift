import Foundation

// MARK: - VerifyHarness — Suite 40: Burn Coordinator

/// Krouton has two ways to burn on this Mac, the destination queue and multi-disc sets. Each
/// used to take the drives without asking the other. `BurnCoordinator` now starts every
/// burn, so neither can start on drives the other is using. This suite keeps every burn going
/// through it; BurnKitTests (BurnCoordinatorTests) test what it decides.
extension VerifyHarness {
    mutating func runVerifyBurnCoordinatorSuite() {
        self.runSuite("40. Burn Coordinator: One Way to the Drives, Queue Pool Tested Outside the App") { h in
            try Self.checkEveryBurnGoesThroughTheCoordinator(&h)
        }
    }

    private static func checkEveryBurnGoesThroughTheCoordinator(_ h: inout VerifyHarness) throws {
        let sources = VerifyHarness.repositoryRoot.appendingPathComponent("Sources")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        var burnCallers: [String] = []
        var imageBurnerCallers: [String] = []
        var setController = ""
        for url in files {
            let path = url.path.components(separatedBy: "/Sources/").last ?? url.lastPathComponent
            let source = try String(contentsOf: url, encoding: .utf8)
            if path.hasPrefix("DriveKit/") || path.hasPrefix("KroutonVerify/") { continue }
            if source.contains(".startPhysicalDataBurn(") { burnCallers.append(path) }
            if source.contains("DiscImageBurner.burn(") && !path.hasPrefix("BurnKit/") { imageBurnerCallers.append(path) }
            if path.hasSuffix("BurnSetController.swift") { setController = source }
        }
        h.lint(burnCallers == ["BurnKit/BurnCoordinator.swift"],
               "Only BurnCoordinator may start a burn on a drive of this Mac; also called from: \(burnCallers.filter { !$0.hasPrefix("BurnKit/") })")
        h.lint(imageBurnerCallers.isEmpty, "Only BurnKit's set scheduler may burn images directly: \(imageBurnerCallers)")
        h.lint(setController.contains("beginSet(") && setController.contains("endSet()"),
               "BurnSetController must claim the drives from BurnCoordinator before a set and give them back after")
    }
}
