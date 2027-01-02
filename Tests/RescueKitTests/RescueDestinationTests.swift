#if canImport(XCTest)
import Foundation
import OpticalCore
import RescueKit
import XCTest

/// Where a disc copy goes: an unfinished image is carried on only for the disc it came from, and
/// any other copy gets a name of its own. Nothing already saved is written over.
final class RescueDestinationTests: XCTestCase {
    /// A disc whose every sector holds `label`, except the blank ones. Sectors in `unreadable`
    /// fail, and `failing` makes the drive itself fail.
    private struct Disc: SectorSource {
        var label: UInt8
        var sectors: Int64 = 1_000
        var blank: Range<Int64> = 0..<16
        var unreadable: Range<Int64> = 0..<0
        var failing = false

        func sectorCount() async throws(SectorReadError) -> Int64 { sectors }

        func read(lba: Int64, count: Int) async throws(SectorReadError) -> [UInt8] {
            if failing { throw .driveFailed("The drive went away") }
            let range = lba..<(lba + Int64(count))
            if range.overlaps(unreadable) { throw .unreadable("Scratched") }
            return range.flatMap { [UInt8](repeating: blank.contains($0) ? 0 : label, count: DataSector.size) }
        }
    }

    private static let size = Int64(DataSector.size)
    private var folder: URL!
    private var image: URL { folder.appendingPathComponent("DVD_VIDEO.iso") }
    private var second: URL { folder.appendingPathComponent("DVD_VIDEO 2.iso") }

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("RescueDestination_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Saves what a copy of `disc` leaves when it stops after `copied` sectors.
    private func save(_ disc: Disc, copied: Int64, at url: URL) async throws {
        var map = RescueMap(totalBytes: disc.sectors * Self.size)
        let sink = try ImageFileSink(url: url, totalBytes: map.totalBytes, keepingExistingData: false)
        if copied > 0 {
            try sink.write(try await disc.read(lba: 0, count: Int(copied)), atByte: 0)
            map.mark(0..<(copied * Self.size), as: .finished)
        }
        try sink.close()
        try map.mapfile().write(to: url.appendingPathExtension("map"), atomically: true, encoding: .utf8)
    }

    private func choose(for disc: Disc) async throws -> RescueDestination {
        try await RescueDestination.choose(named: image, source: disc, totalBytes: disc.sectors * Self.size)
    }

    // MARK: - New Copies

    func testAFreeNameIsKept() async throws {
        let choice = try await choose(for: Disc(label: 1))
        XCTAssertEqual(choice.imageURL.path, image.path)
        XCTAssertEqual(choice.mapURL.path, image.path + ".map")
        XCTAssertNil(choice.resuming)
    }

    /// UX-02: disc B with disc A's label, and another size, used to empty A's finished image.
    func testAnotherDiscOfAnotherSizeGetsItsOwnName() async throws {
        try await save(Disc(label: 1), copied: 1_000, at: image)
        let choice = try await choose(for: Disc(label: 2, sectors: 900))
        XCTAssertEqual(choice.imageURL.path, second.path)
        XCTAssertNil(choice.resuming)
    }

    /// The same, with the same size: A's map used to be carried on with B's sectors.
    func testAnotherDiscOfTheSameSizeGetsItsOwnName() async throws {
        try await save(Disc(label: 1), copied: 600, at: image)
        let choice = try await choose(for: Disc(label: 2))
        XCTAssertEqual(choice.imageURL.path, second.path)
        XCTAssertNil(choice.resuming)
    }

    /// Two discs that start alike and differ further in.
    func testADiscThatDiffersOnlyFurtherInIsAnotherDisc() async throws {
        struct Edited: SectorSource {
            let base: Disc
            func sectorCount() async throws(SectorReadError) -> Int64 { base.sectors }
            func read(lba: Int64, count: Int) async throws(SectorReadError) -> [UInt8] {
                var disc = base
                if lba >= 400 { disc.label = 9 }
                return try await disc.read(lba: lba, count: count)
            }
        }
        try await save(Disc(label: 1), copied: 900, at: image)
        let choice = try await RescueDestination.choose(named: image, source: Edited(base: Disc(label: 1)),
                                                        totalBytes: 1_000 * Self.size)
        XCTAssertEqual(choice.imageURL.path, second.path)
    }

    func testAFinishedImageIsNeverReused() async throws {
        try await save(Disc(label: 1), copied: 1_000, at: image)
        let choice = try await choose(for: Disc(label: 1))
        XCTAssertEqual(choice.imageURL.path, second.path)
        XCTAssertNil(choice.resuming)
    }

    func testAnImageOrAMapAloneKeepsItsName() async throws {
        try Data("mine".utf8).write(to: image)
        try Data("# notes".utf8).write(to: second.appendingPathExtension("map"))
        let choice = try await choose(for: Disc(label: 1))
        XCTAssertEqual(choice.imageURL.lastPathComponent, "DVD_VIDEO 3.iso")
        XCTAssertEqual(try Data(contentsOf: image), Data("mine".utf8))
    }

    // MARK: - Carrying On

    func testTheSameDiscCarriesOn() async throws {
        try await save(Disc(label: 1), copied: 600, at: image)
        let choice = try await choose(for: Disc(label: 1))
        XCTAssertEqual(choice.imageURL.path, image.path)
        XCTAssertEqual(choice.resuming?.bytes(.finished), 600 * Self.size)
    }

    /// The disc's own unfinished copy is found under its numbered name.
    func testADiscFindsItsOwnNumberedCopy() async throws {
        try await save(Disc(label: 1), copied: 600, at: image)
        try await save(Disc(label: 2), copied: 300, at: second)
        let choice = try await choose(for: Disc(label: 2))
        XCTAssertEqual(choice.imageURL.path, second.path)
        XCTAssertEqual(choice.resuming?.bytes(.finished), 300 * Self.size)
    }

    /// Sectors that stopped reading since the first try don't make it another disc.
    func testADamagedDiscStillCarriesOn() async throws {
        try await save(Disc(label: 1), copied: 600, at: image)
        let choice = try await choose(for: Disc(label: 1, unreadable: 0..<320))
        XCTAssertEqual(choice.imageURL.path, image.path)
        XCTAssertNotNil(choice.resuming)
    }

    func testADiscThatCantBeCheckedGetsItsOwnName() async throws {
        try await save(Disc(label: 1), copied: 600, at: image)
        let choice = try await choose(for: Disc(label: 1, unreadable: 0..<1_000))
        XCTAssertEqual(choice.imageURL.path, second.path)
    }

    /// Blank sectors are the same on every disc, so they prove nothing.
    func testMatchingBlankSectorsDontMakeItTheSameDisc() async throws {
        try await save(Disc(label: 1, blank: 0..<1_000), copied: 600, at: image)
        let choice = try await choose(for: Disc(label: 2, blank: 0..<700))
        XCTAssertEqual(choice.imageURL.path, second.path)
    }

    /// A copy that stopped before its first sector left nothing to lose: its name is used again.
    func testACopyThatNeverStartedIsCarriedOn() async throws {
        try await save(Disc(label: 1), copied: 0, at: image)
        let choice = try await choose(for: Disc(label: 2))
        XCTAssertEqual(choice.imageURL.path, image.path)
        XCTAssertNotNil(choice.resuming)
    }

    func testAnEmptyMapBesideAFullImageIsLeftAlone() async throws {
        try await save(Disc(label: 1), copied: 1_000, at: image)
        try RescueMap(totalBytes: 1_000 * Self.size).mapfile()
            .write(to: image.appendingPathExtension("map"), atomically: true, encoding: .utf8)
        let choice = try await choose(for: Disc(label: 1))
        XCTAssertEqual(choice.imageURL.path, second.path)
    }

    func testAFailingDriveIsReported() async throws {
        try await save(Disc(label: 1), copied: 600, at: image)
        do {
            _ = try await choose(for: Disc(label: 1, failing: true))
            XCTFail("A drive that fails must end the copy")
        } catch let error as SectorReadError {
            XCTAssertEqual(error, .driveFailed("The drive went away"))
        }
    }

    // MARK: - The Whole Copy

    /// Copies A, then B under the same name: both images end up whole.
    func testTwoDiscsWithOneLabelGiveTwoImages() async throws {
        for disc in [Disc(label: 1), Disc(label: 2), Disc(label: 3, sectors: 500)] {
            let choice = try await choose(for: disc)
            let sink = try ImageFileSink(url: choice.imageURL, totalBytes: disc.sectors * Self.size,
                                         keepingExistingData: choice.resuming != nil)
            let map = try await DiscRescuer(source: disc, sink: sink).run(resuming: choice.resuming)
            try sink.close()
            try map.mapfile().write(to: choice.mapURL, atomically: true, encoding: .utf8)
        }
        for (name, label, sectors) in [("DVD_VIDEO", 1, 1_000), ("DVD_VIDEO 2", 2, 1_000), ("DVD_VIDEO 3", 3, 500)] {
            let bytes = try Data(contentsOf: folder.appendingPathComponent("\(name).iso"))
            XCTAssertEqual(bytes.count, sectors * DataSector.size, name)
            XCTAssertTrue(bytes.dropFirst(16 * DataSector.size).allSatisfy { $0 == UInt8(label) }, name)
        }
    }
    // MARK: - Numbered and Partial Images

    func testANumberedCopyCarriesOnAfterTheFirstNameIsFree() async throws {
        let disc = Disc(label: 2)
        try await save(disc, copied: 600, at: second)
        let choice = try await choose(for: disc)
        XCTAssertEqual(choice.imageURL.path, second.path)
        XCTAssertNotNil(choice.resuming)
        XCTAssertEqual(RescueDestination.unfinishedCopies(named: image).map(\.path), [second.path])
    }

    func testACopyWithSomethingInItComesBeforeABlankOne() async throws {
        let disc = Disc(label: 2)
        try await save(disc, copied: 0, at: image)
        try await save(disc, copied: 600, at: second)
        let choice = try await choose(for: disc)
        XCTAssertEqual(choice.imageURL.path, second.path)
    }

    func testAnImageThatEndsWhereDdrescueStoppedCarriesOn() async throws {
        let disc = Disc(label: 1)
        try await save(disc, copied: 600, at: image)
        let handle = try FileHandle(forWritingTo: image)
        try handle.truncate(atOffset: UInt64(600 * Self.size))
        try handle.close()
        let whole = try await choose(for: disc)
        XCTAssertNotNil(whole.resuming)
        XCTAssertEqual(whole.imageURL.path, image.path)

        // Shorter than the map says: some of what is listed as copied is gone.
        let cut = try FileHandle(forWritingTo: image)
        try cut.truncate(atOffset: UInt64(500 * Self.size))
        try cut.close()
        let short = try await choose(for: disc)
        XCTAssertNil(short.resuming)
        XCTAssertEqual(short.imageURL.path, second.path)
    }

    func testASectorCopiedInPartIsNotCompared() async throws {
        let disc = Disc(label: 1, blank: 0..<0)
        try await save(disc, copied: 600, at: image)
        // ddrescue counts 512-byte sectors: the first quarter of sector 0 wasn't read.
        let handle = try FileHandle(forWritingTo: image)
        try handle.write(contentsOf: Data(count: 512))
        try handle.close()
        var map = RescueMap(totalBytes: disc.sectors * Self.size)
        map.mark(512..<(600 * Self.size), as: .finished)
        try map.mapfile().write(to: image.appendingPathExtension("map"), atomically: true, encoding: .utf8)
        let choice = try await choose(for: disc)
        XCTAssertEqual(choice.imageURL.path, image.path)
        XCTAssertNotNil(choice.resuming)
    }
    func testSectorsCopiedInPartAreReadAgain() async throws {
        let disc = Disc(label: 7, blank: 0..<0)
        for status in RescueMap.Status.allCases where status != .finished {
            let url = folder.appendingPathComponent("Part \(status).iso")
            try await save(disc, copied: disc.sectors, at: url)
            let hole = (600 * Self.size + 512)..<(600 * Self.size + 1_024)
            var map = RescueMap(totalBytes: disc.sectors * Self.size)
            map.mark(0..<map.totalBytes, as: .finished)
            map.mark(hole, as: status)
            let sink = try ImageFileSink(url: url, totalBytes: map.totalBytes)
            try sink.write([UInt8](repeating: 0, count: 512), atByte: hole.lowerBound)
            let result = try await DiscRescuer(source: disc, sink: sink).run(resuming: map)
            try sink.close()
            XCTAssertEqual(result.bytes(.finished), map.totalBytes)
            XCTAssertTrue(try Data(contentsOf: url).allSatisfy { $0 == 7 }, "\(status)")
        }
    }
}
#endif
