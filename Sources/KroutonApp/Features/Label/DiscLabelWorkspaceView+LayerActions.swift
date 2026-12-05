import CoreImage
import LabelKit
import OpticalCore
import SwiftUI

// MARK: - Layer Actions

extension DiscLabelWorkspaceView {
    // MARK: - Text Layers

    func addDefaultCurvedTextLayer() {
        store.labelWorkspaceSubStore.recordUndoSnapshot(from: store)
        let item = LabelTextElement(text: store.discVolumeTitle.isEmpty ? "DISC TITLE" : store.discVolumeTitle, isCurvedArc: true, radiusMM: 44.0, angleDegrees: 0.0, fontSizePoints: 16.0)
        store.labelTextElements.append(item); store.labelSelectedTextID = item.id
    }

    func deleteSelectedLabelTextLayer() {
        guard let id = store.labelSelectedTextID, let idx = store.labelTextElements.firstIndex(where: { $0.id == id }) else { return }
        store.labelWorkspaceSubStore.recordUndoSnapshot(from: store)
        store.labelTextElements.remove(at: idx); store.labelSelectedTextID = store.labelTextElements.last?.id
    }

    // MARK: - Contour Tracing and Track List

    func traceActiveGPUPatternContoursWithVision() {
        let (r1, g1, b1, a1) = ColorMath.extractSRGB(store.labelBgPrimaryColor)
        let (r2, g2, b2, a2) = ColorMath.extractSRGB(store.labelBgSecondaryColor)
        let seedCI = LabelGeometry.makeGPUSeedCIImage(
            pattern: store.labelGPUSeedPattern,
            primaryColor: RGBAColor(r: Double(r1), g: Double(g1), b: Double(b1), a: Double(a1)),
            secondaryColor: RGBAColor(r: Double(r2), g: Double(g2), b: Double(b2), a: Double(a2)),
            dimension: 256.0
        )
        let ciCtx = CIContext()
        guard let cgImg = ciCtx.createCGImage(seedCI, from: CGRect(x: 0, y: 0, width: 256, height: 256)) else { return }
        let (cr, cg, cb, _) = ColorMath.extractSRGB(store.activeAccent)
        let stroke = RGBAColor(r: Double(cr), g: Double(cg), b: Double(cb), a: 0.88)
        let traced = LabelGeometry.traceImageContoursWithVision(cgImage: cgImg, strokeColor: stroke)
        guard !traced.isEmpty else {
            showTransientBanner("No High-Contrast Contours Found in Current Pattern")
            return
        }
        store.labelWorkspaceSubStore.recordUndoSnapshot(from: store)
        store.labelVectorShapes.append(contentsOf: traced.prefix(6))
        showTransientBanner("Traced \(min(6, traced.count)) Vision Vector Contours onto Disc")
    }

    // MARK: - Stamping the Track List or File List

    func stampProjectTracklistOrManifestOnDisc() {
        Task { @MainActor in
            let summary = await AutoLabelStoreAdapter.generateAndApply(to: store)
            showTransientBanner(summary)
        }
    }

    func safeTextElementBinding<T: Equatable>(
        _ index: Int,
        _ keyPath: WritableKeyPath<LabelTextElement, T>,
        default defaultValue: T
    ) -> Binding<T> {
        Binding(
            get: {
                guard store.labelTextElements.indices.contains(index) else { return defaultValue }
                return store.labelTextElements[index][keyPath: keyPath]
            },
            set: { newValue in
                guard store.labelTextElements.indices.contains(index) else { return }
                if store.labelTextElements[index][keyPath: keyPath] != newValue {
                    store.labelWorkspaceSubStore.recordUndoSnapshot(from: store, coalesceWindow: 0.45)
                    store.labelTextElements[index][keyPath: keyPath] = newValue
                }
            }
        )
    }
}
