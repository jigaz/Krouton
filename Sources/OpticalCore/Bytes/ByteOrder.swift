import Foundation

// MARK: - Byte order

/// Big- and little-endian integers as bytes, for the disc formats Krouton writes and reads
/// (ISO 9660 stores both orders, HFS and MMC big-endian, UDF, WAV and .cdi little-endian).
public enum ByteOrder {
    /// The two bytes of `v`, most significant first.
    @inlinable public static func be16(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }
    /// The four bytes of `v`, most significant first.
    @inlinable public static func be32(_ v: UInt32) -> [UInt8] {
        [UInt8(v >> 24), UInt8(v >> 16 & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v & 0xFF)]
    }
    /// The four bytes of `v`, least significant first.
    @inlinable public static func le32(_ v: UInt32) -> [UInt8] {
        [UInt8(v & 0xFF), UInt8(v >> 8 & 0xFF), UInt8(v >> 16 & 0xFF), UInt8(v >> 24)]
    }

    /// Reads at `at`; the caller checks there are enough bytes.
    @inlinable public static func readBE16(_ b: [UInt8], _ at: Int) -> UInt16 { UInt16(b[at]) << 8 | UInt16(b[at + 1]) }
    /// Reads a big-endian `UInt32` at `at`; the caller checks there are enough bytes.
    @inlinable public static func readBE32(_ b: [UInt8], _ at: Int) -> UInt32 {
        UInt32(b[at]) << 24 | UInt32(b[at + 1]) << 16 | UInt32(b[at + 2]) << 8 | UInt32(b[at + 3])
    }
    /// Reads a little-endian `UInt32` at `at`; the caller checks there are enough bytes.
    @inlinable public static func readLE32(_ b: [UInt8], _ at: Int) -> UInt32 {
        UInt32(b[at]) | UInt32(b[at + 1]) << 8 | UInt32(b[at + 2]) << 16 | UInt32(b[at + 3]) << 24
    }

    // MARK: - Any Width

    /// Appends the bytes of `value`, most significant first, for any fixed-width integer
    /// (`UInt16`, `Int32`, `UInt64`…). Signed values are written in two's complement.
    @inlinable public static func appendBE<T: FixedWidthInteger>(_ value: T, to out: inout [UInt8]) {
        withUnsafeBytes(of: value.bigEndian) { out.append(contentsOf: $0) }
    }

    /// Reads a big-endian `T` at `offset`, such as `readBE(bytes, at: 8, as: UInt64.self)`; the
    /// caller checks there are `MemoryLayout<T>.size` bytes. Signed values are read in two's complement.
    // periphery:ignore:parameters type - only picks `T` at the call site.
    @inlinable public static func readBE<T: FixedWidthInteger>(_ bytes: [UInt8], at offset: Int, as type: T.Type = T.self) -> T {
        var value: T = 0
        for i in 0..<MemoryLayout<T>.size {
            value = (value << 8) | T(truncatingIfNeeded: bytes[offset + i])
        }
        return value
    }
}
