import Foundation

// MARK: - DVD-Video Navigation Pack and IFO Relinker

/// One cell after the shrink: its new sectors in the title VOBs and where its VOBUs start.
public struct DVDVideoRelinkedCellRange: Sendable, Equatable {
    let vobID: UInt16
    /// The cell's number within its VOB.
    public let cellID: UInt8
    let startSector: UInt32
    let endSector: UInt32
    /// The first sector of each VOBU, counted from the start of the title VOBs.
    let vobuStarts: [UInt32]
    /// When each VOBU starts, in seconds from the start of the cell.
    let vobuSeconds: [Double]
    /// How long the cell plays, in seconds.
    let seconds: Double

    /// A cell from `startSector` to `endSector` (both inclusive) whose VOBUs start at
    /// `vobuStarts`, `vobuSeconds` into a cell that plays for `seconds`.
    public init(vobID: UInt16, cellID: UInt8, startSector: UInt32, endSector: UInt32,
                vobuStarts: [UInt32], vobuSeconds: [Double], seconds: Double) {
        self.vobID = vobID
        self.cellID = cellID
        self.startSector = startSector
        self.endSector = endSector
        self.vobuStarts = vobuStarts
        self.vobuSeconds = vobuSeconds
        self.seconds = seconds
    }
}

/// The sizes of one title set after a shrink, in sectors.
public struct DVDVideoVTSLayout: Sendable, Equatable {
    let vtsNumber: Int
    let ifoSectors: UInt32
    /// The menu VOB's size.
    public let menuVobSectors: UInt32
    /// The title VOBs' size.
    public let titleVobSectors: UInt32
    var totalVTSSectors: UInt32 {
        (ifoSectors * 2) + menuVobSectors + titleVobSectors
    }
}

/// Rewrites the sector addresses in DVD-Video navigation packs and IFO tables after title VOBs
/// change size, and re-encodes cells with ffmpeg for the DVD-9 to DVD-5 shrink. The navigation
/// packs are in `DVDVideoIFORelinker+NavPacks.swift`, the title set tables in
/// `DVDVideoIFORelinker+Tables.swift`.
public enum DVDVideoIFORelinker {
    static let sectorBytes = 2048
    /// Spec limit per VOB file: 1 GiB minus 32 KiB (524,272 sectors)
    static let maxSingleVOBBytes = 524_272 * 2048

    // MARK: - Big-Endian Helpers

    static func readUInt16BE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= bytes.count else { return 0 }
        return (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    /// The big-endian `UInt32` at `offset`, or 0 when it runs past the end.
    public static func readUInt32BE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= bytes.count else { return 0 }
        return (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    /// Writes `value` big-endian at `offset`; does nothing when it would run past the end.
    public static func writeUInt16BE(_ value: UInt16, into bytes: inout [UInt8], at offset: Int) {
        guard offset >= 0, offset + 2 <= bytes.count else { return }
        bytes[offset] = UInt8((value >> 8) & 0xFF)
        bytes[offset + 1] = UInt8(value & 0xFF)
    }

    /// Writes `value` big-endian at `offset`; does nothing when it would run past the end.
    public static func writeUInt32BE(_ value: UInt32, into bytes: inout [UInt8], at offset: Int) {
        guard offset >= 0, offset + 4 <= bytes.count else { return }
        bytes[offset] = UInt8((value >> 24) & 0xFF)
        bytes[offset + 1] = UInt8((value >> 16) & 0xFF)
        bytes[offset + 2] = UInt8((value >> 8) & 0xFF)
        bytes[offset + 3] = UInt8(value & 0xFF)
    }

    // MARK: - Navigation Packs (NV_PCK)

    /// Returns true if the 2048-byte pack at `packOffset` is a DVD-Video NV_PCK (PCI + DSI).
    static func isNavigationPack(_ bytes: [UInt8], at packOffset: Int) -> Bool {
        guard packOffset + sectorBytes <= bytes.count else { return false }
        // MPEG-2 Pack start code 0x000001BA + System header 0x000001BB at +14 + Private Stream 2 (PCI) 0x000001BF at +38
        return bytes[packOffset] == 0x00 && bytes[packOffset + 1] == 0x00
            && bytes[packOffset + 2] == 0x01 && bytes[packOffset + 3] == 0xBA
            && bytes[packOffset + 38] == 0x00 && bytes[packOffset + 39] == 0x00
            && bytes[packOffset + 40] == 0x01 && bytes[packOffset + 41] == 0xBF
            && bytes[packOffset + 0x0400] == 0x00 && bytes[packOffset + 0x0401] == 0x00
            && bytes[packOffset + 0x0402] == 0x01 && bytes[packOffset + 0x0403] == 0xBF
    }

    // MARK: - Video Manager

    /// Updates `VIDEO_TS.IFO` (`VMG_EA` and `TT_SRPT` `VTS_N_SA` start sectors) to match the relinked VTS sizes.
    static func relinkVideoManagerIFO(
        vmgIfoData: Data,
        vmgMenuVobSectors: UInt32,
        vtsLayouts: [DVDVideoVTSLayout]
    ) -> Data {
        var bytes = [UInt8](vmgIfoData)
        guard bytes.count >= sectorBytes else { return vmgIfoData }

        let vmgIfoSectors = UInt32((bytes.count + sectorBytes - 1) / sectorBytes)
        var vtsStartSectorByNumber: [Int: UInt32] = [:]
        var cursorSector = (vmgIfoSectors * 2) + vmgMenuVobSectors

        for layout in vtsLayouts.sorted(by: { $0.vtsNumber < $1.vtsNumber }) {
            vtsStartSectorByNumber[layout.vtsNumber] = cursorSector
            cursorSector += layout.totalVTSSectors
        }

        let totalVolumeSectors = max(cursorSector, vmgIfoSectors)
        writeUInt32BE(totalVolumeSectors - 1, into: &bytes, at: 0x000C) // VMG_EA
        writeUInt32BE(vmgMenuVobSectors > 0 ? vmgIfoSectors : 0, into: &bytes, at: 0x00C0) // VMGM_VOBS

        let ttSrptSector = readUInt32BE(bytes, at: 0x00C4)
        if ttSrptSector > 0 && Int(ttSrptSector) * sectorBytes + 8 <= bytes.count {
            let tableBase = Int(ttSrptSector) * sectorBytes
            let numTitles = Int(readUInt16BE(bytes, at: tableBase))
            for tIdx in 0..<numTitles {
                let entryOff = tableBase + 8 + (tIdx * 12)
                guard entryOff + 12 <= bytes.count else { break }
                let vtsNum = Int(bytes[entryOff + 6])
                if let startSec = vtsStartSectorByNumber[vtsNum] {
                    writeUInt32BE(startSec, into: &bytes, at: entryOff + 8) // VTS_N_SA
                }
            }
        }

        return Data(bytes)
    }

    // MARK: - ffmpeg Re-encode

    static func locateFFmpegExecutable() -> URL? {
        for candidate in ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg", "/usr/bin/ffmpeg"] {
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return URL(fileURLWithPath: candidate)
            }
        }
        return nil
    }

    /// Re-encodes one cell (`input`, an ffmpeg URL that reads just its sectors) to
    /// `videoKbps` MPEG-2 with `-f dvd`, which starts each VOBU with an empty NV_PCK, and copies
    /// every audio (AC-3, DTS, LPCM) and subpicture stream unchanged. Frame times pass through,
    /// so the cell keeps its frame count. MPEG-2 has no hardware encoder on the Mac, so this stays
    /// on ffmpeg's software encoder, on every core (`-threads 0`) at user-initiated QoS.
    static func transcodeCell(ffmpegURL: URL, input: String, output: URL, videoKbps: Int, maxKbps: Int) throws {
        let proc = Process()
        proc.executableURL = ffmpegURL
        proc.qualityOfService = .userInitiated
        proc.arguments = [
            "-y", "-nostdin",
            "-hide_banner",
            "-loglevel", "error",
            "-probesize", "50M",
            "-analyzeduration", "30000000",
            "-i", input,
            "-map", "0:v:0",
            "-map", "0:a?",
            "-map", "0:s?",
            "-c:v", "mpeg2video",
            "-threads", "0",
            "-fps_mode", "passthrough",
            "-b:v", "\(videoKbps)k",
            "-maxrate", "\(max(videoKbps, maxKbps))k",
            "-bufsize", "1835k",
            "-g", "15",
            "-bf", "2",
            "-c:a", "copy",
            "-c:s", "copy",
            "-f", "dvd",
            "-muxrate", "10080000",
            "-packetsize", "2048",
            output.path
        ]
        try proc.run()
        proc.waitUntilExit()
        guard proc.terminationStatus == 0 else {
            throw VideoShrinkError.transcodeFailed(exitCode: proc.terminationStatus)
        }
    }
}
