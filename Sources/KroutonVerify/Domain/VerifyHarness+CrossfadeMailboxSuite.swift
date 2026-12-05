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
                fadeOutMidTrim: 0.1,
                fadeInMidTrim: -0.1
            )
            let params = CrossfadeRenderParams(spec: spec, sampleRate: 44_100, suppressedAtDiscBoundary: false)
            let maxDrift = (0...100).map { Double($0) / 100.0 }.map { t -> Double in
                let g = params.gains(at: t)
                return max(abs(g.out - spec.effectiveGainOut(at: t)), abs(g.in - spec.effectiveGainIn(at: t)))
            }.max() ?? 1.0
            h.check(maxDrift < 1e-12, "Real-time CrossfadeRenderParams.gains must match TrackTransitionSpec.effectiveGain* to < 1e-12")

            let suppressed = CrossfadeRenderParams(spec: spec, sampleRate: 44_100, suppressedAtDiscBoundary: true)
            h.check(suppressed.overlapFrames == 0, "Crossfade spilling across a physical disc boundary must suppress overlapFrames to 0")

            let mailbox = CrossfadeParameterMailbox(params)
            let first = mailbox.exchange(lastSeen: 0, playheadFrame: 0)
            h.check(first?.generation == 1 && mailbox.exchange(lastSeen: 1, playheadFrame: 64) == nil,
                    "Render thread must copy parameters only when generation advances")
            var dragged = params
            dragged.overlapFrames = 44_100
            mailbox.publish(dragged)
            h.check(mailbox.exchange(lastSeen: 1, playheadFrame: 128)?.params.overlapFrames == 44_100 && mailbox.playheadFrame == 128,
                    "MainActor slider update must reach the next render exchange without blocking and report playheadFrame")
            var fourPointSpec = TrackTransitionSpec(
                overlapSeconds: 2.5,
                fadeOutMidTrim: 0.15,
                fadeOutThreeQuarterTrim: -0.20,
                fadeInQuarterTrim: -0.15,
                fadeInMidTrim: 0.22
            )
            let geom5s = SpliceCanvasGeometry(size: CGSize(width: 800, height: 180), spec: fourPointSpec, horizontalZoom: 3.0)
            h.check(abs(geom5s.effectiveSpanSeconds - 5.0) < 1e-6, "Crossfade 3.0x default zoom must show an exact 5.0-second total viewport")
            h.check(geom5s.fadeOutMidHandle != nil && geom5s.fadeOutQ3Handle != nil && geom5s.fadeInQ1Handle != nil && geom5s.fadeInMidHandle != nil,
                    "All 4 independent quarter-point Bezier diamond handles (1/4 & 3/4 on Fade-Out and Fade-In) must spawn when trims are active")
            fourPointSpec.fadeOutMidTrim = nil
            fourPointSpec.fadeOutThreeQuarterTrim = nil
            fourPointSpec.fadeInQuarterTrim = nil
            fourPointSpec.fadeInMidTrim = nil
            let resetGeom = SpliceCanvasGeometry(size: CGSize(width: 800, height: 180), spec: fourPointSpec, horizontalZoom: 3.0)
            h.check(resetGeom.fadeOutMidHandle == nil && resetGeom.fadeOutQ3Handle == nil && resetGeom.fadeInQ1Handle == nil && resetGeom.fadeInMidHandle == nil,
                    "Resetting quarter-point trims to nil must hide all 4 quarter-point handles")
        }
    }
}
