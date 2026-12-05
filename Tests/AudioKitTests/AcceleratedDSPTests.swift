#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import AudioKit

// MARK: - Vectorised DSP Against the Scalar Code It Replaced

final class AcceleratedDSPTests: XCTestCase {
    private var signals: [[Float]] {
        [
            TestSignal.sine(count: 100_000, frequency: 997, sampleRate: 44_100, amplitude: 0.5),
            TestSignal.noise(count: 100_003, amplitude: 0.8),
            [Float](repeating: 0, count: 50_000),
            TestSignal.fullScale(count: 70_001),
        ]
    }

    func testPeakPyramidMatchesTheScalarBuildExactly() {
        for signal in signals {
            let pyramid = PeakPyramid(mono: signal)
            let reference = ScalarDSPReference.pyramid(signal)
            XCTAssertEqual(pyramid.levels.count, reference.count)
            for (level, expected) in zip(pyramid.levels, reference) {
                XCTAssertEqual(level.minima, expected.minima)
                XCTAssertEqual(level.maxima, expected.maxima)
            }
        }
    }

    func testPeakPyramidColumnsMatchAScalarScan() {
        let signal = TestSignal.noise(count: 300_000, amplitude: 0.9, seed: 7)
        let pyramid = PeakPyramid(mono: signal)
        let frames = 40..<480
        let columns = pyramid.columns(for: frames, columns: 37)
        let level = pyramid.levels.last { $0.framesPerBucket <= max(1, frames.count / 37) } ?? pyramid.levels[0]
        XCTAssertEqual(columns.count, 37)
        for (column, value) in columns.enumerated() {
            let first = frames.lowerBound + column * frames.count / 37
            let last = frames.lowerBound + (column + 1) * frames.count / 37
            let a = min(level.minima.count - 1, max(0, first / level.framesPerBucket))
            let b = min(level.minima.count - 1, max(a, (last - 1) / level.framesPerBucket))
            XCTAssertEqual(value.min, level.minima[a...b].min())
            XCTAssertEqual(value.max, level.maxima[a...b].max())
        }
        XCTAssertTrue(PeakPyramid(mono: []).columns(for: 0..<10, columns: 4).isEmpty)
    }

    func testLoudnessMatchesTheScalarMeter() throws {
        for rate in [44_100.0, 48_000.0] {
            for signal in signals {
                let mono = ScalarDSPReference.integratedLUFS(channels: [signal], sampleRate: rate)
                let fast = LoudnessMeter.integratedLUFS(channels: [signal], sampleRate: rate)
                XCTAssertEqual(mono == nil, fast == nil)
                if let mono, let fast { XCTAssertEqual(fast, mono, accuracy: 1e-6) }
            }
            let left = signals[0], right = signals[1]
            let stereo = ScalarDSPReference.integratedLUFS(channels: [left, right], sampleRate: rate)
            let fastStereo = LoudnessMeter.integratedLUFS(channels: [left, right], sampleRate: rate)
            XCTAssertEqual(try XCTUnwrap(fastStereo), try XCTUnwrap(stereo), accuracy: 1e-6)
        }
        // BS.1770's own check: a 997 Hz sine at 0 dBFS on one channel reads -3.01 LUFS.
        let sine = TestSignal.sine(count: 96_000, frequency: 997, sampleRate: 48_000, amplitude: 1)
        XCTAssertEqual(try XCTUnwrap(LoudnessMeter.integratedLUFS(channels: [sine], sampleRate: 48_000)), -3.01, accuracy: 0.05)
        XCTAssertNil(LoudnessMeter.integratedLUFS(channels: [[Float](repeating: 0, count: 10)], sampleRate: 48_000))
    }

    func testOverlapPeakMatchesTheScalarPrediction() {
        let gainOut = { (t: Double) in RedBookAudio.equalPowerCrossfadeGains(progress: t).fadeOut }
        let gainIn = { (t: Double) in RedBookAudio.equalPowerCrossfadeGains(progress: t).fadeIn }
        for (a, b) in zip(signals, signals.reversed()) {
            let expected = ScalarDSPReference.overlapPeak(outgoing: a, incoming: b, gainOut: gainOut, gainIn: gainIn)
            let peak = predictedOverlapPeak(outgoing: a, incoming: b, gainOut: gainOut, gainIn: gainIn)
            XCTAssertEqual(peak, expected, accuracy: 1e-12)
        }
        XCTAssertEqual(predictedOverlapPeak(outgoing: [1], incoming: [1], gainOut: gainOut, gainIn: gainIn), 0)
    }

    // MARK: - Mixing

    func testMixBuffersMatchTheScalarMixWithinOneStep() {
        let frames = 4_410
        let a = TestSignal.noise(count: frames * 2, amplitude: 0.9, seed: 1).map { Int16(($0 * 32_767).rounded()) }
        let b = TestSignal.fullScale(count: frames * 2).map { Int16($0 * 30_000) }
        let ramp = (0..<frames).map { Double($0) / Double(frames - 1) }
        let expected = ScalarDSPReference.mix(sources: [a, b], gains: [[Double](repeating: 1, count: frames), ramp])

        let buffers = MixBuffers(sampleFrames: frames)
        buffers.clear(sampleFrames: frames)
        for k in 0..<(frames * 2) { buffers.scratch[k] = Float(a[k]) }
        buffers.add(at: 0, sampleFrames: frames)
        for k in 0..<(frames * 2) { buffers.scratch[k] = Float(b[k]) }
        for k in 0..<frames { buffers.gains[k] = Float(ramp[k]) }
        buffers.addScaled(at: 0, sampleFrames: frames)
        let mixed = Array(buffers.quantized(sampleFrames: frames).bindMemory(to: Int16.self))
        XCTAssertEqual(mixed.count, expected.count)
        // Within one step of the scalar mix, plus the TPDF dither (under one step) on the faded frames.
        XCTAssertTrue(zip(mixed, expected).allSatisfy { abs(Int($0) - Int($1)) <= 2 })
        XCTAssertTrue(mixed.contains(32_767) && mixed.contains(-32_768))   // clipped, not wrapped

        // One source at unity gain comes out bit for bit (what DTS-CD relies on).
        buffers.clear(sampleFrames: frames)
        for k in 0..<(frames * 2) { buffers.scratch[k] = Float(a[k]) }
        buffers.add(at: 0, sampleFrames: frames)
        XCTAssertEqual(Array(buffers.quantized(sampleFrames: frames).bindMemory(to: Int16.self)), a)
    }

    // MARK: - AccurateRip

    func testStreamingAccurateRipSumsMatchTheInMemoryOnes() {
        let range = AccurateRipVerifier.offsetRange
        var state: UInt32 = 12_345
        func next() -> UInt32 { state = state &* 1_664_525 &+ 1_013_904_223; return state }
        for count in [20_000, 6_000, 1_000] {
            let padded = (0..<(count + 2 * range)).map { _ in next() }
            for (isFirst, isLast) in [(false, false), (true, false), (false, true), (true, true)] {
                var sums = SlidingCRCAccumulator(isFirst: isFirst, isLast: isLast, range: range)
                for sample in padded.prefix(range + count) { sums.push(sample) }
                let trackTail = sums.lastPushed(min(range, sums.position - range))
                XCTAssertEqual(trackTail, Array(padded[range..<(range + count)].suffix(range)))
                for sample in padded.dropFirst(range + count) { sums.push(sample) }
                XCTAssertEqual(sums.finish(), ScalarDSPReference.slidingCRCs(
                    padded: padded, count: count, isFirst: isFirst, isLast: isLast, range: range))
            }
        }
    }

    // MARK: - Streaming Decode

    func testWindowsAreConvertedTo44kHz() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonDSP_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("48k.wav")
        let tone = TestSignal.sine(count: 96_000, frequency: 440, sampleRate: 48_000, amplitude: 0.5)
        try TestSignal.writeWAV(url, channels: [tone, tone], sampleRate: 48_000)

        let head = try StereoPCM.window(of: url, seconds: 1, fromEnd: false)
        let tail = try StereoPCM.window(of: url, seconds: 1, fromEnd: true)
        XCTAssertLessThan(abs(head.sampleFrameCount - 44_100), 64)
        XCTAssertLessThan(abs(tail.sampleFrameCount - 44_100), 64)
        XCTAssertGreaterThan(head.left.map(abs).max() ?? 0, 0.45)
        XCTAssertGreaterThan(tail.right.map(abs).max() ?? 0, 0.45)
    }

    func testAMonoFileAtAnotherRateRendersToBothChannels() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("KroutonRender_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("mono22k.wav")
        try TestSignal.writeWAV(url, channels: [TestSignal.sine(count: 22_050 * 5, frequency: 300, sampleRate: 22_050, amplitude: 0.5)],
                                sampleRate: 22_050)

        var project = AudioProject(albumTitle: "Mono", albumPerformer: "Krouton")
        let added = project.append([url])
        project.update(added[0].id) { $0.frameCount = 375 }
        let tracks = try AudioDiscRenderer.render(project: project, into: dir.appendingPathComponent("render"))
        XCTAssertEqual(tracks.count, 1)
        XCTAssertEqual(tracks[0].frames, 375)
        let pcm = try Data(contentsOf: tracks[0].pcm)
        XCTAssertEqual(pcm.count, 375 * 2352)
        let samples = pcm.withUnsafeBytes { Array($0.bindMemory(to: Int16.self)) }.map { Int16(littleEndian: $0) }
        let left = stride(from: 0, to: samples.count, by: 2).map { samples[$0] }
        let right = stride(from: 1, to: samples.count, by: 2).map { samples[$0] }
        XCTAssertEqual(left, right)
        XCTAssertGreaterThan(left.map { abs(Int($0)) }.max() ?? 0, 15_000)
    }
}
