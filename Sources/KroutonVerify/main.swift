import Foundation

// MARK: - Krouton Verify Executable Entry Point

print("=== KROUTON ARCHITECTURE & CORE INVARIANT SUITE (krouton-verify) ===")
var harness = VerifyHarness()

for suite in VerifyHarness.allSuites {
    suite.run(&harness)
}

print("\n🎯 SUMMARY: \(harness.passed) behaviour assertions and \(harness.lintPassed) source-rule checks passed, \(harness.failed) failed.")
if harness.failed > 0 {
    exit(1)
}
