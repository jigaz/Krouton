import Foundation
import XCTest
@testable import KroutonApp

/// Settings › Storage & Reset: which work folders count as left over, and the sizes it shows.
/// Everything is made in the temporary folder under names of its own and removed afterwards.
final class StorageAndResetTests: XCTestCase {
    private var made: [URL] = []

    override func tearDownWithError() throws {
        for url in made { try? FileManager.default.removeItem(at: url) }
        made = []
    }

    private func makeFolder(_ prefix: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(prefix)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        made.append(url)
        return url
    }

    private func setDate(_ date: Date, of url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    private func assertSameSecond(_ lhs: Date, _ rhs: Date, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(abs(lhs.timeIntervalSince(rhs)), 1, file: file, line: line)
    }

    // MARK: - Newest change

    func testNewestChangeLooksInsideSubfolders() throws {
        let top = try makeFolder("StorageAndResetTests")
        let sub = top.appendingPathComponent("VIDEO_TS", isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let file = sub.appendingPathComponent("VTS_01_1.VOB")
        try Data(count: 10).write(to: file)

        let old = Date().addingTimeInterval(-7200)
        let recent = Date().addingTimeInterval(-60)
        try setDate(recent, of: file)
        try setDate(old, of: sub)
        try setDate(old, of: top)

        assertSameSecond(StorageAndReset.newestChange(in: top), recent)
    }

    func testNewestChangeOfAnEmptyFolderIsItsOwnDate() throws {
        let top = try makeFolder("StorageAndResetTests")
        let old = Date().addingTimeInterval(-3600)
        try setDate(old, of: top)
        assertSameSecond(StorageAndReset.newestChange(in: top), old)
    }

    func testNewestChangeOfSomethingMissingIsTheDistantPast() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("StorageAndResetTests-gone-\(UUID().uuidString)")
        XCTAssertEqual(StorageAndReset.newestChange(in: missing), .distantPast)
    }

    // MARK: - Leftover work folders

    func testOnlyOldKroutonFoldersAreLeftovers() throws {
        let old = Date().addingTimeInterval(-3600)

        let abandoned = try makeFolder("KroutonUDF_Tests")
        let abandonedFile = abandoned.appendingPathComponent("image.udf")
        try Data(count: 10).write(to: abandonedFile)
        try setDate(old, of: abandonedFile)
        try setDate(old, of: abandoned)

        // An old top folder with a task still writing inside it.
        let working = try makeFolder("Krouton-AVCHD-Tests")
        let workingSub = working.appendingPathComponent("BDMV", isDirectory: true)
        try FileManager.default.createDirectory(at: workingSub, withIntermediateDirectories: true)
        try Data(count: 10).write(to: workingSub.appendingPathComponent("index.bdmv"))
        try setDate(old, of: workingSub)
        try setDate(old, of: working)

        let fresh = try makeFolder("KroutonUDF_Tests")

        let notOurs = try makeFolder("SomeoneElse_Tests")
        try setDate(old, of: notOurs)

        let names = Set(StorageAndReset.leftoverWorkFolders(olderThan: 600).map(\.lastPathComponent))
        XCTAssertTrue(names.contains(abandoned.lastPathComponent))
        XCTAssertFalse(names.contains(working.lastPathComponent))
        XCTAssertFalse(names.contains(fresh.lastPathComponent))
        XCTAssertFalse(names.contains(notOurs.lastPathComponent))
    }

    func testAgeDecidesWhenAFolderIsLeftOver() throws {
        let folder = try makeFolder("KroutonUDF_Tests")
        try setDate(Date().addingTimeInterval(-120), of: folder)
        XCTAssertTrue(StorageAndReset.leftoverWorkFolders(olderThan: 60).contains { $0.lastPathComponent == folder.lastPathComponent })
        XCTAssertFalse(StorageAndReset.leftoverWorkFolders(olderThan: 600).contains { $0.lastPathComponent == folder.lastPathComponent })
    }

    // MARK: - Measuring

    func testBytesAddsUpAFolderAndHonorsTheFilter() throws {
        let folder = try makeFolder("StorageAndResetTests")
        try Data(count: 10_000).write(to: folder.appendingPathComponent("a.iso"))
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data(count: 20_000).write(to: folder.appendingPathComponent("sub/b.iso"))
        try Data(count: 5_000).write(to: folder.appendingPathComponent("list.json"))

        XCTAssertGreaterThanOrEqual(StorageAndReset.bytes(at: folder), 35_000)
        let isosOnly = StorageAndReset.bytes(at: folder) { $0.hasSuffix(".iso") }
        XCTAssertGreaterThanOrEqual(isosOnly, 30_000)
        XCTAssertLessThan(isosOnly, StorageAndReset.bytes(at: folder))
        XCTAssertEqual(StorageAndReset.bytes(at: folder.appendingPathComponent("list.json")) { _ in false }, 0)
        XCTAssertEqual(StorageAndReset.bytes(at: folder.appendingPathComponent("missing")), 0)
    }

    // MARK: - What a reset goes back to

    func testDefaultNotificationsCoverEveryEventOnce() {
        let rows = StateStore.defaultNotificationMatrix
        XCTAssertEqual(rows.map(\.id), ["start", "done", "err", "swap", "depot"])
        XCTAssertTrue(rows.allSatisfy(\.bannerEnabled))
        // Every default sound is one of Krouton's own voices.
        let voiceIDs = Set(NotificationSound.voices.map(\.id))
        XCTAssertTrue(rows.allSatisfy { voiceIDs.contains($0.sound.source) })
    }

    func testDefaultQueueIsOneDiscBurner() {
        let queue = StateStore.defaultDestinationQueue
        XCTAssertEqual(queue.count, 1)
        XCTAssertEqual(queue.first?.kind, .physicalBurner)
        XCTAssertEqual(queue.first?.verifyAfterBurn, true)
        XCTAssertEqual(queue.first?.simulationMode, false)
    }
}
