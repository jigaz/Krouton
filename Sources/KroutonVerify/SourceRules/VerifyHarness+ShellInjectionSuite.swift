import Foundation
import NetworkSpool

// MARK: - VerifyHarness — Suite 18: Shell-Injection Gate and Telemetry Fuzzing

extension VerifyHarness {
    mutating func runVerifyShellInjectionSuite() {
        self.runSuite("18. Zero Shell-Injection Process Gate & 500-Frame Telemetry State Machine Fuzzing") { h in
            Self.verifyNoShellInvocation(&h)
            Self.verifyTelemetrySanitizerFuzzing(&h)
        }
    }

    /// Scans every production file: `Process` runs an explicit executable with an argument array,
    /// and nothing starts a shell or calls `system` or `popen`.
    private static func verifyNoShellInvocation(_ h: inout VerifyHarness) {
        let forbiddenShellPatterns = ["/bin/sh", "/bin/bash", "/bin/zsh", "/usr/bin/env sh", "Darwin.system(", "popen("]
        let fm = FileManager.default
        let sourcesPath = VerifyHarness.repositoryRoot.appendingPathComponent("Sources").path
        var scannedFileCount = 0
        if let enumerator = fm.enumerator(atPath: sourcesPath) {
            while let rel = enumerator.nextObject() as? String {
                guard rel.hasSuffix(".swift"), !rel.contains("KroutonVerify/") else { continue }
                scannedFileCount += 1
                let content = (try? String(contentsOfFile: sourcesPath + "/" + rel, encoding: .utf8)) ?? ""
                for pat in forbiddenShellPatterns {
                    h.lint(!content.contains(pat), "Forbidden shell pattern '\(pat)' found in \(rel)")
                }
            }
        }
        h.lint(scannedFileCount > 50, "Shell-pattern scan found no sources under \(sourcesPath)")
    }

    /// Fuzzes `SpoolTelemetrySanitizer` with out-of-order packets, NaN, infinity and terminal-state regressions.
    private static func verifyTelemetrySanitizerFuzzing(_ h: inout VerifyHarness) {
        var state: SpoolTelemetryPhase = .preheating
        var frac: Double = 0.0
        var progressRegressed = false
        var staleFrameApplied = false
        var unsafeBufferValue = false
        let batchID = UUID()

        for step in 1...250 {
            let progress = Double(step) / 250.0
            let normalFrame = SpoolTelemetryPacket(
                batchId: batchID,
                driveId: "pioneer-01",
                state: .burningProgress,
                fraction: progress,
                currentLba: Int64(step * 100),
                totalLba: 25000,
                effectiveSpeedX: 16.0,
                fifoFill: 0.95,
                driveBufferFill: 0.92,
                c2Errors: 0,
                etaSeconds: 45
            )
            let res = SpoolTelemetrySanitizer.sanitizeProgressTransition(previousState: state, previousFraction: frac, incomingFrame: normalFrame)
            if res.fraction < frac { progressRegressed = true }
            state = res.state
            frac = res.fraction

            // Inject a stale out-of-order frame with lower fraction + NaN buffer values
            let staleFuzzFrame = SpoolTelemetryPacket(
                batchId: batchID,
                driveId: "pioneer-01",
                state: .burningProgress,
                fraction: max(0.0, progress - 0.15),
                currentLba: 10,
                totalLba: 25000,
                effectiveSpeedX: .nan,
                fifoFill: .nan,
                driveBufferFill: .infinity,
                c2Errors: 0,
                etaSeconds: 99
            )
            let fuzzRes = SpoolTelemetrySanitizer.sanitizeProgressTransition(previousState: state, previousFraction: frac, incomingFrame: staleFuzzFrame)
            if fuzzRes.fraction != frac { staleFrameApplied = true }
            if fuzzRes.fifoClamp != 0.0 || fuzzRes.driveClamp != 0.0 { unsafeBufferValue = true }
        }
        h.check(!progressRegressed, "Progress must never regress during active burn (250 frames)")
        h.check(!staleFrameApplied, "Stale out-of-order telemetry frames must be ignored (250 frames)")
        h.check(!unsafeBufferValue, "NaN/Infinity buffer fills must clamp safely to 0.0 (250 frames)")

        // Transition to terminal BURN_FAILED and verify late BURNING_PROGRESS cannot resurrect the job
        let failFrame = SpoolTelemetryPacket(
            batchId: batchID,
            driveId: "pioneer-01",
            state: .burnFailed,
            fraction: frac,
            currentLba: 12000,
            totalLba: 25000,
            effectiveSpeedX: 0.0,
            fifoFill: 0.0,
            driveBufferFill: 0.0,
            c2Errors: 99,
            etaSeconds: 0
        )
        let termRes = SpoolTelemetrySanitizer.sanitizeProgressTransition(previousState: state, previousFraction: frac, incomingFrame: failFrame)
        state = termRes.state
        h.check(state == .burnFailed, "Must transition to terminal .burnFailed state")

        let zombieFrame = SpoolTelemetryPacket(
            batchId: batchID,
            driveId: "pioneer-01",
            state: .burningProgress,
            fraction: 0.99,
            currentLba: 24900,
            totalLba: 25000,
            effectiveSpeedX: 16.0,
            fifoFill: 1.0,
            driveBufferFill: 1.0,
            c2Errors: 0,
            etaSeconds: 1
        )
        let afterZombie = SpoolTelemetrySanitizer.sanitizeProgressTransition(previousState: state, previousFraction: frac, incomingFrame: zombieFrame)
        h.check(afterZombie.state == .burnFailed, "Terminal state must reject late out-of-order progress frames")
    }
}
