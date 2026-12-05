#if canImport(XCTest)
import XCTest
#else
import Foundation
open class XCTestCase { public init() {} }
public func XCTAssertEqual<T: Equatable>(_ a: T, _ b: T) { precondition(a == b) }
public func XCTAssertNotEqual<T: Equatable>(_ a: T, _ b: T) { precondition(a != b) }
public func XCTAssertTrue(_ cond: Bool) { precondition(cond) }
public func XCTAssertFalse(_ cond: Bool) { precondition(!cond) }
public func XCTAssertGreaterThan<T: Comparable>(_ a: T, _ b: T) { precondition(a > b) }
public func XCTAssertGreaterThanOrEqual<T: Comparable>(_ a: T, _ b: T) { precondition(a >= b) }
public func XCTAssertLessThan<T: Comparable>(_ a: T, _ b: T) { precondition(a < b) }
#endif
@testable import OpticalCore

/// Format names describe only what Krouton writes: no Rock Ridge tree, no UDF 2.60 (the writer
/// does 2.50), and no lifetime promises.
final class WorkflowCatalogClaimsTests: XCTestCase {
    func testDisplayTextClaimsNothingTheWritersDontDo() {
        for spec in OpticalWorkflowCatalog.defaultFormats {
            let text = "\(spec.technicalName) \(spec.colloquialName) \(spec.bookOrFileSystem)"
            XCTAssertFalse(text.contains("Rock Ridge"))
            XCTAssertFalse(text.contains("UDF 2.60"))
            XCTAssertFalse(text.contains("1,000-Year"))
        }
    }
}
