#if canImport(XCTest)
import XCTest
#endif
import Foundation
@testable import DriveKit

/// A track whose PCM can't be read makes the producer return 0, which fails the burn; only the
/// track's last frame may be padded with silence. BURN-8 in the logic review.
final class UnreadableAudioFailsBurnTests: XCTestCase {
    private let frameBytes = 2352

    // MARK: - Helpers

    /// A PCM file of `bytes` bytes, each byte nonzero, so padding shows as zeros.
    private func makePCM(bytes: Int) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("UnreadableAudioFailsBurnTests_\(UUID().uuidString).pcm")
        var data = Data(count: bytes)
        for index in 0..<bytes { data[index] = UInt8(truncatingIfNeeded: index % 251 + 1) }
        try data.write(to: url)
        return url
    }

    /// Asks the producer for the whole track in buffers of `framesPerBuffer` frames, as
    /// DiscRecording does, and returns what each call returned plus the bytes produced.
    private func drain(_ producer: PCMTrackProducer, frames: Int, framesPerBuffer: Int) -> (results: [UInt32], bytes: [UInt8]) {
        var results: [UInt32] = []
        var bytes: [UInt8] = []
        var remaining = frames
        while remaining > 0 {
            let count = min(remaining, framesPerBuffer) * frameBytes
            let buffer = UnsafeMutablePointer<CChar>.allocate(capacity: count)
            buffer.initialize(repeating: 0x55, count: count)
            let result = producer.produce(into: buffer, length: UInt32(count))
            results.append(result)
            buffer.withMemoryRebound(to: UInt8.self, capacity: count) { bytes.append(contentsOf: UnsafeBufferPointer(start: $0, count: count)) }
            buffer.deallocate()
            remaining -= min(remaining, framesPerBuffer)
        }
        return (results, bytes)
    }

    // MARK: - Tests

    func testWholeFileIsProducedUnchanged() throws {
        let frames = 10
        let url = try makePCM(bytes: frames * frameBytes)
        defer { try? FileManager.default.removeItem(at: url) }
        let producer = try XCTUnwrap(PCMTrackProducer(url: url, frames: Int64(frames), name: "Track 1"))
        let drained = drain(producer, frames: frames, framesPerBuffer: 4)
        XCTAssertEqual(drained.results, [UInt32(4 * frameBytes), UInt32(4 * frameBytes), UInt32(2 * frameBytes)])
        let expected = try Data(contentsOf: url)
        XCTAssertEqual(Data(drained.bytes), expected)
        XCTAssertFalse(producer.sourceReadFailed)
    }

    func testFileEndingMidTrackFailsTheBurn() throws {
        let frames = 10
        let url = try makePCM(bytes: 5 * frameBytes) // half the track is missing
        defer { try? FileManager.default.removeItem(at: url) }
        let producer = try XCTUnwrap(PCMTrackProducer(url: url, frames: Int64(frames), name: "Track 2"))
        let drained = drain(producer, frames: frames, framesPerBuffer: 4)
        XCTAssertEqual(drained.results[0], UInt32(4 * frameBytes))
        XCTAssertEqual(drained.results[1], 0, "a buffer the file can't fill must fail the burn, not be filled with silence")
        XCTAssertTrue(producer.sourceReadFailed)
        XCTAssertEqual(producer.sourceName, "Track 2")
    }

    func testMissingWholeLastFrameFailsTheBurn() throws {
        let frames = 10
        let url = try makePCM(bytes: 9 * frameBytes)
        defer { try? FileManager.default.removeItem(at: url) }
        let producer = try XCTUnwrap(PCMTrackProducer(url: url, frames: Int64(frames), name: "Track 3"))
        let drained = drain(producer, frames: frames, framesPerBuffer: 4)
        XCTAssertEqual(drained.results.last, 0)
        XCTAssertTrue(producer.sourceReadFailed)
    }

    func testOnlyTheFinalPartialFrameIsPadded() throws {
        let frames = 10
        let short = 9 * frameBytes + 100 // the file ends 100 bytes into the last frame
        let url = try makePCM(bytes: short)
        defer { try? FileManager.default.removeItem(at: url) }
        let producer = try XCTUnwrap(PCMTrackProducer(url: url, frames: Int64(frames), name: "Track 4"))
        let drained = drain(producer, frames: frames, framesPerBuffer: 4)
        XCTAssertEqual(drained.results, [UInt32(4 * frameBytes), UInt32(4 * frameBytes), UInt32(2 * frameBytes)])
        let expected = try Data(contentsOf: url)
        XCTAssertEqual(Data(drained.bytes.prefix(short)), expected)
        XCTAssertTrue(drained.bytes.dropFirst(short).allSatisfy { $0 == 0 })
        XCTAssertEqual(drained.bytes.count, frames * frameBytes)
        XCTAssertFalse(producer.sourceReadFailed)
    }

    func testReadErrorFailsTheBurn() throws {
        // A folder opens, but reading it fails (EISDIR): a read error, not an early end.
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("UnreadableAudioFailsBurnTests_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let producer = try XCTUnwrap(PCMTrackProducer(url: folder, frames: 1, name: "Track 5"))
        let drained = drain(producer, frames: 1, framesPerBuffer: 1)
        XCTAssertEqual(drained.results, [0])
        XCTAssertTrue(producer.sourceReadFailed)
    }
}
