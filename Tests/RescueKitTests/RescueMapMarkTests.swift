#if canImport(XCTest)
import XCTest
#endif
import Foundation
import RescueKit

/// `RescueMap.mark` rebuilds only the blocks a range touches; this checks it against a byte-by-
/// byte model over many random marks.
final class RescueMapMarkTests: XCTestCase {
    func testMarkMatchesAByteModel() {
        let total = 2_000
        var map = RescueMap(totalBytes: Int64(total))
        var model = [RescueMap.Status](repeating: .nonTried, count: total)
        var seed: UInt64 = 0x9E37_79B9_7F4A_7C15
        func next(_ bound: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((seed >> 33) % UInt64(bound))
        }
        let statuses = RescueMap.Status.allCases
        for _ in 0..<3_000 {
            let start = next(total)
            let length = 1 + next(next(4) == 0 ? 400 : 12)
            let end = min(total + 5, start + length)
            let status = statuses[next(statuses.count)]
            map.mark(Int64(start)..<Int64(end), as: status)
            for byte in start..<min(total, end) { model[byte] = status }
        }
        var expected: [RescueMap.Block] = []
        var runStart = 0
        for byte in 1...total where byte == total || model[byte] != model[runStart] {
            expected.append(RescueMap.Block(position: Int64(runStart), size: Int64(byte - runStart), status: model[runStart]))
            runStart = byte
        }
        XCTAssertEqual(map.blocks, expected)
        XCTAssertEqual(map.totalBytes, Int64(total))
    }

    func testMarkingTheWholeDiscLeavesOneBlock() {
        var map = RescueMap(totalBytes: 4_096)
        map.mark(0..<1_024, as: .finished)
        map.mark(2_048..<3_000, as: .badSector)
        map.mark(0..<4_096, as: .finished)
        XCTAssertEqual(map.blocks, [RescueMap.Block(position: 0, size: 4_096, status: .finished)])
    }
}
