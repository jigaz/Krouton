#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// The main window's column sizes. Suite 39 compares them with the flags they replaced; these
/// pin the edges of each breakpoint.
final class WindowLayoutTests: XCTestCase {
    func testFirstLayoutUsesTheStartingBreakpoint() {
        let narrow = WindowLayout.forWidths(sidebar: 214, queue: 354, previous: nil)
        XCTAssertEqual(narrow, WindowLayout(sidebar: .narrow, queue: .narrow))
        let regular = WindowLayout.forWidths(sidebar: 215, queue: 355, previous: nil)
        XCTAssertEqual(regular, .regular)
    }

    func testRegularTurnsNarrowOnlyBelowTheLowerEdge() {
        let b = WindowLayout.queueBreakpoint
        XCTAssertEqual(b.size(forWidth: 355, previous: .regular), .regular)
        XCTAssertEqual(b.size(forWidth: 354.5, previous: .regular), .narrow)
    }

    func testNarrowTurnsRegularOnlyAboveTheUpperEdge() {
        let b = WindowLayout.queueBreakpoint
        XCTAssertEqual(b.size(forWidth: 368, previous: .narrow), .narrow)
        XCTAssertEqual(b.size(forWidth: 368.5, previous: .narrow), .regular)
    }

    func testColumnsAreIndependent() {
        let start = WindowLayout.regular
        let next = WindowLayout.forWidths(sidebar: 300, queue: 300, previous: start)
        XCTAssertEqual(next, WindowLayout(sidebar: .regular, queue: .narrow))
    }

    func testEveryGapIsAboveItsLowerEdge() {
        for b in [WindowLayout.sidebarBreakpoint, WindowLayout.queueBreakpoint] {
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
                let floor = c.showsSidebar && c.showsQueue
                    ? MainWindowColumns.minimumWorkspaceWithBothColumns : MainWindowColumns.minimumWorkspace
                XCTAssertGreaterThanOrEqual(c.workspace, floor, "width \(width)")
                let splitters = (c.showsSidebar ? 11.0 : 0) + (c.showsQueue ? 11.0 : 0)
                XCTAssertEqual(c.drawnSidebar + c.workspace + c.drawnQueue + splitters, width, accuracy: 0.001)
                if c.showsSidebar { XCTAssertTrue(MainWindowColumns.sidebarRange.contains(c.sidebar)) }
                if c.showsQueue { XCTAssertTrue(MainWindowColumns.queueRange.contains(c.queue)) }
            }
        }
    }

    func testTheThresholdsAreDerivedFromTheWorkspaceMinimums() {
        XCTAssertEqual(MainWindowColumns.minimumWorkspace, 600)
        XCTAssertEqual(MainWindowColumns.minimumWorkspaceWithBothColumns, 900)
        // 182 + 11 + 900 + 11 + 262 = 1366.
        XCTAssertEqual(MainWindowColumns.widthForBothSideColumns, 1366)
        // 600 + 11 + 262 = 873.
        XCTAssertEqual(MainWindowColumns.minimumWindowWidth, 873)
    }

    func testSideColumnsShrinkBeforeOneStepsAside() {
        // All three fit at their minimums: 182 + 11 + 900 + 11 + 262 = 1366.
        let tight = MainWindowColumns.fit(width: 1366, wantsSidebar: true, wantsQueue: true,
                                          preferredSidebar: 300, preferredQueue: 400, keeps: .queue)
        XCTAssertTrue(tight.showsSidebar && tight.showsQueue)
        XCTAssertEqual(tight.sidebar, 182)
        XCTAssertEqual(tight.queue, 262)
        XCTAssertEqual(tight.workspace, 900)
        let crowded = MainWindowColumns.fit(width: 1365, wantsSidebar: true, wantsQueue: true,
                                            preferredSidebar: 300, preferredQueue: 400, keeps: .queue)
        XCTAssertFalse(crowded.showsSidebar)
        XCTAssertTrue(crowded.showsQueue)
        let keepsSidebar = MainWindowColumns.fit(width: 1365, wantsSidebar: true, wantsQueue: true,
                                                 preferredSidebar: 300, preferredQueue: 400, keeps: .sidebar)
        XCTAssertTrue(keepsSidebar.showsSidebar)
        XCTAssertFalse(keepsSidebar.showsQueue)
    }

    func testWideColumnsGiveWayToKeepTheWorkspaceAt900() {
        // 1,400 pt: the dragged 340 + 440 would leave 578, so they shrink (sidebar first).
        let c = MainWindowColumns.fit(width: 1400, wantsSidebar: true, wantsQueue: true,
                                      preferredSidebar: 340, preferredQueue: 440, keeps: .queue)
        XCTAssertTrue(c.showsSidebar && c.showsQueue)
        XCTAssertEqual(c.workspace, 900)
        XCTAssertEqual(c.sidebar, 182)
        XCTAssertEqual(c.queue, 1400 - 22 - 182 - 900)
    }

    func testAWindowOfAround1000ShowsOneSideColumnAndAWorkspaceOfAtLeast600() {
        let c = MainWindowColumns.fit(width: 1000, wantsSidebar: true, wantsQueue: true,
                                      preferredSidebar: 196, preferredQueue: 315, keeps: .queue)
        XCTAssertFalse(c.showsSidebar)
        XCTAssertTrue(c.showsQueue)
        XCTAssertGreaterThanOrEqual(c.workspace, MainWindowColumns.minimumWorkspace)
    }

    func testAWideWindowKeepsTheDraggedWidths() {
        let c = MainWindowColumns.fit(width: 1440, wantsSidebar: true, wantsQueue: true,
                                      preferredSidebar: 196, preferredQueue: 315, keeps: .queue)
        XCTAssertEqual(c.sidebar, 196)
        XCTAssertEqual(c.queue, 315)
        XCTAssertEqual(c.workspace, 1440 - 196 - 315 - 22)
        XCTAssertGreaterThanOrEqual(c.workspace, MainWindowColumns.minimumWorkspaceWithBothColumns)
    }

    func testTheSmallestWindowFitsTheWorkspaceAndTheQueue() {
        let c = MainWindowColumns.fit(width: MainWindowColumns.minimumWindowWidth, wantsSidebar: true, wantsQueue: true,
                                      preferredSidebar: 196, preferredQueue: 315, keeps: .queue)
        XCTAssertTrue(c.showsQueue)
        XCTAssertFalse(c.showsSidebar)
        XCTAssertEqual(c.workspace, MainWindowColumns.minimumWorkspace)
    }
}
