import CoreImage
import LabelKit
import OpticalCore
import SwiftUI

// MARK: - Layer Actions

extension DiscLabelWorkspaceView {
    // MARK: - Text Layers

    /// Adds a curved text layer with the disc's title (or a placeholder) at 44 mm from the center.
    func addCurvedText() {
        store.labelWorkspace.recordUndoSnapshot(from: store)
        let item = LabelTextElement(text: store.discVolumeTitle.isEmpty ? "DISC TITLE" : store.discVolumeTitle, isCurvedArc: true, radiusMM: 44.0, angleDegrees: 0.0, fontSizePoints: 16.0)
        store.labelTextElements.append(item); store.labelSelectedTextID = item.id
    }

    /// Deletes the selected text layer, then selects the last one left.
    func deleteSelectedText() {
        guard let id = store.labelSelectedTextID, let idx = store.labelTextElements.firstIndex(where: { $0.id == id }) else { return }
        store.labelWorkspace.recordUndoSnapshot(from: store)
        store.labelTextElements.remove(at: idx); store.labelSelectedTextID = store.labelTextElements.last?.id
    }

    // MARK: - Contour Tracing

    /// Traces the current kaleidoscope seed's high-contrast outlines (with Vision) into up to six
    /// vector shapes on the disc.
    func traceContours() {
        let (r1, g1, b1, a1) = ColorMath.extractSRGB(store.labelBgPrimaryColor)
        let (r2, g2, b2, a2) = ColorMath.extractSRGB(store.labelBgSecondaryColor)
        let seedCI = LabelGeometry.makeKaleidoscopeSeed(
            pattern: store.labelGPUSeedPattern,
            primaryColor: RGBAColor(r: Double(r1), g: Double(g1), b: Double(b1), a: Double(a1)),
            secondaryColor: RGBAColor(r: Double(r2), g: Double(g2), b: Double(b2), a: Double(a2)),
            dimension: 256.0
        )
        let ciCtx = CIContext()
        guard let cgImg = ciCtx.createCGImage(seedCI, from: CGRect(x: 0, y: 0, width: 256, height: 256)) else { return }
        let (cr, cg, cb, _) = ColorMath.extractSRGB(store.activeAccent)
        let stroke = RGBAColor(r: Double(cr), g: Double(cg), b: Double(cb), a: 0.88)
        let traced = LabelGeometry.contourLayers(cgImage: cgImg, strokeColor: stroke)
        guard !traced.isEmpty else {
            showTransientBanner("No High-Contrast Contours Found in Current Pattern")
            return
        }
        store.labelWorkspace.recordUndoSnapshot(from: store)
        store.labelVectorShapes.append(contentsOf: traced.prefix(6))
        showTransientBanner("Traced \(min(6, traced.count)) Vision Vector Contours onto Disc")
    }

    // MARK: - Auto-Label

    /// Runs Auto-Label: the track list or file list, artwork and colors onto the label.
    func stampTrackOrFileList() {
        Task { @MainActor in
            let summary = await AutoLabelStoreAdapter.applyAutoLabel(to: store)
            showTransientBanner(summary)
        }
    }
}
