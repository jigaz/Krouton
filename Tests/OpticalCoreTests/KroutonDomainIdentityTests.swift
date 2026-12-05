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

/// The domain, subsystems and file types the app names itself with.
final class KroutonDomainIdentityTests: XCTestCase {
    func testDomainIdentitySubsystemsAndUTIs() {
        XCTAssertEqual(KroutonDomainIdentity.domainName, "krouton.app")
        XCTAssertEqual(KroutonDomainIdentity.reverseDNSPrefix, "app.krouton")
        XCTAssertEqual(KroutonDomainIdentity.Module.allCases.count, 11)
        XCTAssertEqual(KroutonDomainIdentity.Module.driveKit.subsystem, "app.krouton.drivekit")
        XCTAssertTrue(KroutonDomainIdentity.sessionVaultDirectory().path.contains("app.krouton"))
    }
}
