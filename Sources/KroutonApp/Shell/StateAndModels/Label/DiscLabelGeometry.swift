import Foundation

/// A disc size and tray offset preset for labels (Settings › Labels & Printers).
struct DiscLabelGeometry: Identifiable, Hashable, Codable, Sendable {
    var id = UUID()
    var name: String
    var outerDiameterMM: Double
    var innerDiameterMM: Double
    var offsetXMM: Double
    var offsetYMM: Double
}
