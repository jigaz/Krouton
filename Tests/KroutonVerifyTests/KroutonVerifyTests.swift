#if canImport(XCTest)
import XCTest
#else
import Foundation
open class XCTestCase { public init() {} }
public func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T, _ msg: String = "", file: StaticString = #file, line: UInt = #line) { precondition(a == b, msg, file: file, line: line) }
public func XCTAssertTrue(_ cond: Bool, _ msg: String = "", file: StaticString = #file, line: UInt = #line) { precondition(cond, msg, file: file, line: line) }
public func XCTAssertFalse(_ cond: Bool, _ msg: String = "", file: StaticString = #file, line: UInt = #line) { precondition(!cond, msg, file: file, line: line) }
public func XCTAssertGreaterThan<T: Comparable>(_ a: T, _ b: T, _ msg: String = "", file: StaticString = #file, line: UInt = #line) { precondition(a > b, msg, file: file, line: line) }
public func XCTFail(_ msg: String = "", file: StaticString = #file, line: UInt = #line) { preconditionFailure(msg, file: file, line: line) }
#endif
@testable import KroutonVerify

/// Runs the `krouton-verify` suites under `swift test`, so one command covers everything: it walks
/// `VerifyHarness.allSuites`, the same list `main.swift` runs. Each failed check becomes its own
/// XCTest failure, prefixed with the suite it came from.
final class KroutonVerifyTests: XCTestCase {
    func testEverySuite() {
        for suite in VerifyHarness.allSuites {
            var harness = VerifyHarness()
            harness.printsProgress = false
            suite.run(&harness)
            for failure in harness.failures {
                XCTFail("Suite \(suite.number) \(suite.title): \(failure)")
            }
            XCTAssertGreaterThan(harness.passed + harness.lintPassed, 0, "Suite \(suite.number) \(suite.title) ran no checks")
        }
    }

    func testSuiteListIsNumberedInOrderWithoutGaps() {
        XCTAssertEqual(VerifyHarness.allSuites.map(\.number), Array(1...VerifyHarness.allSuites.count))
    }

    func testSelectSuitesParsesSingleListAndErrors() throws {
        XCTAssertEqual(try VerifyHarness.selectSuites(arguments: []).map(\.number),
                       VerifyHarness.allSuites.map(\.number))
        XCTAssertEqual(try VerifyHarness.selectSuites(arguments: ["--suite", "36"]).map(\.number), [36])
        XCTAssertEqual(try VerifyHarness.selectSuites(arguments: ["--suite=38"]).map(\.number), [38])
        XCTAssertEqual(try VerifyHarness.selectSuites(arguments: ["--suite", "38,1,36"]).map(\.number), [1, 36, 38])
        XCTAssertEqual(try VerifyHarness.selectSuites(arguments: ["--suite", "36", "--suite", "1", "--suite=36"]).map(\.number), [1, 36])

        XCTAssertThrowsError(try VerifyHarness.selectSuites(arguments: ["--suite"]))
        XCTAssertThrowsError(try VerifyHarness.selectSuites(arguments: ["--suite="]))
        XCTAssertThrowsError(try VerifyHarness.selectSuites(arguments: ["--suite", "abc"]))
        XCTAssertThrowsError(try VerifyHarness.selectSuites(arguments: ["--suite", "0"]))
        XCTAssertThrowsError(try VerifyHarness.selectSuites(arguments: ["--suite", "\(VerifyHarness.allSuites.count + 1)"]))
        XCTAssertThrowsError(try VerifyHarness.selectSuites(arguments: ["--unknown"]))
    }

    // MARK: - The function-length scanner itself

    func testScannerMeasuresBodiesAndIgnoresBracesInStringsAndComments() {
        let source = #"""
        protocol P {
            func requirement(_ x: Int) -> Int
        }
        struct S {
            init(value: Int) {
                self.value = value
            }
            // func commentedOut() {
            func described(
                _ a: Int,
                b: Int
            ) -> String {
                let text = "} not a brace {"
                /* { */
                if a > b {
                    return text
                }
                return "\(a) }"
            }
            var computed: Int { 1 }
        }
        """#
        let found = VerifyFunctionLengthScanner.functions(in: source)
        XCTAssertEqual(found.map(\.name), ["init", "func described"])
        XCTAssertEqual(found.map(\.lineCount), [3, 11])
        XCTAssertEqual(found.map(\.startLine), [5, 9])
    }

    func testScannerFlagsAFunctionOverTheCeiling() {
        let body = (0..<205).map { "    let v\($0) = \($0)" }.joined(separator: "\n")
        let source = "func long() {\n\(body)\n}\nfunc short() {\n}\n"
        let over = VerifyFunctionLengthScanner.functions(in: source).filter { $0.lineCount > 200 }
        XCTAssertEqual(over.map(\.name), ["func long"])
        XCTAssertEqual(over.first?.lineCount, 207)
    }
}
