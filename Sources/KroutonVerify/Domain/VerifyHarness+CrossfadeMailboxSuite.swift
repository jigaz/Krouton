import AudioKit
import Foundation

// MARK: - VerifyHarness — Suite 26: Crossfade Parameter Mailbox

extension VerifyHarness {
    mutating func runVerifyCrossfadeMailboxSuite() {
        self.runSuite("26. Lock-Free CrossfadeParameterMailbox, Disc-Break Suppression & Render Parity") { h in
            let spec = TrackTransitionSpec(
                overlapSeconds: 2.0,
                fadeOutCurve: .sCurveHermite,
                fadeInCurve: .equalPower,
                curveTension: 0.4,
                outgoingTrimDB: -3.0,
                incomingTrimDB: 1.5,
                fadeOutQuarterTrim: 0.1,
                fadeInThreeQuarterTrim: -0.1
            )
            let params = CrossfadeRenderParams(spec: spec, sampleRate: 44_100, suppressedAtDiscBoundary: false)
            let maxDrift = (0...100).map { Double($0) / 100.0 }.map { t -> Double in
                let g = params.gains(at: t)
                return max(abs(g.out - spec.effectiveGainOut(at: t)), abs(g.in - spec.effectiveGainIn(at: t)))
            }.max() ?? 1.0
            h.check(maxDrift < 1e-12, "Real-time CrossfadeRenderParams.gains must match TrackTransitionSpec.effectiveGain* to < 1e-12")

            let suppressed = CrossfadeRenderParams(spec: spec, sampleRate: 44_100, suppressedAtDiscBoundary: true)
            h.check(suppressed.overlapSampleFrames == 0, "Crossfade spilling across a physical disc boundary must suppress overlapSampleFrames to 0")

            let mailbox = CrossfadeParameterMailbox(params)
            let first = mailbox.exchange(lastSeen: 0, playheadFrame: 0)
            h.check(first?.generation == 1 && mailbox.exchange(lastSeen: 1, playheadFrame: 64) == nil,
                    "Render thread must copy parameters only when generation advances")
            var dragged = params
            dragged.overlapSampleFrames = 44_100
            mailbox.publish(dragged)
            h.check(mailbox.exchange(lastSeen: 1, playheadFrame: 128)?.params.overlapSampleFrames == 44_100 && mailbox.playheadFrame == 128,
                    "MainActor slider update must reach the next render exchange without blocking and report playheadFrame")
            var fourPointSpec = TrackTransitionSpec(
                overlapSeconds: 2.5,
                fadeOutQuarterTrim: 0.15,
                fadeOutThreeQuarterTrim: -0.20,
                fadeInQuarterTrim: -0.15,
                fadeInThreeQuarterTrim: 0.22
            )
            let geom5s = MontageCanvasGeometry(size: CGSize(width: 800, height: 180), spec: fourPointSpec, horizontalZoom: 3.0)
            h.check(abs(geom5s.effectiveSpanSeconds - 5.0) < 1e-6, "Crossfade 3.0x default zoom must show an exact 5.0-second total viewport")
            h.check(geom5s.fadeOutQuarterHandle != nil && geom5s.fadeOutThreeQuarterHandle != nil && geom5s.fadeInQuarterHandle != nil && geom5s.fadeInThreeQuarterHandle != nil,
                    "All 4 independent quarter-point Bezier diamond handles (1/4 & 3/4 on Fade-Out and Fade-In) must spawn when trims are active")
            fourPointSpec.fadeOutQuarterTrim = nil
            fourPointSpec.fadeOutThreeQuarterTrim = nil
            fourPointSpec.fadeInQuarterTrim = nil
            fourPointSpec.fadeInThreeQuarterTrim = nil
            let resetGeom = MontageCanvasGeometry(size: CGSize(width: 800, height: 180), spec: fourPointSpec, horizontalZoom: 3.0)
            h.check(resetGeom.fadeOutQuarterHandle == nil && resetGeom.fadeOutThreeQuarterHandle == nil && resetGeom.fadeInQuarterHandle == nil && resetGeom.fadeInThreeQuarterHandle == nil,
                    "Resetting quarter-point trims to nil must hide all 4 quarter-point handles")
        }
    }
}
