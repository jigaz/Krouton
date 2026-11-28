import Foundation

// MARK: - Big-Endian Writer

extension ByteOrder {
    /// Builds a big-endian record: whole integers most significant first, ASCII text, zero
    /// padding and MSB-first bit fields (the Blu-ray navigation files are written with it).
    public struct Writer: Sendable {
        /// The bytes written so far; bits of a bit field not yet filling a byte are not included.
        public private(set) var bytes: [UInt8] = []
        private var accumulator: UInt64 = 0
        private var pending = 0

        public init() {}

        /// How many whole bytes have been written.
        public var count: Int { bytes.count }
        /// The bytes written so far, as `Data`.
        public var data: Data { Data(bytes) }

        /// Appends one byte.
        public mutating func u8(_ v: UInt8) { bytes.append(v) }
        /// Appends `v`, most significant byte first.
        public mutating func u16(_ v: UInt16) { ByteOrder.appendBE(v, to: &bytes) }
        /// Appends `v`, most significant byte first.
        public mutating func u32(_ v: UInt32) { ByteOrder.appendBE(v, to: &bytes) }
        /// Appends `n` zero bytes.
        public mutating func zeros(_ n: Int) { bytes += [UInt8](repeating: 0, count: n) }
        /// Appends the UTF-8 bytes of `s` (ASCII in every caller), with no terminator.
        public mutating func ascii(_ s: String) { bytes += Array(s.utf8) }
        /// Appends `b` as it is.
        public mutating func put(_ b: [UInt8]) { bytes += b }

        /// Appends the low `count` bits of `value`, most significant first; whole bytes are
        /// flushed as they fill.
        public mutating func bits(_ value: UInt64, _ count: Int) {
            for shift in stride(from: count - 1, through: 0, by: -1) {
                accumulator = accumulator << 1 | (value >> UInt64(shift) & 1)
                pending += 1
                if pending == 8 {
                    bytes.append(UInt8(accumulator & 0xFF))
                    accumulator = 0
                    pending = 0
                }
            }
        }
    }
}
