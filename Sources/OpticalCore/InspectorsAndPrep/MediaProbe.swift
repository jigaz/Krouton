import Foundation

// MARK: - Media File Descriptions

/// The decode path `MediaProbe` names for a file type. The raw values are display text.
public enum DecoderPath: String, Sendable {
    case videoToolboxASIC = "Apple Silicon VideoToolbox ASIC (Zero-Copy GPU)"
    case hybridDemuxVT = "Container Stream Demux -> VideoToolbox Hardware"
    case accelerateSIMD = "Apple Accelerate vDSP / ARM64 NEON SIMD"
    case coreAudioHardware = "CoreAudio / AudioToolbox ExtAudioFile"
    case bitstreamPassthrough = "Direct Optical Bitstream Passthrough (Zero Re-encode)"
}

/// What `MediaProbe.probeFile` says about a file type, for the video workspace's
/// badges.
public struct MediaProbeResult: Identifiable, Hashable, Sendable {
    public let id = UUID()
    /// The file's extension, upper case.
    public let fileExtension: String
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    let containerFormat: String
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    let videoCodecName: String?
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    let audioCodecName: String
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    let subtitleSummary: String?
    /// The decode path named for this file type.
    public let accelerationTier: DecoderPath
    /// A short badge for the file row.
    public let shortHardwareBadge: String
    /// True when the named decode path uses hardware.
    public let isHardwareAccelerated: Bool
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    let targetMasteringPipeline: String

    public init(
        fileExtension: String,
        containerFormat: String,
        videoCodecName: String?,
        audioCodecName: String,
        subtitleSummary: String?,
        accelerationTier: DecoderPath,
        shortHardwareBadge: String,
        isHardwareAccelerated: Bool,
        targetMasteringPipeline: String
    ) {
        self.fileExtension = fileExtension
        self.containerFormat = containerFormat
        self.videoCodecName = videoCodecName
        self.audioCodecName = audioCodecName
        self.subtitleSummary = subtitleSummary
        self.accelerationTier = accelerationTier
        self.shortHardwareBadge = shortHardwareBadge
        self.isHardwareAccelerated = isHardwareAccelerated
        self.targetMasteringPipeline = targetMasteringPipeline
    }
}

/// Describes media files by extension for the video workspace.
public enum MediaProbe {

    /// What the file name alone says about a media file: its container, from the extension.
    /// Nothing is opened, so the codecs, captions and decoding path are not known and are left
    /// empty (`videoCodecName` and `subtitleSummary` nil, `audioCodecName` "Not probed",
    /// `isHardwareAccelerated` false). `accelerationTier` is only the family of file.
    public static func probeFile(_ url: URL) -> MediaProbeResult {
        let ext = url.pathExtension.lowercased()
        let (container, tier) = containerByExtension(ext)
        return MediaProbeResult(
            fileExtension: ext.isEmpty ? "MEDIA" : ext.uppercased(),
            containerFormat: container,
            videoCodecName: nil,
            audioCodecName: "Not probed",
            subtitleSummary: nil,
            accelerationTier: tier,
            shortHardwareBadge: "\(container) (codecs not probed)",
            isHardwareAccelerated: false,
            targetMasteringPipeline: "Not determined"
        )
    }

    static func containerByExtension(_ ext: String) -> (container: String, tier: DecoderPath) {
        switch ext {
        case "mov": return ("QuickTime movie", .videoToolboxASIC)
        case "mxf": return ("MXF file", .videoToolboxASIC)
        case "mp4", "m4v": return ("MPEG-4 file", .videoToolboxASIC)
        case "mkv": return ("Matroska file", .hybridDemuxVT)
        case "webm": return ("WebM file", .hybridDemuxVT)
        case "m2ts", "mts", "ts": return ("MPEG transport stream", .hybridDemuxVT)
        case "vob", "mpg", "mpeg", "m2v", "evo": return ("MPEG program stream", .bitstreamPassthrough)
        case "avi", "wmv", "asf", "flv", "divx", "dv", "ogv", "rmvb": return ("\(ext.uppercased()) file", .accelerateSIMD)
        case "flac", "ape", "wv", "tta", "shn": return ("\(ext.uppercased()) lossless audio", .accelerateSIMD)
        case "dsf", "dff": return ("\(ext.uppercased()) DSD audio", .accelerateSIMD)
        case "wav", "aiff", "aif", "caf", "alac": return ("\(ext.uppercased()) audio", .coreAudioHardware)
        case "ac3", "eac3", "thd", "mlp", "dts", "dtshd": return ("\(ext.uppercased()) audio bitstream", .bitstreamPassthrough)
        default: return (ext.isEmpty ? "Media file" : "\(ext.uppercased()) file", .coreAudioHardware)
        }
    }
}
