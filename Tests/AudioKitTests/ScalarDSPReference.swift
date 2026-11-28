import Foundation

// MARK: - Scalar References

/// The plain-loop versions of the DSP that AudioKit now does with Accelerate, kept exactly as
/// they were before the change, so the tests can show the vectorised code gives the same answers.
enum ScalarDSPReference {
    /// `PeakPyramid.init(mono:)` before vDSP: (minima, maxima) per level.
    static func pyramid(_ mono: [Float]) -> [(minima: [Float], maxima: [Float])] {
        let size = 588
        var minima: [Float] = [], maxima: [Float] = []
        var start = 0
        while start < mono.count {
            let slice = mono[start..<min(start + size, mono.count)]
            minima.append(slice.min() ?? 0)
            maxima.append(slice.max() ?? 0)
            start += size
        }
        var built = [(minima: minima, maxima: maxima)]
        while let last = built.last, last.minima.count > 64 {
            var lo: [Float] = [], hi: [Float] = []
            var i = 0
            while i < last.minima.count {
                let j = min(i + 1, last.minima.count - 1)
                lo.append(min(last.minima[i], last.minima[j]))
                hi.append(max(last.maxima[i], last.maxima[j]))
                i += 2
            }
            built.append((lo, hi))
        }
        return built
    }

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

    /// `LoudnessMeter.integratedLUFS` before vDSP.
    static func integratedLUFS(channels: [[Float]], sampleRate fs: Double) -> Double? {
        guard let frameCount = channels.map(\.count).min(), !channels.isEmpty else { return nil }
        let block = Int((0.4 * fs).rounded()), hop = Int((0.1 * fs).rounded())
        guard frameCount >= block else { return nil }
        var energy = [Double](repeating: 0, count: frameCount)
        for channel in channels {
            var f0 = 1681.974450955533, q = 0.7071752369554196
            let gainDB = 3.999843853973347
            var k = tan(.pi * f0 / fs)
            let vh = pow(10, gainDB / 20), vb = pow(vh, 0.4996667741545416)
            var a0 = 1 + k / q + k * k
            var shelf = Biquad(b0: (vh + vb * k / q + k * k) / a0, b1: 2 * (k * k - vh) / a0,
                               b2: (vh - vb * k / q + k * k) / a0, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
            f0 = 38.13547087602444; q = 0.5003270373238773
            k = tan(.pi * f0 / fs)
            a0 = 1 + k / q + k * k
            var highPass = Biquad(b0: 1, b1: -2, b2: 1, a1: 2 * (k * k - 1) / a0, a2: (1 - k / q + k * k) / a0)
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

    /// `predictedOverlapPeak` before vDSP.
    static func overlapPeak(outgoing: [Float], incoming: [Float],
                            gainOut: (Double) -> Double, gainIn: (Double) -> Double) -> Double {
        let n = min(outgoing.count, incoming.count)
        guard n > 1 else { return 0 }
        var peak = 0.0
        for i in 0..<n {
            let t = Double(i) / Double(n - 1)
            peak = max(peak, abs(Double(outgoing[i]) * gainOut(t) + Double(incoming[i]) * gainIn(t)))
        }
        return peak
    }

    /// `AccurateRipVerifier.slidingCRCs` before streaming: all of the padded track in memory.
    static func slidingCRCs(padded: [UInt32], count: Int, isFirst: Bool, isLast: Bool, range: Int) -> [UInt32] {
        let skip = 5 * 588
        let lo = isFirst ? skip - 1 : 0
        let hi = isLast ? count - skip : count
        guard hi > lo else { return Array(repeating: 0, count: 2 * range + 1) }
        var crc: UInt32 = 0, window: UInt32 = 0
        for i in lo..<hi {
            crc &+= padded[i] &* UInt32(i + 1)
            window &+= padded[i]
        }
        var out = [crc]
        for step in 0..<(2 * range) {
            let leaving = padded[step + lo]
            let entering = padded[step + hi]
            crc = crc &- window &- leaving &* UInt32(lo) &+ entering &* UInt32(hi)
            window = window &- leaving &+ entering
            out.append(crc)
        }
        return out
    }

    /// The renderer's old per-sample mix of one chunk: Double sums, rounded and clipped to 16 bits.
    static func mix(sources: [[Int16]], gains: [[Double]]) -> [Int16] {
        let samples = sources.map(\.count).min() ?? 0
        return (0..<samples).map { k in
            var value = 0.0
            for (source, gain) in zip(sources, gains) { value += Double(source[k]) * gain[k / 2] }
            return Int16(max(-32_768, min(32_767, value.rounded())))
        }
    }
}

// MARK: - Test Signals

/// Deterministic signals for the comparisons.
enum TestSignal {
    static func sine(count: Int, frequency: Double, sampleRate: Double, amplitude: Float) -> [Float] {
        (0..<count).map { amplitude * Float(sin(2 * .pi * frequency * Double($0) / sampleRate)) }
    }

    /// Uniform noise in -amplitude...amplitude from a fixed-seed LCG.
    static func noise(count: Int, amplitude: Float, seed: UInt64 = 0x5EED) -> [Float] {
        var state = seed
        return (0..<count).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return amplitude * (Float(state >> 40) / Float(1 << 24) * 2 - 1)
        }
    }

    /// Alternating +1/-1: the loudest a signal can be.
    static func fullScale(count: Int) -> [Float] {
        (0..<count).map { $0 % 2 == 0 ? 1 : -1 }
    }

    /// Writes a 16-bit PCM WAV with any rate and channel count.
    static func writeWAV(_ url: URL, channels: [[Float]], sampleRate: Int) throws {
        let frames = channels.map(\.count).min() ?? 0
        let channelCount = channels.count
        var data = Data()
        func le32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { data.append(contentsOf: $0) } }
        func le16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); le32(36 + frames * channelCount * 2)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); le32(16); le16(1); le16(channelCount)
        le32(sampleRate); le32(sampleRate * channelCount * 2); le16(channelCount * 2); le16(16)
        data.append(contentsOf: Array("data".utf8)); le32(frames * channelCount * 2)
        for i in 0..<frames {
            for channel in channels {
                let sample = Int16(max(-32_768, min(32_767, (channel[i] * 32_767).rounded())))
                withUnsafeBytes(of: sample.littleEndian) { data.append(contentsOf: $0) }
            }
        }
        try data.write(to: url)
    }
}
