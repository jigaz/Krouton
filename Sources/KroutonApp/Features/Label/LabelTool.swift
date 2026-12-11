import SwiftUI

// MARK: - Label Tools

/// The label workspace's tools, one per button on the tool rail. `title` is the tool's name
/// (the button's help tag and VoiceOver label), `railLabel` the short word under its icon.
enum LabelTool: String, CaseIterable, Identifiable {
    case select     = "Select"
    case text       = "Text Tool"
    case shapes     = "Vector Shapes"
    case background = "Background"
    case planet     = "Panorama Planet"
    case adjust     = "Adjust FX"
    case discSize   = "Disc Size"
    case print      = "Print Setup"
    var id: String { rawValue }

    var iconName: String {
        switch self {
        case .select:     return "cursorarrow"
        case .text:       return "textformat"
        case .shapes:     return "seal.fill"
        case .background: return "circle.lefthalf.filled"
        case .planet:     return "globe.americas.fill"
        case .adjust:     return "slider.horizontal.3"
        case .discSize:   return "ruler"
        case .print:      return "printer"
        }
    }

    var title: String {
        switch self {
        case .select:     return KroutonL10n.tr("Select")
        case .text:       return KroutonL10n.tr("Text Tool")
        case .shapes:     return KroutonL10n.tr("Vector Shapes")
        case .background: return KroutonL10n.tr("Background")
        case .planet:     return KroutonL10n.tr("Panorama Planet")
        case .adjust:     return KroutonL10n.tr("Adjust FX")
        case .discSize:   return KroutonL10n.tr("Disc Size")
        case .print:      return KroutonL10n.tr("Print Setup")
        }
    }

    var railLabel: String {
        switch self {
        case .select:     return KroutonL10n.tr("Move")
        case .text:       return KroutonL10n.tr("Text")
        case .shapes:     return KroutonL10n.tr("Shapes")
        case .background: return KroutonL10n.tr("Bg")
        case .planet:     return KroutonL10n.tr("Planet")
        case .adjust:     return KroutonL10n.tr("Adjust")
        case .discSize:   return KroutonL10n.tr("Size")
        case .print:      return KroutonL10n.tr("Print")
        }
    }
}
