import Accelerate
import Foundation

// MARK: - Track Feeds

/// One project track, streamed from its file as the render reaches it. The layout fixes the
/// track's length: a file that ends early is padded with silence, and samples past the length
/// are never read.
final class TrackFeed {
    private let stream: RedBookSampleStream
    private let length: Int64
    private var fileEnded = false
    /// The next sample frame this feed hands out, counted from the track's start.
    private(set) var position: Int64 = 0

    init(url: URL, length: Int64) throws {
        stream = try RedBookSampleStream(url: url, mastering: true)
        self.length = length
    }

    /// Fills `out` (room for `2 * sampleFrames` floats) with the next `sampleFrames` sample frames.
    func read(into out: UnsafeMutablePointer<Float>, sampleFrames frames: Int) throws {
        let wanted = Int(max(0, min(Int64(frames), length - position)))
        var got = 0
        if wanted > 0, !fileEnded {
            got = try stream.read(into: out, sampleFrames: wanted)
            if got < wanted { fileEnded = true }
        }
        if got < frames { vDSP_vclr(out + got * 2, 1, vDSP_Length((frames - got) * 2)) }
        position += Int64(frames)
    }

    /// Reads and drops sample frames up to `target`, through `scratch` (room for `capacity`
    /// sample frames).
    func skip(to target: Int64, using scratch: UnsafeMutablePointer<Float>, capacity: Int) throws {
        while position < target {
            try read(into: scratch, sampleFrames: Int(min(Int64(capacity), target - position)))
        }
    }
}

// MARK: - Mix Buffers

/// The render's working memory, allocated once per render: the mix of one chunk, the track
/// being added to it, a gain per sample frame, and the 16-bit output. Samples are interleaved stereo
/// `Float` in 16-bit units, so a CD-format source at unity gain comes out bit for bit.
///
/// Frames where a gain other than unity (or silence) was applied get TPDF dither before they
/// are rounded to 16 bits: two uniform values of one step each, subtracted, so the rounding
/// error is noise instead of distortion that follows the music. Unity frames are left alone,
/// which keeps DTS-CD and other bit-exact sources intact. The noise comes from a fixed-seed
/// generator, so the same project renders to the same bytes every time.
final class MixBuffers {
    /// How many sample frames each buffer holds.
    let sampleFrames: Int
    let mix: UnsafeMutablePointer<Float>
    let scratch: UnsafeMutablePointer<Float>
    let gains: UnsafeMutablePointer<Float>
    private let pcm: UnsafeMutablePointer<Int16>
    /// 1 for a frame of the current chunk that had gain applied, else 0.
    private let dithered: UnsafeMutablePointer<UInt8>
    private var noiseState: UInt64 = 0x4B52_4F55_544F_4E31

    init(sampleFrames frames: Int) {
        self.sampleFrames = frames
        mix = .allocate(capacity: frames * 2)
        scratch = .allocate(capacity: frames * 2)
        gains = .allocate(capacity: frames)
        pcm = .allocate(capacity: frames * 2)
        dithered = .allocate(capacity: frames)
        dithered.initialize(repeating: 0, count: frames)
        mix.initialize(repeating: 0, count: frames * 2)
        scratch.initialize(repeating: 0, count: frames * 2)
        gains.initialize(repeating: 1, count: frames)
        pcm.initialize(repeating: 0, count: frames * 2)
    }

    deinit {
        mix.deallocate()
        scratch.deallocate()
        gains.deallocate()
        pcm.deallocate()
        dithered.deallocate()
    }

    /// Silences the first `count` sample frames of the mix.
    func clear(sampleFrames count: Int) {
        vDSP_vclr(mix, 1, vDSP_Length(count * 2))
        dithered.update(repeating: 0, count: count)
    }

    /// Adds `scratch` to the mix from sample frame `offset`, at unity gain.
    func add(at offset: Int, sampleFrames count: Int) {
        let dst = mix + offset * 2
        vDSP_vadd(scratch, 1, dst, 1, dst, 1, vDSP_Length(count * 2))
    }

    /// Adds `scratch` times `gains` (one per sample frame, both channels) to the mix from sample
    /// frame `offset`.
    func addScaled(at offset: Int, sampleFrames count: Int) {
        let dst = mix + offset * 2
        vDSP_vma(scratch, 2, gains, 1, dst, 2, dst, 2, vDSP_Length(count))
        vDSP_vma(scratch + 1, 2, gains, 1, dst + 1, 2, dst + 1, 2, vDSP_Length(count))
        for k in 0..<count where gains[k] != 1 && gains[k] != 0 { dithered[offset + k] = 1 }
    }

    /// One TPDF dither value in -1...1 steps (the difference of two uniform values in 0..<1).
    private func tpdf() -> Float {
        func uniform() -> Float {
            noiseState ^= noiseState << 13
            noiseState ^= noiseState >> 7
            noiseState ^= noiseState << 17
            return Float(noiseState >> 40) / Float(1 << 24)
        }
        return uniform() - uniform()
    }

    /// The first `count` sample frames of the mix as 16-bit little-endian PCM: dithered where gain was
    /// applied, clipped to full scale and rounded to the nearest sample. Valid until the next call.
    func quantized(sampleFrames count: Int) -> UnsafeRawBufferPointer {
        for k in 0..<count where dithered[k] != 0 {
            mix[k * 2] += tpdf()
            mix[k * 2 + 1] += tpdf()
        }
        var lowest: Float = -32_768
        var highest: Float = 32_767
        let n = vDSP_Length(count * 2)
        vDSP_vclip(mix, 1, &lowest, &highest, mix, 1, n)
        vDSP_vfixr16(mix, 1, pcm, 1, n)
        #if _endian(big)
        for k in 0..<(count * 2) { pcm[k] = pcm[k].littleEndian }
        #endif
        return UnsafeRawBufferPointer(start: pcm, count: count * 4)
    }
}
