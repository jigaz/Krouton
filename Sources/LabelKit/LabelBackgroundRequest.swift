import CoreGraphics
import Foundation
import OpticalCore

// MARK: - Background Request

/// Everything a disc label's background depends on, and nothing else: the canvas redraws it
/// only when this changes (not when text or shapes move), and renders keyed by it are cached.
public struct LabelBackgroundRequest: Hashable, Sendable {
    /// How the background is drawn.
    public enum Kind: Sendable, Equatable {
        /// A Panorama Planet bitmap (`PlanetProjection`).
        case planet
        /// A Core Image bitmap: the kaleidoscope, or a gradient with adjustments.
        case kaleidoscope
        /// Cover artwork filling the disc (`LabelArtwork`).
        case artwork
        /// SwiftUI fills and gradients, drawn by the view itself.
        case vector
    }

    /// Compares panoramas by decode, not by their pixels.
    private struct SourceReference: Hashable, Sendable {
        let source: PlanetSource
        static func == (a: Self, b: Self) -> Bool { a.source.identity == b.source.identity }
        func hash(into hasher: inout Hasher) { hasher.combine(source.identity) }
    }

    /// Compares artwork by decode, not by its pixels.
    private struct ArtworkReference: Hashable, Sendable {
        let artwork: LabelArtwork
        static func == (a: Self, b: Self) -> Bool { a.artwork.identity == b.artwork.identity }
        func hash(into hasher: inout Hasher) { hasher.combine(artwork.identity) }
    }

    public var style: VectorBackgroundStyle
    public var seedPattern: GPUSeedPattern
    public var mirrorRig: KaleidoscopeMirrorRig
    public var chamberTumble: Double
    public var backdropLightness: Double
    public var primaryColor: RGBAColor
    public var secondaryColor: RGBAColor
    public var angleDegrees: Double
    public var facetCount: Int
    public var adjustments: BackgroundAdjustments
    public var planet: PlanetSettings
    /// Hub diameter over disc diameter.
    public var hubRatio: Double
    /// The canvas's diameter in points (pixels, for a print render).
    public var diameterPoints: Double
    /// A print render: one pixel a point, rendered synchronously, no on-screen oversampling.
    public var isExport: Bool
    private var source: SourceReference?
    private var artworkReference: ArtworkReference?

    public init(style: VectorBackgroundStyle, seedPattern: GPUSeedPattern, mirrorRig: KaleidoscopeMirrorRig, chamberTumble: Double,
                backdropLightness: Double, primaryColor: RGBAColor, secondaryColor: RGBAColor, angleDegrees: Double,
                facetCount: Int, adjustments: BackgroundAdjustments, planet: PlanetSettings, planetSource: PlanetSource?,
                hubRatio: Double, diameterPoints: Double, isExport: Bool, artwork: LabelArtwork? = nil) {
        self.style = style
        self.seedPattern = seedPattern
        self.mirrorRig = mirrorRig
        self.chamberTumble = chamberTumble
        self.backdropLightness = backdropLightness
        self.primaryColor = primaryColor
        self.secondaryColor = secondaryColor
        self.angleDegrees = angleDegrees
        self.facetCount = facetCount
        self.adjustments = adjustments
        self.planet = planet
        self.source = planetSource.map { SourceReference(source: $0) }
        self.hubRatio = hubRatio
        self.diameterPoints = diameterPoints
        self.isExport = isExport
        self.artworkReference = artwork.map { ArtworkReference(artwork: $0) }
    }

    /// The panorama a planet background wraps, once one is chosen.
    public var planetSource: PlanetSource? { source?.source }

    /// The artwork a cover-artwork background shows, once Auto-Label has found some.
    public var artwork: LabelArtwork? { artworkReference?.artwork }

    public var kind: Kind {
        if style == .tinyPlanetGlobe { return .planet }
        if style == .coverArtwork { return .artwork }
        if (!adjustments.isIdentity && style != .templateDefault) || style == .gpuKaleidoscope { return .kaleidoscope }
        return .vector
    }

    /// The planet's (and the artwork's) square size: the canvas's size for print, about twice it
    /// on screen.
    var bitmapPixels: Int { Int(isExport ? diameterPoints : min(1_400, diameterPoints * 2)) }

    /// The Core Image render's square size: the canvas's for print, 1.4 times it on screen.
    var kaleidoscopePixels: Int { Int(max(300, min(1417, diameterPoints * (isExport ? 1.0 : 1.4)))) }

    // MARK: - Rendering

    /// The bitmap, rendered now if it isn't cached; nil for vector backgrounds and for a planet
    /// with no photo yet.
    public func render() -> CGImage? {
        switch kind {
        case .vector:
            return nil
        case .planet:
            guard let planetSource else { return nil }
            return PlanetProjection.render(planetSource, settings: planet, pixels: bitmapPixels, hubRatio: hubRatio,
                                           adjustments: adjustments)
        case .artwork:
            return artwork?.render(pixels: bitmapPixels, adjustments: adjustments)
        case .kaleidoscope:
            return LabelGeometry.kaleidoscopeBackground(
                style: style, seedPattern: seedPattern, mirrorRig: mirrorRig, chamberTumble: chamberTumble,
                backdropLightness: backdropLightness, primaryColor: primaryColor, secondaryColor: secondaryColor,
                angleDegrees: angleDegrees, facetCount: facetCount, adjustments: adjustments, dimensionPixels: kaleidoscopePixels)
        }
    }

    /// The bitmap if it is already cached, without rendering.
    public func cachedImage() -> CGImage? {
        switch kind {
        case .vector:
            return nil
        case .planet:
            guard let planetSource else { return nil }
            return PlanetProjection.cachedRender(planetSource, settings: planet, pixels: bitmapPixels, hubRatio: hubRatio,
                                                 adjustments: adjustments)
        case .artwork:
            return artwork?.cachedRender(pixels: bitmapPixels, adjustments: adjustments)
        case .kaleidoscope:
            let key = LabelGeometry.kaleidoscopeRenderKey(
                style: style, seedPattern: seedPattern, mirrorRig: mirrorRig, chamberTumble: chamberTumble,
                backdropLightness: backdropLightness, primaryColor: primaryColor, secondaryColor: secondaryColor,
                angleDegrees: angleDegrees, facetCount: facetCount, adjustments: adjustments, dimensionPixels: kaleidoscopePixels)
            return LabelGeometry.kaleidoscopeRenderCache.image(for: key)
        }
    }
}

// MARK: - Rendering Off the Main Actor

/// Renders label backgrounds one at a time, away from the main actor, so dragging a planet or
/// kaleidoscope slider never blocks the window. A request whose task was cancelled while it
/// waited (the slider has moved on) is skipped rather than rendered.
public actor LabelBackgroundRenderer {
    public static let shared = LabelBackgroundRenderer()

    public func render(_ request: LabelBackgroundRequest) -> CGImage? {
        guard !Task.isCancelled else { return nil }
        return request.render()
    }
}
