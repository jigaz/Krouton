import Foundation

// MARK: - Loudness (ITU-R BS.1770 integrated, gated)

// Measured, never made up: loudness is measured to ITU-R BS.1770 (`LoudnessMeter`),
// and clipping is reported (`predictedOverlapPeak`), not clamped.
//
// Not wired up yet: `predictedOverlapPeak` has no caller in the app, and the
// measured loudness isn't used for gain matching.

/// Integrated loudness to ITU-R BS.1770 (K-weighting, 400 ms blocks, absolute and relative gates).
public enum LoudnessMeter {
    private struct Biquad {
        var b0, b1, b2, a1, a2: Double
        var z1 = 0.0, z2 = 0.0
        mutating func process(_ x: Double) -> Double {
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            return y
        }
    }

    /// K-weighting for any sample rate (the published tables are 48 kHz only).
    private static func kWeighting(sampleRate fs: Double) -> (shelf: Biquad, highPass: Biquad) {
        var f0 = 1681.974450955533, q = 0.7071752369554196
        let gainDB = 3.999843853973347
        var k = tan(.pi * f0 / fs)
        let vh = pow(10, gainDB / 20), vb = pow(vh, 0.4996667741545416)
        var a0 = 1 + k / q + k * k
        let shelf = Biquad(b0: (vh + vb * k / q + k * k) / a0, b1: 2 * (k * k - vh) / a0,
                           b2: (vh - vb * k / q + k * k) / a0, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
        f0 = 38.13547087602444; q = 0.5003270373238773
        k = tan(.pi * f0 / fs)
        a0 = 1 + k / q + k * k
        let highPass = Biquad(b0: 1, b1: -2, b2: 1, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
        return (shelf, highPass)
    }

    /// Integrated loudness in LUFS for mono or stereo float samples in -1...1.
    /// Returns nil for silence or for clips shorter than one 400 ms block.
    ///
    /// Plain loops: fine for the 10-30 s windows around a transition. For whole
    /// albums, run it when files are staged, off the main actor, or swap the inner
    /// loop for vDSP biquads.
    static func integratedLUFS(channels: [[Float]], sampleRate: Double) -> Double? {
        guard let frameCount = channels.map(\.count).min(), !channels.isEmpty else { return nil }
        let block = Int((0.4 * sampleRate).rounded()), hop = Int((0.1 * sampleRate).rounded())
        guard frameCount >= block else { return nil }

        // Squared, K-weighted signal summed across channels (L and R weigh 1.0).
        var energy = [Double](repeating: 0, count: frameCount)
        for channel in channels {
            var (shelf, highPass) = kWeighting(sampleRate: sampleRate)
            for i in 0..<frameCount {
                let y = highPass.process(shelf.process(Double(channel[i])))
                energy[i] += y * y
            }
        }

        var blockPowers: [Double] = []
        var start = 0
        while start + block <= frameCount {
            var sum = 0.0
            for i in start..<(start + block) { sum += energy[i] }
            blockPowers.append(sum / Double(block))
            start += hop
        }

        func lufs(_ power: Double) -> Double { power > 0 ? -0.691 + 10 * log10(power) : -.infinity }
        let aboveAbsolute = blockPowers.filter { lufs($0) > -70 }
        guard !aboveAbsolute.isEmpty else { return nil }
        let relativeGate = lufs(aboveAbsolute.reduce(0, +) / Double(aboveAbsolute.count)) - 10
        let gated = aboveAbsolute.filter { lufs($0) > relativeGate }
        guard !gated.isEmpty else { return nil }
        return lufs(gated.reduce(0, +) / Double(gated.count))
    }
}

// Proposal for gain matching: replace `TrackTransitionSpec.gainMatchLUFS` (a
// flag nothing reads) with a measured `gainMatchOffsetDB: Double?` added to the
// incoming trim, and show the figure in the UI so it can be checked.

// MARK: - Clipping instead of a silent clamp

/// Worst-case sample peak of the summed overlap, as a linear value (1.0 = full
/// scale): the gain stays what the user asked for, and this says whether the result
/// clips.
///
/// `outgoing` and `incoming` are the overlap region of each track, same length,
/// one channel. Run per channel and take the maximum.
func predictedOverlapPeak(
    outgoing: [Float], incoming: [Float],
    gainOut: (Double) -> Double, gainIn: (Double) -> Double
) -> Double {
    let n = min(outgoing.count, incoming.count)
    guard n > 1 else { return 0 }
    var peak = 0.0
    for i in 0..<n {
        let t = Double(i) / Double(n - 1)
        let mixed = Double(outgoing[i]) * gainOut(t) + Double(incoming[i]) * gainIn(t)
        peak = max(peak, abs(mixed))
    }
    return peak
}
// Proposal: above about 0.98, show "Overlap clips by +x.x dB" and offer a one-click
// trim of both sides. Whatever gain is applied, re-dither to 16 bit
// (TPDF) when rendering the final 44.1 kHz stream; undithered gain changes on
// 16-bit audio add distortion at low levels.
