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

    /// Fills `out` (room for `2 * frames` floats) with the next `frames` frames.
    func read(into out: UnsafeMutablePointer<Float>, frames: Int) throws {
        let wanted = Int(max(0, min(Int64(frames), length - position)))
        var got = 0
        if wanted > 0, !fileEnded {
            got = try stream.read(into: out, frames: wanted)
            if got < wanted { fileEnded = true }
        }
        if got < frames { vDSP_vclr(out + got * 2, 1, vDSP_Length((frames - got) * 2)) }
        position += Int64(frames)
    }

    /// Reads and drops frames up to `target`, through `scratch` (room for `capacity` frames).
    func skip(to target: Int64, using scratch: UnsafeMutablePointer<Float>, capacity: Int) throws {
        while position < target {
            try read(into: scratch, frames: Int(min(Int64(capacity), target - position)))
        }
    }
}

// MARK: - Mix Buffers

/// The render's working memory, allocated once per render: the mix of one chunk, the track
/// being added to it, a gain per frame, and the 16-bit output. Samples are interleaved stereo
/// `Float` in 16-bit units, so a CD-format source at unity gain comes out bit for bit.
final class MixBuffers {
    let frames: Int
    let mix: UnsafeMutablePointer<Float>
    let scratch: UnsafeMutablePointer<Float>
    let gains: UnsafeMutablePointer<Float>
    private let pcm: UnsafeMutablePointer<Int16>

    init(frames: Int) {
        self.frames = frames
        mix = .allocate(capacity: frames * 2)
        scratch = .allocate(capacity: frames * 2)
        gains = .allocate(capacity: frames)
        pcm = .allocate(capacity: frames * 2)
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
    }

    /// Silences the first `frames` frames of the mix.
    func clear(frames count: Int) {
        vDSP_vclr(mix, 1, vDSP_Length(count * 2))
    }

    /// Adds `scratch` to the mix from frame `offset`, at unity gain.
    func add(at offset: Int, frames count: Int) {
        let dst = mix + offset * 2
        vDSP_vadd(scratch, 1, dst, 1, dst, 1, vDSP_Length(count * 2))
    }

    /// Adds `scratch` times `gains` (one per frame, both channels) to the mix from frame `offset`.
    func addScaled(at offset: Int, frames count: Int) {
        let dst = mix + offset * 2
        vDSP_vma(scratch, 2, gains, 1, dst, 2, dst, 2, vDSP_Length(count))
        vDSP_vma(scratch + 1, 2, gains, 1, dst + 1, 2, dst + 1, 2, vDSP_Length(count))
    }

    /// The first `frames` frames of the mix as 16-bit little-endian PCM: clipped to full scale and
    /// rounded to the nearest sample. Valid until the next call.
    func quantized(frames count: Int) -> UnsafeRawBufferPointer {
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
