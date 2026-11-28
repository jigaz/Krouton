#if canImport(XCTest)
import XCTest
#endif
import Foundation
import AudioKit

final class AudioProjectPersistenceTests: XCTestCase {
    private func sampleProject() -> AudioProject {
        var project = AudioProject(albumTitle: "Night Drive", writeCDText: false)
        project.targetDiscMedium = .cd74Min650MB
        _ = project.append(["one.flac", "two.flac", "three.flac"].map { URL(fileURLWithPath: "/Music/\($0)") })
        return project
    }

    /// An album saved in sessions and projects reads back as it was.
    func testAnAlbumRoundTripsThroughJSON() throws {
        let project = sampleProject()
        let read = try JSONDecoder().decode(AudioProject.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(read, project)
        XCTAssertEqual(read.tracks.map(\.source.lastPathComponent), ["one.flac", "two.flac", "three.flac"])
    }

    /// There is one format: a saved album that lacks a field is refused, not patched.
    func testAnAlbumMissingAFieldIsRefused() throws {
        var saved = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(sampleProject())) as? [String: Any])
        saved.removeValue(forKey: "targetDiscMedium")
        XCTAssertThrowsError(try JSONDecoder().decode(AudioProject.self, from: JSONSerialization.data(withJSONObject: saved)))
    }
}
