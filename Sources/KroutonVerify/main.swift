import Foundation

// MARK: - Krouton Verify Executable Entry Point

let selectedSuites: [VerifyHarness.Suite]
do {
    selectedSuites = try VerifyHarness.selectSuites(arguments: Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("error: \(error.localizedDescription)\n".utf8))
    exit(2)
}

print("=== KROUTON ARCHITECTURE & CORE INVARIANT SUITE (krouton-verify) ===")
var harness = VerifyHarness()

for suite in selectedSuites {
    suite.run(&harness)
}

print("\n🎯 SUMMARY: \(harness.passed) behavior assertions and \(harness.lintPassed) source-rule checks passed, \(harness.failed) failed.")
if harness.failed > 0 {
    exit(1)
}
