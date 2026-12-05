import Foundation

// MARK: - Disc Hub Geometry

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
