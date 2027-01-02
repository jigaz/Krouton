#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// A new file takes a name nothing has: "Backup.iso", else "Backup 2.iso", "Backup 3.iso"…
final class FreeFileNameTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("FreeFileName_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testTheNumberGoesBeforeTheExtension() {
        XCTAssertEqual(FreeFileName.numbered("~/Desktop/Backup.iso", 1), "~/Desktop/Backup.iso")
        XCTAssertEqual(FreeFileName.numbered("~/Desktop/Backup.iso", 2), "~/Desktop/Backup 2.iso")
        XCTAssertEqual(FreeFileName.numbered("/tmp/Backup", 3), "/tmp/Backup 3")
        XCTAssertEqual(FreeFileName.numbered("Backup.iso", 2), "Backup 2.iso")
    }

    func testTheNameIsKeptWhenNothingHasIt() {
        let wanted = folder.appendingPathComponent("Backup.iso").path
        XCTAssertEqual(FreeFileName.first(for: wanted), wanted)
    }

    func testTakenNamesAreSkipped() throws {
        let wanted = folder.appendingPathComponent("Backup.iso")
        try Data("one".utf8).write(to: wanted)
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("Backup 2.iso"),
                                                withIntermediateDirectories: false)
        XCTAssertEqual(FreeFileName.first(for: wanted.path), folder.appendingPathComponent("Backup 3.iso").path)
    }

    /// A link whose target is away (an unplugged disk) still has the name.
    func testALinkToNothingHasItsName() throws {
        let link = folder.appendingPathComponent("Backup.iso")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "/nowhere/Backup.iso")
        XCTAssertTrue(FreeFileName.isTaken(link.path))
        XCTAssertEqual(FreeFileName.first(for: link.path), folder.appendingPathComponent("Backup 2.iso").path)
    }

    func testEveryFileOfANameHasToBeFree() {
        let taken: Set<String> = ["/a/Album.bin", "/a/Album 2.cue"]
        let name = FreeFileName.first(for: "/a/Album.cue") { path in
            taken.contains(path) || taken.contains((path as NSString).deletingPathExtension + ".bin")
        }
        XCTAssertEqual(name, "/a/Album 3.cue")
    }
    func testTheNumberInAName() {
        XCTAssertEqual(FreeFileName.number(of: "MOVIE.iso", in: "MOVIE.iso"), 1)
        XCTAssertEqual(FreeFileName.number(of: "MOVIE 12.iso", in: "MOVIE.iso"), 12)
        XCTAssertEqual(FreeFileName.number(of: "Movie.iso", in: "movie.ISO"), 1)
        XCTAssertEqual(FreeFileName.number(of: "Movie 2.iso", in: "movie.iso"), 2)
        for other in ["MOVIE 1.iso", "MOVIE 02.iso", "MOVIE 2.dmg", "MOVIE 2 copy.iso", "MOVIE2.iso", "M", "OTHER 2.iso"] {
            XCTAssertNil(FreeFileName.number(of: other, in: "MOVIE.iso"), other)
        }
    }
}
