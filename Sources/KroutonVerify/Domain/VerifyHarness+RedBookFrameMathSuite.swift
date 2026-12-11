import Foundation
import OpticalCore

// MARK: - VerifyHarness — Suite 10: Red Book Frame and PCM Byte Math

extension VerifyHarness {
    mutating func runVerifyRedBookFrameMathSuite() {
        self.runSuite("10. Red Book Audio CD Frame (75 fps) & PCM Byte (2352 B/frame) Math") { h in
            let cube = RedBookTrack(
                url: URL(fileURLWithPath: "/tmp/test.wav"),
                title: "Track 01",
                performer: "Krouton Trio",
                songWriter: "Greybeard",
                isrcCode: "USKRO2600001",
                durationSeconds: 10.0,
                pregapSeconds: 2.0,
                crossfadeSeconds: 0.0,
                transitionStyle: .standard2s
            )
            h.check(cube.totalRedBookFrames == 900, "Expected 900 Red Book frames for 10s + 2s pregap")
            h.check(cube.redBookByteSize == 900 * 2352, "Expected 2,116,800 Red Book bytes")
            h.check(cube.formattedDurationMMSSFF == "00:10:00", "Expected 00:10:00 MM:SS:FF formatting")
        }
    }
}
