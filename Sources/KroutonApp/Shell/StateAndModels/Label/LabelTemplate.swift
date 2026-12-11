import Foundation

// MARK: - Label Template

/// The disc label's background template. The raw values are saved in preferences and projects,
/// and never shown: no control lists the templates by name.
enum LabelTemplate: String, CaseIterable, Identifiable, Sendable {
    case synthGrid     = "Synth Technical Grid"
    case vinylGrooves  = "Concentric Workspace Rings"
    case dualHalftone  = "Split-Harmony Radial"
    case archivalSpec  = "Minimalist Archival Spec"
    var id: String { rawValue }
}
