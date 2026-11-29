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

    // MARK: - Column Widths

    func testTheWorkspaceNeverGetsLessThanItsMinimum() {
        for width in stride(from: MainWindowColumns.minimumWindowWidth, through: 2400, by: 7) {
            for keeps in [MainWindowColumns.Side.sidebar, .queue] {
                let c = MainWindowColumns.fit(width: width, wantsSidebar: true, wantsQueue: true,
                                              preferredSidebar: 340, preferredQueue: 440, keeps: keeps)
                XCTAssertGreaterThanOrEqual(c.workspace, MainWindowColumns.minimumWorkspace, "width \(width)")
                let splitters = (c.showsSidebar ? 11.0 : 0) + (c.showsQueue ? 11.0 : 0)
                XCTAssertEqual(c.drawnSidebar + c.workspace + c.drawnQueue + splitters, width, accuracy: 0.001)
                if c.showsSidebar { XCTAssertTrue(MainWindowColumns.sidebarRange.contains(c.sidebar)) }
                if c.showsQueue { XCTAssertTrue(MainWindowColumns.queueRange.contains(c.queue)) }
            }
        }
    }

    func testSideColumnsShrinkBeforeOneStepsAside() {
        // 182 + 11 + 600 + 11 + 262 = 1066: all three fit at their minimums.
        let tight = MainWindowColumns.fit(width: 1066, wantsSidebar: true, wantsQueue: true,
                                          preferredSidebar: 300, preferredQueue: 400, keeps: .queue)
        XCTAssertTrue(tight.showsSidebar && tight.showsQueue)
        XCTAssertEqual(tight.sidebar, 182)
        XCTAssertEqual(tight.queue, 262)
        let crowded = MainWindowColumns.fit(width: 1065, wantsSidebar: true, wantsQueue: true,
                                            preferredSidebar: 300, preferredQueue: 400, keeps: .queue)
        XCTAssertFalse(crowded.showsSidebar)
        XCTAssertTrue(crowded.showsQueue)
        let keepsSidebar = MainWindowColumns.fit(width: 1065, wantsSidebar: true, wantsQueue: true,
                                                 preferredSidebar: 300, preferredQueue: 400, keeps: .sidebar)
        XCTAssertTrue(keepsSidebar.showsSidebar)
        XCTAssertFalse(keepsSidebar.showsQueue)
    }

    func testAWideWindowKeepsTheDraggedWidths() {
        let c = MainWindowColumns.fit(width: 1440, wantsSidebar: true, wantsQueue: true,
                                      preferredSidebar: 196, preferredQueue: 315, keeps: .queue)
        XCTAssertEqual(c.sidebar, 196)
        XCTAssertEqual(c.queue, 315)
        XCTAssertEqual(c.workspace, 1440 - 196 - 315 - 22)
    }

    func testTheSmallestWindowFitsTheWorkspaceAndTheQueue() {
        let c = MainWindowColumns.fit(width: MainWindowColumns.minimumWindowWidth, wantsSidebar: true, wantsQueue: true,
                                      preferredSidebar: 196, preferredQueue: 315, keeps: .queue)
        XCTAssertTrue(c.showsQueue)
        XCTAssertFalse(c.showsSidebar)
        XCTAssertEqual(c.workspace, MainWindowColumns.minimumWorkspace)
    }
}
