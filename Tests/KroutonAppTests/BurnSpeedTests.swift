import AudioKit
import Foundation
import XCTest
@testable import KroutonApp

/// Burn speed labels as DriveKit reports them and as saved.
final class BurnSpeedTests: XCTestCase {
    func testReadsDriveKitsLabels() {
        XCTAssertEqual(BurnSpeed(driveLabel: "24x (4234 KB/s)"), .fixed(multiplier: 24, kilobytesPerSecond: 4234))
        XCTAssertEqual(BurnSpeed(driveLabel: "Max Safe (Auto)"), .maxSafe)
        XCTAssertEqual(BurnSpeed(driveLabel: "flac"), .maxSafe)
        XCTAssertEqual(BurnSpeed(driveLabel: ""), .maxSafe)
        XCTAssertEqual(BurnSpeed(driveLabel: "0x (0 KB/s)"), .maxSafe)
    }

    func testWritesTheLabelDriveKitReadsBack() {
        let speed = BurnSpeed.fixed(multiplier: 8, kilobytesPerSecond: 11080)
        XCTAssertEqual(speed.driveLabel, "8x (11080 KB/s)")
        XCTAssertEqual(BurnSpeed(driveLabel: speed.driveLabel), speed)
        XCTAssertEqual(BurnSpeed.maxSafe.driveLabel, "Max Safe (Auto)")
        XCTAssertEqual(speed.shortTitle, "8x")
    }

    func testASpeedTheDriveDoesntOfferIsTheMaximum() {
        let labels = ["Max Safe (Auto)", "24x (4234 KB/s)", "10x (1764 KB/s)"]
        XCTAssertEqual(BurnSpeed.fixed(multiplier: 10, kilobytesPerSecond: 1764).offered(byDriveLabels: labels),
                       .fixed(multiplier: 10, kilobytesPerSecond: 1764))
        XCTAssertEqual(BurnSpeed.fixed(multiplier: 8, kilobytesPerSecond: 11080).offered(byDriveLabels: labels), .maxSafe)
        XCTAssertEqual(BurnSpeed.fixed(multiplier: 24, kilobytesPerSecond: 4234).offered(byDriveLabels: []), .maxSafe)
    }

    func testTheMenuListsTheMaximumFirstAndOnce() {
        let offered = BurnSpeed.offered(byDriveLabels: ["Max Safe (Auto)", "24x (4234 KB/s)", "24x (4234 KB/s)"])
        XCTAssertEqual(offered, [.maxSafe, .fixed(multiplier: 24, kilobytesPerSecond: 4234)])
        XCTAssertEqual(BurnSpeed.offered(byDriveLabels: []), [.maxSafe])
    }

    func testSavesAsNumbers() throws {
        let fixed = BurnSpeed.fixed(multiplier: 4, kilobytesPerSecond: 705)
        let data = try JSONEncoder().encode(fixed)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Int])
        XCTAssertEqual(object, ["multiplier": 4, "kilobytesPerSecond": 705])
        XCTAssertEqual(try JSONDecoder().decode(BurnSpeed.self, from: data), fixed)
        let maximum = try JSONEncoder().encode(BurnSpeed.maxSafe)
        XCTAssertEqual(String(decoding: maximum, as: UTF8.self), "{}")
        XCTAssertEqual(try JSONDecoder().decode(BurnSpeed.self, from: maximum), .maxSafe)
    }
}
