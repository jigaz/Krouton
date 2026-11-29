import Foundation
import LabelKit
import Observation
import OpticalCore
import SwiftUI

// MARK: - Label Canvas Undo

/// One state of the label canvas, as Undo and Redo (⌘Z, ⇧⌘Z) step through them.
struct LabelCanvasSnapshot: Equatable, Sendable {
    var templateStyle: LabelTemplate
    var backgroundStyle: VectorBackgroundStyle
    var vectorShapes: [VectorShapeLayer]
    var primaryRGBA: RGBAColor
    var secondaryRGBA: RGBAColor
    var gradientMidpoint: Double
    var gradientAngle: Double
    var gpuSeedPattern: GPUSeedPattern
    var kaleidoscopeRig: KaleidoscopeMirrorRig
    var kaleidoscopeFacets: Int
    var chamberTumble: Double
    var planet: PlanetSettings
    var bgAdjustments: BackgroundAdjustments
    var textElements: [LabelTextElement]
    var selectedTextID: UUID?
    var workingGeometryOverride: DiscLabelGeometry?
    var artwork: ArtworkReference?

    /// The cover artwork, compared by decode rather than by its pixels.
    struct ArtworkReference: Equatable, Sendable {
        let artwork: LabelArtwork
        static func == (a: Self, b: Self) -> Bool { a.artwork.identity == b.artwork.identity }
    }

    @MainActor
    init(from store: StateStore, overrideGeometry: DiscLabelGeometry?) {
        let (r1, g1, b1, a1) = ColorMath.extractSRGB(store.labelBgPrimaryColor)
        let (r2, g2, b2, a2) = ColorMath.extractSRGB(store.labelBgSecondaryColor)
        self.templateStyle = store.selectedLabelTemplate
        self.backgroundStyle = store.labelBackgroundStyle
        self.vectorShapes = store.labelVectorShapes
        self.primaryRGBA = RGBAColor(r: Double(r1), g: Double(g1), b: Double(b1), a: Double(a1))
        self.secondaryRGBA = RGBAColor(r: Double(r2), g: Double(g2), b: Double(b2), a: Double(a2))
        self.gradientMidpoint = store.labelGradientMidpoint
        self.gradientAngle = store.labelGradientAngle
        self.gpuSeedPattern = store.labelGPUSeedPattern
        self.kaleidoscopeRig = store.labelKaleidoscopeRig
        self.kaleidoscopeFacets = store.labelKaleidoscopeFacets
        self.chamberTumble = store.labelChamberTumble
        self.planet = store.labelPlanet
        self.bgAdjustments = store.labelBgAdjustments
        self.textElements = store.labelTextElements
        self.selectedTextID = store.labelSelectedTextID
        self.workingGeometryOverride = overrideGeometry
        self.artwork = store.labelArtwork.map { ArtworkReference(artwork: $0) }
    }

    /// Epsilon-tolerant comparison so ColorPicker / Slider float rounding never triggers a false edit after Undo/Redo.
    func isMeaningfullyDifferent(from other: LabelCanvasSnapshot) -> Bool {
        if templateStyle != other.templateStyle { return true }
        if backgroundStyle != other.backgroundStyle { return true }
        if vectorShapes != other.vectorShapes { return true }
        if gpuSeedPattern != other.gpuSeedPattern { return true }
        if kaleidoscopeRig != other.kaleidoscopeRig { return true }
        if kaleidoscopeFacets != other.kaleidoscopeFacets { return true }
        if workingGeometryOverride != other.workingGeometryOverride { return true }
        if bgAdjustments != other.bgAdjustments { return true }
        if abs(gradientMidpoint - other.gradientMidpoint) > 0.002 { return true }
        if abs(gradientAngle - other.gradientAngle) > 0.05 { return true }
        if abs(chamberTumble - other.chamberTumble) > 0.002 { return true }
        if planet != other.planet { return true }
        if artwork != other.artwork { return true }
        if !Self.rgbaNearEqual(primaryRGBA, other.primaryRGBA) { return true }
        if !Self.rgbaNearEqual(secondaryRGBA, other.secondaryRGBA) { return true }
        if textElements.count != other.textElements.count { return true }
        for (a, b) in zip(textElements, other.textElements) {
            if a.id != b.id || a.text != b.text || a.isCurvedArc != b.isCurvedArc ||
               a.isBottomUpright != b.isBottomUpright || a.isBold != b.isBold ||
               a.hasDropShadow != b.hasDropShadow || a.fontDesignRaw != b.fontDesignRaw ||
               abs(a.radiusMM - b.radiusMM) > 0.02 || abs(a.angleDegrees - b.angleDegrees) > 0.05 ||
               abs(a.fontSizePoints - b.fontSizePoints) > 0.05 || abs(a.letterTracking - b.letterTracking) > 0.005 ||
               !Self.rgbaNearEqual(a.color, b.color) {
                return true
            }
        }
        return false
    }

    private static func rgbaNearEqual(_ a: RGBAColor, _ b: RGBAColor) -> Bool {
        abs(a.r - b.r) < 0.004 && abs(a.g - b.g) < 0.004 && abs(a.b - b.b) < 0.004 && abs(a.a - b.a) < 0.004
    }

    @MainActor
    func apply(to store: StateStore) -> DiscLabelGeometry? {
        store.selectedLabelTemplate = templateStyle
        store.labelBackgroundStyle = backgroundStyle
        store.labelVectorShapes = vectorShapes
        store.labelBgPrimaryColor = Color(red: primaryRGBA.r, green: primaryRGBA.g, blue: primaryRGBA.b, opacity: primaryRGBA.a)
        store.labelBgSecondaryColor = Color(red: secondaryRGBA.r, green: secondaryRGBA.g, blue: secondaryRGBA.b, opacity: secondaryRGBA.a)
        store.labelGradientMidpoint = gradientMidpoint
        store.labelGradientAngle = gradientAngle
        store.labelGPUSeedPattern = gpuSeedPattern
        store.labelKaleidoscopeRig = kaleidoscopeRig
        store.labelKaleidoscopeFacets = kaleidoscopeFacets
        store.labelChamberTumble = chamberTumble
        store.labelPlanet = planet
        store.labelBgAdjustments = bgAdjustments
        store.labelArtwork = artwork?.artwork
        store.labelTextElements = textElements
        if let sel = selectedTextID, textElements.contains(where: { $0.id == sel }) {
            store.labelSelectedTextID = sel
        } else {
            store.labelSelectedTextID = textElements.last?.id
        }
        return workingGeometryOverride
    }
}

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
