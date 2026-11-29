import CoreMedia
import Foundation
import VideoToolbox

// MARK: - Media Engine

/// What the Mac's media engine can do, asked of VideoToolbox once per launch. Apple silicon
/// Macs, and most Intel Macs (Quick Sync or the T2), have hardware H.264; most virtual machines
/// (CI runners among them) don't, and then every encode stays on ffmpeg's software codecs.
enum VideoHardware {
    /// A hardware H.264 encoder answers: the same check ffmpeg's `-allow_sw 0` makes, so
    /// `h264_videotoolbox` is only asked for when it can open.
    static let hasH264Encoder: Bool = {
        let specification = [kVTVideoEncoderSpecification_RequireHardwareAcceleratedVideoEncoder as String: true] as CFDictionary
        var session: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: nil, width: 1920, height: 1080, codecType: kCMVideoCodecType_H264,
            encoderSpecification: specification, imageBufferAttributes: nil, compressedDataAllocator: nil,
            outputCallback: nil, refcon: nil, compressionSessionOut: &session)
        guard status == 0, let session else { return false }
        VTCompressionSessionInvalidate(session)
        return true
    }()

    /// H.264 decodes in hardware; ffmpeg's `-hwaccel videotoolbox` then takes other codecs the
    /// engine knows (HEVC, ProRes on recent Macs) the same way, and decodes the rest in software.
    static let hasH264Decoder: Bool = VTIsHardwareDecodeSupported(kCMVideoCodecType_H264)
}
