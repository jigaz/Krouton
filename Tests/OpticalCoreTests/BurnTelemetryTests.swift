#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// The phase scope's graph from Krouton Server telemetry stays small however long a burn runs.
final class BurnTelemetryTests: XCTestCase {
    private func sample(_ fraction: Double) -> BurnTelemetrySample {
        BurnTelemetrySample(progressFraction: fraction, speedMultiplierX: 8, spindleRPM: 0, throughputKBs: 11_080)
    }

    func testAPointCloseToTheLastReplacesIt() {
        var tel = DrivePhaseScopeTelemetry(id: "d", driveName: "Drive")
        tel.appendBoundedSample(sample(0.100))
        tel.appendBoundedSample(sample(0.101))
        XCTAssertEqual(tel.samples.count, 1)
        XCTAssertEqual(tel.samples.last?.progressFraction, 0.101)
        tel.appendBoundedSample(sample(0.11))
        XCTAssertEqual(tel.samples.count, 2)
    }

    func testTheGraphIsThinnedPastTheLimitAndKeepsTheNewestPoint() {
        var tel = DrivePhaseScopeTelemetry(id: "d", driveName: "Drive")
        // Four passes of 250 points 0.4 % apart: 1,000 points, more than the limit.
        for pass in 0..<4 {
            for step in 0..<250 {
                tel.appendBoundedSample(sample(Double(step) * 0.004 + Double(pass) * 0.0001))
            }
        }
        XCTAssertTrue(tel.samples.count <= DrivePhaseScopeTelemetry.maxBoundedSamples)
        XCTAssertTrue(tel.samples.count > DrivePhaseScopeTelemetry.maxBoundedSamples / 4)
        XCTAssertTrue(abs((tel.samples.last?.progressFraction ?? 0) - 0.9963) < 1e-9)
    }
}
