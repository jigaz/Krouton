import Foundation

// MARK: - Curved Text Placement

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
