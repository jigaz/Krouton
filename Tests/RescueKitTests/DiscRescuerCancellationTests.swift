#if canImport(XCTest)
import Foundation
import OpticalCore
import RescueKit
import XCTest

/// A stopped rescue throws `CancellationError`; what it already copied stays in the sink, and the
/// last map passed to `progress` says how far it got. `RescueController` relies on both.
final class DiscRescuerCancellationTests: XCTestCase {
    /// A clean disc that cancels the rescuing task after a few reads, as Stop would.
    private struct StoppingDisc: SectorSource {
        let sectors: Int64
        let stopAfterReads: Int
        let reads = Counter()

        func sectorCount() async throws(SectorReadError) -> Int64 { sectors }

        func read(lba: Int64, count: Int) async throws(SectorReadError) -> [UInt8] {
            if reads.increment() == stopAfterReads {
                withUnsafeCurrentTask { $0?.cancel() }
            }
            return [UInt8](repeating: 0x5A, count: count * DataSector.size)
        }
    }

    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func increment() -> Int { lock.withLock { value += 1; return value } }
    }

    private final class Recorder: SectorSink, @unchecked Sendable {
        private let lock = NSLock()
        private(set) var written: [Int64] = []
        private(set) var lastMap: RescueMap?
        func write(_ bytes: [UInt8], atByte offset: Int64) throws { lock.withLock { written.append(offset) } }
        func record(_ map: RescueMap) { lock.withLock { lastMap = map } }
    }

    func testStoppedRescueThrowsAndKeepsWhatItCopied() async throws {
        let sink = Recorder()
        let disc = StoppingDisc(sectors: 1_000, stopAfterReads: 3)
        let rescuer = DiscRescuer(source: disc, sink: sink, plan: RescuePlan(clusterSectors: 10))

        do {
            _ = try await rescuer.run { map in sink.record(map) }
            XCTFail("A cancelled rescue must throw")
        } catch is CancellationError {
            // Expected.
        }

        let size = Int64(DataSector.size)
        XCTAssertEqual(sink.written, [0, 10 * size, 20 * size])
        let map = try XCTUnwrap(sink.lastMap)
        XCTAssertEqual(map.bytes(.finished), 30 * size)
        XCTAssertEqual(map.bytes(.nonTried), 970 * size)
    }
}
#endif
