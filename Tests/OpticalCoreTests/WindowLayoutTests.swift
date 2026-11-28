#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// The main window's column sizes. Suite 39 compares them with the flags they replaced; these
/// pin the edges of each breakpoint.
final class WindowLayoutTests: XCTestCase {
    func testFirstLayoutUsesTheStartingBreakpoint() {
        let narrow = WindowLayout.forWidths(sidebar: 214, workspace: 519, queue: 354, previous: nil)
        XCTAssertEqual(narrow, WindowLayout(sidebar: .narrow, workspace: .narrow, queue: .narrow))
        let regular = WindowLayout.forWidths(sidebar: 215, workspace: 520, queue: 355, previous: nil)
        XCTAssertEqual(regular, .regular)
    }

    func testRegularTurnsNarrowOnlyBelowTheLowerEdge() {
        let b = WindowLayout.workspaceBreakpoint
        XCTAssertEqual(b.size(forWidth: 510, previous: .regular), .regular)
        XCTAssertEqual(b.size(forWidth: 509.5, previous: .regular), .narrow)
    }

    func testNarrowTurnsRegularOnlyAboveTheUpperEdge() {
        let b = WindowLayout.workspaceBreakpoint
        XCTAssertEqual(b.size(forWidth: 535, previous: .narrow), .narrow)
        XCTAssertEqual(b.size(forWidth: 535.5, previous: .narrow), .regular)
    }

    func testColumnsAreIndependent() {
        let start = WindowLayout.regular
        let next = WindowLayout.forWidths(sidebar: 300, workspace: 700, queue: 300, previous: start)
        XCTAssertEqual(next, WindowLayout(sidebar: .regular, workspace: .regular, queue: .narrow))
    }

    func testEveryGapIsAboveItsLowerEdge() {
        for b in [WindowLayout.sidebarBreakpoint, WindowLayout.workspaceBreakpoint, WindowLayout.queueBreakpoint] {
            XCTAssertTrue(b.regularAbove > b.narrowBelow)
            XCTAssertTrue(b.startsNarrowBelow >= b.narrowBelow && b.startsNarrowBelow <= b.regularAbove)
        }
    }
}
