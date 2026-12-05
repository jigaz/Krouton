import Foundation

/// Collects results for `krouton-verify` and for the XCTest bridge in `Tests/KroutonVerifyTests`.
///
/// Two kinds of result are counted separately so the summary means what it says:
///   - `check`: a behaviour assertion. Code ran and produced this value.
///   - `lint`: a source-text rule (file size, banned symbol, required directory). No code ran.
///
/// `VerifyHarness.allSuites` (`VerifyHarness+SuiteList.swift`) lists the suites that report into it.
struct VerifyHarness {
    var passed = 0
    var lintPassed = 0
    var failed = 0
    var failures: [String] = []
    /// When false, nothing is printed; the XCTest bridge reports through `failures` instead.
    var printsProgress = true

    /// The package root, found from this file's own location so the suites do not depend on
    /// the working directory. (`Sources/KroutonVerify/VerifyHarness.swift` -> three levels up.)
    static let repositoryRoot: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    mutating func check(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passed += 1
        } else {
            recordFailure(message)
        }
    }

    mutating func lint(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            lintPassed += 1
        } else {
            recordFailure(message)
        }
    }

    mutating func runSuite(_ title: String, _ block: (inout VerifyHarness) throws -> Void) {
        let beforeFail = failed
        do {
            try block(&self)
            if failed == beforeFail, printsProgress {
                print("  ✅ PASS: \(title)")
            }
        } catch {
            failed += 1
            failures.append("\(title): \(error)")
            if printsProgress { print("  ❌ ERROR in \(title): \(error)") }
        }
    }

    private mutating func recordFailure(_ message: String) {
        failed += 1
        failures.append(message)
        if printsProgress { print("  ❌ FAIL: \(message)") }
    }
}
