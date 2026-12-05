import CoreGraphics
import Foundation

// MARK: - Overlap Peaks

/// The peak of each CD frame of a stretch of audio, as the analysis reads it. Two values
/// are equal only when they are the same analysis (`id`), so comparing them is cheap.
public struct FramePeaks: Equatable, Sendable {
    /// Identifies the analysis these peaks came from.
    public let id: UUID
    /// One peak per CD frame, 0 to 1.
    public let values: [Float]
    /// The highest of `values`.
    public let maximum: Float

    public init(values: [Float]) {
        self.id = UUID()
        self.values = values
        self.maximum = values.max() ?? 0
    }

    public static func == (lhs: FramePeaks, rhs: FramePeaks) -> Bool { lhs.id == rhs.id }
}

/// Predicts how loud a crossfade gets.
public enum MontageOverlapMath {
    /// An upper bound for the peak of the mixed overlap, from each frame's peaks and the larger
    /// gain at either edge of the frame. Nil when not crossfading or when the peaks don't cover the
    /// overlap.
    public static func peakUpperBound(
        outgoingTail: FramePeaks,
        incomingHead: FramePeaks,
        spec: TrackTransitionSpec
    ) -> Double? {
        guard spec.isCrossfading else { return nil }
        let frames = Int(spec.overlapRedBookFrames)
        guard frames > 0, outgoingTail.values.count >= frames, incomingHead.values.count >= frames else { return nil }

        let tailStart = outgoingTail.values.count - frames
        var peak = 0.0
        var gainOutAtStart = spec.effectiveGainOut(at: 0)
        var gainInAtStart = spec.effectiveGainIn(at: 0)
        for k in 0..<frames {
            let t1 = Double(k + 1) / Double(frames)
            let gainOutAtEnd = spec.effectiveGainOut(at: t1)
            let gainInAtEnd = spec.effectiveGainIn(at: t1)
            let out = Double(outgoingTail.values[tailStart + k]) * max(gainOutAtStart, gainOutAtEnd)
            let incoming = Double(incomingHead.values[k]) * max(gainInAtStart, gainInAtEnd)
            peak = max(peak, out + incoming)
            gainOutAtStart = gainOutAtEnd
            gainInAtStart = gainInAtEnd
        }
        return peak
    }

    /// `linear` in dB relative to full scale; nil for 0.
    public static func dBFS(_ linear: Double) -> Double? {
        linear > 0 ? 20 * log10(linear) : nil
    }
}

// MARK: - Montage Editor Geometry and Sub-Index Marks

/// One extra index mark in the montage editor.
public struct MontageSubIndexDescriptor: Identifiable, Equatable, Sendable {
    public var id: Int { arrayIndex }
    /// Index into `spec.subIndexRatios`, so a drag changes the right mark.
    let arrayIndex: Int
    /// X position on the canvas.
    public let x: CGFloat
    /// Position as a fraction of the canvas (0.05 to 0.95).
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    public let ratio: Double
    /// True when the mark is right of INDEX 01, so it belongs to the next track.
    public let isIncomingTrack: Bool
    /// Its index number within its track: 2 for INDEX 02, 3 for INDEX 03 and so on.
    public let redBookIndexNumber: Int
}

/// Where everything in the montage editor is drawn for a transition at a canvas size and zoom: the
/// overlap zone, INDEX 01, index marks and curve handles. Pure geometry, shared by drawing and hit
/// testing.
public struct MontageCanvasGeometry: Equatable, Sendable {
    static let baseTimelineSpanSeconds: Double = 15.0
    /// The height of the ruler with the index flags.
    public static let rulerHeight: CGFloat = 24
    static let handleSlop: CGFloat = 10

    /// The canvas size.
    public let size: CGSize
    /// The zoom factor.
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    public let horizontalZoom: Double
    /// Seconds shown across the canvas at this zoom.
    public let effectiveSpanSeconds: Double
    /// The overlap zone's left edge.
    public let zoneX0: CGFloat
    /// The overlap zone's right edge.
    public let zoneX1: CGFloat
    /// INDEX 01's position.
    public let index01X: CGFloat
    let index01RatioInCanvas: Double
    let subIndexXs: [CGFloat]
    /// The extra index marks.
    public let subIndexDescriptors: [MontageSubIndexDescriptor]
    /// The curve-body handle.
    public let centerHandle: CGPoint
    public let fadeOutQuarterAnchor: CGPoint
    public let fadeOutThreeQuarterAnchor: CGPoint
    public let fadeInQuarterAnchor: CGPoint
    public let fadeInThreeQuarterAnchor: CGPoint
    /// The fade-out's quarter handle, when it is in use.
    public let fadeOutQuarterHandle: CGPoint?
    public let fadeOutThreeQuarterHandle: CGPoint?
    public let fadeInQuarterHandle: CGPoint?
    public let fadeInThreeQuarterHandle: CGPoint?
    /// The span to draw while the overlap is being stretched, if it is.
    public let rubberBandSpan: Double?

    /// Lays out the editor for `spec`.
    public init(size: CGSize, spec: TrackTransitionSpec, horizontalZoom: Double = 1.0, rubberBandSpan: Double? = nil) {
        self.rubberBandSpan = rubberBandSpan
        let w = max(180, size.width), h = max(36, size.height)
        self.size = CGSize(width: w, height: h)
        let zoom = max(1.0, min(3.0, horizontalZoom))
        self.horizontalZoom = zoom
        let rawSpan = Self.baseTimelineSpanSeconds / zoom
        let baseSpan = rubberBandSpan ?? (spec.isCrossfading ? max(rawSpan, spec.overlapSeconds * 1.25) : rawSpan)
        self.effectiveSpanSeconds = baseSpan

        if !spec.isCrossfading && spec.pregapSeconds <= 0.01 {
            let midX = w * 0.5
            zoneX0 = midX
            zoneX1 = midX
            index01X = midX
        } else if spec.isCrossfading {
            let activeSpan = effectiveSpanSeconds
            let half: Double
            if rubberBandSpan != nil {
                half = (spec.overlapSeconds / activeSpan) * 0.36
            } else if zoom >= 2.0 {
                half = 0.36
            } else {
                half = max(0.14, min(0.22, (spec.overlapSeconds / activeSpan) * 0.46))
            }
            let baseHalf = max(0.08, min(0.47, half))
            let baseLeft = 0.5 - baseHalf
            let baseRight = 0.5 + baseHalf
            let left = baseLeft + (spec.asymmetricUnlinked ? spec.fadeOutStartRatio * 0.22 : 0)
            let right = baseRight - (spec.asymmetricUnlinked ? (1 - spec.fadeInEndRatio) * 0.22 : 0)
            zoneX0 = w * CGFloat(max(0.06, min(0.46, left)))
            zoneX1 = w * CGFloat(min(0.94, max(0.54, right)))
            let zoneW = max(24, zoneX1 - zoneX0)
            index01X = zoneX0 + zoneW * CGFloat(spec.index01Ratio)
        } else {
            let gapHalf = max(0.05, min(0.32, (spec.pregapSeconds / 6.0) * 0.32))
            zoneX0 = w * CGFloat(0.5 - gapHalf)
            zoneX1 = w * CGFloat(0.5 + gapHalf)
            index01X = zoneX1
        }
        let idx01Norm = Double(index01X / max(1, w))
        self.index01RatioInCanvas = idx01Norm

        let zoneW = max(24, zoneX1 - zoneX0)
        let bodyH = max(16, h - Self.rulerHeight)
        func yForGain(_ g: Double) -> CGFloat {
            Self.rulerHeight + bodyH * (1 - CGFloat(min(1, max(0, g)) * 0.86 + 0.07))
        }
        let midGain = 0.5 * (spec.effectiveGainOut(at: 0.5) + spec.effectiveGainIn(at: 0.5))
        centerHandle = CGPoint(x: zoneX0 + zoneW * 0.5, y: h * CGFloat(1 - min(0.90, max(0.12, midGain))))

        let outQ1Point = CGPoint(x: zoneX0 + zoneW * 0.25, y: yForGain(spec.effectiveGainOut(at: 0.25)))
        let outQ3Point = CGPoint(x: zoneX0 + zoneW * 0.75, y: yForGain(spec.effectiveGainOut(at: 0.75)))
        let inQ1Point  = CGPoint(x: zoneX0 + zoneW * 0.25, y: yForGain(spec.effectiveGainIn(at: 0.25)))
        let inQ3Point  = CGPoint(x: zoneX0 + zoneW * 0.75, y: yForGain(spec.effectiveGainIn(at: 0.75)))
        fadeOutQuarterAnchor = outQ1Point
        fadeOutThreeQuarterAnchor  = outQ3Point
        fadeInQuarterAnchor   = inQ1Point
        fadeInThreeQuarterAnchor  = inQ3Point
        fadeOutQuarterHandle = spec.fadeOutQuarterTrim != nil ? outQ1Point : nil
        fadeOutThreeQuarterHandle  = spec.fadeOutThreeQuarterTrim != nil ? outQ3Point : nil
        fadeInQuarterHandle   = spec.fadeInQuarterTrim != nil ? inQ1Point : nil
        fadeInThreeQuarterHandle  = spec.fadeInThreeQuarterTrim != nil ? inQ3Point : nil

        let rawXs = spec.subIndexRatios.map { ratio in
            w * CGFloat(max(0.05, min(0.95, ratio)))
        }
        self.subIndexXs = rawXs

        // Split the marks at INDEX 01 and number them left to right within each track.
        let indexed = spec.subIndexRatios.enumerated().map { (idx, r) -> (Int, Double, CGFloat) in
            let clamped = max(0.05, min(0.95, r))
            return (idx, clamped, w * CGFloat(clamped))
        }.sorted { $0.1 < $1.1 }

        var outCounter = 2
        var inCounter = 2
        var descriptors: [MontageSubIndexDescriptor] = []
        for (origIdx, ratio, xPos) in indexed {
            let isIncoming = (xPos > index01X)
            let num: Int
            if isIncoming {
                num = inCounter
                inCounter += 1
            } else {
                num = outCounter
                outCounter += 1
            }
            descriptors.append(MontageSubIndexDescriptor(
                arrayIndex: origIdx,
                x: xPos,
                ratio: ratio,
                isIncomingTrack: isIncoming,
                redBookIndexNumber: min(99, num)
            ))
        }
        self.subIndexDescriptors = descriptors
    }

    /// What a click at `p` grabs: an index flag on the ruler, a curve handle, a zone edge, or the
    /// curve body.
    public func hitTest(_ p: CGPoint) -> MontageDragTarget? {
        if p.y < Self.rulerHeight {
            for desc in subIndexDescriptors where abs(p.x - desc.x) <= Self.handleSlop * 1.6 {
                return .subIndexFlag(desc.arrayIndex)
            }
            if abs(p.x - index01X) <= Self.handleSlop * 1.8 { return .indexFlag }
        }
        let activeHandles: [(CGPoint?, MontageDragTarget)] = [
            (fadeOutQuarterHandle, .fadeOutQuarterHandle),
            (fadeOutThreeQuarterHandle, .fadeOutThreeQuarterHandle),
            (fadeInQuarterHandle, .fadeInQuarterHandle),
            (fadeInThreeQuarterHandle, .fadeInThreeQuarterHandle)
        ]
        if let nearest = activeHandles
            .compactMap({ pt, target in pt.map { (hypot(p.x - $0.x, p.y - $0.y), target) } })
            .filter({ $0.0 <= Self.handleSlop * 1.45 })
            .min(by: { $0.0 < $1.0 }) {
            return nearest.1
        }
        let d0 = abs(p.x - zoneX0), d1 = abs(p.x - zoneX1)
        if min(d0, d1) <= Self.handleSlop { return d0 <= d1 ? .fadeOutRail : .fadeInRail }
        if p.x > zoneX0, p.x < zoneX1, p.y >= Self.rulerHeight { return .curveBody }
        return nil
    }

    /// The hidden curve handle within 18 pt of `p`, if any: a quarter-point handle that isn't
    /// shown yet, which a click there creates.
    public func hiddenHandle(near p: CGPoint) -> MontageDragTarget? {
        guard p.y >= Self.rulerHeight, zoneX1 - zoneX0 > 32 else { return nil }
        let radius: CGFloat = 18.0
        let candidates: [( Bool, CGPoint, MontageDragTarget )] = [
            (fadeOutQuarterHandle == nil, fadeOutQuarterAnchor, .fadeOutQuarterHandle),
            (fadeOutThreeQuarterHandle == nil,  fadeOutThreeQuarterAnchor,  .fadeOutThreeQuarterHandle),
            (fadeInQuarterHandle == nil,   fadeInQuarterAnchor,   .fadeInQuarterHandle),
            (fadeInThreeQuarterHandle == nil,  fadeInThreeQuarterAnchor,  .fadeInThreeQuarterHandle)
        ]
        return candidates
            .filter { $0.0 }
            .map { (hypot(p.x - $0.1.x, p.y - $0.1.y), $0.2) }
            .filter { $0.0 <= radius }
            .min(by: { $0.0 < $1.0 })?.1
    }
}

/// What a drag in the montage editor moves.
public enum MontageDragTarget: Equatable, Sendable {
    case indexFlag
    case subIndexFlag(Int)
    case fadeOutRail
    case fadeInRail
    case fadeOutQuarterHandle
    case fadeOutThreeQuarterHandle
    case fadeInQuarterHandle
    case fadeInThreeQuarterHandle
    case curveBody
}

/// One drag in the montage editor: what it grabbed, the transition when it started, and the axis it
/// locked to.
public struct MontageDragSession: Equatable, Sendable {
    /// The direction a drag locked to.
    public enum Axis: Sendable { case horizontal, vertical }

    /// What the drag moves.
    public let target: MontageDragTarget
    /// The transition when the drag started.
    public let startSpec: TrackTransitionSpec
    let startGeometry: MontageCanvasGeometry
    let grabOffsetX: CGFloat
    public private(set) var lockedAxis: Axis?

    /// Starts a drag at `start`; nil when nothing is there.
    public init?(start: CGPoint, spec: TrackTransitionSpec, geometry: MontageCanvasGeometry) {
        guard let target = geometry.hitTest(start) else { return nil }
        self.target = target
        self.startSpec = spec
        self.startGeometry = geometry
        switch target {
        case .indexFlag: grabOffsetX = start.x - geometry.index01X
        case .subIndexFlag(let i):
            let sx = geometry.subIndexXs.indices.contains(i) ? geometry.subIndexXs[i] : start.x
            grabOffsetX = start.x - sx
        case .fadeOutRail: grabOffsetX = start.x - geometry.zoneX0
        case .fadeInRail: grabOffsetX = start.x - geometry.zoneX1
        case .fadeOutQuarterHandle, .fadeOutThreeQuarterHandle, .fadeInQuarterHandle, .fadeInThreeQuarterHandle, .curveBody: grabOffsetX = 0
        }
    }

    /// The transition with the drag applied at `location`. `fine` makes the change smaller.
    public mutating func spec(location: CGPoint, translation: CGSize, fine: Bool = false) -> TrackTransitionSpec {
        var spec = startSpec
        let g = startGeometry
        let w = g.size.width, h = g.size.height
        let handleX = location.x - grabOffsetX
        let scale = fine ? 0.25 : 1.0
        let span = g.effectiveSpanSeconds

        switch target {
        case .indexFlag:
            guard startSpec.isCrossfading else { return startSpec }
            let ratio = Double((handleX - g.zoneX0) / max(24, g.zoneX1 - g.zoneX0))
            spec.index01Ratio = clamp(ratio, 0.15, 0.85)

        case .subIndexFlag(let idx):
            guard spec.subIndexRatios.indices.contains(idx) else { return startSpec }
            var ratio = clamp(Double(handleX / max(1, w)), 0.05, 0.95)
            // Keep a ±0.025 guard exclusion margin around INDEX 01 so a sub-index never overlaps INDEX 01
            let idx01R = g.index01RatioInCanvas
            if abs(ratio - idx01R) < 0.025 {
                ratio = ratio < idx01R ? max(0.05, idx01R - 0.025) : min(0.95, idx01R + 0.025)
            }
            spec.subIndexRatios[idx] = ratio

        case .fadeOutRail:
            if startSpec.isCrossfading {
                let deltaSec = -Double(translation.width / w) * span * scale
                spec.overlapSeconds = quantizeToFrames(clamp(startSpec.overlapSeconds + deltaSec, 0.5, 30.0))
            } else if startSpec.pregapSeconds > 0.01 {
                let deltaSec = -Double(translation.width / w) * 6.0 * scale
                spec.pregapSeconds = quantizeToFrames(clamp(startSpec.pregapSeconds + deltaSec, 0.25, 4.0))
            }

        case .fadeInRail:
            if startSpec.isCrossfading {
                let deltaSec = Double(translation.width / w) * span * scale
                spec.overlapSeconds = quantizeToFrames(clamp(startSpec.overlapSeconds + deltaSec, 0.5, 30.0))
            } else if startSpec.pregapSeconds > 0.01 {
                let deltaSec = Double(translation.width / w) * 6.0 * scale
                spec.pregapSeconds = quantizeToFrames(clamp(startSpec.pregapSeconds + deltaSec, 0.25, 4.0))
            }

        case .fadeOutQuarterHandle:
            guard startSpec.isCrossfading else { return startSpec }
            let startTrim = startSpec.fadeOutQuarterTrim ?? 0.0
            let delta = -Double(translation.height / max(40, h - MontageCanvasGeometry.rulerHeight)) * 1.35 * scale
            spec.fadeOutQuarterTrim = clamp(startTrim + delta, -0.45, 0.45)

        case .fadeOutThreeQuarterHandle:
            guard startSpec.isCrossfading else { return startSpec }
            let startTrim = startSpec.fadeOutThreeQuarterTrim ?? 0.0
            let delta = -Double(translation.height / max(40, h - MontageCanvasGeometry.rulerHeight)) * 1.35 * scale
            spec.fadeOutThreeQuarterTrim = clamp(startTrim + delta, -0.45, 0.45)

        case .fadeInQuarterHandle:
            guard startSpec.isCrossfading else { return startSpec }
            let startTrim = startSpec.fadeInQuarterTrim ?? 0.0
            let delta = -Double(translation.height / max(40, h - MontageCanvasGeometry.rulerHeight)) * 1.35 * scale
            spec.fadeInQuarterTrim = clamp(startTrim + delta, -0.45, 0.45)

        case .fadeInThreeQuarterHandle:
            guard startSpec.isCrossfading else { return startSpec }
            let startTrim = startSpec.fadeInThreeQuarterTrim ?? 0.0
            let delta = -Double(translation.height / max(40, h - MontageCanvasGeometry.rulerHeight)) * 1.35 * scale
            spec.fadeInThreeQuarterTrim = clamp(startTrim + delta, -0.45, 0.45)

        case .curveBody:
            guard startSpec.isCrossfading else { return startSpec }
            if lockedAxis == nil, max(abs(translation.width), abs(translation.height)) > 5 {
                lockedAxis = abs(translation.width) > abs(translation.height) ? .horizontal : .vertical
            }
            switch lockedAxis {
            case .vertical?:
                let delta = -Double(translation.height / h) * 2.0 * scale
                spec.curveTension = clamp(startSpec.curveTension + delta, -1.0, 1.0)
            case .horizontal?:
                let delta = Double(translation.width / w) * span * scale
                spec.overlapSeconds = quantizeToFrames(clamp(startSpec.overlapSeconds + delta, 0.5, 30.0))
            case nil:
                break
            }
        }
        return spec
    }

    private func clamp<T: Comparable>(_ v: T, _ lo: T, _ hi: T) -> T { min(hi, max(lo, v)) }
    private func quantizeToFrames(_ seconds: Double) -> Double { (seconds * 75).rounded() / 75 }
}
