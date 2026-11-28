import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import OpticalCore
import Vision

extension LabelGeometry {
    // MARK: - Freehand Shape Recognition

    /// Turns a freehand stroke into a shape layer: with `autoSnapGeometry`, a closed stroke close
    /// to round becomes a circle (or a hub ring), one with 4 to 6 corners a rectangle, otherwise a
    /// simplified polygon; an open stroke becomes a smoothed curve.
    public static func recognizeAndVectorizeDrawnStroke(
        rawPoints: [NormalizedPoint],
        autoSnapGeometry: Bool = true,
        strokeColor: RGBAColor = RGBAColor(r: 0.25, g: 0.88, b: 0.96, a: 1.0)
    ) -> VectorShapeLayer {
        guard rawPoints.count >= 3 else {
            return VectorShapeLayer(name: "Vector Line", kind: .smoothBezier, points: rawPoints, isClosed: false, strokeColor: strokeColor)
        }

        let xs = rawPoints.map(\.nx)
        let ys = rawPoints.map(\.ny)
        let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
        let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
        let width = max(0.02, maxX - minX)
        let height = max(0.02, maxY - minY)
        let cx = (minX + maxX) * 0.5
        let cy = (minY + maxY) * 0.5
        let diag = hypot(width, height)

        let firstPt = rawPoints.first!
        let lastPt = rawPoints.last!
        let closureDist = hypot(lastPt.nx - firstPt.nx, lastPt.ny - firstPt.ny)
        let isClosedStroke = (closureDist < diag * 0.32) && rawPoints.count >= 8

        if autoSnapGeometry && isClosedStroke {
            let avgR = (width + height) * 0.25
            let radialErrors = rawPoints.map { abs(hypot($0.nx - cx, $0.ny - cy) - avgR) / max(0.01, avgR) }
            let meanRadialError = radialErrors.reduce(0.0, +) / Double(radialErrors.count)
            let aspect = min(width, height) / max(width, height)

            if meanRadialError < 0.22 && aspect > 0.72 {
                let circlePts = (0..<36).map { i -> NormalizedPoint in
                    let ang = Double(i) * (2.0 * Double.pi / 36.0)
                    return NormalizedPoint(nx: cx + cos(ang) * avgR, ny: cy + sin(ang) * avgR)
                }
                let isHubRing = hypot(cx, cy) < 0.14
                return VectorShapeLayer(
                    name: isHubRing ? "Concentric Ring" : "Snapped Circle",
                    kind: isHubRing ? .concentricRing : .circle,
                    points: circlePts,
                    isClosed: true,
                    strokeColor: strokeColor,
                    fillColor: RGBAColor(r: strokeColor.r, g: strokeColor.g, b: strokeColor.b, a: 0.14)
                )
            }

            let simplified = simplifyPointsRDP(rawPoints, epsilon: diag * 0.065)
            if simplified.count >= 4 && simplified.count <= 6 {
                let rectPts = [
                    NormalizedPoint(nx: minX, ny: minY),
                    NormalizedPoint(nx: maxX, ny: minY),
                    NormalizedPoint(nx: maxX, ny: maxY),
                    NormalizedPoint(nx: minX, ny: maxY)
                ]
                return VectorShapeLayer(
                    name: "Snapped Rectangle",
                    kind: .rectangle,
                    points: rectPts,
                    isClosed: true,
                    strokeColor: strokeColor,
                    fillColor: RGBAColor(r: strokeColor.r, g: strokeColor.g, b: strokeColor.b, a: 0.14)
                )
            }

            return VectorShapeLayer(
                name: "Vector Polygon (\(simplified.count) pts)",
                kind: .polygon,
                points: simplified,
                isClosed: true,
                strokeColor: strokeColor,
                fillColor: RGBAColor(r: strokeColor.r, g: strokeColor.g, b: strokeColor.b, a: 0.12)
            )
        }

        let smoothed = simplifyPointsRDP(rawPoints, epsilon: max(0.008, diag * 0.025))
        return VectorShapeLayer(
            name: "Freehand Vector Curve",
            kind: .smoothBezier,
            points: smoothed,
            isClosed: isClosedStroke,
            strokeColor: strokeColor
        )
    }

    /// A shape layer of `kind`, centred at (`centerX`, `centerY`) with `radius`, in label
    /// coordinates.
    public static func makeParametricVectorShape(
        kind: VectorShapeKind,
        centerX: Double = 0.0,
        centerY: Double = -0.42,
        radius: Double = 0.16,
        strokeColor: RGBAColor = RGBAColor(r: 0.98, g: 0.78, b: 0.18, a: 1.0)
    ) -> VectorShapeLayer {
        let softFill = RGBAColor(r: strokeColor.r, g: strokeColor.g, b: strokeColor.b, a: 0.20)
        switch kind {
        case .line:
            let pts = [
                NormalizedPoint(nx: centerX - radius, ny: centerY + radius),
                NormalizedPoint(nx: centerX + radius, ny: centerY - radius)
            ]
            return VectorShapeLayer(name: "Vector Line", kind: .line, points: pts, strokeWidthPoints: 2.6, isClosed: false, strokeColor: strokeColor)
        case .curveArc:
            let pts = (0...20).map { i -> NormalizedPoint in
                let t = Double(i) / 20.0
                let ang = -Double.pi * 0.85 + t * (Double.pi * 0.70)
                return NormalizedPoint(nx: cos(ang) * 0.54, ny: sin(ang) * 0.54)
            }
            return VectorShapeLayer(name: "Polar Curve Arc", kind: .curveArc, points: pts, strokeWidthPoints: 2.6, isClosed: false, strokeColor: strokeColor)
        case .circle:
            let pts = (0..<36).map { i -> NormalizedPoint in
                let ang = Double(i) * (2.0 * Double.pi / 36.0)
                return NormalizedPoint(nx: centerX + cos(ang) * radius, ny: centerY + sin(ang) * radius)
            }
            return VectorShapeLayer(name: "Circle", kind: .circle, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        case .triangle:
            let pts = (0..<3).map { i -> NormalizedPoint in
                let ang = Double(i) * (2.0 * Double.pi / 3.0) - (Double.pi / 2.0)
                return NormalizedPoint(nx: centerX + cos(ang) * radius, ny: centerY + sin(ang) * radius)
            }
            return VectorShapeLayer(name: "Triangle", kind: .triangle, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        case .pentagon:
            let pts = (0..<5).map { i -> NormalizedPoint in
                let ang = Double(i) * (2.0 * Double.pi / 5.0) - (Double.pi / 2.0)
                return NormalizedPoint(nx: centerX + cos(ang) * radius, ny: centerY + sin(ang) * radius)
            }
            return VectorShapeLayer(name: "Pentagon", kind: .pentagon, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        case .diamond:
            let pts = [
                NormalizedPoint(nx: centerX, ny: centerY - radius),
                NormalizedPoint(nx: centerX + radius * 0.82, ny: centerY),
                NormalizedPoint(nx: centerX, ny: centerY + radius),
                NormalizedPoint(nx: centerX - radius * 0.82, ny: centerY)
            ]
            return VectorShapeLayer(name: "Diamond", kind: .diamond, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        case .rectangle, .roundedRect:
            let r = radius * 0.82
            let pts = [
                NormalizedPoint(nx: centerX - r, ny: centerY - r),
                NormalizedPoint(nx: centerX + r, ny: centerY - r),
                NormalizedPoint(nx: centerX + r, ny: centerY + r),
                NormalizedPoint(nx: centerX - r, ny: centerY + r)
            ]
            return VectorShapeLayer(name: kind == .roundedRect ? "Rounded Square" : "Square", kind: kind, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        case .capsule:
            var pts: [NormalizedPoint] = []
            let w = radius * 0.95, h = radius * 0.48
            for i in 0...12 {
                let ang = -Double.pi / 2.0 + Double(i) * (Double.pi / 12.0)
                pts.append(NormalizedPoint(nx: centerX + w * 0.5 + cos(ang) * h, ny: centerY + sin(ang) * h))
            }
            for i in 0...12 {
                let ang = Double.pi / 2.0 + Double(i) * (Double.pi / 12.0)
                pts.append(NormalizedPoint(nx: centerX - w * 0.5 + cos(ang) * h, ny: centerY + sin(ang) * h))
            }
            return VectorShapeLayer(name: "Capsule Badge", kind: .capsule, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        case .parallelogram:
            let w = radius * 0.95, h = radius * 0.62, skew = radius * 0.32
            let pts = [
                NormalizedPoint(nx: centerX - w + skew, ny: centerY - h),
                NormalizedPoint(nx: centerX + w + skew, ny: centerY - h),
                NormalizedPoint(nx: centerX + w - skew, ny: centerY + h),
                NormalizedPoint(nx: centerX - w - skew, ny: centerY + h)
            ]
            return VectorShapeLayer(name: "Parallelogram", kind: .parallelogram, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        case .arrow:
            let r = radius
            let pts = [
                NormalizedPoint(nx: centerX - r, ny: centerY - r * 0.35),
                NormalizedPoint(nx: centerX + r * 0.15, ny: centerY - r * 0.35),
                NormalizedPoint(nx: centerX + r * 0.15, ny: centerY - r * 0.80),
                NormalizedPoint(nx: centerX + r, ny: centerY),
                NormalizedPoint(nx: centerX + r * 0.15, ny: centerY + r * 0.80),
                NormalizedPoint(nx: centerX + r * 0.15, ny: centerY + r * 0.35),
                NormalizedPoint(nx: centerX - r, ny: centerY + r * 0.35)
            ]
            return VectorShapeLayer(name: "Arrow", kind: .arrow, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        case .star:
            var pts: [NormalizedPoint] = []
            for i in 0..<10 {
                let r = (i % 2 == 0) ? radius : (radius * 0.42)
                let ang = (Double(i) * Double.pi / 5.0) - (Double.pi / 2.0)
                pts.append(NormalizedPoint(nx: centerX + cos(ang) * r, ny: centerY + sin(ang) * r))
            }
            return VectorShapeLayer(name: "5-Point Star", kind: .star, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        case .concentricRing:
            let pts = (0..<48).map { i -> NormalizedPoint in
                let ang = Double(i) * (2.0 * Double.pi / 48.0)
                return NormalizedPoint(nx: cos(ang) * 0.62, ny: sin(ang) * 0.62)
            }
            return VectorShapeLayer(name: "Concentric Ring", kind: .concentricRing, points: pts, strokeWidthPoints: 2.0, isClosed: true, strokeColor: strokeColor)
        default:
            let pts = (0..<6).map { i -> NormalizedPoint in
                let ang = Double(i) * (2.0 * Double.pi / 6.0) - (Double.pi / 2.0)
                return NormalizedPoint(nx: centerX + cos(ang) * radius, ny: centerY + sin(ang) * radius)
            }
            return VectorShapeLayer(name: "Hexagon", kind: .polygon, points: pts, isClosed: true, strokeColor: strokeColor, fillColor: softFill)
        }
    }

    /// Scales, rotates, or flips a VectorShapeLayer around its local centroid (Apple Pages Arrange tab)
    public static func transformVectorShape(
        _ shape: VectorShapeLayer,
        scaleFactor: Double = 1.0,
        rotateDegrees: Double = 0.0,
        translateX: Double = 0.0,
        translateY: Double = 0.0,
        flipHorizontal: Bool = false,
        flipVertical: Bool = false
    ) -> VectorShapeLayer {
        guard !shape.points.isEmpty else { return shape }
        let cx = shape.points.map(\.nx).reduce(0.0, +) / Double(shape.points.count)
        let cy = shape.points.map(\.ny).reduce(0.0, +) / Double(shape.points.count)
        let rad = rotateDegrees * Double.pi / 180.0
        let cosT = cos(rad), sinT = sin(rad)
        let sx = (flipHorizontal ? -1.0 : 1.0) * scaleFactor
        let sy = (flipVertical ? -1.0 : 1.0) * scaleFactor

        var copy = shape
        copy.points = shape.points.map { pt in
            let dx = (pt.nx - cx) * sx
            let dy = (pt.ny - cy) * sy
            let rx = dx * cosT - dy * sinT
            let ry = dx * sinT + dy * cosT
            return NormalizedPoint(
                nx: max(-0.98, min(0.98, cx + rx + translateX)),
                ny: max(-0.98, min(0.98, cy + ry + translateY))
            )
        }
        return copy
    }

    /// Returns the ID of the vector shape closest to (normalizedX, normalizedY) in [-1, 1] disc coordinates.
    public static func nearestVectorShapeID(
        in shapes: [VectorShapeLayer],
        normalizedX nx: Double,
        normalizedY ny: Double
    ) -> UUID? {
        guard !shapes.isEmpty else { return nil }
        return shapes.min { a, b in
            shapeHitDistance(a, nx: nx, ny: ny) < shapeHitDistance(b, nx: nx, ny: ny)
        }?.id
    }

    private static func shapeHitDistance(_ shape: VectorShapeLayer, nx: Double, ny: Double) -> Double {
        guard !shape.points.isEmpty else { return 999.0 }
        let cx = shape.points.map(\.nx).reduce(0.0, +) / Double(shape.points.count)
        let cy = shape.points.map(\.ny).reduce(0.0, +) / Double(shape.points.count)
        let centroidDist = hypot(cx - nx, cy - ny)
        let vertexDist = shape.points.map { hypot($0.nx - nx, $0.ny - ny) }.min() ?? centroidDist
        return min(centroidDist, vertexDist)
    }

    /// Translates a vector shape so its centroid moves to (toNormalizedX, normalizedY) while staying within the disc rim.
    public static func recenterVectorShape(
        _ shape: VectorShapeLayer,
        toNormalizedX targetNX: Double,
        normalizedY targetNY: Double
    ) -> VectorShapeLayer {
        guard !shape.points.isEmpty else { return shape }
        let cx = shape.points.map(\.nx).reduce(0.0, +) / Double(shape.points.count)
        let cy = shape.points.map(\.ny).reduce(0.0, +) / Double(shape.points.count)
        let clampedX = max(-0.88, min(0.88, targetNX))
        let clampedY = max(-0.88, min(0.88, targetNY))
        return transformVectorShape(shape, translateX: clampedX - cx, translateY: clampedY - cy)
    }
}
