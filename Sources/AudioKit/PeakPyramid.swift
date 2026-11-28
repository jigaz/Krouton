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
    public init(mono: [Float]) {
        let size = Self.samplesPerRedBookFrame
        var minima: [Float] = [], maxima: [Float] = []
        var start = 0
        while start < mono.count {
            let slice = mono[start..<min(start + size, mono.count)]
            minima.append(slice.min() ?? 0)
            maxima.append(slice.max() ?? 0)
            start += size
        }
        var built = [Level(framesPerBucket: 1, minima: minima, maxima: maxima)]
        while let last = built.last, last.minima.count > 64 {
            var lo: [Float] = [], hi: [Float] = []
            var i = 0
            while i < last.minima.count {
                let j = min(i + 1, last.minima.count - 1)
                lo.append(min(last.minima[i], last.minima[j]))
                hi.append(max(last.maxima[i], last.maxima[j]))
                i += 2
            }
            built.append(Level(framesPerBucket: last.framesPerBucket * 2, minima: lo, maxima: hi))
        }
        levels = built
    }

    /// Returns `columns` (min, max) pairs covering `frames` (Red Book frames).
    public func columns(for frames: Range<Int>, columns: Int) -> [(min: Float, max: Float)] {
        guard columns > 0, !frames.isEmpty, let finest = levels.first else { return [] }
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
            var lo = Float.greatestFiniteMagnitude, hi = -Float.greatestFiniteMagnitude
            for bucket in a...b {
                lo = min(lo, level.minima[bucket])
                hi = max(hi, level.maxima[bucket])
            }
            result.append((lo, hi))
        }
        return result
    }
}
// Proposal: draw the splice editor's waveforms from `pyramid.columns(for:columns:)`
// times the same `effectiveGainOut`/`effectiveGainIn` the burn uses, built when a
// file is staged (see PENDING_INTEGRATION.md). The audition already renders through
// `CrossfadeRenderer`, the same gains the burn uses.
