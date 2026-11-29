import AudioToolbox
import Foundation

// MARK: - Streaming the Rip

extension AccurateRipVerifier {
    /// Hands a ripped file's samples (16-bit stereo, one UInt32 per sample frame) to `body` a
    /// chunk at a time, through one reused buffer, stopping after `limit` samples.
    static func forEachSampleChunk(
        _ url: URL, limit: Int = .max, _ body: (UnsafeBufferPointer<UInt32>) -> Void
    ) throws {
        var ref: ExtAudioFileRef?
        guard ExtAudioFileOpenURL(url as CFURL, &ref) == noErr, let file = ref else {
            throw CocoaError(.fileReadCorruptFile)
        }
        defer { ExtAudioFileDispose(file) }
        var format = AudioStreamBasicDescription(
            mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2,
            mBitsPerChannel: 16, mReserved: 0)
        guard ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat,
                                      UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &format) == noErr else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var chunk = [UInt32](repeating: 0, count: 44_100)
        var delivered = 0
        while delivered < limit {
            var frames = UInt32(min(chunk.count, limit - delivered))
            let status = chunk.withUnsafeMutableBytes { raw -> OSStatus in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                    mNumberChannels: 2, mDataByteSize: frames * 4, mData: raw.baseAddress))
                return ExtAudioFileRead(file, &frames, &list)
            }
            guard status == noErr else { throw CocoaError(.fileReadCorruptFile) }
            if frames == 0 { break }
            #if _endian(big)
            for k in 0..<Int(frames) { chunk[k] = UInt32(littleEndian: chunk[k]) }
            #endif
            chunk.withUnsafeBufferPointer { body(UnsafeBufferPointer(rebasing: $0[0..<Int(frames)])) }
            delivered += Int(frames)
        }
    }

    /// The first `limit` samples of a ripped file.
    static func readSamples(_ url: URL, limit: Int) throws -> [UInt32] {
        var samples: [UInt32] = []
        samples.reserveCapacity(min(limit, 1 << 20))
        try forEachSampleChunk(url, limit: limit) { samples.append(contentsOf: $0) }
        return samples
    }
}

// MARK: - Sliding Checksums

/// The v1 checksums of one track at every offset in -range...range, fed one sample at a time.
///
/// The samples pushed are the padded track: `range` samples before it, the track, `range`
/// after it. At offset -range, position i (0-based) reads pushed sample i with weight i + 1,
/// over positions lo..<hi. Sliding one sample later drops pushed sample `step + lo` and takes
/// in `step + hi`. So the running sums cover every position from `lo` on, and `finish` takes
/// back the ones at `hi` and later, which it still has in a ring of the last
/// 2 * range + skip samples; the first 2 * range from `lo` are kept as `head`. Memory is a
/// few tens of kilobytes whatever the track's length.
struct SlidingCRCAccumulator {
    private let lo: Int
    private let range: Int
    private let isLast: Bool
    private let ringSize: Int
    private var ring: [UInt32]
    private var head: [UInt32] = []
    private var crc: UInt32 = 0
    private var window: UInt32 = 0
    /// How many samples have been pushed.
    private(set) var position = 0

    init(isFirst: Bool, isLast: Bool, range: Int) {
        lo = isFirst ? AccurateRipVerifier.skip - 1 : 0
        self.range = range
        self.isLast = isLast
        ringSize = 2 * range + AccurateRipVerifier.skip
        ring = [UInt32](repeating: 0, count: ringSize)
        head.reserveCapacity(2 * range)
    }

    mutating func push(_ sample: UInt32) {
        let p = position
        if p >= lo {
            crc &+= sample &* UInt32(truncatingIfNeeded: p + 1)
            window &+= sample
            if head.count < 2 * range { head.append(sample) }
        }
        ring[p % ringSize] = sample
        position = p + 1
    }

    /// The last `count` samples pushed, oldest first (`count` at most the ring's size).
    func lastPushed(_ count: Int) -> [UInt32] {
        let n = max(0, min(count, position, ringSize))
        return (0..<n).map { ring[(position - n + $0) % ringSize] }
    }

    /// The 2 * range + 1 checksums, offset -range first. Call once every sample is pushed.
    func finish() -> [UInt32] {
        let total = position
        let count = total - 2 * range
        let hi = isLast ? count - AccurateRipVerifier.skip : count
        guard hi > lo else { return Array(repeating: 0, count: 2 * range + 1) }
        var crc = self.crc, window = self.window
        for q in hi..<total {
            let sample = ring[q % ringSize]
            crc &-= sample &* UInt32(truncatingIfNeeded: q + 1)
            window &-= sample
        }
        var out = [crc]
        out.reserveCapacity(2 * range + 1)
        for step in 0..<(2 * range) {
            let leaving = head[step]
            let entering = ring[(hi + step) % ringSize]
            crc = crc &- window &- leaving &* UInt32(lo) &+ entering &* UInt32(hi)
            window = window &- leaving &+ entering
            out.append(crc)
        }
        return out
    }
}
