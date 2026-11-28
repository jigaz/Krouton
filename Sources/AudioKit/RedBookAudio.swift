import Foundation
import OpticalCore

// MARK: - CD-Text Packs, Timecodes and Cue Sheets

/// One 18-byte CD-Text pack, as `RedBookAudio.buildCDTextPacks` builds it.
public struct CDTextPack: Sendable, Equatable {
    /// The pack type: 0x80 title, 0x81 performer, 0x8E UPC/ISRC.
    public let packType: UInt8
    /// 0 for the album, 1 to 99 for a track.
    public let trackNumber: UInt8
    let sequenceNumber: UInt8
    let blockAndCharPos: UInt8
    let payload12Bytes: [UInt8]
    /// The pack's CRC-16 (CCITT polynomial 0x1021, inverted).
    public let crc16Inverted: UInt16

    /// The pack as 18 bytes: header, payload, CRC.
    public var raw18Bytes: [UInt8] {
        var bytes: [UInt8] = [packType, trackNumber, sequenceNumber, blockAndCharPos]
        bytes.append(contentsOf: payload12Bytes.prefix(12))
        while bytes.count < 16 { bytes.append(0) }
        bytes.append(UInt8((crc16Inverted >> 8) & 0xFF))
        bytes.append(UInt8(crc16Inverted & 0xFF))
        return bytes
    }
}

/// Audio CD helpers: timecodes, crossfade gains, CD-Text packs and cue sheets.
public struct RedBookAudio {
    /// The module version krouton-verify checks.
    public static let version = "0.1.0-alpha.1"

    /// A CD frame count (75 a second) as MM:SS:FF.
    public static func formatFramesToMMSSFF(_ totalFrames: Int64) -> String {
        let clamped = max(0, totalFrames)
        let ff = clamped % 75
        let totalSeconds = clamped / 75
        let ss = totalSeconds % 60
        let mm = totalSeconds / 60
        return String(format: "%02d:%02d:%02d", mm, ss, ff)
    }

    /// Equal-power crossfade gains at progress `t` (0…1): fadeOut² + fadeIn² = 1.
    public static func equalPowerCrossfadeGains(progress t: Double) -> (fadeOut: Double, fadeIn: Double) {
        let clamped = max(0.0, min(1.0, t))
        let angle = clamped * (.pi / 2.0)
        return (cos(angle), sin(angle))
    }

    /// The CD-Text pack CRC over the first 16 bytes: CRC-16 CCITT (polynomial 0x1021, initial 0),
    /// inverted.
    public static func computeCDTextInvertedCRC16(_ headerAndPayload16Bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0x0000
        for byte in headerAndPayload16Bytes.prefix(16) {
            crc ^= UInt16(byte) << 8
            for _ in 0..<8 {
                if (crc & 0x8000) != 0 {
                    crc = (crc << 1) ^ 0x1021
                } else {
                    crc <<= 1
                }
            }
        }
        return ~crc
    }

    /// Packs one string into 18-byte CD-Text packs, each string padded to a pack boundary and
    /// the character position always 0. A real block needs `CDTextBlockCompiler`, which packs all
    /// strings of a type together; only krouton-verify calls this.
    public static func buildCDTextPacks(
        packType: UInt8,
        trackNumber: UInt8,
        text: String,
        startSequence: UInt8 = 0
    ) -> [CDTextPack] {
        let clean = CDTextSanitizer.sanitize(text)
        var nullTerminated = Array(clean.utf8)
        nullTerminated.append(0x00)

        var packs: [CDTextPack] = []
        var seq = startSequence
        var idx = 0

        while idx < nullTerminated.count {
            let chunkEnd = min(idx + 12, nullTerminated.count)
            var payload = Array(nullTerminated[idx..<chunkEnd])
            while payload.count < 12 { payload.append(0x00) }

            let headerAndPayload: [UInt8] = [packType, trackNumber, seq, 0x00] + payload
            let crc = computeCDTextInvertedCRC16(headerAndPayload)
            packs.append(
                CDTextPack(
                    packType: packType,
                    trackNumber: trackNumber,
                    sequenceNumber: seq,
                    blockAndCharPos: 0x00,
                    payload12Bytes: payload,
                    crc16Inverted: crc
                )
            )
            seq &+= 1
            idx += 12
        }
        return packs
    }

    /// A cue sheet for `tracks` in one BINARY file: CATALOG, TITLE and PERFORMER, then per track
    /// its ISRC, FLAGS (DCP, PRE), INDEX 00 for a pause and INDEX 01. The app uses
    /// `AudioProject.compileCueSheet()` and falls back to this.
    public static func compileRedBookCueSheet(
        albumTitle: String,
        albumPerformer: String,
        mcnCatalog: String = "",
        masterBinFilename: String = "KROUTON_AUDIO_MASTER.BIN",
        tracks: [RedBookTrack]
    ) -> String {
        var lines: [String] = []
        let cleanMCN = CDTextSanitizer.sanitizeMCN(mcnCatalog)
        if cleanMCN.count == 13 {
            lines.append("CATALOG \(cleanMCN)")
        }
        lines.append("TITLE \"\(CDTextSanitizer.sanitize(albumTitle))\"")
        lines.append("PERFORMER \"\(CDTextSanitizer.sanitize(albumPerformer))\"")
        lines.append("FILE \"\(masterBinFilename)\" BINARY")

        var cursorFrames: Int64 = 0
        for (idx, cube) in tracks.enumerated() {
            let trackNum = idx + 1
            lines.append(String(format: "  TRACK %02d AUDIO", trackNum))
            lines.append("    TITLE \"\(CDTextSanitizer.sanitize(cube.title))\"")
            lines.append("    PERFORMER \"\(CDTextSanitizer.sanitize(cube.performer))\"")

            let cleanISRC = CDTextSanitizer.sanitizeISRC(cube.isrcCode)
            if cleanISRC.count == 12 {
                lines.append("    ISRC \(cleanISRC)")
            }

            var flags: [String] = []
            if cube.copyPermittedSCMS { flags.append("DCP") }
            if cube.preEmphasisEnabled { flags.append("PRE") }
            if !flags.isEmpty {
                lines.append("    FLAGS \(flags.joined(separator: " "))")
            }

            let pregapFrames = Int64((max(0.0, cube.preGapSeconds) * 75.0).rounded())
            if pregapFrames > 0 {
                lines.append("    INDEX 00 \(formatFramesToMMSSFF(cursorFrames))")
                cursorFrames += pregapFrames
            }
            lines.append("    INDEX 01 \(formatFramesToMMSSFF(cursorFrames))")
            let audioFrames = Int64((max(0.0, cube.durationSeconds) * 75.0).rounded())
            cursorFrames += audioFrames
        }

        return lines.joined(separator: "\n") + "\n"
    }
}
