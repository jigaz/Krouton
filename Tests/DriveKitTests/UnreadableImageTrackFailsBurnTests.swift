#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import DriveKit

/// A DiscJuggler image track whose sectors can't be read makes the producer return 0, which
/// fails the burn, instead of writing zeros; only the track's last block may be padded.
final class UnreadableImageTrackFailsBurnTests: XCTestCase {
    private let stride = 2352
    private let blockSize = 2048
    private let offsetInSector = 16

    private func makeImage(bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("UnreadableImageTrackFailsBurnTests_\(UUID().uuidString).cdi")
        var data = Data(count: bytes)
        for index in 0..<bytes { data[index] = UInt8(truncatingIfNeeded: index % 251 + 1) }
        try data.write(to: url)
        return url
    }

    /// Calls the producer once for `blocks` blocks and returns its result and the bytes.
    private func produce(_ producer: SectorTrackProducer, blocks: Int) -> (result: UInt32, bytes: [UInt8]) {
        let count = blocks * blockSize
        let buffer = UnsafeMutablePointer<CChar>.allocate(capacity: count)
        defer { buffer.deallocate() }
        buffer.initialize(repeating: 0x55, count: count)
        let result = producer.produce(into: buffer, length: UInt32(count))
        let bytes = buffer.withMemoryRebound(to: UInt8.self, capacity: count) { Array(UnsafeBufferPointer(start: $0, count: count)) }
        return (result, bytes)
    }

    func testImageEndingMidTrackFailsTheBurn() throws {
        let url = try makeImage(bytes: 2 * stride + 100) // 4 sectors expected, 2 and a bit stored
        defer { try? FileManager.default.removeItem(at: url) }
        let producer = try XCTUnwrap(SectorTrackProducer(
            url: url, firstByte: 0, stride: stride, offsetInSector: offsetInSector, blockSize: blockSize,
            blocks: 4, name: "game.cdi"))
        XCTAssertEqual(produce(producer, blocks: 2).result, UInt32(2 * blockSize))
        XCTAssertFalse(producer.sourceReadFailed)
        XCTAssertEqual(produce(producer, blocks: 2).result, 0)
        XCTAssertTrue(producer.sourceReadFailed)
        XCTAssertEqual(producer.sourceName, "game.cdi")
    }

    func testOnlyTheLastBlockIsPadded() throws {
        let short = 3 * stride + offsetInSector + 10 // the last block holds 10 bytes
        let url = try makeImage(bytes: short)
        defer { try? FileManager.default.removeItem(at: url) }
        let producer = try XCTUnwrap(SectorTrackProducer(
            url: url, firstByte: 0, stride: stride, offsetInSector: offsetInSector, blockSize: blockSize,
            blocks: 4, name: "game.cdi"))
        let produced = produce(producer, blocks: 4)
        XCTAssertEqual(produced.result, UInt32(4 * blockSize))
        XCTAssertTrue(produced.bytes.suffix(blockSize - 10).allSatisfy { $0 == 0 })
        XCTAssertFalse(produced.bytes.prefix(3 * blockSize + 10).contains(0))
        XCTAssertFalse(producer.sourceReadFailed)
    }
}
