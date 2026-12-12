#if canImport(XCTest)
import XCTest
#endif
import Foundation
import AudioKit

/// A saved project is input: whatever it holds, reading it can't crash, and values the editor
/// can't make are brought into range when it is read.
final class SavedProjectRangeTests: XCTestCase {
    private func json(_ value: some Encodable) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(value)) as? [String: Any])
    }

    private func decode<T: Decodable>(_ type: T.Type, from object: [String: Any]) throws -> T {
        try JSONDecoder().decode(type, from: JSONSerialization.data(withJSONObject: object))
    }

    /// Every field of a transition out of range in the file comes back within its range.
    func testOutOfRangeTransitionFieldsAreClamped() throws {
        var saved = try json(TrackTransitionSpec(overlapSeconds: 3, gainMatchOffsetDB: 2,
                                                 fadeOutQuarterTrim: 0.1))
        saved["overlapSeconds"] = 1e300
        saved["preGapSeconds"] = -5.0
        saved["curveTension"] = 9.0
        saved["spliceIndex01Ratio"] = -2.0
        saved["outgoingTrimDB"] = 40.0
        saved["incomingTrimDB"] = -99.0
        saved["fadeOutStartRatio"] = 3.0
        saved["fadeInEndRatio"] = -1.0
        saved["gainMatchOffsetDB"] = 60.0
        saved["subIndexRatios"] = [2.0, -1.0]
        saved["fadeOutMidTrim"] = 5.0

        let spec = try decode(TrackTransitionSpec.self, from: saved)
        XCTAssertEqual(spec.overlapSeconds, 30)
        XCTAssertEqual(spec.overlapRedBookFrames, 2250)
        XCTAssertEqual(spec.pregapSeconds, 0)
        XCTAssertEqual(spec.curveTension, 1)
        XCTAssertEqual(spec.index01Ratio, 0.15)
        XCTAssertEqual(spec.outgoingTrimDB, 6)
        XCTAssertEqual(spec.incomingTrimDB, -12)
        XCTAssertEqual(spec.fadeOutStartRatio, 0.45)
        XCTAssertEqual(spec.fadeInEndRatio, 0.55)
        XCTAssertEqual(spec.gainMatchOffsetDB, 6)
        XCTAssertEqual(spec.subIndexRatios, [0.05, 0.95])
        XCTAssertEqual(spec.fadeOutQuarterTrim, 0.45)
    }

    /// A transition in range reads back exactly as it was saved, and a missing field is refused.
    func testATransitionInRangeRoundTripsAndAMissingFieldIsRefused() throws {
        let spec = TrackTransitionSpec(overlapSeconds: 4.5, curveTension: -0.3, index01Ratio: 0.4,
                                       gainMatchOffsetDB: -1.5, subIndexRatios: [0.2, 0.7])
        XCTAssertEqual(try JSONDecoder().decode(TrackTransitionSpec.self, from: JSONEncoder().encode(spec)), spec)
        var saved = try json(spec)
        saved.removeValue(forKey: "overlapSeconds")
        XCTAssertThrowsError(try decode(TrackTransitionSpec.self, from: saved))
    }

    /// A project whose crossfade and track lengths are absurd opens and lays out without trapping.
    func testAProjectWithAHugeOverlapAndLengthsLaysOutWithoutTrapping() throws {
        var project = AudioProject()
        let added = project.append(["a.wav", "b.wav"].map { URL(fileURLWithPath: "/Music/\($0)") })
        for track in added {
            project.update(track.id) {
                $0.frameCount = 18_000
                $0.transitionToNext = TrackTransitionSpec(overlapSeconds: 5)
            }
        }
        var saved = try json(project)
        var tracks = try XCTUnwrap(saved["tracks"] as? [[String: Any]])
        var first = tracks[0]
        var transition = try XCTUnwrap(first["transitionToNext"] as? [String: Any])
        transition["overlapSeconds"] = 1e300
        transition["spliceIndex01Ratio"] = -2.0
        first["transitionToNext"] = transition
        tracks[0] = first
        saved["tracks"] = tracks

        let read = try decode(AudioProject.self, from: saved)
        let layout = try XCTUnwrap(read.layout().layout)
        XCTAssertEqual(layout[1].overlapWithPrevious, 2250)
        XCTAssertGreaterThanOrEqual(layout[1].index01, layout[1].audioStart)

        tracks[0]["frameCount"] = Int64.max
        tracks[1]["frameCount"] = Int64.max
        tracks[1]["probedFrameCount"] = -4
        saved["tracks"] = tracks
        let damaged = try decode(AudioProject.self, from: saved)
        XCTAssertNil(damaged.tracks[0].frameCount)
        XCTAssertNil(damaged.tracks[1].probedFrameCount)
        XCTAssertNil(damaged.layout().layout)
        _ = damaged.discPlan()
    }

    /// An ISRC that isn't well formed is dropped; a good one is kept.
    func testASavedISRCIsValidated() throws {
        var project = AudioProject()
        let added = project.append([URL(fileURLWithPath: "/Music/a.wav")])
        project.update(added[0].id) { _ = $0.setISRC("USRC17607839") }
        var saved = try json(project)
        XCTAssertEqual(try decode(AudioProject.self, from: saved).tracks[0].isrc, "USRC17607839")
        var tracks = try XCTUnwrap(saved["tracks"] as? [[String: Any]])
        tracks[0]["isrc"] = "not an isrc"
        saved["tracks"] = tracks
        XCTAssertEqual(try decode(AudioProject.self, from: saved).tracks[0].isrc, "")
    }

    /// A track as an older build saved it: the transition still carries the `gainMatchLUFS`
    /// flag (since replaced by `gainMatchOffsetDB`) and none of the optional trims, the match
    /// or the probed length. It reads, with the old flag ignored and the optional fields empty.
    func testATrackAsAnOlderBuildSavedItReads() throws {
        let saved = Data("""
        {
          "id": "6F1C2A8E-1B3D-4F5A-9C7E-2D4B6A8C0E1F",
          "source": "file:///Music/a.wav",
          "title": "Opening",
          "performer": "",
          "isrc": "USRC17607839",
          "frameCount": 13500,
          "userEdited": ["title"],
          "startsNewDisc": false,
          "transitionToNext": {
            "id": "0A2B4C6D-8E0F-4A1B-8C3D-5E7F9A1B3C5D",
            "overlapSeconds": 3,
            "preGapSeconds": 0,
            "fadeOutCurve": "Equal-Power (cos/sin)",
            "fadeInCurve": "S-Curve (Smooth Hermite)",
            "curveTension": 0.25,
            "spliceIndex01Ratio": 0.5,
            "outgoingTrimDB": 0,
            "incomingTrimDB": -1.5,
            "asymmetricUnlinked": false,
            "fadeOutStartRatio": 0,
            "fadeInEndRatio": 1,
            "spectralTransientTint": false,
            "gainMatchLUFS": true,
            "subIndexRatios": [0.25]
          }
        }
        """.utf8)

        let track = try JSONDecoder().decode(AudioTrack.self, from: saved)
        XCTAssertEqual(track.title, "Opening")
        XCTAssertEqual(track.isrc, "USRC17607839")
        XCTAssertEqual(track.frameCount, 13_500)
        XCTAssertNil(track.probedFrameCount)
        XCTAssertEqual(track.userEdited, [.title])
        let spec = track.transitionToNext
        XCTAssertEqual(spec.overlapSeconds, 3)
        XCTAssertEqual(spec.fadeInCurve, .sCurveHermite)
        XCTAssertEqual(spec.curveTension, 0.25)
        XCTAssertEqual(spec.index01Ratio, 0.5)
        XCTAssertEqual(spec.incomingTrimDB, -1.5)
        XCTAssertEqual(spec.subIndexRatios, [0.25])
        XCTAssertNil(spec.gainMatchOffsetDB)
        XCTAssertNil(spec.fadeOutQuarterTrim)
        XCTAssertNil(spec.fadeOutThreeQuarterTrim)
        XCTAssertNil(spec.fadeInQuarterTrim)
        XCTAssertNil(spec.fadeInThreeQuarterTrim)
    }
}
