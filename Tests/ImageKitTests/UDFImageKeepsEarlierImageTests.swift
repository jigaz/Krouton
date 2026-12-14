#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import ImageKit

/// USE-10: the UDF writer (Blu-ray, AVCHD, large-file data and DVD-Video images) builds beside
/// its output and moves the image into place once complete, so a stopped build keeps an image
/// saved earlier at that path, and a folder at that path is refused and left alone.
final class UDFImageKeepsEarlierImageTests: XCTestCase {
    private var base: URL!
    private var tree: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("UDFKeeps_\(UUID().uuidString)")
        tree = base.appendingPathComponent("tree")
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        try Data(repeating: 0x5A, count: 3 << 20).write(to: tree.appendingPathComponent("big.bin"))
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: base)
    }

    func testAStoppedBuildKeepsTheEarlierImage() throws {
        let output = base.appendingPathComponent("disc.iso")
        try Data("earlier image".utf8).write(to: output)
        XCTAssertThrowsError(try UDFImageWriter.build(folder: tree, output: output, label: "STOP", isCancelled: { true })) {
            XCTAssertTrue($0 is CancellationError, "got \($0)")
        }
        XCTAssertEqual(try Data(contentsOf: output), Data("earlier image".utf8))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: base.path).sorted(), ["disc.iso", "tree"])
    }

    func testAFinishedBuildReplacesTheEarlierImage() throws {
        let output = base.appendingPathComponent("disc.iso")
        try Data("earlier image".utf8).write(to: output)
        let built = try UDFImageWriter.build(folder: tree, output: output, label: "NEW", now: 1_795_000_000)
        let size = try XCTUnwrap(try output.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        XCTAssertEqual(UInt64(size), built.sectors * 2048)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: base.path).sorted(), ["disc.iso", "tree"])
    }

    func testAFolderAtTheOutputIsLeftAlone() throws {
        let output = base.appendingPathComponent("disc.iso", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: false)
        try Data("keep".utf8).write(to: output.appendingPathComponent("photo.jpg"))
        XCTAssertThrowsError(try UDFImageWriter.build(folder: tree, output: output, label: "FOLDER"))
        XCTAssertEqual(try Data(contentsOf: output.appendingPathComponent("photo.jpg")), Data("keep".utf8))
    }
}
