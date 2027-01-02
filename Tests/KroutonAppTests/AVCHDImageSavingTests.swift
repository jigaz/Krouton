import Foundation
import XCTest
@testable import KroutonApp

/// Saving an AVCHD image: whatever has its name already is kept, and an image that doesn't fit
/// the disc leaves no file.
final class AVCHDImageSavingTests: XCTestCase {
    private var base = URL(fileURLWithPath: "/")
    private var disc: URL { base.appendingPathComponent("disc") }
    private var movies: URL { base.appendingPathComponent("Movies/Krouton") }

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("avchd-save-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: disc.appendingPathComponent("BDMV"), withIntermediateDirectories: true)
        try Data(repeating: 7, count: 5_000).write(to: disc.appendingPathComponent("BDMV/index.bdmv"))
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: base)
    }

    private func save(capacity: Int64 = 4_700_000_000, isCancelled: () -> Bool = { false }) throws -> URL? {
        try AVCHDController.saveImage(of: disc, label: "HD Video", in: movies, capacity: capacity, isCancelled: isCancelled)
    }

    /// Everything in the output folder, hidden staging folders included.
    private func saved() throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: movies.path).sorted()
    }

    private func putEarlierImage() throws {
        try FileManager.default.createDirectory(at: movies, withIntermediateDirectories: true)
        try Data("earlier".utf8).write(to: movies.appendingPathComponent("HD Video.iso"))
    }

    private func earlierImage() throws -> String {
        try String(contentsOf: movies.appendingPathComponent("HD Video.iso"), encoding: .utf8)
    }

    func testAFreeNameIsUsedAsItIs() throws {
        XCTAssertEqual(try save()?.lastPathComponent, "HD Video.iso")
        XCTAssertEqual(try saved(), ["HD Video.iso"])
    }

    func testAnEarlierImageIsKeptAndTheNewOneGetsANumber() throws {
        try putEarlierImage()
        XCTAssertEqual(try save()?.lastPathComponent, "HD Video 2.iso")
        XCTAssertEqual(try save()?.lastPathComponent, "HD Video 3.iso")
        XCTAssertEqual(try earlierImage(), "earlier")
        XCTAssertEqual(try saved(), ["HD Video 2.iso", "HD Video 3.iso", "HD Video.iso"])
    }

    func testAnImageThatDoesNotFitLeavesTheEarlierOneAndNoFile() throws {
        try putEarlierImage()
        XCTAssertNil(try save(capacity: 2_048))
        XCTAssertEqual(try earlierImage(), "earlier")
        XCTAssertEqual(try saved(), ["HD Video.iso"])
    }

    func testStoppingLeavesTheEarlierImageAndNoFile() throws {
        try putEarlierImage()
        XCTAssertThrowsError(try save(isCancelled: { true })) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertEqual(try earlierImage(), "earlier")
        XCTAssertEqual(try saved(), ["HD Video.iso"])
    }

    func testAFolderOfThatNameIsLeftAlone() throws {
        let folder = movies.appendingPathComponent("HD Video.iso")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertEqual(try save()?.lastPathComponent, "HD Video 2.iso")
        XCTAssertEqual(try saved(), ["HD Video 2.iso", "HD Video.iso"])
    }

    func testSlashesAndColonsInTheTitleAreReplaced() {
        XCTAssertEqual(AVCHDController.fileName(for: "AC/DC: Live"), "AC-DC- Live.iso")
    }
}
