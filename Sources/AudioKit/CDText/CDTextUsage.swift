import Foundation

// MARK: - CD-Text Usage

/// How much of one disc's CD-Text space its titles and performers take.
///
/// The count is what `CDTextBlockCompiler` needs for the strings DiscRecording receives (the disc's
/// and each track's title and performer), including the three size packs. ISRC and UPC codes are
/// not counted: they go to the disc's subcode, not to CD-Text.
public struct CDTextUsage: Sendable, Equatable {
    /// The most packs one CD-Text block holds.
    public static let capacity = 255

    /// Packs the disc needs. Above `capacity` it doesn't fit.
    public let packs: Int
    /// Fields whose text the burn changes on the way to the disc (`CDTextSanitizer.sanitize`:
    /// letters folded, characters replaced, or cut at 60 characters).
    public let foldedFields: Int

    /// True when the text needs more packs than a disc holds.
    public var isOver: Bool { packs > Self.capacity }

    /// How many packs too many (0 when it fits).
    public var overBy: Int { max(0, packs - Self.capacity) }

    /// Above this many packs the counter warns that the disc is nearly full.
    public static let nearlyFullThreshold = 240

    /// How full the block is, for the counters' colors: fits (green), nearly full (orange,
    /// above `nearlyFullThreshold`), over (red, above `capacity`).
    public enum Level: Sendable, Equatable {
        case fits, nearlyFull, over
    }

    /// How full the block is.
    public var level: Level {
        if isOver { return .over }
        return packs > Self.nearlyFullThreshold ? .nearlyFull : .fits
    }
}
