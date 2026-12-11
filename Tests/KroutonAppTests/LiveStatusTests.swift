import Foundation
import XCTest
@testable import KroutonApp

/// The menu bar status.
final class LiveStatusTests: XCTestCase {
    @MainActor private func item(_ id: String, _ fraction: Double?) -> LiveStatus.Item {
        LiveStatus.Item(id: id, title: id, detail: "", fraction: fraction, symbol: "opticaldisc")
    }

    @MainActor func testNothingRunningShowsNoLabel() {
        XCTAssertEqual(LiveStatus.labelText([]), "")
    }

    @MainActor func testUnknownLengthsShowHowManyTasksThereAre() {
        XCTAssertEqual(LiveStatus.labelText([item("burn", nil)]), "")
        XCTAssertEqual(LiveStatus.labelText([item("burn", nil), item("rescue", nil)]), "2")
    }

    @MainActor func testTheFurthestBehindTaskGivesThePercentage() {
        XCTAssertEqual(LiveStatus.labelText([item("burn", 0.5), item("depot-a", 0.257)]), "26%")
        XCTAssertEqual(LiveStatus.labelText([item("burn", nil), item("avchd", 0.9)]), "90%")
        XCTAssertEqual(LiveStatus.labelText([item("burn", 1)]), "100%")
        XCTAssertEqual(LiveStatus.labelText([item("burn", 0)]), "0%")
    }

    @MainActor func testMenuBarChoiceReadsItsSavedValues() {
        XCTAssertEqual(LiveStatus.MenuBarMode(rawValue: "While Krouton is working"), .whileWorking)
        XCTAssertEqual(LiveStatus.MenuBarMode(rawValue: "Always"), .always)
        XCTAssertEqual(LiveStatus.MenuBarMode(rawValue: "Never"), .never)
        XCTAssertNil(LiveStatus.MenuBarMode(rawValue: "Sometimes"))
    }
}
