import Foundation

// MARK: - Crossfade Curves and Track Transitions

/// The shape of a fade. The raw values are display names and are saved.
public enum CrossfadeCurve: String, CaseIterable, Identifiable, Codable, Sendable {
    case equalPower = "Equal-Power (cos/sin)"
    case sCurveHermite = "S-Curve (Smooth Hermite)"
    case linear = "Linear Ramp"
    case exponential = "Exponential Punch"

    public var id: String { rawValue }

    /// The fade-in gain (0…1) at progress `t` (0…1).
    public func gainIn(at t: Double) -> Double {
        let x = max(0.0, min(1.0, t))
        switch self {
        case .equalPower:
            return sin(x * (.pi / 2.0))
        case .sCurveHermite:
            return x * x * (3.0 - 2.0 * x)
        case .linear:
            return x
        case .exponential:
            return x * x
        }
    }

    /// The fade-out gain (0…1) at progress `t` (0…1).
    public func gainOut(at t: Double) -> Double {
        let x = max(0.0, min(1.0, t))
        switch self {
        case .equalPower:
            return cos(x * (.pi / 2.0))
        case .sCurveHermite:
            let inv = 1.0 - x
            return inv * inv * (3.0 - 2.0 * inv)
        case .linear:
            return 1.0 - x
        case .exponential:
            let inv = 1.0 - x
            return inv * inv
        }
    }
}

/// How one track hands over to the next on an audio CD: a pause, a gapless cut or a crossfade, with
/// its curves and gains. Values are clamped to their ranges on creation.
public struct TrackTransitionSpec: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    /// How long the two tracks overlap, 0 to 30 s; 0 is a cut or a pause.
    public var overlapSeconds: Double
    /// The pause before the next track (INDEX 00), 0 to 4 s.
    public var pregapSeconds: Double
    /// The curve the outgoing track fades on.
    public var fadeOutCurve: CrossfadeCurve
    /// The curve the incoming track fades on.
    public var fadeInCurve: CrossfadeCurve
    /// Bends both curves, -1 (dips) to 1 (bulges); 0 leaves them as they are.
    public var curveTension: Double
    /// Where in the overlap the next track's INDEX 01 falls, 0.15 to 0.85.
    public var index01Ratio: Double
    /// Gain on the outgoing track, -12 to +6 dB.
    public var outgoingTrimDB: Double
    /// Gain on the incoming track, -12 to +6 dB.
    public var incomingTrimDB: Double
    /// Lets the fade-out start and the fade-in end move apart from the overlap's edges.
    public var asymmetricUnlinked: Bool
    /// With `asymmetricUnlinked`, where the fade-out starts, 0 to 0.45 of the overlap.
    public var fadeOutStartRatio: Double
    /// With `asymmetricUnlinked`, where the fade-in ends, 0.55 to 1 of the overlap.
    public var fadeInEndRatio: Double
    var spectralTransientTint: Bool
    /// Loudness matching: dB added to the incoming trim so the incoming track's head is as loud
    /// as the outgoing track's tail (`CrossfadeLoudnessMatch` measures it); nil is off. It applies
    /// during the overlap, like the trim, in the burn and in the montage editor's audition.
    public var gainMatchOffsetDB: Double?
    /// Extra index marks (INDEX 02 and on) placed in the montage editor around this boundary, as
    /// fractions (0.05 to 0.95) of its view, sorted. The cue sheet maps marks before INDEX 01
    /// into this track and marks after it into the next.
    public var subIndexRatios: [Double]
    // The four curve trims, -0.45 to +0.45, nil until their handle is shown. Each is named by
    // where its handle sits in the overlap: a quarter (0.25) or three quarters (0.75) of the way
    // through. With t the progress through the fade, the fade-out's quarter trim and the
    // fade-in's three-quarter trim add a bell that peaks halfway, 4t(1-t); the other two add a
    // skew that peaks two thirds (fade-out) or one third (fade-in) of the way through.
    /// The fade-out's trim at its quarter-point handle: a bell, 4t(1-t).
    public var fadeOutQuarterTrim: Double?
    /// The fade-out's trim at its three-quarter-point handle: a skew, 6.75t²(1-t).
    public var fadeOutThreeQuarterTrim: Double?
    /// The fade-in's trim at its quarter-point handle: a skew, 6.75t(1-t)².
    public var fadeInQuarterTrim: Double?
    /// The fade-in's trim at its three-quarter-point handle: a bell, 4t(1-t).
    public var fadeInThreeQuarterTrim: Double?

    /// The saved keys. Projects keep the names these properties had when they were first saved.
    enum CodingKeys: String, CodingKey {
        case id, overlapSeconds, fadeOutCurve, fadeInCurve, curveTension
        case pregapSeconds = "preGapSeconds"
        case index01Ratio = "spliceIndex01Ratio"
        case outgoingTrimDB, incomingTrimDB, asymmetricUnlinked, fadeOutStartRatio, fadeInEndRatio
        case spectralTransientTint, gainMatchOffsetDB, subIndexRatios
        case fadeOutQuarterTrim = "fadeOutMidTrim"
        case fadeOutThreeQuarterTrim
        case fadeInQuarterTrim
        case fadeInThreeQuarterTrim = "fadeInMidTrim"
    }

    public init(
        id: UUID = UUID(),
        overlapSeconds: Double = 0.0,
        pregapSeconds: Double = 2.0,
        fadeOutCurve: CrossfadeCurve = .equalPower,
        fadeInCurve: CrossfadeCurve = .equalPower,
        curveTension: Double = 0.0,
        index01Ratio: Double = 0.50,
        outgoingTrimDB: Double = 0.0,
        incomingTrimDB: Double = 0.0,
        asymmetricUnlinked: Bool = false,
        fadeOutStartRatio: Double = 0.0,
        fadeInEndRatio: Double = 1.0,
        spectralTransientTint: Bool = true,
        gainMatchOffsetDB: Double? = nil,
        subIndexRatios: [Double] = [],
        fadeOutQuarterTrim: Double? = nil,
        fadeOutThreeQuarterTrim: Double? = nil,
        fadeInQuarterTrim: Double? = nil,
        fadeInThreeQuarterTrim: Double? = nil
    ) {
        self.id = id
        self.overlapSeconds = max(0.0, min(30.0, overlapSeconds))
        self.pregapSeconds = max(0.0, min(4.0, pregapSeconds))
        self.fadeOutCurve = fadeOutCurve
        self.fadeInCurve = fadeInCurve
        self.curveTension = max(-1.0, min(1.0, curveTension))
        self.index01Ratio = max(0.15, min(0.85, index01Ratio))
        self.outgoingTrimDB = max(-12.0, min(6.0, outgoingTrimDB))
        self.incomingTrimDB = max(-12.0, min(6.0, incomingTrimDB))
        self.asymmetricUnlinked = asymmetricUnlinked
        self.fadeOutStartRatio = max(0.0, min(0.45, fadeOutStartRatio))
        self.fadeInEndRatio = max(0.55, min(1.0, fadeInEndRatio))
        self.spectralTransientTint = spectralTransientTint
        self.gainMatchOffsetDB = gainMatchOffsetDB.map { max(-12.0, min(6.0, $0)) }
        self.subIndexRatios = subIndexRatios.map { max(0.05, min(0.95, $0)) }.sorted()
        self.fadeOutQuarterTrim = fadeOutQuarterTrim.map { max(-0.45, min(0.45, $0)) }
        self.fadeOutThreeQuarterTrim = fadeOutThreeQuarterTrim.map { max(-0.45, min(0.45, $0)) }
        self.fadeInQuarterTrim = fadeInQuarterTrim.map { max(-0.45, min(0.45, $0)) }
        self.fadeInThreeQuarterTrim = fadeInThreeQuarterTrim.map { max(-0.45, min(0.45, $0)) }
    }

    /// The outgoing track's gain at progress `t` (0…1) through the overlap, with tension, handle
    /// trims and its dB trim applied.
    public func effectiveGainOut(at t: Double) -> Double {
        let start = asymmetricUnlinked ? fadeOutStartRatio : 0.0
        let normT = t <= start ? 0.0 : min(1.0, (t - start) / max(0.05, 1.0 - start))
        let base = fadeOutCurve.gainOut(at: normT)
        let expPower = pow(2.0, -curveTension * 1.35)
        var shaped = pow(max(0.0, min(1.0, base)), expPower)
        if let q1 = fadeOutQuarterTrim {
            let bell = 4.0 * normT * (1.0 - normT)
            shaped = max(0.0, min(1.0, shaped + q1 * bell))
        }
        if let q3 = fadeOutThreeQuarterTrim {
            let skewQ3 = 6.75 * normT * normT * (1.0 - normT)
            shaped = max(0.0, min(1.0, shaped + q3 * skewQ3))
        }
        let trimLinear = pow(10.0, outgoingTrimDB / 20.0)
        return max(0.0, shaped * trimLinear)
    }

    /// The incoming track's gain at progress `t` (0…1) through the overlap, with tension, handle
    /// trims and its dB trim applied.
    public func effectiveGainIn(at t: Double) -> Double {
        let end = asymmetricUnlinked ? fadeInEndRatio : 1.0
        let normT = t >= end ? 1.0 : max(0.0, t / max(0.05, end))
        let base = fadeInCurve.gainIn(at: normT)
        let expPower = pow(2.0, -curveTension * 1.35)
        var shaped = pow(max(0.0, min(1.0, base)), expPower)
        if let q1 = fadeInQuarterTrim {
            let skewQ1 = 6.75 * normT * (1.0 - normT) * (1.0 - normT)
            shaped = max(0.0, min(1.0, shaped + q1 * skewQ1))
        }
        if let q3 = fadeInThreeQuarterTrim {
            let bell = 4.0 * normT * (1.0 - normT)
            shaped = max(0.0, min(1.0, shaped + q3 * bell))
        }
        let trimLinear = pow(10.0, effectiveIncomingTrimDB / 20.0)
        return max(0.0, shaped * trimLinear)
    }

    /// Seconds after the overlap over which the loudness match eases back to 0 dB, so the
    /// incoming track returns to its own level without a step.
    public static let gainMatchEaseSeconds = 3.0

    /// The incoming track's gain in the overlap, in dB: its trim plus the loudness match, within
    /// the trim range (-12 to +6 dB). After the overlap the match eases back over
    /// `gainMatchEaseSeconds` (`CrossfadeRenderParams.easeBackGain`).
    public var effectiveIncomingTrimDB: Double {
        max(-12.0, min(6.0, incomingTrimDB + (gainMatchOffsetDB ?? 0)))
    }

    /// True for an overlap of at least 0.1 s.
    public var isCrossfading: Bool { overlapSeconds >= 0.1 }
    /// The overlap in CD frames.
    public var overlapRedBookFrames: Int64 { Int64((overlapSeconds * 75.0).rounded()) }
    /// The pause in CD frames; 0 while crossfading.
    public var pregapRedBookFrames: Int64 { isCrossfading ? 0 : Int64((pregapSeconds * 75.0).rounded()) }
}

// MARK: - Reading a Saved Transition

extension TrackTransitionSpec {
    /// Reads a saved transition through the clamping initializer, so a value the editor can't
    /// make (a hand edit, a damaged file) is brought into its range instead of reaching the
    /// layout, where a huge overlap would trap. A missing field is still refused.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(UUID.self, forKey: .id),
            overlapSeconds: try c.decode(Double.self, forKey: .overlapSeconds),
            pregapSeconds: try c.decode(Double.self, forKey: .pregapSeconds),
            fadeOutCurve: try c.decode(CrossfadeCurve.self, forKey: .fadeOutCurve),
            fadeInCurve: try c.decode(CrossfadeCurve.self, forKey: .fadeInCurve),
            curveTension: try c.decode(Double.self, forKey: .curveTension),
            index01Ratio: try c.decode(Double.self, forKey: .index01Ratio),
            outgoingTrimDB: try c.decode(Double.self, forKey: .outgoingTrimDB),
            incomingTrimDB: try c.decode(Double.self, forKey: .incomingTrimDB),
            asymmetricUnlinked: try c.decode(Bool.self, forKey: .asymmetricUnlinked),
            fadeOutStartRatio: try c.decode(Double.self, forKey: .fadeOutStartRatio),
            fadeInEndRatio: try c.decode(Double.self, forKey: .fadeInEndRatio),
            spectralTransientTint: try c.decode(Bool.self, forKey: .spectralTransientTint),
            gainMatchOffsetDB: try c.decodeIfPresent(Double.self, forKey: .gainMatchOffsetDB),
            subIndexRatios: try c.decode([Double].self, forKey: .subIndexRatios),
            fadeOutQuarterTrim: try c.decodeIfPresent(Double.self, forKey: .fadeOutQuarterTrim),
            fadeOutThreeQuarterTrim: try c.decodeIfPresent(Double.self, forKey: .fadeOutThreeQuarterTrim),
            fadeInQuarterTrim: try c.decodeIfPresent(Double.self, forKey: .fadeInQuarterTrim),
            fadeInThreeQuarterTrim: try c.decodeIfPresent(Double.self, forKey: .fadeInThreeQuarterTrim)
        )
    }
}

// MARK: - Montage Editor Transition Modes

/// The three kinds of transition the montage editor offers.
public enum MontageTransitionMode: String, CaseIterable, Identifiable, Sendable {
    case gap = "Gap"
    case gapless = "Gapless"
    case crossfade = "Crossfade"
    public var id: String { rawValue }
}

extension TrackTransitionSpec {
    /// This transition changed to `mode`, keeping what still applies: a 2 s pause for a gap, 2.5 s
    /// of overlap for a new crossfade.
    public func switched(to mode: MontageTransitionMode) -> TrackTransitionSpec {
        var updated = self
        switch mode {
        case .gap:
            updated.overlapSeconds = 0
            updated.pregapSeconds = pregapSeconds > 0.1 ? pregapSeconds : 2.0
        case .gapless:
            updated.overlapSeconds = 0
            updated.pregapSeconds = 0
        case .crossfade:
            updated.overlapSeconds = overlapSeconds >= 0.25 ? overlapSeconds : 2.5
            updated.pregapSeconds = 0
        }
        return updated
    }
}
