import Accelerate
import Foundation

// MARK: - Loudness (ITU-R BS.1770 integrated, gated)

// Measured, never made up: loudness is measured to ITU-R BS.1770 (`LoudnessMeter`),
// and clipping is reported (`predictedOverlapPeak`), not clamped.
//
// Not wired up yet: neither has a caller in the app. The analysis measured head and
// tail loudness until nothing read it; gain matching would measure it again here.

/// Integrated loudness to ITU-R BS.1770 (K-weighting, 400 ms blocks, absolute and relative gates).
enum LoudnessMeter {
    /// The two K-weighting sections for any sample rate (the published tables are 48 kHz only),
    /// as vDSP wants them: b0, b1, b2, a1, a2 for the shelf, then for the high-pass.
    static func kWeightingCoefficients(sampleRate fs: Double) -> [Double] {
        var f0 = 1681.974450955533, q = 0.7071752369554196
        let gainDB = 3.999843853973347
        var k = tan(.pi * f0 / fs)
        let vh = pow(10, gainDB / 20), vb = pow(vh, 0.4996667741545416)
        var a0 = 1 + k / q + k * k
        let shelf = [(vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0,
                     (vh - vb * k / q + k * k) / a0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
        f0 = 38.13547087602444; q = 0.5003270373238773
        k = tan(.pi * f0 / fs)
        a0 = 1 + k / q + k * k
        let highPass = [1, -2, 1, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0]
        return shelf + highPass
    }

    /// Integrated loudness in LUFS for mono or stereo float samples in -1...1.
    /// Returns nil for silence or for clips shorter than one 400 ms block.
    ///
    /// Accelerate does the work: the K-weighting runs as a two-section `vDSP.Biquad` in Double
    /// precision, a chunk at a time through reused buffers, and the squares and block sums are
    /// vDSP calls, so a 35-second window costs one pass and one energy buffer.
    static func integratedLUFS(channels: [[Float]], sampleRate: Double) -> Double? {
        guard !channels.isEmpty, let frameCount = channels.map(\.count).min() else { return nil }
        let block = Int((0.4 * sampleRate).rounded()), hop = Int((0.1 * sampleRate).rounded())
        guard frameCount >= block, block > 0, hop > 0 else { return nil }

        // Squared, K-weighted signal summed across channels (L and R weigh 1.0).
        let coefficients = kWeightingCoefficients(sampleRate: sampleRate)
        let chunk = 16_384
        var energy = [Double](repeating: 0, count: frameCount)
        var input = [Double](repeating: 0, count: chunk)
        var weighted = [Double](repeating: 0, count: chunk)
        for channel in channels {
            guard var filter = vDSP.Biquad(coefficients: coefficients, channelCount: 1, sectionCount: 2,
                                           ofType: Double.self) else { return nil }
            var at = 0
            while at < frameCount {
                let n = min(chunk, frameCount - at)
                vDSP.convertElements(of: channel[at..<(at + n)], to: &input[0..<n])
                filter.apply(input: input[0..<n], output: &weighted[0..<n])
                weighted.withUnsafeBufferPointer { y in
                    energy.withUnsafeMutableBufferPointer { e in
                        guard let yBase = y.baseAddress, let eBase = e.baseAddress else { return }
                        vDSP_vmaD(yBase, 1, yBase, 1, eBase + at, 1, eBase + at, 1, vDSP_Length(n))
                    }
                }
                at += n
            }
        }

        var blockPowers: [Double] = []
        blockPowers.reserveCapacity((frameCount - block) / hop + 1)
        energy.withUnsafeBufferPointer { e in
            guard let base = e.baseAddress else { return }
            var start = 0
            while start + block <= frameCount {
                var mean = 0.0
                vDSP_meanvD(base + start, 1, &mean, vDSP_Length(block))
                blockPowers.append(mean)
                start += hop
            }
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
    var gOut = [Double](repeating: 0, count: n)
    var gIn = [Double](repeating: 0, count: n)
    for i in 0..<n {
        let t = Double(i) / Double(n - 1)
        gOut[i] = gainOut(t)
        gIn[i] = gainIn(t)
    }
    // The mix and its peak are vDSP: out * gOut + in * gIn, then the largest magnitude.
    let mixed = vDSP.add(vDSP.multiply(vDSP.floatToDouble(outgoing[0..<n]), gOut),
                         vDSP.multiply(vDSP.floatToDouble(incoming[0..<n]), gIn))
    return vDSP.maximumMagnitude(mixed)
}
// Proposal: above about 0.98, show "Overlap clips by +x.x dB" and offer a one-click
// trim of both sides. Whatever gain is applied, re-dither to 16 bit
// (TPDF) when rendering the final 44.1 kHz stream; undithered gain changes on
// 16-bit audio add distortion at low levels.
