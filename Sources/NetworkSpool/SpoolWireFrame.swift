import Foundation
import OpticalCore

// MARK: - KRSP v1 Frames
//
// Every message on a connection to Krouton Server is one frame: a fixed 64-byte big-endian header
// followed by `payloadLength` bytes. An extent's sectors travel as ONE frame payload (never re-chunked), so a
// receiver can hand the payload to the staging writer whole.

/// What a frame carries. The values are on the wire and must match Krouton Server.
public enum SpoolFrameKind: UInt8, Sendable, CaseIterable {
    case bitmapQuery = 1
    case bitmapReply = 2
    case extentData = 3
    case extentAck = 4
    case extentReject = 5
    case credit = 6
    case telemetry = 7
    case control = 8
    case manifestMismatch = 9
    case manifestOffer = 10
}

/// Why a frame couldn't be decoded.
public enum SpoolWireError: Error, Sendable, Equatable {
    case badMagic
    case unsupportedVersion(UInt8)
    case unknownKind(UInt8)
    case payloadTooLarge(UInt32)
    case malformedExtentFrame
}

// MARK: - Frame Header

/// A frame's 64-byte header, big-endian: magic "KRSP" (0-3), version (4), kind (5), flags (6-7),
/// extent index (8-11), first LBA (12-19), sector size (20-21), 2 reserved bytes, payload length
/// (24-27), 4 reserved bytes, and a 32-byte digest (32-63).
public struct SpoolFrameHeader: Sendable, Equatable {
    /// The header's size.
    public static let byteCount = 64
    /// "KRSP" in ASCII.
    public static let magic: UInt32 = 0x4B52_5350
    /// The protocol version this client speaks.
    public static let currentVersion: UInt8 = 1
    /// Upper bound on any single frame, so a hostile length field can never make a receiver allocate more.
    public static let maxPayloadBytes: UInt32 = 8 * 1_048_576
    /// The sector sizes an extent frame may carry.
    public static let supportedSectorSizes: Set<UInt16> = [2048, 2336, 2352, 2448]

    /// What the frame carries.
    public var kind: SpoolFrameKind
    /// Kind-specific flags.
    public var flags: UInt16
    /// The extent the frame is about.
    public var extentIndex: UInt32
    /// The extent's first sector.
    public var firstLBA: UInt64
    /// Bytes per sector in an extent frame; 0 otherwise.
    public var sectorSize: UInt16
    /// Bytes after the header.
    public var payloadLength: UInt32
    /// 32 bytes: an extent's SHA-256, or zeros.
    public var digest: [UInt8]

    public init(
        kind: SpoolFrameKind,
        flags: UInt16 = 0,
        extentIndex: UInt32 = 0,
        firstLBA: UInt64 = 0,
        sectorSize: UInt16 = 0,
        payloadLength: UInt32 = 0,
        digest: [UInt8] = [UInt8](repeating: 0, count: 32)
    ) {
        self.kind = kind
        self.flags = flags
        self.extentIndex = extentIndex
        self.firstLBA = firstLBA
        self.sectorSize = sectorSize
        self.payloadLength = payloadLength
        self.digest = digest
    }

    /// The 64 header bytes.
    public func encoded() -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(Self.byteCount)
        ByteOrder.appendBE(Self.magic, to: &out)
        out.append(Self.currentVersion)
        out.append(kind.rawValue)
        ByteOrder.appendBE(flags, to: &out)
        ByteOrder.appendBE(extentIndex, to: &out)
        ByteOrder.appendBE(firstLBA, to: &out)
        ByteOrder.appendBE(sectorSize, to: &out)
        ByteOrder.appendBE(UInt16(0), to: &out)
        ByteOrder.appendBE(payloadLength, to: &out)
        ByteOrder.appendBE(UInt32(0), to: &out)
        out.append(contentsOf: digest.prefix(32))
        while out.count < Self.byteCount { out.append(0) }
        return out
    }

    /// Decodes the header at `offset`. The caller guarantees `byteCount` bytes are available.
    public static func decode(_ bytes: [UInt8], at offset: Int = 0) throws(SpoolWireError) -> SpoolFrameHeader {
        guard ByteOrder.readBE(bytes, at: offset, as: UInt32.self) == magic else { throw .badMagic }
        let version = bytes[offset + 4]
        guard version == currentVersion else { throw .unsupportedVersion(version) }
        guard let kind = SpoolFrameKind(rawValue: bytes[offset + 5]) else { throw .unknownKind(bytes[offset + 5]) }
        let length = ByteOrder.readBE(bytes, at: offset + 24, as: UInt32.self)
        guard length <= maxPayloadBytes else { throw .payloadTooLarge(length) }
        let header = SpoolFrameHeader(
            kind: kind,
            flags: ByteOrder.readBE(bytes, at: offset + 6, as: UInt16.self),
            extentIndex: ByteOrder.readBE(bytes, at: offset + 8, as: UInt32.self),
            firstLBA: ByteOrder.readBE(bytes, at: offset + 12, as: UInt64.self),
            sectorSize: ByteOrder.readBE(bytes, at: offset + 20, as: UInt16.self),
            payloadLength: length,
            digest: Array(bytes[(offset + 32)..<(offset + byteCount)])
        )
        if kind == .extentData {
            guard supportedSectorSizes.contains(header.sectorSize),
                  length > 0,
                  length % UInt32(header.sectorSize) == 0 else { throw .malformedExtentFrame }
        }
        return header
    }
}

// MARK: - Frame

/// A header and its payload.
public struct SpoolFrame: Sendable, Equatable {
    /// The header; its `payloadLength` matches `payload`.
    public var header: SpoolFrameHeader
    /// The bytes after the header.
    public var payload: [UInt8]

    public init(header: SpoolFrameHeader, payload: [UInt8] = []) {
        var sized = header
        sized.payloadLength = UInt32(payload.count)
        self.header = sized
        self.payload = payload
    }

    /// The frame as bytes.
    public func encoded() -> [UInt8] {
        header.encoded() + payload
    }

    /// A frame with no payload, such as a bitmap query.
    public static func signal(_ kind: SpoolFrameKind, extentIndex: Int = 0) -> SpoolFrame {
        SpoolFrame(header: SpoolFrameHeader(kind: kind, extentIndex: UInt32(clamping: extentIndex)))
    }
}

// MARK: - Incremental Decoder

/// Splits a byte stream into frames, keeping any partial frame for the next push.
public struct SpoolFrameDecoder: Sendable {
    private var buffer: [UInt8] = []

    public init() {}

    /// Bytes held for a frame not yet complete.
    public var bufferedByteCount: Int { buffer.count }

    /// Adds received bytes and returns every frame now complete. Throws on a malformed header; the
    /// stream can't be trusted after that.
    public mutating func push(_ bytes: [UInt8]) throws(SpoolWireError) -> [SpoolFrame] {
        buffer.append(contentsOf: bytes)
        var frames: [SpoolFrame] = []
        var cursor = 0
        while buffer.count - cursor >= SpoolFrameHeader.byteCount {
            let header = try SpoolFrameHeader.decode(buffer, at: cursor)
            let total = SpoolFrameHeader.byteCount + Int(header.payloadLength)
            guard buffer.count - cursor >= total else { break }
            let payload = Array(buffer[(cursor + SpoolFrameHeader.byteCount)..<(cursor + total)])
            frames.append(SpoolFrame(header: header, payload: payload))
            cursor += total
        }
        if cursor > 0 { buffer.removeFirst(cursor) }
        return frames
    }

    /// Drops anything buffered.
    public mutating func reset() {
        buffer.removeAll(keepingCapacity: true)
    }
}
