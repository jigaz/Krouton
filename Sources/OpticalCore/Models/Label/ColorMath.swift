import Foundation
import SwiftUI

// MARK: - Color Math

/// Color arithmetic for the theme and label code, without AppKit: sRGB components, HSB conversion,
/// Display P3 colors and the theme's secondary accents.
public enum ColorMath {
    /// The color's sRGB components and opacity, clamped to 0…1.
    public static func extractSRGB(_ color: Color) -> (r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat) {
        let resolved = color.resolve(in: EnvironmentValues())
        return (
            CGFloat(max(0.0, min(1.0, resolved.red))),
            CGFloat(max(0.0, min(1.0, resolved.green))),
            CGFloat(max(0.0, min(1.0, resolved.blue))),
            CGFloat(max(0.0, min(1.0, resolved.opacity)))
        )
    }

    /// Hue, saturation and brightness (each 0…1) for an sRGB color.
    public static func rgbToHSB(r: CGFloat, g: CGFloat, b: CGFloat) -> (h: CGFloat, s: CGFloat, v: CGFloat) {
        let maxC = max(r, max(g, b))
        let minC = min(r, min(g, b))
        let delta = maxC - minC

        var h: CGFloat = 0.0
        let s: CGFloat = (maxC == 0.0) ? 0.0 : (delta / maxC)
        let v: CGFloat = maxC

        if delta > 0.00001 {
            if maxC == r {
                h = (g - b) / delta
                if h < 0.0 { h += 6.0 }
            } else if maxC == g {
                h = 2.0 + (b - r) / delta
            } else {
                h = 4.0 + (r - g) / delta
            }
            h /= 6.0
        }
        return (h, s, v)
    }

}
