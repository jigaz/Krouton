import Foundation

// MARK: - Purging Render Caches

extension LabelGeometry {
    /// Drops every cached background render (kaleidoscope, gradients, Panorama Planet, and the
    /// planet with its adjustments). Called on memory pressure and when the label workspace
    /// closes; the next preview renders again.
    public static func purgeRenderCaches() {
        LabelRenderMemory.purgeAll()
    }
}
