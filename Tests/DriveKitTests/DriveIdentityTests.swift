import Foundation
import OpticalCore
import XCTest
@testable import DriveKit

/// How drives are told apart: vendor, product and firmware, and a number when two are alike.
final class DriveIdentityTests: XCTestCase {
    func testBaseIDJoinsVendorProductAndFirmware() {
        XCTAssertEqual(DriveIdentity.baseID(vendor: "PIONEER", product: "BD-RW BDR-XD08", firmware: "1.02"),
                       "PIONEER-BD-RW BDR-XD08-1.02")
    }

    func testMissingRegistryPathsStillGiveDistinctIdentifiers() {
        let base = "LG-GP65-1.00"
        let ids = DriveIdentity.uniqueIDs(baseIDs: [base, base, "Other"], registryPaths: [])
        XCTAssertEqual(ids, [base, "\(base)#2", "Other"])
    }

    func testNoDrivesGiveNoIdentifiers() {
        XCTAssertEqual(DriveIdentity.uniqueIDs(baseIDs: [], registryPaths: []), [])
    }
}
