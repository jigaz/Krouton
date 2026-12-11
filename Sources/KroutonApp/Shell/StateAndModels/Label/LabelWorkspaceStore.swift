import Foundation
import LabelKit
import Observation
import OpticalCore
import SwiftUI

// MARK: - Label Workspace Store

/// The label workspace's own state: the undo history (up to 32 steps, a cursor into
/// `timeline`), the geometry override, freehand drawing and the transient status line. The
/// Edit menu's Undo and Redo act on this history.
@Observable
@MainActor
final class LabelWorkspaceStore {
    var workingGeometryOverride: DiscLabelGeometry? = nil
    var transientStatusBanner: String = ""
    var isFreehandDrawMode: Bool = false
    var autoSnapFreehandShapes: Bool = true
    /// The Planet tool's photo picker is showing.
    var isChoosingPlanetPhoto: Bool = false
    private(set) var timeline: [LabelCanvasSnapshot] = []
    private(set) var cursor: Int = -1
    let maxHistoryDepth: Int = 32
    private var suppressRecordingUntil: TimeInterval = 0
    private var lastEditTimestamp: TimeInterval = 0

    init() {}

    var canUndo: Bool { cursor > 0 && timeline.indices.contains(cursor - 1) }
    var canRedo: Bool { cursor >= 0 && (cursor + 1) < timeline.count }

    func seedInitialSnapshotIfNeeded(from store: StateStore) {
        if timeline.isEmpty {
            let initial = LabelCanvasSnapshot(from: store, overrideGeometry: workingGeometryOverride)
            timeline = [initial]
            cursor = 0
        }
    }

    /// Called before an explicit discrete action or automatically via `.onChange` when canvas state changes.
    func recordUndoSnapshot(from store: StateStore, coalesceWindow: TimeInterval = 0.0) {
        let now = ProcessInfo.processInfo.systemUptime
        guard now >= suppressRecordingUntil else { return }
        seedInitialSnapshotIfNeeded(from: store)
        let current = LabelCanvasSnapshot(from: store, overrideGeometry: workingGeometryOverride)
        guard timeline.indices.contains(cursor) else { return }
        guard current.isMeaningfullyDifferent(from: timeline[cursor]) else { return }

        if cursor < timeline.count - 1 {
            timeline.removeSubrange((cursor + 1)..<timeline.count)
        }
        if coalesceWindow > 0, (now - lastEditTimestamp) < coalesceWindow, cursor > 0 {
            timeline[cursor] = current
        } else {
            timeline.append(current)
            if timeline.count > maxHistoryDepth {
                timeline.removeFirst(timeline.count - maxHistoryDepth)
            }
            cursor = timeline.count - 1
        }
        lastEditTimestamp = now
    }

    func undo(into store: StateStore) {
        seedInitialSnapshotIfNeeded(from: store)
        // Flush any unrecorded live state into the timeline before stepping back
        let live = LabelCanvasSnapshot(from: store, overrideGeometry: workingGeometryOverride)
        if timeline.indices.contains(cursor), live.isMeaningfullyDifferent(from: timeline[cursor]) {
            if cursor < timeline.count - 1 {
                timeline.removeSubrange((cursor + 1)..<timeline.count)
            }
            timeline.append(live)
            cursor = timeline.count - 1
        }
        guard cursor > 0 else { return }
        cursor -= 1
        suppressRecordingUntil = ProcessInfo.processInfo.systemUptime + 0.35
        lastEditTimestamp = 0
        workingGeometryOverride = timeline[cursor].apply(to: store)
    }

    func redo(into store: StateStore) {
        guard (cursor + 1) < timeline.count else { return }
        cursor += 1
        suppressRecordingUntil = ProcessInfo.processInfo.systemUptime + 0.35
        lastEditTimestamp = 0
        workingGeometryOverride = timeline[cursor].apply(to: store)
    }
}
