#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import ImageKit

/// The Inspector's .dmg ⇄ .iso Convert (`convertDiskImageWithHdiutil`): a folder at the output
/// path is refused before hdiutil runs and left alone, and nothing is left beside it.
final class ImageConvertLeavesFoldersAloneTests: XCTestCase {
    func testAFolderAtTheOutputIsLeftAlone() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("ConvertFolders_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        let source = base.appendingPathComponent("Game.dmg")
        try Data(repeating: 0, count: 4096).write(to: source)
        let taken = base.appendingPathComponent("Game.iso", isDirectory: true)
        try FileManager.default.createDirectory(at: taken, withIntermediateDirectories: false)
        try Data("keep".utf8).write(to: taken.appendingPathComponent("photo.jpg"))

        XCTAssertThrowsError(try DiscImageInspector.convertDiskImageWithHdiutil(sourceURL: source, outputURL: taken))
        XCTAssertEqual(try Data(contentsOf: taken.appendingPathComponent("photo.jpg")), Data("keep".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: base.path).sorted(), ["Game.dmg", "Game.iso"])
    }
}
