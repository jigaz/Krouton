import Foundation
import SwiftUI
import XCTest
@testable import KroutonApp

/// A notification's sound: how it is saved, and the cue each drive gets.
final class NotificationSoundTests: XCTestCase {
    private func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
        try JSONDecoder().decode(type, from: Data(json.utf8))
    }

    // MARK: - Saved sounds

    func testSoundRoundTripsThroughJSON() throws {
        let sound = NotificationSound(source: "tray-lock", pitch: 5, reversed: true, lofiBits: 6, metallicHz: 40)
        let data = try JSONEncoder().encode(sound)
        XCTAssertEqual(try JSONDecoder().decode(NotificationSound.self, from: data), sound)
    }

    func testSoundWithoutASourceIsRefused() {
        XCTAssertThrowsError(try decode(NotificationSound.self, #"{"pitch":2}"#))
    }

    func testSoundWithoutEveryEffectIsRefused() {
        // There is one saved shape: every field is written, so one missing means another format.
        XCTAssertThrowsError(try decode(NotificationSound.self, #"{"source":"toaster-ding"}"#))
    }

    func testSavedNotificationRowsRoundTrip() throws {
        let rows = [NotificationEventSetting.Saved(id: "done", bannerEnabled: false, soundEnabled: true,
                                                   sound: NotificationSound(source: "servo-thud", pitch: 2))]
        let read = try JSONDecoder().decode([NotificationEventSetting.Saved].self, from: JSONEncoder().encode(rows))
        XCTAssertEqual(read.map(\.id), ["done"])
        XCTAssertFalse(read[0].bannerEnabled)
        XCTAssertEqual(read[0].sound, NotificationSound(source: "servo-thud", pitch: 2))
    }

    // MARK: - Names

    func testNames() {
        XCTAssertEqual(NotificationSound(source: "system:Submarine").name, "Submarine")
        XCTAssertEqual(NotificationSound(source: "toaster-ding").name, "Toaster Ding")
        XCTAssertEqual(NotificationSound(source: "from-a-later-version").name, "from-a-later-version")
        XCTAssertFalse(NotificationSound(source: "system-alert").canBeShaped)
        XCTAssertTrue(NotificationSound(source: "spindle").canBeShaped)
    }

    // MARK: - Cues

    func testCueComesFromTheVoiceOrTheSystemSound() {
        XCTAssertEqual(NotificationSound(source: "system:Hero").cue().source, .osSound("Hero"))
        XCTAssertEqual(NotificationSound(source: "toaster-ding").cue(), SoundCue.success)
        XCTAssertEqual(NotificationSound(source: "spindle").cue(), SoundCue.fastPurr)
        // A voice this version doesn't have plays the success chord rather than nothing.
        XCTAssertEqual(NotificationSound(source: "from-a-later-version").cue().source, SoundCue.success.source)
    }

    func testEffectsShapeTheCue() {
        let plain = SoundCue.trayLock
        let cue = NotificationSound(source: "tray-lock", pitch: 12, reversed: true, lofiBits: 4, metallicHz: 30).cue()
        XCTAssertEqual(cue.dsp.rate, plain.dsp.rate * 2, accuracy: 1e-9)
        XCTAssertEqual(cue.dsp.reversed, !plain.dsp.reversed)
        XCTAssertEqual(cue.dsp.crushBits, 4)
        XCTAssertEqual(cue.dsp.ringModHz, 30)
        XCTAssertEqual(cue.dsp.gain, plain.dsp.gain)
    }

    func testEachDriveGetsItsOwnInterval() {
        // Unison, a fifth, a third, an octave or a fourth below, from a hash of the name.
        XCTAssertEqual(NotificationSound.driveInterval("Drive A"), 0)
        XCTAssertEqual(NotificationSound.driveInterval("Drive B"), 4)
        XCTAssertEqual(NotificationSound.driveInterval("Drive C"), 12)
        XCTAssertEqual(NotificationSound.driveInterval("Drive E"), -5)
        XCTAssertEqual(NotificationSound.driveInterval("Drive F"), 7)

        let ding = NotificationSound(source: "toaster-ding")
        XCTAssertEqual(ding.cue(forDrive: "Drive A").dsp.rate, 1, accuracy: 1e-9)
        XCTAssertEqual(ding.cue(forDrive: "Drive B").dsp.rate, pow(2, 4.0 / 12), accuracy: 1e-9)
        XCTAssertEqual(ding.cue(forDrive: "Drive C").dsp.rate, 2, accuracy: 1e-9)
        XCTAssertEqual(ding.cue(forDrive: "Drive E").dsp.rate, pow(2, -5.0 / 12), accuracy: 1e-9)
        XCTAssertEqual(ding.cue(forDrive: nil), ding.cue())
    }

    func testTheSameDriveAlwaysSoundsTheSame() {
        let allowed: Set<Double> = [0, 7, 4, 12, -5]
        for index in 0..<50 {
            let name = "PIONEER BDR-XD08 #\(index)"
            XCTAssertEqual(NotificationSound.driveInterval(name), NotificationSound.driveInterval(name))
            XCTAssertTrue(allowed.contains(NotificationSound.driveInterval(name)))
        }
    }

    func testPitchAndDriveIntervalAddUpButStayInRange() {
        // The spindle trill is already 2.2x; an octave up and an octave for Drive C is past the 8x limit.
        let cue = NotificationSound(source: "spindle", pitch: 12).cue(forDrive: "Drive C")
        XCTAssertEqual(cue.dsp.rate, 8, accuracy: 1e-9)
    }
}

// MARK: - Trackpad Haptics

@MainActor
final class HapticPulseTests: XCTestCase {
    func testEachSoundAsksForItsHapticAgainEvenWhenTheSame() {
        let pulse = HapticPulse.shared
        pulse.isEnabled = true
        let before = pulse.event.count
        pulse.fire(.impact)
        pulse.fire(.impact)
        XCTAssertEqual(pulse.event.count, before + 2)
        XCTAssertEqual(pulse.event.role, .impact)
    }

    func testOffMeansNoHaptic() {
        let pulse = HapticPulse.shared
        pulse.isEnabled = false
        defer { pulse.isEnabled = true }
        let before = pulse.event
        pulse.fire(.success)
        XCTAssertEqual(pulse.event, before)
    }

    func testFinishedAndFailedBurnsTapFirmerThanNotices() {
        XCTAssertEqual(HapticPulse.feedback(for: .impact), .alignment)
        XCTAssertEqual(HapticPulse.feedback(for: .success), .levelChange)
        XCTAssertEqual(HapticPulse.feedback(for: .warning), .levelChange)
    }
}
