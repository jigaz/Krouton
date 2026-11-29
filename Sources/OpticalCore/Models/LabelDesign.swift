import Foundation

// MARK: - Disc Label Models (saved in .krut projects)

/// A color as sRGB components and opacity, each 0…1, as saved in projects.
public struct RGBAColor: Codable, Hashable, Sendable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }
}

/// The label background. The raw values are display names and are saved.
public enum VectorBackgroundStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case templateDefault = "Template Default"
    case solidColor      = "Solid Color"
    case linearGradient  = "Linear Gradient"
    case radialGradient  = "Radial Gradient"
    case angularGradient = "Angular Sweep"
    case gpuKaleidoscope = "GPU Kaleidoscope"
    case tinyPlanetGlobe = "360° Tiny Planet"
    /// Cover artwork filling the disc (`LabelArtworkPlacement`), as Auto-Label sets it.
    case coverArtwork    = "Cover Artwork"
    public var id: String { rawValue }
}

/// Cover artwork on the label: the picture, as PNG, and where it sits. It fills the disc, is
/// scaled by `scale`, and is moved by `offsetX`/`offsetY` (fractions of the disc's diameter,
/// positive is right and up) so its subject clears the centre hole.
public struct LabelArtworkPlacement: Codable, Hashable, Sendable {
    public var pngData: Data
    public var offsetX: Double
    public var offsetY: Double
    public var scale: Double

    public init(pngData: Data, offsetX: Double = 0, offsetY: Double = 0, scale: Double = 1) {
        self.pngData = pngData
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.scale = scale
    }
}

/// Image adjustments for the label background.
public struct BackgroundAdjustments: Codable, Hashable, Sendable {
    public var blurRadius: Double = 0.0
    public var brightness: Double = 0.0
    public var contrast: Double = 1.0
    public var hueDegrees: Double = 0.0
    public var saturation: Double = 1.0

    public init(
        blurRadius: Double = 0.0,
        brightness: Double = 0.0,
        contrast: Double = 1.0,
        hueDegrees: Double = 0.0,
        saturation: Double = 1.0
    ) {
        self.blurRadius = blurRadius
        self.brightness = brightness
        self.contrast = contrast
        self.hueDegrees = hueDegrees
        self.saturation = saturation
    }

    /// True when every adjustment is at its neutral value.
    public var isIdentity: Bool {
        abs(blurRadius) < 0.05 &&
        abs(brightness) < 0.005 &&
        abs(contrast - 1.0) < 0.005 &&
        abs(hueDegrees) < 0.1 &&
        abs(saturation - 1.0) < 0.005
    }
}

/// The mirror layout of the kaleidoscope background.
public enum KaleidoscopeMirrorRig: String, Codable, CaseIterable, Identifiable, Sendable {
    case twoMirrorRosette  = "2-Mirror Mandala"
    case threeMirrorPrism  = "3-Mirror Triangle Lattice"
    case eightFoldStarTile = "8-Fold Star Tile"
    public var id: String { rawValue }
}

/// The generated pattern the kaleidoscope background starts from.
public enum GPUSeedPattern: String, Codable, CaseIterable, Identifiable, Sendable {
    case neonLaserPrism   = "Neon Laser Prism"
    case cyberSunburst    = "Cyber Sunburst Horizon"
    case holographicFoil  = "Holographic Lenticular Foil"
    case cmykHalftone     = "Retro CMYK Halftone"
    public var id: String { rawValue }
}

/// The shapes a label's vector layers can be. The raw values are display names and are saved.
public enum VectorShapeKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case line           = "Diagonal Line"
    case curveArc       = "Bezier Arc"
    case roundedRect    = "Rounded Square"
    case circle         = "Circle"
    case triangle       = "Triangle"
    case pentagon       = "Pentagon"
    case rectangle      = "Square"
    case diamond        = "Diamond"
    case capsule        = "Capsule Pill"
    case parallelogram  = "Parallelogram"
    case arrow          = "Arrow"
    case star           = "5-Point Star"
    case concentricRing = "Concentric Ring"
    case polygon        = "Polygon"
    case smoothBezier   = "Smooth Curve"
    case visionContour  = "Vision Contour"
    public var id: String { rawValue }
}

/// A point on the label in disc radii from the centre: (0, 0) is the centre, -1 and 1 the edges,
/// and y grows downwards.
public struct LabelPoint: Codable, Hashable, Sendable {
    public var nx: Double
    public var ny: Double

    public init(nx: Double, ny: Double) {
        self.nx = nx
        self.ny = ny
    }
}

/// A text layer on the label, straight or along an arc.
public struct LabelTextElement: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var isCurvedArc: Bool
    /// For curved text, the arc's radius in mm.
    public var radiusMM: Double
    public var angleDegrees: Double
    public var fontSizePoints: Double
    public var letterTracking: Double
    /// For curved text along the bottom, keeps the letters upright.
    public var isBottomUpright: Bool
    public var isBold: Bool
    public var hasDropShadow: Bool = false
    /// The font design ("Default", "Serif", "Rounded", "Monospaced").
    public var fontDesignRaw: String
    public var color: RGBAColor

    public init(
        id: UUID = UUID(),
        text: String = "NEW DISC TITLE",
        isCurvedArc: Bool = true,
        radiusMM: Double = 44.0,
        angleDegrees: Double = 0.0,
        fontSizePoints: Double = 16.0,
        letterTracking: Double = 1.0,
        isBottomUpright: Bool = false,
        isBold: Bool = true,
        fontDesignRaw: String = "Default",
        color: RGBAColor = RGBAColor(r: 0.10, g: 0.11, b: 0.14, a: 1.0)
    ) {
        self.id = id
        self.text = text
        self.isCurvedArc = isCurvedArc
        self.radiusMM = radiusMM
        self.angleDegrees = angleDegrees
        self.fontSizePoints = fontSizePoints
        self.letterTracking = letterTracking
        self.isBottomUpright = isBottomUpright
        self.isBold = isBold
        self.fontDesignRaw = fontDesignRaw
        self.color = color
    }
}

/// A vector shape on the label.
public struct VectorShapeLayer: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var kind: VectorShapeKind
    public var points: [LabelPoint]
    public var strokeWidthPoints: Double
    public var isClosed: Bool
    public var strokeColor: RGBAColor
    /// The fill, or nil for an outline only.
    public var fillColor: RGBAColor?

    public init(
        id: UUID = UUID(),
        name: String,
        kind: VectorShapeKind,
        points: [LabelPoint],
        strokeWidthPoints: Double = 2.2,
        isClosed: Bool = true,
        strokeColor: RGBAColor = RGBAColor(r: 0.25, g: 0.88, b: 0.96, a: 1.0),
        fillColor: RGBAColor? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.points = points
        self.strokeWidthPoints = strokeWidthPoints
        self.isClosed = isClosed
        self.strokeColor = strokeColor
        self.fillColor = fillColor
    }
}

/// The disc label saved in a project: text, colors, background, layers and print settings.
public struct EmbeddedLabelSpec: Codable, Hashable, Sendable {
    var specVersion: String
    public var primaryArcTitle: String
    public var bottomSubtitle: String
    public var performer: String
    /// The catalog number printed as a barcode.
    public var mcnCatalogBarcode: String
    public var templateStyleRaw: String
    /// The printer tray template.
    public var trayPresetName: String
    /// The printable area's outer diameter in mm.
    public var outerDiameterMM: Double
    /// The printable area's inner (hub) diameter in mm.
    public var innerDiameterMM: Double
    public var offsetXMM: Double
    public var offsetYMM: Double
    public var showTracklistOnDisc: Bool
    public var stampedTracklistLines: [String]
    public var accentPresetIndex: Int
    public var useHarmonySplitComplement: Bool
    public var autoSearchQuery: String
    public var backgroundStyle: VectorBackgroundStyle = .templateDefault
    public var backgroundPrimaryColor: RGBAColor = RGBAColor(r: 0.08, g: 0.10, b: 0.15)
    public var backgroundSecondaryColor: RGBAColor = RGBAColor(r: 0.18, g: 0.36, b: 0.62)
    public var gradientAngleDegrees: Double = 45.0
    public var gpuSeedPattern: GPUSeedPattern = .neonLaserPrism
    public var kaleidoscopeFacetCount: Int = 8
    public var kaleidoscopeMirrorRig: KaleidoscopeMirrorRig = .twoMirrorRosette
    public var kaleidoscopeChamberTumble: Double = 0.35
    /// The panorama planet's settings, and its photo when one was chosen.
    public var planet: PlanetSettings = PlanetSettings()
    public var planetPhotoPath: String?
    /// The cover artwork, when the background is `.coverArtwork` or was once.
    public var artwork: LabelArtworkPlacement?
    public var printSettings: LabelPrintSettings = LabelPrintSettings()
    public var useVisionForegroundCutout: Bool = false
    public var topArcRadiusMM: Double = 47.0
    public var bottomArcRadiusMM: Double = 45.0
    public var arcLetterSpacing: Double = 1.0
    public var textElements: [LabelTextElement] = []
    public var gradientMidpointRatio: Double = 0.50
    public var bgAdjustments: BackgroundAdjustments = BackgroundAdjustments()
    public var vectorShapeLayers: [VectorShapeLayer] = []
    var renderedPreviewPNGBase64: String?

    public init(
        specVersion: String = "1.0",
        primaryArcTitle: String = "THE KROUTON ARCHIVE",
        bottomSubtitle: String = "2026 MASTER EDITION",
        performer: String = "The Kroutons",
        mcnCatalogBarcode: String = "0123456789012",
        templateStyleRaw: String = "Synth Technical Grid",
        trayPresetName: String = "Epson ET-8550 Full Hub (120mm / 18mm)",
        outerDiameterMM: Double = 120.0,
        innerDiameterMM: Double = 18.0,
        offsetXMM: Double = 0.0,
        offsetYMM: Double = 0.0,
        showTracklistOnDisc: Bool = true,
        stampedTracklistLines: [String] = [],
        accentPresetIndex: Int = 8,
        useHarmonySplitComplement: Bool = true,
        autoSearchQuery: String = "",
        renderedPreviewPNGBase64: String? = nil
    ) {
        self.specVersion = specVersion
        self.primaryArcTitle = primaryArcTitle
        self.bottomSubtitle = bottomSubtitle
        self.performer = performer
        self.mcnCatalogBarcode = mcnCatalogBarcode
        self.templateStyleRaw = templateStyleRaw
        self.trayPresetName = trayPresetName
        self.outerDiameterMM = outerDiameterMM
        self.innerDiameterMM = innerDiameterMM
        self.offsetXMM = offsetXMM
        self.offsetYMM = offsetYMM
        self.showTracklistOnDisc = showTracklistOnDisc
        self.stampedTracklistLines = stampedTracklistLines
        self.accentPresetIndex = accentPresetIndex
        self.useHarmonySplitComplement = useHarmonySplitComplement
        self.autoSearchQuery = autoSearchQuery
        self.renderedPreviewPNGBase64 = renderedPreviewPNGBase64
    }
}
