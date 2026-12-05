import CoreText
import LabelKit
import OpticalCore
import SwiftUI

// MARK: - Disc Label Canvas

/// The label itself, drawn: the background, the alignment grid, shapes and text, and the spindle
/// hole. The workspace shows it on screen with its editing callbacks; an export renders it with
/// `isExportMode` at print size.
struct DiscLabelArtworkCanvas: View {
    @State var activeDragTargetID: UUID?
    @State var freehandDraftPoints: [LabelPoint] = []
    var onCommitFreehandStroke: (([LabelPoint]) -> Void)? = nil
    let preset: DiscLabelGeometry
    let isExportMode: Bool
    let diameterPoints: CGFloat

    // What to draw (each has a default so a bare canvas is a blank disc)
    var backgroundStyle: VectorBackgroundStyle
    var bgPrimaryColor: Color
    var bgSecondaryColor: Color
    var gradientMidpoint: Double
    var gradientAngle: Double
    var gpuSeedPattern: GPUSeedPattern
    var kaleidoscopeFacets: Int
    var kaleidoscopeRig: KaleidoscopeMirrorRig
    var chamberTumble: Double
    var planet: PlanetSettings
    var planetSource: PlanetSource?
    /// The cover artwork a `.coverArtwork` background shows.
    var artwork: LabelArtwork?
    /// Soft proof: lightens the canvas as the print's ink density will.
    var inkDensityPreview: Double
    var bgAdjustments: BackgroundAdjustments
    var vectorShapes: [VectorShapeLayer]
    var textElements: [LabelTextElement]
    var selectedTextID: UUID?
    var showAlignmentGrid: Bool
    var onSelectOrDragText: ((UUID, Double, Double) -> Void)?
    var onDragVectorShape: ((UUID, Double, Double) -> Void)?

    init(
        preset: DiscLabelGeometry,
        isExportMode: Bool = false,
        diameterPoints: CGFloat = 360.0,
        backgroundStyle: VectorBackgroundStyle = .templateDefault,
        bgPrimaryColor: Color = .white,
        bgSecondaryColor: Color = Color(red: 0.16, green: 0.42, blue: 0.82),
        gradientMidpoint: Double = 0.50,
        gradientAngle: Double = 45.0,
        gpuSeedPattern: GPUSeedPattern = .neonLaserPrism,
        kaleidoscopeFacets: Int = 8,
        kaleidoscopeRig: KaleidoscopeMirrorRig = .twoMirrorRosette,
        chamberTumble: Double = 0.35,
        planet: PlanetSettings = PlanetSettings(),
        planetSource: PlanetSource? = nil,
        artwork: LabelArtwork? = nil,
        inkDensityPreview: Double = 1.0,
        bgAdjustments: BackgroundAdjustments = BackgroundAdjustments(),
        vectorShapes: [VectorShapeLayer] = [],
        textElements: [LabelTextElement] = [],
        selectedTextID: UUID? = nil,
        showAlignmentGrid: Bool = false,
        onSelectOrDragText: ((UUID, Double, Double) -> Void)? = nil,
        onDragVectorShape: ((UUID, Double, Double) -> Void)? = nil,
        onCommitFreehandStroke: (([LabelPoint]) -> Void)? = nil
    ) {
        self.preset = preset
        self.isExportMode = isExportMode
        self.diameterPoints = diameterPoints
        self.backgroundStyle = backgroundStyle
        self.bgPrimaryColor = bgPrimaryColor
        self.bgSecondaryColor = bgSecondaryColor
        self.gradientMidpoint = gradientMidpoint
        self.gradientAngle = gradientAngle
        self.gpuSeedPattern = gpuSeedPattern
        self.kaleidoscopeFacets = kaleidoscopeFacets
        self.kaleidoscopeRig = kaleidoscopeRig
        self.chamberTumble = chamberTumble
        self.planet = planet
        self.planetSource = planetSource
        self.artwork = artwork
        self.inkDensityPreview = inkDensityPreview
        self.bgAdjustments = bgAdjustments
        self.vectorShapes = vectorShapes
        self.textElements = textElements
        self.selectedTextID = selectedTextID
        self.showAlignmentGrid = showAlignmentGrid
        self.onSelectOrDragText = onSelectOrDragText
        self.onDragVectorShape = onDragVectorShape
        self.onCommitFreehandStroke = onCommitFreehandStroke
    }

    /// "120 mm disc, Panorama Planet background, 3 text layers, 1 shape".
    var canvasDescription: String {
        let texts = textElements.filter { !$0.text.isEmpty }.count
        var parts = ["\(Int(outerMM.rounded())) mm disc", backgroundStyle == .tinyPlanetGlobe ? "Panorama Planet background"
                     : backgroundStyle == .templateDefault ? "blank white" : "\(backgroundStyle.rawValue) background",
                     "\(texts) text layer\(texts == 1 ? "" : "s")"]
        if !vectorShapes.isEmpty { parts.append("\(vectorShapes.count) shape\(vectorShapes.count == 1 ? "" : "s")") }
        return parts.joined(separator: ", ")
    }

    var outerMM: Double {
        max(70.0, min(120.0, preset.outerDiameterMM))
    }

    var innerMM: Double {
        max(15.0, min(54.0, preset.innerDiameterMM))
    }

    var holeDiameter: CGFloat {
        diameterPoints * CGFloat(innerMM / outerMM)
    }

    var body: some View {
        ZStack {
            // 1. Printable disc surface (redrawn only when the background's own settings change)
            discSurfaceBackground
                .accessibilityHidden(true)

            // 1B. Soft proof of the print's ink density (lightening toward the white disc)
            if inkDensityPreview < 0.999 {
                Color.white.opacity(1 - inkDensityPreview).allowsHitTesting(false)
            }

            // 2. Optional 10mm Alignment Grid
            if showAlignmentGrid && !isExportMode {
                alignmentGridOverlay.accessibilityHidden(true)
            }

            // 2B and 3. Vector shapes, the live freehand stroke, and text (curved or straight)
            artworkLayers

            // 4. Center Hub Clamping Guide & Spindle Hole Cutout
            spindleHoleCutout
                .accessibilityHidden(true)
        }
        .frame(width: diameterPoints, height: diameterPoints)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Disc label")
        .accessibilityValue(canvasDescription)
        .clipShape(Circle())
        .overlay(
            Circle()
                .strokeBorder(Color.black.opacity(isExportMode ? 0.0 : 0.28), lineWidth: 1.0)
        )
        .contentShape(Circle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { val in
                    guard !isExportMode else { return }
                    let halfD = max(1.0, Double(diameterPoints) * 0.5)
                    let center = CGPoint(x: diameterPoints * 0.5, y: diameterPoints * 0.5)
                    if onCommitFreehandStroke != nil {
                        let curNX = max(-0.92, min(0.92, Double(val.location.x - center.x) / halfD))
                        let curNY = max(-0.92, min(0.92, Double(val.location.y - center.y) / halfD))
                        freehandDraftPoints.append(LabelPoint(nx: curNX, ny: curNY))
                        return
                    }
                    if let onShapeDrag = onDragVectorShape, !vectorShapes.isEmpty {
                        if activeDragTargetID == nil {
                            let sNX = Double(val.startLocation.x - center.x) / halfD
                            let sNY = Double(val.startLocation.y - center.y) / halfD
                            activeDragTargetID = LabelGeometry.nearestVectorShapeID(in: vectorShapes, normalizedX: sNX, normalizedY: sNY)
                        }
                        if let shapeID = activeDragTargetID {
                            let curNX = Double(val.location.x - center.x) / halfD
                            let curNY = Double(val.location.y - center.y) / halfD
                            onShapeDrag(shapeID, curNX, curNY)
                        }
                        return
                    }
                    guard let onDrag = onSelectOrDragText, !textElements.isEmpty else { return }
                    let dx = Double(val.location.x - center.x)
                    let dy = Double(val.location.y - center.y)
                    let distPts = hypot(dx, dy)
                    let pointsPerMM = Double(diameterPoints) / outerMM
                    let clickRadiusMM = distPts / max(0.1, pointsPerMM)
                    let clampedRadiusMM = Self.clampedTextRadiusMM(clickRadiusMM, hubDiameterMM: preset.innerDiameterMM, outerDiameterMM: preset.outerDiameterMM)

                    var deg = (atan2(dy, dx) * 180.0 / Double.pi) + 90.0
                    if deg < 0 { deg += 360.0 }
                    let snappedDeg = (deg / 2.0).rounded() * 2.0

                    // On drag start, hit-test which text layer is closest to the initial click point
                    if activeDragTargetID == nil {
                        let startDX = Double(val.startLocation.x - center.x)
                        let startDY = Double(val.startLocation.y - center.y)
                        let startRMM = hypot(startDX, startDY) / max(0.1, pointsPerMM)
                        var startDeg = (atan2(startDY, startDX) * 180.0 / Double.pi) + 90.0
                        if startDeg < 0 { startDeg += 360.0 }

                        let nearest = textElements.min { a, b in
                            Self.polarHitDistance(item: a, clickR: startRMM, clickDeg: startDeg, hubDiameterMM: preset.innerDiameterMM, outerDiameterMM: preset.outerDiameterMM) <
                            Self.polarHitDistance(item: b, clickR: startRMM, clickDeg: startDeg, hubDiameterMM: preset.innerDiameterMM, outerDiameterMM: preset.outerDiameterMM)
                        }
                        activeDragTargetID = nearest?.id ?? selectedTextID ?? textElements.last?.id
                    }

                    if let targetID = activeDragTargetID {
                        onDrag(targetID, clampedRadiusMM, snappedDeg)
                    }
                }
                .onEnded { _ in
                    if let commit = onCommitFreehandStroke, freehandDraftPoints.count >= 3 {
                        commit(freehandDraftPoints)
                    }
                    freehandDraftPoints.removeAll()
                    activeDragTargetID = nil
                }
        )
    }

    /// What the background depends on; the background layer redraws only when it changes.
    var backgroundRequest: LabelBackgroundRequest {
        let (r1, g1, b1, _) = ColorMath.extractSRGB(bgPrimaryColor)
        let (r2, g2, b2, _) = ColorMath.extractSRGB(bgSecondaryColor)
        return LabelBackgroundRequest(
            style: backgroundStyle,
            seedPattern: gpuSeedPattern,
            mirrorRig: kaleidoscopeRig,
            chamberTumble: chamberTumble,
            backdropLightness: gradientMidpoint,
            primaryColor: RGBAColor(r: Double(r1), g: Double(g1), b: Double(b1)),
            secondaryColor: RGBAColor(r: Double(r2), g: Double(g2), b: Double(b2)),
            angleDegrees: gradientAngle,
            facetCount: kaleidoscopeFacets,
            adjustments: bgAdjustments,
            planet: planet,
            planetSource: planetSource,
            hubRatio: innerMM / outerMM,
            diameterPoints: Double(diameterPoints),
            isExport: isExportMode,
            artwork: artwork
        )
    }

    /// The printable surface: SwiftUI gradients, or a planet or Core Image bitmap.
    var discSurfaceBackground: some View {
        DiscLabelBackgroundLayer(
            request: backgroundRequest,
            bgPrimaryColor: bgPrimaryColor,
            bgSecondaryColor: bgSecondaryColor,
            gradientMidpoint: gradientMidpoint,
            gradientAngle: gradientAngle,
            holeDiameter: holeDiameter,
            diameterPoints: diameterPoints
        )
        .equatable()
    }

    /// Text and shapes. On screen they are composited on the GPU as one layer
    /// (`drawingGroup`), instead of a layer (and a shadow) for every glyph; the print render
    /// draws them as they are.
    @ViewBuilder
    var artworkLayers: some View {
        if isExportMode {
            artworkLayerStack
        } else {
            artworkLayerStack.drawingGroup()
        }
    }

    var artworkLayerStack: some View {
        ZStack {
            ForEach(vectorShapes) { shape in
                vectorShapeView(shape)
            }
            if freehandDraftPoints.count >= 2 {
                vectorShapeView(VectorShapeLayer(
                    name: "Draft", kind: .smoothBezier, points: freehandDraftPoints,
                    strokeWidthPoints: 2.2, isClosed: false,
                    strokeColor: RGBAColor(r: 0.25, g: 0.92, b: 1.0, a: 0.95)
                ))
            }
            ForEach(textElements) { item in
                if !item.text.isEmpty {
                    textElementView(item)
                }
            }
        }
        .frame(width: diameterPoints, height: diameterPoints)
    }

    var alignmentGridOverlay: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width * 0.5, y: size.height * 0.5)
            let pointsPerMM = size.width / CGFloat(outerMM)
            var gridPath = Path()
            let step = pointsPerMM * 10.0
            var offset: CGFloat = step
            while offset < size.width * 0.5 {
                gridPath.move(to: CGPoint(x: center.x + offset, y: 0))
                gridPath.addLine(to: CGPoint(x: center.x + offset, y: size.height))
                gridPath.move(to: CGPoint(x: center.x - offset, y: 0))
                gridPath.addLine(to: CGPoint(x: center.x - offset, y: size.height))
                gridPath.move(to: CGPoint(x: 0, y: center.y + offset))
                gridPath.addLine(to: CGPoint(x: size.width, y: center.y + offset))
                gridPath.move(to: CGPoint(x: 0, y: center.y - offset))
                gridPath.addLine(to: CGPoint(x: size.width, y: center.y - offset))
                offset += step
            }
            context.stroke(gridPath, with: .color(.gray.opacity(0.32)), style: StrokeStyle(lineWidth: 0.6, dash: [3, 3]))

            var axisPath = Path()
            axisPath.move(to: CGPoint(x: center.x, y: 0))
            axisPath.addLine(to: CGPoint(x: center.x, y: size.height))
            axisPath.move(to: CGPoint(x: 0, y: center.y))
            axisPath.addLine(to: CGPoint(x: size.width, y: center.y))
            context.stroke(axisPath, with: .color(.blue.opacity(0.35)), style: StrokeStyle(lineWidth: 0.8))
        }
        .allowsHitTesting(false)
    }
}
