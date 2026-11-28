import Foundation

/// One row of the Rip Audio CD track list.
public struct RipTrackItem: Identifiable, Hashable, Codable, Sendable {
    public var id: Int { num }
    public var num: Int
    public var title: String
    public var performer: String
    public var duration: String
    /// The AccurateRip result for the track, as display text.
    public var arStatus: String

    public init(num: Int, title: String, performer: String, duration: String, arStatus: String) {
        self.num = num
        self.title = title
        self.performer = performer
        self.duration = duration
        self.arStatus = arStatus
    }

    /// Empty: the list starts empty until a disc is read.
    public static let defaultRedBookTOC: [RipTrackItem] = []
    /// Empty, like `defaultRedBookTOC`.
    public static let musicBrainzMatchedTOC: [RipTrackItem] = []
}

/// One title of a video disc in Extract Video Disc.
public struct VideoExtractTitleItem: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var streamInfo: String
    public var sizeLabel: String
    public var duration: String
    public var seconds: Int

    public init(id: String, name: String, streamInfo: String, sizeLabel: String, duration: String, seconds: Int) {
        self.id = id
        self.name = name
        self.streamInfo = streamInfo
        self.sizeLabel = sizeLabel
        self.duration = duration
        self.seconds = seconds
    }

    /// Empty: the list starts empty until a disc is read.
    public static let defaultVideoTitles: [VideoExtractTitleItem] = []
}
