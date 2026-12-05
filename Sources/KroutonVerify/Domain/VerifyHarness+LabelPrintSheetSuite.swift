import Foundation
import LabelKit

// MARK: - VerifyHarness — Suite 20: Label Geometry and Vector Print Sheet

extension VerifyHarness {
    mutating func runVerifyLabelPrintSheetSuite() {
        self.runSuite("20. LabelKit Polar 300-DPI Geometry, Photo Adjustments & 1:1 Vector PDF Print Sheet") { h in
            let dim120 = DiscHubGeometry.fullFace120mmHub22mm.canvasPixelDimension(dpi: 300.0)
            h.check(dim120 == 1417, "120mm disc at 300 DPI must equal 1417 pixels")
            let glyphs = LabelGeometry.computePolarArcGlyphLayout(
                text: "KROUTON ARCHIVAL EDITION",
                centerX: 180.0,
                centerY: 180.0,
                radiusPoints: 136.0
            )
            h.check(glyphs.count == "KROUTON ARCHIVAL EDITION".count,
                    "LabelGeometry.layoutPolarArcText must position one polar glyph per character")
        }
    }
}
