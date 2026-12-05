import Foundation

// MARK: - Crossfade Loudness Matching

/// Measures how much louder or quieter the incoming track starts than the outgoing track ends,
/// and whether the crossfade's summed overlap would clip.
///
/// What is measured: integrated loudness to ITU-R BS.1770 (`LoudnessMeter`, K-weighting and
/// both gates) of the outgoing track's last *overlap + `contextSeconds`* and the incoming
/// track's first *overlap + `contextSeconds`*. The overlap alone can be a fade the mastering
/// engineer already put in, so five seconds of the music next to it (before the overlap on
/// the outgoing side, after it on the incoming side) are measured with it.
///
/// The offset is outgoing minus incoming, so adding it to the incoming trim brings the
/// incoming head to the outgoing tail's loudness. It is limited to the trim range (-12 to
/// +6 dB) and the result says when it was. Silence, or a region too short to gate, gives no
/// offset rather than a made-up one.
public enum CrossfadeLoudnessMatch {
    /// Seconds of music measured beyond the overlap on each track.
    public static let contextSeconds = 5.0
    /// The shortest region measured: enough 400 ms blocks for the relative gate to mean something.
    static let minimumSeconds = 1.0
    /// The incoming trim's range; the offset is limited to it.
    static let offsetRange: ClosedRange<Double> = -12.0...6.0
    /// The sample peak above which the overlap is reported as clipping (about -0.18 dBFS), so
    /// a little room is left for the 16-bit rounding and dither.
    public static let clipCeiling = 0.98
    /// How much of each track is decoded: the longest overlap (30 s) plus the context.
    static let windowSeconds = 30.0 + contextSeconds
    static let sampleRate = 44_100.0

    // MARK: - Decoded Edges

    /// The end of the outgoing track and the start of the incoming one, decoded to 44.1 kHz
    /// stereo in -1...1: enough for any overlap the editor allows plus the context, so a new
    /// overlap length needs no second decode.
    public struct Edges: Sendable {
        let outgoingTail: StereoPCM
        let incomingHead: StereoPCM

        init(outgoingTail: StereoPCM, incomingHead: StereoPCM) {
            self.outgoingTail = outgoingTail
            self.incomingHead = incomingHead
        }

        /// Decodes both edges off the caller's actor with the streaming decoder.
        public static func decode(outgoing: URL, incoming: URL) async throws -> Edges {
            try await Task.detached(priority: .userInitiated) {
                let tail = try StereoPCM.window(of: outgoing, seconds: CrossfadeLoudnessMatch.windowSeconds, fromEnd: true)
                let head = try StereoPCM.window(of: incoming, seconds: CrossfadeLoudnessMatch.windowSeconds, fromEnd: false)
                return Edges(outgoingTail: tail, incomingHead: head)
            }.value
        }
    }

    // MARK: - Outcome

    /// What a measurement found.
    public enum Outcome: Sendable, Equatable {
        /// Both regions measured. `offsetDB` is what to add to the incoming trim; `limited` says
        /// it was cut to the trim range, or a boost to the incoming track's headroom.
        case matched(offsetDB: Double, outgoingLUFS: Double, incomingLUFS: Double, limited: Bool)
        /// The outgoing tail is silent (no block above the -70 LUFS gate).
        case outgoingSilent
        /// The incoming head is silent.
        case incomingSilent
        /// A region is shorter than `minimumSeconds`.
        case tooShort
    }

    /// How many dB the first `sampleFrames` of `pcm` can rise before their peak reaches `clipCeiling`;
    /// nil for silence.
    static func headroomDB(_ pcm: StereoPCM, sampleFrames: Int) -> Double? {
        let n = min(sampleFrames, pcm.sampleFrameCount)
        var peak: Float = 0
        for i in 0..<n { peak = max(peak, abs(pcm.left[i]), abs(pcm.right[i])) }
        guard peak > 0 else { return nil }
        return 20 * log10(clipCeiling / Double(peak))
    }

    /// The offset for two measured loudnesses, limited to the trim range.
    static func offset(outgoingLUFS: Double, incomingLUFS: Double) -> (offsetDB: Double, limited: Bool) {
        let raw = outgoingLUFS - incomingLUFS
        let limited = min(offsetRange.upperBound, max(offsetRange.lowerBound, raw))
        return (limited, limited != raw)
    }

    /// Measures the regions around `spec`'s overlap. Runs a full BS.1770 pass over up to 35 s
    /// per track: call it off the main actor.
    public static func measure(_ edges: Edges, spec: TrackTransitionSpec) -> Outcome {
        let sampleFrames = Int(((Double(spec.overlapRedBookFrames) / 75.0 + contextSeconds) * sampleRate).rounded())
        let minimum = Int(minimumSeconds * sampleRate)
        let tail = edges.outgoingTail, head = edges.incomingHead
        let tailCount = min(sampleFrames, tail.sampleFrameCount), headCount = min(sampleFrames, head.sampleFrameCount)
        guard tailCount >= minimum, headCount >= minimum else { return .tooShort }
        let tailChannels = [Array(tail.left.suffix(tailCount)), Array(tail.right.suffix(tailCount))]
        let headChannels = [Array(head.left.prefix(headCount)), Array(head.right.prefix(headCount))]
        guard let outLUFS = LoudnessMeter.integratedLUFS(channels: tailChannels, sampleRate: sampleRate) else {
            return .outgoingSilent
        }
        guard let inLUFS = LoudnessMeter.integratedLUFS(channels: headChannels, sampleRate: sampleRate) else {
            return .incomingSilent
        }
        var (offsetDB, limited) = offset(outgoingLUFS: outLUFS, incomingLUFS: inLUFS)
        // After the overlap only the match raises the incoming track, for the ease-back, where a
        // trim can't help: a boost stops where the head's own peaks would reach the ceiling.
        let easeSampleFrames = Int(spec.overlapRedBookFrames * 588) + Int(TrackTransitionSpec.gainMatchEaseSeconds * sampleRate)
        if offsetDB > 0, let headroom = headroomDB(head, sampleFrames: easeSampleFrames), offsetDB > headroom {
            offsetDB = max(0, (headroom * 10).rounded(.down) / 10)
            limited = true
        }
        return .matched(offsetDB: offsetDB, outgoingLUFS: outLUFS, incomingLUFS: inLUFS, limited: limited)
    }

    // MARK: - Clipping

    /// The sample peak of the summed overlap as `spec` renders it (curves, tension, handles,
    /// trims and the loudness match: the same gains as the burn), 1.0 = full scale; 0 without
    /// a crossfade. Call it off the main actor.
    public static func overlapPeak(_ edges: Edges, spec: TrackTransitionSpec) -> Double {
        guard spec.isCrossfading else { return 0 }
        let wanted = Int(spec.overlapRedBookFrames * 588)
        let n = min(wanted, edges.outgoingTail.sampleFrameCount, edges.incomingHead.sampleFrameCount)
        guard n > 1 else { return 0 }
        // The gains once, shared by both channels; `predictedOverlapPeak` asks for them at i / (n - 1).
        let params = CrossfadeRenderParams(spec: spec, sampleRate: sampleRate, suppressedAtDiscBoundary: false)
        var gOut = [Double](repeating: 0, count: n)
        var gIn = [Double](repeating: 0, count: n)
        for i in 0..<n {
            let g = params.gains(at: Double(i) / Double(n - 1))
            gOut[i] = g.out
            gIn[i] = g.in
        }
        let last = Double(n - 1)
        let gainOut = { (t: Double) in gOut[min(n - 1, max(0, Int((t * last).rounded())))] }
        let gainIn = { (t: Double) in gIn[min(n - 1, max(0, Int((t * last).rounded())))] }
        let tail = edges.outgoingTail, head = edges.incomingHead
        let left = predictedOverlapPeak(outgoing: Array(tail.left.suffix(n)), incoming: Array(head.left.prefix(n)),
                                        gainOut: gainOut, gainIn: gainIn)
        let right = predictedOverlapPeak(outgoing: Array(tail.right.suffix(n)), incoming: Array(head.right.prefix(n)),
                                         gainOut: gainOut, gainIn: gainIn)
        return max(left, right)
    }

    /// How many dB both sides must come down for `peak` to sit at `clipCeiling`, rounded up to
    /// the 0.1 dB shown; nil when it already does.
    public static func clipTrimDB(peak: Double) -> Double? {
        guard peak > clipCeiling else { return nil }
        return (20 * log10(peak / clipCeiling) * 10).rounded(.up) / 10
    }
}

// MARK: - Spec Edits

extension TrackTransitionSpec {
    /// Both tracks' gain in the overlap lowered by `decibels`, within the trim range: the
    /// one-click answer to a clipping overlap. The loudness match stays as measured.
    public func trimmingBothSides(byDB decibels: Double) -> TrackTransitionSpec {
        var updated = self
        updated.outgoingTrimDB = max(-12.0, min(6.0, outgoingTrimDB - decibels))
        updated.incomingTrimDB = max(-12.0, min(6.0, incomingTrimDB - decibels))
        return updated
    }
}
