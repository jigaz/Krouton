#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import AudioKit

// MARK: - Crossfade Loudness Matching

final class CrossfadeLoudnessMatchTests: XCTestCase {
    private let rate = 44_100.0

    /// A stereo 997 Hz sine at `lufs` (both channels: 0 LUFS at full scale), `seconds` long.
    private func sine(lufs: Double, seconds: Double) -> StereoPCM {
        let amplitude = Float(pow(10, lufs / 20))
        let tone = TestSignal.sine(count: Int(seconds * rate), frequency: 997, sampleRate: rate, amplitude: amplitude)
        return StereoPCM(left: tone, right: tone)
    }

    private func constant(_ value: Float, seconds: Double) -> StereoPCM {
        let samples = [Float](repeating: value, count: Int(seconds * rate))
        return StereoPCM(left: samples, right: samples)
    }

    private let crossfade = TrackTransitionSpec(overlapSeconds: 2, pregapSeconds: 0)

    func testAQuieterIncomingHeadIsRaisedToTheOutgoingTail() {
        let edges = CrossfadeLoudnessMatch.Edges(outgoingTail: sine(lufs: -14, seconds: 35),
                                                 incomingHead: sine(lufs: -20, seconds: 35))
        guard case let .matched(offset, outLUFS, inLUFS, _) = CrossfadeLoudnessMatch.measure(edges, spec: crossfade) else {
            return XCTFail("both regions should measure")
        }
        XCTAssertEqual(outLUFS, -14, accuracy: 0.1)
        XCTAssertEqual(inLUFS, -20, accuracy: 0.1)
        XCTAssertEqual(offset, 6, accuracy: 0.1)

        let louder = CrossfadeLoudnessMatch.Edges(outgoingTail: sine(lufs: -20, seconds: 10),
                                                  incomingHead: sine(lufs: -17, seconds: 10))
        guard case let .matched(down, _, _, limited) = CrossfadeLoudnessMatch.measure(louder, spec: crossfade) else {
            return XCTFail("both regions should measure")
        }
        XCTAssertEqual(down, -3, accuracy: 0.1)
        XCTAssertFalse(limited)
    }

    func testTheOffsetIsLimitedToTheTrimRange() {
        let up = CrossfadeLoudnessMatch.offset(outgoingLUFS: -10, incomingLUFS: -30)
        XCTAssertEqual(up.offsetDB, 6)
        XCTAssertTrue(up.limited)
        let down = CrossfadeLoudnessMatch.offset(outgoingLUFS: -30, incomingLUFS: -10)
        XCTAssertEqual(down.offsetDB, -12)
        XCTAssertTrue(down.limited)
        let inside = CrossfadeLoudnessMatch.offset(outgoingLUFS: -16, incomingLUFS: -14)
        XCTAssertEqual(inside.offsetDB, -2)
        XCTAssertFalse(inside.limited)
        // The spec keeps the trim and the match inside the range together.
        let spec = TrackTransitionSpec(overlapSeconds: 2, incomingTrimDB: 3, gainMatchOffsetDB: 6)
        XCTAssertEqual(spec.effectiveIncomingTrimDB, 6)
        XCTAssertEqual(TrackTransitionSpec(gainMatchOffsetDB: 20).gainMatchOffsetDB, 6)
    }

    func testSilenceOrAShortRegionGivesNoOffset() {
        let tone = sine(lufs: -14, seconds: 10)
        let silence = constant(0, seconds: 10)
        XCTAssertEqual(CrossfadeLoudnessMatch.measure(.init(outgoingTail: tone, incomingHead: silence), spec: crossfade),
                       .incomingSilent)
        XCTAssertEqual(CrossfadeLoudnessMatch.measure(.init(outgoingTail: silence, incomingHead: tone), spec: crossfade),
                       .outgoingSilent)
        XCTAssertEqual(CrossfadeLoudnessMatch.measure(.init(outgoingTail: sine(lufs: -14, seconds: 0.5), incomingHead: tone),
                                                      spec: crossfade), .tooShort)
    }

    // MARK: - Rendering and Audition Gains

    func testTheMatchIsAddedToTheIncomingTrimInTheRenderGains() {
        let spec = TrackTransitionSpec(overlapSeconds: 2, pregapSeconds: 0, incomingTrimDB: -1, gainMatchOffsetDB: 4)
        let params = CrossfadeRenderParams(spec: spec, sampleRate: rate, suppressedAtDiscBoundary: false)
        XCTAssertEqual(params.incomingTrimLinear, pow(10, 3.0 / 20), accuracy: 1e-12)
        XCTAssertEqual(params.gains(at: 0.7).in, spec.effectiveGainIn(at: 0.7), accuracy: 1e-12)
        var off = spec
        off.gainMatchOffsetDB = nil
        XCTAssertEqual(CrossfadeRenderParams(spec: off, sampleRate: rate, suppressedAtDiscBoundary: false).incomingTrimLinear,
                       pow(10, -1.0 / 20), accuracy: 1e-12)
    }

    func testTheMatchIsSaved() throws {
        let spec = TrackTransitionSpec(overlapSeconds: 2, gainMatchOffsetDB: 2.4)
        let data = try JSONEncoder().encode(spec)
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["gainMatchOffsetDB"] as? Double, 2.4)
        XCTAssertEqual(try JSONDecoder().decode(TrackTransitionSpec.self, from: data), spec)
    }

    // MARK: - Clipping

    func testTheOverlapPeakFollowsTheCurvesTrimsAndMatch() throws {
        let edges = CrossfadeLoudnessMatch.Edges(outgoingTail: constant(0.6, seconds: 3), incomingHead: constant(0.6, seconds: 3))
        // Linear fades sum to one: the overlap peaks where each side does.
        var spec = TrackTransitionSpec(overlapSeconds: 2, pregapSeconds: 0, fadeOutCurve: .linear, fadeInCurve: .linear)
        XCTAssertEqual(CrossfadeLoudnessMatch.overlapPeak(edges, spec: spec), 0.6, accuracy: 1e-6)
        XCTAssertNil(CrossfadeLoudnessMatch.clipTrimDB(peak: 0.6))
        // Equal-power fades sum to 1.414 at the middle.
        spec.fadeOutCurve = .equalPower
        spec.fadeInCurve = .equalPower
        XCTAssertEqual(CrossfadeLoudnessMatch.overlapPeak(edges, spec: spec), 0.6 * 2.squareRoot(), accuracy: 1e-3)
        // +6 dB on the incoming side takes it over full scale; the trim brings it back under the ceiling.
        spec.fadeOutCurve = .linear
        spec.fadeInCurve = .linear
        spec.gainMatchOffsetDB = 6
        let peak = CrossfadeLoudnessMatch.overlapPeak(edges, spec: spec)
        XCTAssertEqual(peak, 0.6 * pow(10, 6.0 / 20), accuracy: 1e-3)
        let trim = try XCTUnwrap(CrossfadeLoudnessMatch.clipTrimDB(peak: peak))
        XCTAssertEqual(trim, 1.8, accuracy: 1e-9)
        let trimmed = spec.trimmingBothSides(byDB: trim)
        XCTAssertEqual(trimmed.outgoingTrimDB, -1.8, accuracy: 1e-9)
        XCTAssertEqual(trimmed.gainMatchOffsetDB, 6)
        XCTAssertLessThanOrEqual(CrossfadeLoudnessMatch.overlapPeak(edges, spec: trimmed), CrossfadeLoudnessMatch.clipCeiling)
        // No crossfade, nothing to sum.
        XCTAssertEqual(CrossfadeLoudnessMatch.overlapPeak(edges, spec: TrackTransitionSpec()), 0)
    }

    // MARK: - Dither

    private func quantize(value: Float, gain: Float, scaled: Bool) -> [Int16] {
        let frames = 44_100
        let buffers = MixBuffers(sampleFrames: frames)
        buffers.clear(sampleFrames: frames)
        for k in 0..<(frames * 2) { buffers.scratch[k] = value }
        if scaled {
            for k in 0..<frames { buffers.gains[k] = gain }
            buffers.addScaled(at: 0, sampleFrames: frames)
        } else {
            buffers.add(at: 0, sampleFrames: frames)
        }
        return Array(buffers.quantized(sampleFrames: frames).bindMemory(to: Int16.self))
    }

    func testGainChangesAreDitheredWithTPDF() {
        // 0.5 steps at half gain: a quarter of a step, which plain rounding turns into silence.
        let dithered = quantize(value: 0.5, gain: 0.5, scaled: true).map(Double.init)
        let mean = dithered.reduce(0, +) / Double(dithered.count)
        let variance = dithered.map { ($0 - 0.25) * ($0 - 0.25) }.reduce(0, +) / Double(dithered.count)
        XCTAssertEqual(mean, 0.25, accuracy: 0.02)          // the dithered quantizer keeps the level
        XCTAssertEqual(variance, 0.25, accuracy: 0.03)      // TPDF (1/6) plus rounding (1/12)
        XCTAssertTrue(dithered.allSatisfy { (-1...1).contains($0) })
        // The same render twice gives the same bytes.
        XCTAssertEqual(quantize(value: 0.5, gain: 0.5, scaled: true), quantize(value: 0.5, gain: 0.5, scaled: true))
    }

    func testUnityFramesAreNotDithered() {
        XCTAssertTrue(quantize(value: 0.25, gain: 1, scaled: false).allSatisfy { $0 == 0 })
        XCTAssertTrue(quantize(value: 0.25, gain: 1, scaled: true).allSatisfy { $0 == 0 })
        XCTAssertTrue(quantize(value: 0.25, gain: 0, scaled: true).allSatisfy { $0 == 0 })
        XCTAssertTrue(quantize(value: 1_000, gain: 1, scaled: false).allSatisfy { $0 == 1_000 })
    }

    // MARK: - Easing Back After the Overlap

    func testTheMatchEasesBackWithoutAStep() {
        var spec = crossfade
        spec.gainMatchOffsetDB = 6
        let params = CrossfadeRenderParams(spec: spec, sampleRate: rate, suppressedAtDiscBoundary: false)
        let endOfOverlap = params.gains(at: 1).in
        XCTAssertEqual(params.easeBackGain(sampleFramesAfterOverlap: 0), endOfOverlap, accuracy: 1e-9, "no step where the overlap ends")
        XCTAssertEqual(params.matchEaseSampleFrames, Int(TrackTransitionSpec.gainMatchEaseSeconds * rate))
        var last = endOfOverlap
        for f in stride(from: 0, to: params.matchEaseSampleFrames, by: 4_410) {
            let g = params.easeBackGain(sampleFramesAfterOverlap: f)
            XCTAssertLessThanOrEqual(g, last + 1e-12, "a boost only comes down")
            last = g
        }
        XCTAssertEqual(params.easeBackGain(sampleFramesAfterOverlap: params.matchEaseSampleFrames), 1)
    }

    func testNoMatchMeansNoEase() {
        let params = CrossfadeRenderParams(spec: crossfade, sampleRate: rate, suppressedAtDiscBoundary: false)
        XCTAssertEqual(params.matchEaseSampleFrames, 0)
        XCTAssertEqual(params.easeBackGain(sampleFramesAfterOverlap: 10), 1)
    }

    func testThePreviewEasesBackAsTheDiscDoes() {
        var spec = crossfade
        spec.gainMatchOffsetDB = -6
        let params = CrossfadeRenderParams(spec: spec, sampleRate: rate, suppressedAtDiscBoundary: false)
        let overlap = params.overlapSampleFrames
        let ones = StereoPCM(left: [Float](repeating: 0.25, count: overlap + 200_000),
                             right: [Float](repeating: 0.25, count: overlap + 200_000))
        let silent = StereoPCM(left: [Float](repeating: 0, count: overlap), right: [Float](repeating: 0, count: overlap))
        var cursor = CrossfadeRenderCursor(params: params)
        cursor.frame = overlap + 22_050 // half a second after the overlap
        var left = [Float](repeating: 0, count: 1), right = [Float](repeating: 0, count: 1)
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                CrossfadeRenderer.render(left: l, right: r, frameCount: 1, cursor: &cursor, preRollSampleFrames: 0,
                                         outgoing: silent, incoming: ones)
            }
        }
        XCTAssertEqual(Double(left[0]), 0.25 * params.easeBackGain(sampleFramesAfterOverlap: 22_050), accuracy: 1e-6)
        XCTAssertLessThan(left[0], 0.25, "still eased half a second in")
    }

    func testABoostStopsAtTheIncomingHeadroom() {
        // A loud incoming head (a -3 LUFS sine, peaks at 0.708) can rise 2.83 dB before it reaches
        // 0.98, short of the ~3 dB the 0 LUFS tail asks for.
        let edges = CrossfadeLoudnessMatch.Edges(outgoingTail: sine(lufs: 0, seconds: 35),
                                                 incomingHead: sine(lufs: -3, seconds: 35))
        guard case .matched(let offset, _, _, let limited) = CrossfadeLoudnessMatch.measure(edges, spec: crossfade) else {
            return XCTFail("both sides are measurable")
        }
        XCTAssertTrue(limited)
        XCTAssertEqual(offset, 2.8, accuracy: 0.05)
    }
}
