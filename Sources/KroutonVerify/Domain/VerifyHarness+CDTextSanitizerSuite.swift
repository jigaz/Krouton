import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 9: CD-Text, ISRC and MCN Sanitizing

extension VerifyHarness {
    mutating func runVerifyCDTextSanitizerSuite() {
        self.runSuite("9. Red Book CD-Text, ISRC (ISO 3901) & MCN Sanitizer Constraints") { h in
            let sanitizedText = CDTextSanitizer.sanitize("Café   Krouton — Live!\n\t")
            h.check(!sanitizedText.isEmpty && sanitizedText.allSatisfy { $0.isASCII }, "CD-Text ASCII sanitization")

            let isrc = CDTextSanitizer.sanitizeISRC("us-kro-26-00001-extra")
            h.check(isrc == "USKRO2600001" && isrc.count == 12, "ISRC 12-char normalization")

            let mcn = CDTextSanitizer.sanitizeMCN("0123-4567-89012-abc")
            h.check(mcn == "0123456789012" && mcn.count == 13, "MCN 13-digit EAN-13 normalization")
            let defaultTrack = RedBookTrack(url: URL(fileURLWithPath: "/tmp/blank_isrc.wav"), title: "Unassigned")
            h.check(defaultTrack.isrcCode.isEmpty, "RedBookTrack must default isrcCode to empty string instead of a fabricated registrant code")
        }
    }
}
