import Accelerate
import Foundation

// MARK: - Waveform Data

// Waveforms come from real samples. Not wired up yet: `PeakPyramid` has no caller
// in the app.

/// Min/max peak pyramid. Level 0 has one bucket per Red Book frame (588 samples at
/// 44.1 kHz); each higher level halves the resolution. Immutable and Sendable, so
/// the Canvas can read it from any thread without locks, and a redraw only ever
/// touches about one bucket per horizontal point.
public struct PeakPyramid: Sendable {
    /// One resolution of the pyramid.
    public struct Level: Sendable {
        let framesPerBucket: Int
        let minima: [Float]
        /// The highest sample in each bucket.
        public let maxima: [Float]
    }
    static let samplesPerRedBookFrame = 588
    /// Level 0 first (one bucket per CD frame), each next one half as fine.
    public let levels: [Level]

    /// `mono` is the channel-averaged signal resampled to 44.1 kHz. Build this once
    /// when a file is staged, off the main actor, and cache it next to the session.
    ///
    /// Accelerate does the scanning: `vDSP_minv`/`vDSP_maxv` per 588-sample bucket, then
    /// `vDSP_vmin`/`vDSP_vmax` over neighbouring pairs for each coarser level.
    public init(mono: [Float]) {
        let size = Self.samplesPerRedBookFrame
        let bucketCount = (mono.count + size - 1) / size
        var minima = [Float](repeating: 0, count: bucketCount)
        var maxima = [Float](repeating: 0, count: bucketCount)
        mono.withUnsafeBufferPointer { samples in
            guard let base = samples.baseAddress else { return }
            for bucket in 0..<bucketCount {
                let start = bucket * size
                let n = vDSP_Length(min(size, mono.count - start))
                vDSP_minv(base + start, 1, &minima[bucket], n)
                vDSP_maxv(base + start, 1, &maxima[bucket], n)
            }
        }
        var built = [Level(framesPerBucket: 1, minima: minima, maxima: maxima)]
        while let last = built.last, last.minima.count > 64 {
            built.append(Self.halved(last))
        }
        levels = built
    }

    /// The next coarser level: each bucket covers two of `level`'s; an odd last bucket stands alone.
    static func halved(_ level: Level) -> Level {
        let count = level.minima.count
        let pairs = count / 2
        let outCount = (count + 1) / 2
        var lo = [Float](repeating: 0, count: outCount)
        var hi = [Float](repeating: 0, count: outCount)
        level.minima.withUnsafeBufferPointer { m in
            guard let base = m.baseAddress, pairs > 0 else { return }
            vDSP_vmin(base, 2, base + 1, 2, &lo, 1, vDSP_Length(pairs))
        }
        level.maxima.withUnsafeBufferPointer { m in
            guard let base = m.baseAddress, pairs > 0 else { return }
            vDSP_vmax(base, 2, base + 1, 2, &hi, 1, vDSP_Length(pairs))
        }
        if count % 2 == 1 {
            lo[outCount - 1] = level.minima[count - 1]
            hi[outCount - 1] = level.maxima[count - 1]
        }
        return Level(framesPerBucket: level.framesPerBucket * 2, minima: lo, maxima: hi)
    }

    /// Returns `columns` (min, max) pairs covering `frames` (Red Book frames).
    // periphery:ignore - the waveform's column query; used by tests.
    public func columns(for frames: Range<Int>, columns: Int) -> [(min: Float, max: Float)] {
        guard columns > 0, !frames.isEmpty, let finest = levels.first, !finest.minima.isEmpty else { return [] }
        let framesPerColumn = max(1, frames.count / columns)
        // Coarsest level that still has at least one bucket per column.
        let level = levels.last { $0.framesPerBucket <= framesPerColumn } ?? finest
        var result: [(min: Float, max: Float)] = []
        result.reserveCapacity(columns)
        for column in 0..<columns {
            let firstFrame = frames.lowerBound + column * frames.count / columns
            let lastFrame = frames.lowerBound + (column + 1) * frames.count / columns
            let a = min(level.minima.count - 1, max(0, firstFrame / level.framesPerBucket))
            let b = min(level.minima.count - 1, max(a, (lastFrame - 1) / level.framesPerBucket))
            var lo: Float = 0, hi: Float = 0
            let n = vDSP_Length(b - a + 1)
            level.minima.withUnsafeBufferPointer { vDSP_minv($0.baseAddress! + a, 1, &lo, n) }
            level.maxima.withUnsafeBufferPointer { vDSP_maxv($0.baseAddress! + a, 1, &hi, n) }
            result.append((lo, hi))
        }
        return result
    }
}
// Proposal: draw the montage editor's waveforms from `pyramid.columns(for:columns:)`
// times the same `effectiveGainOut`/`effectiveGainIn` the burn uses, built when a
// file is staged (see PENDING_INTEGRATION.md). The audition already renders through
// `CrossfadeRenderer`, the same gains the burn uses.
