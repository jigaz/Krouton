import Foundation
import OpticalCore

// MARK: - Track Title Suggestions

/// A title and performer suggested for a staged file.
public struct IdentifiedTrackMetadata: Sendable, Equatable {
    public let title: String
    public let performer: String
    /// Always empty: an ISRC can't be guessed.
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    public let isrcCode: String
    // periphery:ignore - a field of a result value; kept with the result, no caller reads it yet.
    let confidenceSource: String
}

/// Suggests track metadata for staged files. Not wired into the app yet (see
/// PENDING_INTEGRATION.md).
public enum TrackAutoIdentifier {
    /// A title and performer guessed from the file name with `FilenameTitleGuess`, or "Track NN"
    /// and `fallbackPerformer`. It never makes up an ISRC, and it says where each value came from.
    public static func identifyTrack(
        url: URL,
        trackNumber: Int,
        fallbackPerformer: String,
        byteSize: Int64 = 0
    ) -> IdentifiedTrackMetadata {
        let guessed = FilenameTitleGuess.guess(from: url)
        let title = guessed.title?.value ?? "Track \(String(format: "%02d", trackNumber))"
        let trimmedFallback = fallbackPerformer.trimmingCharacters(in: .whitespacesAndNewlines)
        let performer = guessed.performer?.value ?? trimmedFallback
        let sourceLabel = guessed.title?.source.rawValue ?? MetadataSource.filenameGuess.rawValue
        return IdentifiedTrackMetadata(
            title: CDTextSanitizer.sanitize(title),
            performer: performer.isEmpty ? "" : CDTextSanitizer.sanitize(performer),
            isrcCode: "",
            confidenceSource: sourceLabel
        )
    }
}
