import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 8: Container Stream Probing

extension VerifyHarness {
    mutating func runVerifyMediaProbeSuite() {
        self.runSuite("8. Container Stream Probing") { h in
            let mkvProbe = MediaProbe.probeFile(URL(fileURLWithPath: "/tmp/concert.mkv"))
            h.check(mkvProbe.fileExtension == "MKV" && mkvProbe.shortHardwareBadge.hasPrefix("Matroska") && !mkvProbe.isHardwareAccelerated,
                    "MKV probe names the container from the extension and claims no decoder")

            let flacProbe = MediaProbe.probeFile(URL(fileURLWithPath: "/tmp/master.flac"))
            h.check(flacProbe.accelerationTier == .accelerateSIMD, "FLAC Accelerate SIMD tier")
        }
    }
}
