#if canImport(XCTest)
import XCTest
#endif
import CryptoKit
import Foundation
@testable import ImageKit

/// Large-buffer, uncached streaming: the bytes and digests match plain Foundation reads.
final class StreamingFileIOTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("StreamingFileIO_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func pattern(_ count: Int) -> Data {
        Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 131 &+ ($0 >> 9)) })
    }

    private func write(_ data: Data, _ name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try data.write(to: url)
        return url
    }

    // MARK: - Hashing and copying

    func testHashMatchesCryptoKitAcrossChunkBoundaries() throws {
        for size in [0, 1, StreamingFileIO.chunkSize, StreamingFileIO.chunkSize + 3] {
            let data = pattern(size)
            let url = try write(data, "h\(size).bin")
            let digest = try StreamingFileIO.sha256(ofFileAt: url)
            XCTAssertEqual(digest.byteCount, Int64(size))
            XCTAssertEqual(digest.hex, StreamingFileIO.hex(SHA256.hash(data: data)))
        }
    }

    func testCopyHashesTheBytesItWrites() throws {
        let data = pattern(StreamingFileIO.chunkSize * 2 + 77)
        let source = try write(data, "src.bin")
        let destination = dir.appendingPathComponent("dst.bin")
        let copied = try StreamingFileIO.copy(from: source, to: destination, hashing: true)
        XCTAssertEqual(copied.byteCount, Int64(data.count))
        XCTAssertEqual(copied.sha256Hex, StreamingFileIO.hex(SHA256.hash(data: data)))
        XCTAssertEqual(try Data(contentsOf: destination), data)
        XCTAssertNil(try StreamingFileIO.copy(from: source, to: destination, hashing: false).sha256Hex)
    }

    func testCancelledHashStops() throws {
        let url = try write(pattern(10), "c.bin")
        XCTAssertThrowsError(try StreamingFileIO.sha256(ofFileAt: url, isCancelled: { true })) {
            XCTAssertTrue($0 is CancellationError)
        }
    }

    func testCopyRangeWritesAtTheOffsetAndStopsAtTheEndOfAShortFile() throws {
        let data = pattern(5000)
        let source = try write(data, "part.bin")
        let image = try write(Data(repeating: 0xEE, count: 10_000), "image.bin")
        let handle = try FileHandle(forUpdating: image)
        var reported = 0
        let copied = try StreamingFileIO.copyRange(of: source, into: handle, at: 1000, length: 8000, progress: { reported += $0 })
        try handle.close()
        XCTAssertEqual(copied, 5000)
        XCTAssertEqual(reported, 5000)
        let result = try Data(contentsOf: image)
        XCTAssertEqual(result.count, 10_000)
        XCTAssertEqual(result[0..<1000], Data(repeating: 0xEE, count: 1000))
        XCTAssertEqual(result[1000..<6000], data)
        XCTAssertEqual(result[6000...], Data(repeating: 0xEE, count: 4000))
    }

    // MARK: - Sectors, clones and preallocation

    func testTransformSectorsPadsTheLastSectorAndCountsIndexes() throws {
        // 2.5 sectors of 4 bytes, each becoming [index, first byte of the input sector].
        let source = try write(Data([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]), "in.bin")
        let destination = dir.appendingPathComponent("out.bin")
        let written = try StreamingFileIO.transformSectors(
            from: source, to: destination, inputSectorSize: 4, outputSectorSize: 2
        ) { index, input, output in
            output[0] = UInt8(index)
            output[1] = input[0] &+ input[3]
        }
        XCTAssertEqual(written, 6)
        XCTAssertEqual(try Data(contentsOf: destination), Data([0, 5, 1, 13, 2, 9]))
    }

    func testCloneOrCopyCopiesFilesAndFolders() throws {
        let data = pattern(70_000)
        let file = try write(data, "a.bin")
        let fileCopy = dir.appendingPathComponent("a-copy.bin")
        try StreamingFileIO.cloneOrCopy(from: file, to: fileCopy)
        XCTAssertEqual(try Data(contentsOf: fileCopy), data)

        let tree = dir.appendingPathComponent("tree/inner", isDirectory: true)
        try FileManager.default.createDirectory(at: tree, withIntermediateDirectories: true)
        try data.write(to: tree.appendingPathComponent("b.bin"))
        let treeCopy = dir.appendingPathComponent("tree-copy")
        try StreamingFileIO.cloneOrCopy(from: dir.appendingPathComponent("tree"), to: treeCopy)
        XCTAssertEqual(try Data(contentsOf: treeCopy.appendingPathComponent("inner/b.bin")), data)
    }

    func testPreallocationLeavesTheFileEmptyUntilWritten() throws {
        let url = try write(Data(), "pre.bin")
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        XCTAssertTrue(StreamingFileIO.preallocate(fileDescriptor: handle.fileDescriptor, byteCount: 8 << 20))
        XCTAssertEqual(try FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int, 0)
    }
}
