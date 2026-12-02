import Foundation

// MARK: - Content Kinds

/// What a format's content is, so the content follows you between formats of one kind and each
/// kind keeps its own list: the audio track list (Audio CD, CD-Extra, MP3 CD, DTS-CD and
/// DVD-Audio), the files and folders of a data disc, the video sources of a video disc. A disc
/// image or console format takes one image file and keeps a slot of its own.
public enum ContentKind: Hashable, Sendable {
    case audio
    case data
    case video
    /// A format that keeps its own single slot: Burn Image and the game consoles.
    case single(FormatID)

    /// The kind as saved in a session or project: `audio`, `data`, `video`, or `single:` and
    /// the format's identifier.
    public var storageKey: String {
        switch self {
        case .audio: return "audio"
        case .data: return "data"
        case .video: return "video"
        case .single(let format): return "single:" + format.rawValue
        }
    }

    /// The kind saved as `storageKey`; nil when it isn't one Krouton knows.
    public init?(storageKey: String) {
        switch storageKey {
        case "audio": self = .audio
        case "data": self = .data
        case "video": self = .video
        default:
            let prefix = "single:"
            guard storageKey.hasPrefix(prefix),
                  let format = FormatID(rawValue: String(storageKey.dropFirst(prefix.count))) else { return nil }
            self = .single(format)
        }
    }
}

extension FormatID {
    /// The kind of content the format takes. Every format has exactly one.
    public var contentKind: ContentKind {
        switch self {
        case .cdDA, .mp3CD, .cdExtra, .dtsCD, .dvdAudio:
            return .audio
        case .dvdVideo, .bdOnDVD, .bluRayVideo, .vcdSVCD:
            return .video
        case .dataHybrid, .dataUDFModern, .bd25, .bd50, .bdUHD, .dataAppleAPFS, .dataRetroISO, .mdiscVault, .dvdRAM, .macos9HFS, .photoCD:
            return .data
        case .imageBurn, .consoleWii, .consoleGC, .consolePS2, .consolePS1, .consoleXbox,
             .consoleDC, .consoleSaturn, .console3DO:
            return .single(self)
        }
    }
}
