import CoreGraphics
import CoreImage
import Foundation
import Vision

// MARK: - Label Geometry

/// Printable disc sizes: the print diameter and the hub left clear. Not used by the label canvas
/// yet (see PENDING_INTEGRATION.md).
public enum DiscHubGeometry: String, Codable, Sendable, CaseIterable {
    case standard120mmHub41mm     = "Standard 120mm Disc (41mm Clear Hub)"
    case fullFace120mmHub22mm     = "Full-Face Inkjet 120mm (22mm Micro Hub)"
    case miniDisc80mmHub22mm      = "Mini Optical 80mm Disc (22mm Hub)"

    var outerPrintDiameterMM: Double {
        switch self {
        case .standard120mmHub41mm, .fullFace120mmHub22mm: return 118.0
        case .miniDisc80mmHub22mm: return 78.0
        }
    }

    var innerHubDiameterMM: Double {
        switch self {
        case .standard120mmHub41mm: return 41.0
        case .fullFace120mmHub22mm, .miniDisc80mmHub22mm: return 22.0
        }
    }

    /// The side of a square canvas for a 120 mm disc at `dpi`, in pixels (1,417 at 300 dpi).
    public func canvasPixelDimension(dpi: Double = 300.0) -> Int {
        Int(((120.0 / 25.4) * dpi).rounded())
    }
}

/// Where one character of curved text goes.
public struct PolarArcGlyphPlacement: Sendable, Equatable, Identifiable {
    /// The character's index in the text.
    public let id: Int
    /// The character.
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    public let character: String
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    let xPoints: Double
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    let yPoints: Double
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    let angleRadians: Double
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    let tangentRotationRadians: Double
}

/// Label geometry: curved text, shapes, shaders, the PDF print sheet and photo adjustments (see its
/// extensions).
public struct LabelGeometry {
    /// The module version krouton-verify checks.
    public static let version = "0.1.0-alpha.1"

    /// Places each character of `text` evenly along an arc of `arcSpanRadians` centered on
    /// `centerAngleRadians` (the top by default), with the rotation that keeps it tangent.
    public static func computePolarArcGlyphLayout(
        text: String,
        centerX: Double,
        centerY: Double,
        radiusPoints: Double,
        centerAngleRadians: Double = -.pi / 2.0, // Top 12-o'clock crown
        arcSpanRadians: Double = .pi * 0.65
    ) -> [PolarArcGlyphPlacement] {
        let chars = Array(text)
        guard !chars.isEmpty else { return [] }

        if chars.count == 1 {
            let x = centerX + radiusPoints * cos(centerAngleRadians)
            let y = centerY + radiusPoints * sin(centerAngleRadians)
            return [
                PolarArcGlyphPlacement(
                    id: 0,
                    character: String(chars[0]),
                    xPoints: x,
                    yPoints: y,
                    angleRadians: centerAngleRadians,
                    tangentRotationRadians: centerAngleRadians + (.pi / 2.0)
                )
            ]
        }

        let startAngle = centerAngleRadians - (arcSpanRadians / 2.0)
        let step = arcSpanRadians / Double(chars.count - 1)

        return chars.enumerated().map { idx, ch in
            let theta = startAngle + Double(idx) * step
            let x = centerX + radiusPoints * cos(theta)
            let y = centerY + radiusPoints * sin(theta)
            return PolarArcGlyphPlacement(
                id: idx,
                character: String(ch),
                xPoints: x,
                yPoints: y,
                angleRadians: theta,
                tangentRotationRadians: theta + (.pi / 2.0)
            )
        }
    }
}
