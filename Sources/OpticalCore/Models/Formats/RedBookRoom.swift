import Foundation

// MARK: - Audio CD room on a blank

/// Whether an audio CD's program fits the blank in the drive. A drive reports a blank's free
/// blocks from LBA 0, where track 1's audio starts; track 1's 2-second pregap is written before
/// LBA 0 and is not part of them. Every later pregap is.
public enum RedBookRoom {
    /// Track 1's pregap, in frames (2 s).
    public static let firstPregapFrames: Int64 = 150

    /// Frames that don't fit, or nil when the program fits. `programFrames` counts every track
    /// and every pregap, track 1's included; `freeBlocks` is what the drive reports for the blank.
    public static func overflowFrames(programFrames: Int64, freeBlocks: Int64) -> Int64? {
        let needed = programFrames - firstPregapFrames
        return needed > freeBlocks ? needed - freeBlocks : nil
    }
}
