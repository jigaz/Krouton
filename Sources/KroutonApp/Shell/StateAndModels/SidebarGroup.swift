import Foundation

/// The four groups in the Format Chooser, each with its own workspace: Burn, Disc Image
/// Depot, Copy and Label. The raw values are saved as the last category; don't change them.
enum SidebarGroup: String, CaseIterable, Identifiable, Sendable {
    case burn = "BURN"
    case depot = "DISC IMAGE DEPOT"
    case copy = "COPY"
    case label = "LABEL"
    var id: String { rawValue }
}
