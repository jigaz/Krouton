import Accelerate
import AudioToolbox
import Foundation

// MARK: - Streaming Decode to CD Audio

/// Why a file couldn't be streamed. `AudioDiscRenderer` turns it into `AudioRenderError.decodeFailed`.
struct RedBookStreamError: Error, Equatable {
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    let status: OSStatus
}

/// Reads an audio file as CD audio, a chunk at a time, through a buffer it reuses: 44.1 kHz,
/// stereo, `Float` samples interleaved left/right in 16-bit units (-32,768 to 32,767). Nothing
/// holds the whole track, so rendering a disc needs a few hundred kilobytes per sounding track
/// instead of the whole decoded file.
///
/// ExtAudioFile (Core Audio's file reader and converter) does the decoding and the sample-rate
/// conversion, at its best quality when `mastering` is set. A WAV already in CD format is read
/// as its own 16-bit samples with no converter in between, so its bits come through unchanged
/// (DTS-CD hides its stream in them).
final class RedBookSampleStream {
    static let sampleRate = 44_100.0

    private let file: ExtAudioFileRef
    /// 1 for a mono file (spread to both channels here), else 2.
    private let channels: Int
    private let scratchFrames: Int
    private let intScratch: UnsafeMutablePointer<Int16>?
    private let floatScratch: UnsafeMutablePointer<Float>?
    /// The file's length in its own sample frames, and its own sample rate.
    let fileSampleFrames: Int64
    let fileSampleRate: Double

    /// Opens `url`. `mastering` asks the converter for its slowest, cleanest sample-rate conversion
    /// (for the burn); leave it off for previews.
    init(url: URL, mastering: Bool, chunkFrames: Int = 16_384) throws {
        var ref: ExtAudioFileRef?
        let openStatus = ExtAudioFileOpenURL(url as CFURL, &ref)
        guard openStatus == noErr, let opened = ref else { throw RedBookStreamError(status: openStatus) }
        file = opened

        var fileFormat = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var lengthFrames: Int64 = 0
        var lengthSize = UInt32(MemoryLayout<Int64>.size)
        let formatStatus = ExtAudioFileGetProperty(opened, kExtAudioFileProperty_FileDataFormat, &size, &fileFormat)
        let lengthStatus = ExtAudioFileGetProperty(opened, kExtAudioFileProperty_FileLengthFrames, &lengthSize, &lengthFrames)
        fileSampleFrames = lengthStatus == noErr ? max(0, lengthFrames) : 0
        fileSampleRate = fileFormat.mSampleRate

        let integer = formatStatus == noErr && AudioDiscRenderer.isRedBookWAV(url)
        let channelCount = integer || fileFormat.mChannelsPerFrame != 1 ? 2 : 1
        channels = channelCount
        let bytesPerSample: UInt32 = integer ? 2 : 4
        var client = AudioStreamBasicDescription(
            mSampleRate: Self.sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: (integer ? kAudioFormatFlagIsSignedInteger : kAudioFormatFlagIsFloat) | kAudioFormatFlagIsPacked,
            mBytesPerPacket: bytesPerSample * UInt32(channelCount), mFramesPerPacket: 1,
            mBytesPerFrame: bytesPerSample * UInt32(channelCount), mChannelsPerFrame: UInt32(channelCount),
            mBitsPerChannel: bytesPerSample * 8, mReserved: 0)
        let clientStatus = ExtAudioFileSetProperty(
            opened, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &client)
        guard formatStatus == noErr, clientStatus == noErr else {
            ExtAudioFileDispose(opened)
            throw RedBookStreamError(status: clientStatus != noErr ? clientStatus : formatStatus)
        }
        if mastering, !integer { Self.useMasteringConversion(opened) }

        let frames = max(1, chunkFrames)
        scratchFrames = frames
        if integer {
            let buffer = UnsafeMutablePointer<Int16>.allocate(capacity: frames * 2)
            buffer.initialize(repeating: 0, count: frames * 2)
            intScratch = buffer
            floatScratch = nil
        } else {
            let buffer = UnsafeMutablePointer<Float>.allocate(capacity: frames * channelCount)
            buffer.initialize(repeating: 0, count: frames * channelCount)
            floatScratch = buffer
            intScratch = nil
        }
    }

    deinit {
        ExtAudioFileDispose(file)
        intScratch?.deallocate()
        floatScratch?.deallocate()
    }

    /// Moves the read position to `frame`, counted in the file's own frames (ExtAudioFileSeek's unit).
    func seek(toFileFrame frame: Int64) throws {
        let status = ExtAudioFileSeek(file, max(0, frame))
        guard status == noErr else { throw RedBookStreamError(status: status) }
    }

    /// Fills `out` (room for `2 * sampleFrames` floats) with the next `sampleFrames` stereo sample
    /// frames and returns how many it read: fewer only at the end of the file.
    func read(into out: UnsafeMutablePointer<Float>, sampleFrames frames: Int) throws -> Int {
        var done = 0
        while done < frames {
            let want = min(frames - done, scratchFrames)
            var got = UInt32(want)
            let raw: UnsafeMutableRawPointer? = intScratch.map { UnsafeMutableRawPointer($0) }
                ?? floatScratch.map { UnsafeMutableRawPointer($0) }
            let bytes = want * channels * (intScratch != nil ? 2 : 4)
            var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                mNumberChannels: UInt32(channels), mDataByteSize: UInt32(bytes), mData: raw))
            let status = ExtAudioFileRead(file, &got, &list)
            guard status == noErr else { throw RedBookStreamError(status: status) }
            let n = Int(got)
            if n == 0 { break }
            let dst = out + done * 2
            if let ints = intScratch {
                vDSP_vflt16(ints, 1, dst, 1, vDSP_Length(n * 2))
            } else if let floats = floatScratch {
                var scale: Float = 32_768
                if channels == 2 {
                    vDSP_vsmul(floats, 1, &scale, dst, 1, vDSP_Length(n * 2))
                } else {
                    vDSP_vsmul(floats, 1, &scale, dst, 2, vDSP_Length(n))
                    vDSP_vsmul(floats, 1, &scale, dst + 1, 2, vDSP_Length(n))
                }
            }
            done += n
        }
        return done
    }

    /// Asks the file's converter for mastering-quality sample-rate conversion. Without a converter
    /// (the file is already 44.1 kHz float) there is nothing to set.
    private static func useMasteringConversion(_ file: ExtAudioFileRef) {
        var converter: AudioConverterRef?
        var size = UInt32(MemoryLayout<AudioConverterRef?>.size)
        guard ExtAudioFileGetProperty(file, kExtAudioFileProperty_AudioConverter, &size, &converter) == noErr,
              let converter else { return }
        var quality = UInt32(kAudioConverterQuality_Max)
        var complexity = UInt32(kAudioConverterSampleRateConverterComplexity_Mastering)
        let u32 = UInt32(MemoryLayout<UInt32>.size)
        _ = AudioConverterSetProperty(converter, kAudioConverterSampleRateConverterComplexity, u32, &complexity)
        _ = AudioConverterSetProperty(converter, kAudioConverterSampleRateConverterQuality, u32, &quality)
        // Setting the configuration to nil makes ExtAudioFile pick up the converter's new settings.
        // A null CFPropertyListRef, spelled as a plain pointer so no object reference is formed.
        var config: OpaquePointer?
        _ = ExtAudioFileSetProperty(file, kExtAudioFileProperty_ConverterConfig,
                                    UInt32(MemoryLayout<OpaquePointer?>.size), &config)
    }
}

// MARK: - Preview Windows

extension StereoPCM {
    /// The first (or, with `fromEnd`, the last) `seconds` of `url` as 44.1 kHz stereo in -1...1,
    /// converted by Core Audio whatever the file's own rate, so a preview plays at the right pitch.
    public static func window(of url: URL, seconds: Double, fromEnd: Bool) throws -> StereoPCM {
        let stream = try RedBookSampleStream(url: url, mastering: false)
        let rate = stream.fileSampleRate > 0 ? stream.fileSampleRate : RedBookSampleStream.sampleRate
        let wantedFileSampleFrames = min(stream.fileSampleFrames, Int64((max(0, seconds) * rate).rounded()))
        if fromEnd { try stream.seek(toFileFrame: stream.fileSampleFrames - wantedFileSampleFrames) }
        // A little room for the converter's rounding; `read` stops at the end of the file.
        let capacity = Int((Double(wantedFileSampleFrames) * RedBookSampleStream.sampleRate / rate).rounded(.up)) + 64
        guard capacity > 64 else { return StereoPCM(left: [], right: []) }
        let interleaved = UnsafeMutablePointer<Float>.allocate(capacity: capacity * 2)
        defer { interleaved.deallocate() }
        let frames = try stream.read(into: interleaved, sampleFrames: fromEnd ? capacity : capacity - 64)
        var scale: Float = 1 / 32_768
        var left = [Float](repeating: 0, count: frames)
        var right = [Float](repeating: 0, count: frames)
        left.withUnsafeMutableBufferPointer { l in
            right.withUnsafeMutableBufferPointer { r in
                guard let lBase = l.baseAddress, let rBase = r.baseAddress, frames > 0 else { return }
                vDSP_vsmul(interleaved, 2, &scale, lBase, 1, vDSP_Length(frames))
                vDSP_vsmul(interleaved + 1, 2, &scale, rBase, 1, vDSP_Length(frames))
            }
        }
        return StereoPCM(left: left, right: right)
    }
}

// MARK: - Test Signals

extension RedBookAudio {
    /// Writes a WAV file of a 440 Hz stereo sine tone, for tests of the decoder.
    public static func synthesizeTestToneWAV(at url: URL, durationSeconds: Double = 0.20) throws {
        let sampleRate: Int = 44_100
        let numFrames = max(588, Int(Double(sampleRate) * durationSeconds))
        let dataByteCount = numFrames * 4
        var wav = Data()
        wav.reserveCapacity(44 + dataByteCount)

        wav.append(contentsOf: Array("RIFF".utf8))
        var chunkSize = UInt32(36 + dataByteCount).littleEndian
        withUnsafeBytes(of: &chunkSize) { wav.append(contentsOf: $0) }
        wav.append(contentsOf: Array("WAVEfmt ".utf8))
        var subchunk1Size = UInt32(16).littleEndian
        withUnsafeBytes(of: &subchunk1Size) { wav.append(contentsOf: $0) }
        var audioFormat = UInt16(1).littleEndian
        var numChannels = UInt16(2).littleEndian
        var srLE = UInt32(sampleRate).littleEndian
        var byteRate = UInt32(sampleRate * 4).littleEndian
        var blockAlign = UInt16(4).littleEndian
        var bitsPerSample = UInt16(16).littleEndian
        withUnsafeBytes(of: &audioFormat) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: &numChannels) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: &srLE) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: &byteRate) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: &blockAlign) { wav.append(contentsOf: $0) }
        withUnsafeBytes(of: &bitsPerSample) { wav.append(contentsOf: $0) }
        wav.append(contentsOf: Array("data".utf8))
        var subchunk2Size = UInt32(dataByteCount).littleEndian
        withUnsafeBytes(of: &subchunk2Size) { wav.append(contentsOf: $0) }

        for i in 0..<numFrames {
            let sample = Int16(sin(2.0 * Double.pi * 440.0 * Double(i) / Double(sampleRate)) * 12_000.0)
            var le = sample.littleEndian
            withUnsafeBytes(of: &le) {
                wav.append(contentsOf: $0)
                wav.append(contentsOf: $0)
            }
        }
        try wav.write(to: url, options: .atomic)
    }
}
