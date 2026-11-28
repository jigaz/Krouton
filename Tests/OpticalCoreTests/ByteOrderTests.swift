#if canImport(XCTest)
import XCTest
#endif
import Foundation
import OpticalCore

/// `ByteOrder` is the one big-endian helper: the KRSP frame header, MMC replies and the Blu-ray
/// navigation files all go through it, so its bytes are pinned here.
final class ByteOrderTests: XCTestCase {
    // MARK: - Any Width

    func testAppendWritesMostSignificantByteFirst() {
        var out: [UInt8] = []
        ByteOrder.appendBE(UInt16(0x1234), to: &out)
        ByteOrder.appendBE(UInt32(0x4B52_5350), to: &out)
        ByteOrder.appendBE(UInt64(0x0102_0304_0506_0708), to: &out)
        XCTAssertEqual(out, [0x12, 0x34, 0x4B, 0x52, 0x53, 0x50, 1, 2, 3, 4, 5, 6, 7, 8])
    }

    func testAppendWritesSignedValuesInTwosComplement() {
        var out: [UInt8] = []
        ByteOrder.appendBE(Int16(-2), to: &out)
        ByteOrder.appendBE(Int32(-1), to: &out)
        ByteOrder.appendBE(Int64.min, to: &out)
        XCTAssertEqual(out, [0xFF, 0xFE, 0xFF, 0xFF, 0xFF, 0xFF, 0x80, 0, 0, 0, 0, 0, 0, 0])
    }

    func testReadAtAnOffsetMatchesKnownPatterns() {
        let bytes: [UInt8] = [0xAA, 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, 0xDE, 0xF0, 0xBB]
        XCTAssertEqual(ByteOrder.readBE(bytes, at: 1, as: UInt16.self), 0x1234)
        XCTAssertEqual(ByteOrder.readBE(bytes, at: 1, as: UInt32.self), 0x1234_5678)
        XCTAssertEqual(ByteOrder.readBE(bytes, at: 1, as: UInt64.self), 0x1234_5678_9ABC_DEF0)
        XCTAssertEqual(ByteOrder.readBE(bytes, at: 0, as: UInt8.self), 0xAA)
        XCTAssertEqual(ByteOrder.readBE(bytes, at: 0, as: Int8.self), -86)
        XCTAssertEqual(ByteOrder.readBE([0xFF, 0xFE], at: 0, as: Int16.self), -2)
        XCTAssertEqual(ByteOrder.readBE([0x80, 0, 0, 0], at: 0, as: Int32.self), Int32.min)
    }

    func testReadAndAppendRoundTrip() {
        for value: UInt64 in [0, 1, 0xFF, 0x0100, 0xDEAD_BEEF, UInt64.max, 0x8000_0000_0000_0001] {
            var out: [UInt8] = [0x55]
            ByteOrder.appendBE(value, to: &out)
            XCTAssertEqual(ByteOrder.readBE(out, at: 1, as: UInt64.self), value)
            var narrow: [UInt8] = []
            ByteOrder.appendBE(UInt32(truncatingIfNeeded: value), to: &narrow)
            XCTAssertEqual(ByteOrder.readBE(narrow, at: 0, as: UInt32.self), UInt32(truncatingIfNeeded: value))
        }
        for value: Int64 in [0, -1, 42, -42, Int64.min, Int64.max] {
            var out: [UInt8] = []
            ByteOrder.appendBE(value, to: &out)
            XCTAssertEqual(ByteOrder.readBE(out, at: 0, as: Int64.self), value)
        }
    }

    func testGenericFunctionsAgreeWithTheFixedWidthOnes() {
        var out: [UInt8] = []
        ByteOrder.appendBE(UInt16(0xBEEF), to: &out)
        XCTAssertEqual(out, ByteOrder.be16(0xBEEF))
        out = []
        ByteOrder.appendBE(UInt32(0xCAFE_F00D), to: &out)
        XCTAssertEqual(out, ByteOrder.be32(0xCAFE_F00D))
        XCTAssertEqual(ByteOrder.readBE(out, at: 0, as: UInt32.self), ByteOrder.readBE32(out, 0))
        XCTAssertEqual(ByteOrder.readBE(out, at: 2, as: UInt16.self), ByteOrder.readBE16(out, 2))
    }

    // MARK: - Writer

    func testWriterAppendsIntegersTextAndPadding() {
        var w = ByteOrder.Writer()
        w.ascii("MPLS")
        w.u8(0x7F)
        w.u16(0x0102)
        w.u32(0x0304_0506)
        w.zeros(3)
        w.put([0xEE, 0xFF])
        XCTAssertEqual(w.bytes, [0x4D, 0x50, 0x4C, 0x53, 0x7F, 1, 2, 3, 4, 5, 6, 0, 0, 0, 0xEE, 0xFF])
        XCTAssertEqual(w.count, 16)
        XCTAssertEqual(w.data, Data(w.bytes))
    }

    func testWriterPacksBitFieldsMostSignificantFirst() {
        // The EP map header: reserved 10 bits, stream type 4, coarse count 16, fine count 18.
        var w = ByteOrder.Writer()
        w.bits(0, 10)
        w.bits(1, 4)
        w.bits(3, 16)
        w.bits(5, 18)
        XCTAssertEqual(w.bytes, [0x00, 0x04, 0x00, 0x0C, 0x00, 0x05])
        // A partial byte stays out of `bytes` until it fills.
        var partial = ByteOrder.Writer()
        partial.bits(0b101, 3)
        XCTAssertEqual(partial.count, 0)
        partial.bits(0b00001, 5)
        XCTAssertEqual(partial.bytes, [0b1010_0001])
    }
}
