import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import OpticalCore
import os

// MARK: - Kaleidoscope Seed

/// The seed image a kaleidoscope pattern starts from, and the plain kaleidoscope render of it.
extension LabelGeometry {
    /// `CIContext` is not `Sendable` in the macOS 26 SDK, so the shared context lives behind a lock
    /// (the same pattern `HybridImageBuilder` uses); renders through it are serialized.
    private static let seedContext = OSAllocatedUnfairLock(uncheckedState:
        CIContext(options: [.useSoftwareRenderer: false, .workingColorSpace: LabelGeometry.sRGBColorSpace, .outputColorSpace: LabelGeometry.sRGBColorSpace])
    )

    /// The seed image a kaleidoscope pattern starts from, in the two colors given.
    public static func makeKaleidoscopeSeed(
        pattern: GPUSeedPattern,
        primaryColor: RGBAColor,
        secondaryColor: RGBAColor,
        dimension: CGFloat = 420.0
    ) -> CIImage {
        let rect = CGRect(x: 0, y: 0, width: dimension, height: dimension)
        let c1 = CIColor(red: primaryColor.r, green: primaryColor.g, blue: primaryColor.b, alpha: 1.0)
        let c2 = CIColor(red: secondaryColor.r, green: secondaryColor.g, blue: secondaryColor.b, alpha: 1.0)
        let darkCore = CIColor(red: primaryColor.r * 0.28, green: primaryColor.g * 0.28, blue: primaryColor.b * 0.32, alpha: 1.0)

        let linear = CIFilter.linearGradient()
        linear.point0 = CGPoint(x: 0, y: 0)
        linear.point1 = CGPoint(x: dimension, y: dimension)
        linear.color0 = c1
        linear.color1 = c2
        var base = (linear.outputImage ?? CIImage(color: c1)).cropped(to: rect)

        switch pattern {
        case .neonLaserPrism:
            // Soft radial and diagonal waves.
            let rad1 = CIFilter.radialGradient()
            rad1.center = CGPoint(x: dimension * 0.32, y: dimension * 0.68)
            rad1.radius0 = Float(dimension * 0.04)
            rad1.radius1 = Float(dimension * 0.48)
            rad1.color0 = c2
            rad1.color1 = CIColor(red: c1.red, green: c1.green, blue: c1.blue, alpha: 0.0)
            if let rOut = rad1.outputImage?.cropped(to: rect) {
                base = rOut.composited(over: base)
            }
            let rad2 = CIFilter.radialGradient()
            rad2.center = CGPoint(x: dimension * 0.68, y: dimension * 0.34)
            rad2.radius0 = Float(dimension * 0.02)
            rad2.radius1 = Float(dimension * 0.36)
            rad2.color0 = darkCore
            rad2.color1 = CIColor(red: 0, green: 0, blue: 0, alpha: 0)
            if let r2Out = rad2.outputImage?.cropped(to: rect) {
                base = r2Out.composited(over: base)
            }
        case .cyberSunburst:
            let stripes = CIFilter.stripesGenerator()
            stripes.center = CGPoint(x: dimension * 0.5, y: dimension * 0.5)
            stripes.color0 = c1
            stripes.color1 = c2
            stripes.width = Float(dimension * 0.045)
            stripes.sharpness = 0.35
            if let st = stripes.outputImage?.cropped(to: rect) {
                base = st
            }
        case .holographicFoil:
            let halo = CIFilter.lenticularHaloGenerator()
            halo.center = CGPoint(x: dimension * 0.5, y: dimension * 0.5)
            halo.color = c2
            halo.haloRadius = Float(dimension * 0.24)
            halo.haloWidth = Float(dimension * 0.14)
            halo.striationStrength = 0.65
            halo.striationContrast = 0.85
            if let hOut = halo.outputImage?.cropped(to: rect) {
                base = hOut.composited(over: base)
            }
        case .cmykHalftone:
            let dot = CIFilter.dotScreen()
            dot.inputImage = base
            dot.center = CGPoint(x: dimension * 0.5, y: dimension * 0.5)
            dot.width = 8.0
            dot.sharpness = 0.55
            if let dOut = dot.outputImage?.cropped(to: rect) {
                base = dOut.composited(over: base)
            }
        }
        return base.cropped(to: rect)
    }

    /// Renders the GPU kaleidoscope from a seed pattern.
    public static func kaleidoscopeImage(
        style: VectorBackgroundStyle,
        seedPattern: GPUSeedPattern,
        primaryColor: RGBAColor,
        secondaryColor: RGBAColor,
        angleDegrees: Double,
        facetCount: Int = 8,
        dimensionPixels: Int = 420
    ) -> CGImage? {
        let dim = CGFloat(max(64, min(1024, dimensionPixels)))
        let rect = CGRect(x: 0, y: 0, width: dim, height: dim)
        let center = CGPoint(x: dim * 0.5, y: dim * 0.5)
        let angleRad = Float(angleDegrees * Double.pi / 180.0)

        let seed = makeKaleidoscopeSeed(
            pattern: seedPattern,
            primaryColor: primaryColor,
            secondaryColor: secondaryColor,
            dimension: dim
        )

        var outputCI: CIImage = seed

        if style == .gpuKaleidoscope {
            let kal = CIFilter.kaleidoscope()
            kal.inputImage = seed.clampedToExtent()
            kal.count = max(2, min(24, facetCount))
            kal.center = center
            kal.angle = angleRad
            if let kOut = kal.outputImage?.cropped(to: rect) {
                outputCI = kOut
            }
        }

        return seedContext.withLockUnchecked { $0.createCGImage(outputCI, from: rect) }
    }
}
