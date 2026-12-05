import LabelKit
import OpticalCore
import SwiftUI

// MARK: - Disc Label Background

/// The printable surface under the label's text and shapes. It compares equal while its own
/// inputs stay the same, so dragging text or a shape doesn't redraw it. A bitmap background
/// (planet, cover artwork or Core Image) comes from LabelKit's cache; while a slider moves, the last image
/// stays up and the next renders off the main actor. A print render is made synchronously,
/// as `ImageRenderer` needs.
struct DiscLabelBackgroundLayer: View, Equatable {
    @State private var lastRender: (style: VectorBackgroundStyle, image: CGImage)? = nil

    let request: LabelBackgroundRequest
    let bgPrimaryColor: Color
    let bgSecondaryColor: Color
    let gradientMidpoint: Double
    let gradientAngle: Double
    let holeDiameter: CGFloat
    let diameterPoints: CGFloat

    init(request: LabelBackgroundRequest, bgPrimaryColor: Color, bgSecondaryColor: Color, gradientMidpoint: Double,
         gradientAngle: Double, holeDiameter: CGFloat, diameterPoints: CGFloat) {
        self.request = request
        self.bgPrimaryColor = bgPrimaryColor
        self.bgSecondaryColor = bgSecondaryColor
        self.gradientMidpoint = gradientMidpoint
        self.gradientAngle = gradientAngle
        self.holeDiameter = holeDiameter
        self.diameterPoints = diameterPoints
    }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.request == b.request && a.bgPrimaryColor == b.bgPrimaryColor && a.bgSecondaryColor == b.bgSecondaryColor
            && a.gradientMidpoint == b.gradientMidpoint && a.gradientAngle == b.gradientAngle
            && a.holeDiameter == b.holeDiameter && a.diameterPoints == b.diameterPoints
    }

    var body: some View {
        switch request.kind {
        case .vector:
            vectorFill
        case .planet, .kaleidoscope, .artwork:
            bitmapFill
                .task(id: request) { await renderOffMainActor() }
        }
    }

    // MARK: - Bitmap Backgrounds

    /// The image to show now: the cached render; else, on screen, the last one of this style
    /// while the new one renders; else (first draw, a style change, print) rendered here.
    private var currentImage: CGImage? {
        if request.isExport { return request.render() }
        if let cached = request.cachedImage() { return cached }
        if let lastRender, lastRender.style == request.style { return lastRender.image }
        // Artwork is scaled off the main actor (the task); until then the disc shows its colour.
        if request.kind == .artwork { return nil }
        return request.render()
    }

    @ViewBuilder
    private var bitmapFill: some View {
        if let image = currentImage {
            if request.kind == .planet {
                Image(decorative: image, scale: 1.0)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
            } else {
                Image(decorative: image, scale: 1.0)
                    .resizable()
                    .scaledToFill()
            }
        } else if request.kind == .planet {
            // Grey until a photo is chosen.
            Circle().fill(Color(red: 0.80, green: 0.82, blue: 0.85))
        } else {
            Circle().fill(bgPrimaryColor)
        }
    }

    private func renderOffMainActor() async {
        guard !request.isExport else { return }
        let wanted = request
        let image: CGImage?
        if let cached = wanted.cachedImage() {
            image = cached
        } else {
            image = await LabelBackgroundRenderer.shared.render(wanted)
        }
        guard let image, !Task.isCancelled, lastRender?.image !== image else { return }
        lastRender = (wanted.style, image)
    }

    // MARK: - Vector Backgrounds

    @ViewBuilder
    private var vectorFill: some View {
        let midRatio = max(0.08, min(0.92, gradientMidpoint))
        let ang = Angle.degrees(gradientAngle)
        switch request.style {
        case .templateDefault:
            Circle()
                .fill(Color(red: 0.985, green: 0.985, blue: 0.988))
        case .solidColor:
            Circle()
                .fill(bgPrimaryColor)
        case .radialGradient:
            let midColor = DiscLabelArtworkCanvas.blendedColor(bgPrimaryColor, bgSecondaryColor, fraction: 0.5)
            Circle()
                .fill(
                    RadialGradient(
                        stops: [
                            .init(color: bgPrimaryColor, location: 0.0),
                            .init(color: midColor, location: CGFloat(midRatio)),
                            .init(color: bgSecondaryColor, location: 1.0)
                        ],
                        center: .center,
                        startRadius: holeDiameter * 0.48,
                        endRadius: diameterPoints * 0.50
                    )
                )
        case .linearGradient:
            let midColor = DiscLabelArtworkCanvas.blendedColor(bgPrimaryColor, bgSecondaryColor, fraction: 0.5)
            Circle()
                .fill(
                    LinearGradient(
                        stops: [
                            .init(color: bgPrimaryColor, location: 0.0),
                            .init(color: midColor, location: CGFloat(midRatio)),
                            .init(color: bgSecondaryColor, location: 1.0)
                        ],
                        startPoint: UnitPoint(x: 0.5 - 0.5 * cos(ang.radians), y: 0.5 - 0.5 * sin(ang.radians)),
                        endPoint: UnitPoint(x: 0.5 + 0.5 * cos(ang.radians), y: 0.5 + 0.5 * sin(ang.radians))
                    )
                )
        case .angularGradient:
            Circle()
                .fill(
                    AngularGradient(
                        colors: [bgPrimaryColor, bgSecondaryColor, bgPrimaryColor],
                        center: .center,
                        angle: ang
                    )
                )
        case .gpuKaleidoscope, .tinyPlanetGlobe, .coverArtwork:
            Circle().fill(bgPrimaryColor)
        }
    }
}
