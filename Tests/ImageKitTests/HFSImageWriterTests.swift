#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import ImageKit

final class HFSImageWriterTests: XCTestCase {
    /// 600 files with 31-character names fill three to a catalog leaf, and the index nodes above
    /// them took the tree past the old `records / 3 + 16` node estimate, so the build failed
    /// with "too many files and folders" on an ordinary CD.
    func testSixHundredLongNamesFitTheCatalog() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("HFSWriter_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let tree = base.appendingPathComponent("tree")
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        for i in 0..<600 {
            let name = "Photograph from the trip " + String(100_000 + i)
            XCTAssertEqual(name.count, 31)
            try Data([UInt8(i & 0xFF)]).write(to: tree.appendingPathComponent(name))
        }
        let built = try HFSImageWriter.build(folder: tree, output: base.appendingPathComponent("disc.cdr"), label: "Trip",
                                                     now: Date(timeIntervalSince1970: 1_795_000_000),
                                                     timeZone: TimeZone(identifier: "UTC")!)
        XCTAssertEqual(built.files, 600)
    }

    func testNodesNeededIsTheLeastNodeCountBuildAccepts() throws {
        let name = [UInt8](repeating: UInt8(ascii: "a"), count: 31)
        let records = (0..<600).map { _ in HFSBTree.Record(parent: 2, name: name, data: [UInt8](repeating: 0, count: 102)) }
        let needed = HFSBTree.nodesNeeded(records: records)
        XCTAssertGreaterThan(needed, 600 / 3 + 16)
        let tree = try HFSBTree.build(records: records, maxKeyLength: 37, nodeCount: needed)
        XCTAssertEqual(tree.count, needed * HFSBTree.nodeSize)
        var rejected = false
        do { _ = try HFSBTree.build(records: records, maxKeyLength: 37, nodeCount: needed - 1) } catch { rejected = true }
        XCTAssertTrue(rejected)
    }

    /// A file above 33,553,920 bytes used to trap in `UInt16(dataPhysical / 512)` during the
    /// catalog node-count draft before the block size was scaled up (IMG-01).
    func testFortyMegabyteFileBuildsWithoutTrapping() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("HFSWriter40M_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let tree = base.appendingPathComponent("tree")
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        let bigFile = tree.appendingPathComponent("BigInstaller.bin")
        let totalSize: UInt64 = 40 * 1024 * 1024
        FileManager.default.createFile(atPath: bigFile.path, contents: nil)
        let handle = try FileHandle(forWritingTo: bigFile)
        try handle.truncate(atOffset: totalSize)
        try handle.seek(toOffset: 0)
        try handle.write(contentsOf: Data("KROUTON-START-40M".utf8))
        try handle.seek(toOffset: 20 * 1024 * 1024)
        try handle.write(contentsOf: Data("KROUTON-MIDDLE-40M".utf8))
        try handle.seek(toOffset: totalSize - 16)
        try handle.write(contentsOf: Data("KROUTON-END--40M".utf8))
        try handle.close()

        let output = base.appendingPathComponent("big.cdr")
        let built = try HFSImageWriter.build(
            folder: tree,
            output: output,
            label: "BigDisc",
            now: Date(timeIntervalSince1970: 1_795_000_000),
            timeZone: TimeZone(identifier: "UTC")!
        )
        XCTAssertEqual(built.files, 1)
        XCTAssertGreaterThan(built.bytes, totalSize)

        let scriptURL = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Scripts/check-hfs-image.py")
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        proc.arguments = [scriptURL.path, "--compare-folder", tree.path, output.path]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        try proc.run()
        proc.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
        XCTAssertEqual(proc.terminationStatus, 0, "Independent HFS reader failed: \(out)")
    }

    /// A 5 GB sparse file exceeds Classic HFS's 2 GB volume limit and must throw `HFSError.tooLarge`
    /// rather than trapping when converting sizes to 16-bit or 32-bit integers (IMG-01).
    func testFiveGigabyteFileThrowsTooLargeInsteadOfTrapping() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("HFSWriter5G_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: base) }
        let tree = base.appendingPathComponent("tree")
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        let hugeFile = tree.appendingPathComponent("TooBig.bin")
        FileManager.default.createFile(atPath: hugeFile.path, contents: nil)
        let handle = try FileHandle(forWritingTo: hugeFile)
        try handle.truncate(atOffset: 5 * 1024 * 1024 * 1024)
        try handle.close()

        XCTAssertThrowsError(
            try HFSImageWriter.build(
                folder: tree,
                output: base.appendingPathComponent("huge.cdr"),
                label: "TooBig",
                now: Date(timeIntervalSince1970: 1_795_000_000),
                timeZone: TimeZone(identifier: "UTC")!
            )
        ) { error in
            XCTAssertEqual(error as? HFSError, .tooLarge)
        }
    }

    func testFileRecordRejectsOversizedForkBlockCounts() {
        var dataItem = HFSImageWriter.Item(
            name: Array("Data".utf8), url: URL(fileURLWithPath: "/tmp/data"),
            isDir: false, parent: 0, cnid: 16
        )
        dataItem.dataLength = 40 * 1024 * 1024
        XCTAssertThrowsError(try HFSImageWriter.fileRecord(dataItem, blockSize: 512)) { error in
            XCTAssertEqual(error as? HFSError, .tooLarge)
        }

        var resourceItem = HFSImageWriter.Item(
            name: Array("Rsrc".utf8), url: URL(fileURLWithPath: "/tmp/rsrc"),
            isDir: false, parent: 0, cnid: 17
        )
        resourceItem.resourceStart = 70_000
        XCTAssertThrowsError(try HFSImageWriter.fileRecord(resourceItem, blockSize: 512)) { error in
            XCTAssertEqual(error as? HFSError, .tooLarge)
        }
    }
}
