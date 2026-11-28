import Foundation

// MARK: - Rip Codec

/// The formats Krouton writes ripped CD tracks in. All four keep every sample: Krouton has
/// no lossy encoder, so there is no MP3 or AAC here.
public enum RipCodec: String, CaseIterable, Codable, Sendable, Identifiable {
    case flac
    case alac
    case wav
    case aiff

    public var id: String { rawValue }

    /// The name the pickers show; the app's String Catalog translates it.
    public var title: String {
        switch self {
        case .flac: return "FLAC (Lossless)"
        case .alac: return "Apple Lossless (ALAC)"
        case .wav: return "WAV (Uncompressed PCM)"
        case .aiff: return "AIFF (1:1 Red Book PCM)"
        }
    }

    /// The extension the ripped file gets (ALAC goes in .m4a).
    public var fileExtension: String {
        switch self {
        case .flac: return "flac"
        case .alac: return "m4a"
        case .wav: return "wav"
        case .aiff: return "aiff"
        }
    }

    /// The folder a rip card suggests under ~/Music/Krouton Rips.
    public var defaultFolderName: String {
        switch self {
        case .flac: return "FLAC"
        case .alac: return "Apple Lossless"
        case .wav: return "WAV"
        case .aiff: return "AIFF"
        }
    }
}
