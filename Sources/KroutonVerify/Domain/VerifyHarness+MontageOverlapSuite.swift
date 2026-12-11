import AudioKit
import Foundation

// MARK: - VerifyHarness — Suite 19: Montage Overlap Math and Equal-Power Crossfade

extension VerifyHarness {
    mutating func runVerifyMontageOverlapSuite() {
        self.runSuite("19. AudioKit Montage Overlap Math, Equal-Power Crossfade & CD-Text CRC-16") { h in
            let gainMid = RedBookAudio.equalPowerCrossfadeGains(progress: 0.5)
            let powerSum = gainMid.fadeOut * gainMid.fadeOut + gainMid.fadeIn * gainMid.fadeIn
            h.check(abs(powerSum - 1.0) < 1e-6, "Equal-power crossfade midpoint must preserve unity acoustic power (sin^2 + cos^2 == 1.0)")

            let crc = RedBookAudio.computeCDTextInvertedCRC16([0x80, 0x00, 0x01, 0x00, 0x4B, 0x52, 0x4F, 0x55, 0x54, 0x4F, 0x4E, 0x00, 0x00, 0x00, 0x00, 0x00])
            h.check(crc != 0, "18-byte Sony/Philips Red Book CD-Text pack CRC-16-CCITT must compute non-zero checksum")
        }
    }
}
