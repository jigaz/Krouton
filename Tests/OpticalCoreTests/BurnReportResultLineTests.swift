#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// The result line on the burn banner.
final class BurnReportResultLineTests: XCTestCase {
    private func report(speed: String, time: String) -> BurnSessionReport {
        BurnSessionReport(isSuccess: true, title: "Burn Complete", summary: "", driveModel: "", firmwareRevision: "",
                          mediaFormattedName: "", volumeName: "", sectorsWrittenLBA: 0, bytesWritten: 0,
                          averageSpeedText: speed, peakSpeedText: "—", elapsedDurationText: time, diagnosticAdvice: "")
    }

    func testAMeasuredBurnGivesItsSpeedAndTime() {
        XCTAssertEqual(report(speed: "24.0x (3600 KB/s)", time: "04:12").resultLine, "24.0x average · 04:12")
    }

    func testOnlyWhatWasMeasuredIsShown() {
        XCTAssertEqual(report(speed: "—", time: "04:12").resultLine, "04:12")
        XCTAssertEqual(report(speed: "8.0x", time: "00:00").resultLine, "8.0x average")
        XCTAssertNil(report(speed: "0.0x", time: "00:00").resultLine)
        XCTAssertNil(report(speed: "-", time: "00:00").resultLine)
    }
}
