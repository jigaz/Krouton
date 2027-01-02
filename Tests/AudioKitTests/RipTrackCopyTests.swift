import Foundation
import XCTest
@testable import AudioKit

/// A track is copied whole or not at all: a read or write that fails isn't the end of the track.
final class RipTrackCopyTests: XCTestCase {
    private struct Failure: Error, Equatable {}

    private func copy(
        expected: Int64, chunk: Int64 = 100,
        cancelAfter: Int64 = .max, failReadAt: Int64 = .max, failWriteAt: Int64 = .max, fileEndsAt: Int64 = .max
    ) -> (written: Int64, error: Error?) {
        var read: Int64 = 0, written: Int64 = 0
        do {
            try RipTrackCopy.run(
                track: 5, expected: expected, framesPerChunk: chunk,
                shouldCancel: { written >= cancelAfter },
                read: { wanted in
                    if read >= failReadAt { throw Failure() }
                    let count = min(wanted, fileEndsAt - read)
                    read += count
                    return count
                },
                write: { count in
                    if written >= failWriteAt { throw Failure() }
                    written += count
                },
                onProgress: { XCTAssertEqual($0, written) })
            return (written, nil)
        } catch {
            return (written, error)
        }
    }

    func testEveryFrameIsCopiedAndNoMore() {
        let result = copy(expected: 1_050)
        XCTAssertNil(result.error)
        XCTAssertEqual(result.written, 1_050)
    }

    func testAFailedReadIsNotTheEndOfTheTrack() {
        XCTAssertEqual(copy(expected: 1_000, failReadAt: 500).error as? Failure, Failure())
    }

    func testAFailedWriteIsNotTheEndOfTheTrack() {
        XCTAssertEqual(copy(expected: 1_000, failWriteAt: 500).error as? Failure, Failure())
    }

    func testAFileThatEndsEarlyIsIncomplete() {
        XCTAssertEqual(copy(expected: 1_000, fileEndsAt: 640).error as? AudioRipError,
                       .incomplete(track: 5, frames: 640, expected: 1_000))
        XCTAssertEqual(copy(expected: 1_000, fileEndsAt: 0).error as? AudioRipError,
                       .incomplete(track: 5, frames: 0, expected: 1_000))
        XCTAssertEqual(copy(expected: 0).error as? AudioRipError, .incomplete(track: 5, frames: 0, expected: 0))
    }

    func testStopEndsTheCopy() {
        let result = copy(expected: 1_000, cancelAfter: 300)
        XCTAssertEqual(result.error as? AudioRipError, .canceled)
        XCTAssertEqual(result.written, 300)
    }
}
