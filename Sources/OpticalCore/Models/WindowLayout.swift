import Foundation

// MARK: - Column Sizes

/// How much room one column of the main window has. A view in a narrow column shows its short
/// labels and leaves out secondary text, so nothing has to wrap.
public enum ColumnSize: String, Sendable, Equatable, CaseIterable {
    case regular
    case narrow
}

/// When a column counts as narrow, with a gap so a label doesn't flicker between its long and
/// short form while a splitter is dragged across the line: a regular column turns narrow below
/// `narrowBelow`, and a narrow one turns regular again above `regularAbove`. The first layout,
/// with nothing to compare to, uses `startsNarrowBelow`.
public struct ColumnBreakpoint: Sendable, Equatable {
    public let narrowBelow: Double
    public let regularAbove: Double
    public let startsNarrowBelow: Double

    public init(narrowBelow: Double, regularAbove: Double, startsNarrowBelow: Double) {
        self.narrowBelow = narrowBelow
        self.regularAbove = regularAbove
        self.startsNarrowBelow = startsNarrowBelow
    }

    /// The size for `width`, given the size the column had before (nil for the first layout).
    public func size(forWidth width: Double, previous: ColumnSize?) -> ColumnSize {
        switch previous {
        case nil: return width < startsNarrowBelow ? .narrow : .regular
        case .regular?: return width < narrowBelow ? .narrow : .regular
        case .narrow?: return width > regularAbove ? .regular : .narrow
        }
    }
}

// MARK: - Window Layout

/// The sizes of the main window's three columns: the format sidebar, the workspace and the
/// destination queue. They resize separately, so each has its own size.
///
/// The breakpoints are the ones the separate flags used before 2026-11-27
/// (`isLeftSidebarUltraSkinny`, `isCenterWorkspaceNarrow`, `isRightQueueCompact`), whose short
/// labels were sized for them. Change one only together with the labels it guards.
public struct WindowLayout: Sendable, Equatable {
    /// The format sidebar.
    public var sidebar: ColumnSize
    /// The center workspace.
    public var workspace: ColumnSize
    /// The destination queue.
    public var queue: ColumnSize

    public init(sidebar: ColumnSize = .regular, workspace: ColumnSize = .regular,
                queue: ColumnSize = .regular) {
        self.sidebar = sidebar
        self.workspace = workspace
        self.queue = queue
    }

    /// Every column regular.
    public static let regular = WindowLayout()

    /// Breakpoints for the format sidebar, in points.
    public static let sidebarBreakpoint = ColumnBreakpoint(narrowBelow: 215, regularAbove: 228, startsNarrowBelow: 215)
    /// Breakpoints for the workspace, in points.
    public static let workspaceBreakpoint = ColumnBreakpoint(narrowBelow: 510, regularAbove: 535, startsNarrowBelow: 520)
    /// Breakpoints for the destination queue, in points.
    public static let queueBreakpoint = ColumnBreakpoint(narrowBelow: 355, regularAbove: 368, startsNarrowBelow: 355)

    /// The layout for these column widths. Pass the previous layout to keep the gap between
    /// the breakpoints; nil for the first layout of a window.
    public static func forWidths(sidebar: Double, workspace: Double, queue: Double,
                                 previous: WindowLayout?) -> WindowLayout {
        WindowLayout(
            sidebar: sidebarBreakpoint.size(forWidth: sidebar, previous: previous?.sidebar),
            workspace: workspaceBreakpoint.size(forWidth: workspace, previous: previous?.workspace),
            queue: queueBreakpoint.size(forWidth: queue, previous: previous?.queue))
    }
}

// MARK: - Column Widths

/// How wide the main window draws its three columns, and which side columns it shows.
///
/// The workspace never gets less than `minimumWorkspace`: when the window narrows, the format
/// sidebar shrinks to its minimum first, then the destination queue, and then one side column
/// steps aside (the one not in `keeps`), then the other. A column that steps aside comes back by
/// itself when the window widens again; only the toolbar toggles hide one for good.
public struct MainWindowColumns: Sendable, Equatable {
    /// One of the two side columns.
    public enum Side: Sendable, Equatable {
        case sidebar
        case queue
    }

    /// The format sidebar's width, in points.
    public static let sidebarRange: ClosedRange<Double> = 182...340
    /// The destination queue's width, in points.
    public static let queueRange: ClosedRange<Double> = 262...440
    /// The narrowest the workspace gets. Its regular layout is drawn for this width and up.
    public static let minimumWorkspace: Double = 600
    /// The width of the splitter beside each side column.
    public static let splitter: Double = 11
    /// The narrowest window: the workspace and the destination queue at their minimums.
    public static var minimumWindowWidth: Double { minimumWorkspace + splitter + queueRange.lowerBound }

    /// Whether the format sidebar is drawn.
    public var showsSidebar: Bool
    /// Whether the destination queue is drawn.
    public var showsQueue: Bool
    /// The sidebar's width, also while it is hidden (the width it comes back at).
    public var sidebar: Double
    /// The workspace's width.
    public var workspace: Double
    /// The queue's width, also while it is hidden.
    public var queue: Double

    /// The sidebar's drawn width: 0 while hidden.
    public var drawnSidebar: Double { showsSidebar ? sidebar : 0 }
    /// The queue's drawn width: 0 while hidden.
    public var drawnQueue: Double { showsQueue ? queue : 0 }

    /// The columns for a window `width` points wide. `wantsSidebar` and `wantsQueue` are the
    /// toolbar toggles; `preferredSidebar` and `preferredQueue` the widths the splitters were
    /// dragged to; `keeps` the side column that stays when only one fits.
    public static func fit(width: Double, wantsSidebar: Bool, wantsQueue: Bool,
                           preferredSidebar: Double, preferredQueue: Double,
                           keeps: Side) -> MainWindowColumns {
        let needsSidebar = sidebarRange.lowerBound + splitter
        let needsQueue = queueRange.lowerBound + splitter
        var showsSidebar = wantsSidebar
        var showsQueue = wantsQueue
        if showsSidebar && showsQueue && width < minimumWorkspace + needsSidebar + needsQueue {
            if keeps == .sidebar { showsQueue = false } else { showsSidebar = false }
        }
        if showsSidebar && width < minimumWorkspace + needsSidebar { showsSidebar = false }
        if showsQueue && width < minimumWorkspace + needsQueue { showsQueue = false }

        let splitters = (showsSidebar ? splitter : 0) + (showsQueue ? splitter : 0)
        var queue = clamp(preferredQueue, to: queueRange)
        var sidebar = clamp(preferredSidebar, to: sidebarRange)
        // The sidebar gives way first, down to its minimum; then the queue.
        if showsSidebar {
            let room = width - splitters - (showsQueue ? queue : 0) - minimumWorkspace
            sidebar = clamp(min(sidebar, room), to: sidebarRange)
        }
        if showsQueue {
            let room = width - splitters - (showsSidebar ? sidebar : 0) - minimumWorkspace
            queue = clamp(min(queue, room), to: queueRange)
        }
        let workspace = max(0, width - splitters - (showsSidebar ? sidebar : 0) - (showsQueue ? queue : 0))
        return MainWindowColumns(showsSidebar: showsSidebar, showsQueue: showsQueue,
                                 sidebar: sidebar, workspace: workspace, queue: queue)
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
