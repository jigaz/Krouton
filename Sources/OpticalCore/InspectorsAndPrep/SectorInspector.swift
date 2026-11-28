import CryptoKit
import Foundation

// MARK: - Sector Hex Dumps and Image Digests

/// Reads disc images for the image inspector: hex dumps of single sectors and SHA-256 digests.
/// Despite the name, it doesn't parse El Torito boot records.
public enum SectorInspector {
    /// One 16-byte row of a hex dump.
    public struct HexDumpRow: Identifiable, Hashable, Sendable {
        /// The row's index, 0 to 15.
        public let id: Int
        /// The row's byte offset in the image, as 8 hex digits.
        public let offsetHex: String
        /// The 16 bytes in hex, in two groups of 8.
        public let hexBytes: String
        /// The bytes as printable ASCII, with "." for the rest.
        public let asciiText: String
    }

    /// Reads the first 256 bytes of sector `lba` from the file on disk, 16 bytes a row. Only bytes
    /// that are really in the file are shown: a sector near the end gives a shorter last row, and
    /// a sector past the end, or a file that can't be read, gives no rows (see
    /// `sectorDumpUnavailableReason`).
    public static func readSectorHexDump(url: URL, lba: Int, sectorSize: Int = 2048) -> [HexDumpRow] {
        guard lba >= 0, sectorSize > 0 else { return [] }
        let byteOffset = UInt64(lba) * UInt64(sectorSize)
        guard let handle = try? FileHandle(forReadingFrom: url) else { return [] }
        defer { try? handle.close() }
        guard let fileSize = try? handle.seekToEnd(), byteOffset < fileSize else { return [] }
        guard (try? handle.seek(toOffset: byteOffset)) != nil,
              let data = try? handle.read(upToCount: 256), !data.isEmpty else { return [] }
        let bytes = [UInt8](data)
        var rows: [HexDumpRow] = []
        for (rowIdx, start) in stride(from: 0, to: bytes.count, by: 16).enumerated() {
            let slice = bytes[start..<min(start + 16, bytes.count)]
            let offsetStr = String(format: "%08llX", byteOffset + UInt64(start))
            var hexParts = slice.map { String(format: "%02X", $0) }
            hexParts += Array(repeating: "  ", count: 16 - hexParts.count)
            let leftHex = hexParts[0..<8].joined(separator: " ")
            let rightHex = hexParts[8..<16].joined(separator: " ")
            let asciiStr = slice.map { (b: UInt8) -> String in
                (b >= 32 && b <= 126) ? String(UnicodeScalar(b)) : "."
            }.joined()
            rows.append(HexDumpRow(id: rowIdx, offsetHex: offsetStr, hexBytes: "\(leftHex)  \(rightHex)", asciiText: asciiStr))
        }
        return rows
    }

    /// Why `readSectorHexDump` has nothing to show for `lba`, or nil when it has.
    public static func sectorDumpUnavailableReason(url: URL, lba: Int, sectorSize: Int = 2048) -> String? {
        guard let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else {
            return "The image can't be read."
        }
        let sectorBytes = Int64(max(1, sectorSize))
        let sectors = (Int64(size) + sectorBytes - 1) / sectorBytes
        guard lba >= 0, Int64(lba) < sectors else {
            return "LBA \(lba) is past the end of the image (\(sectors) sectors of \(sectorBytes) bytes)."
        }
        return nil
    }

    /// The file's SHA-256 as lowercase hex, read in 1 MiB pieces so a disc image of any size uses
    /// little memory. Nil when the file can't be opened or a read fails.
    public static func computeSHA256Hex(url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk: Data?
            do {
                chunk = try handle.read(upToCount: 1 << 20)
            } catch {
                return nil
            }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
