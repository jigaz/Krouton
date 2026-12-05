import CoreGraphics
import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif
import ImageIO
import Vision

// MARK: - Reading a Track List from a Photo

/// Reads the track list on a photographed disc case or back cover, on this Mac, when a person
/// chooses or drops a photo on **Read Track List from Photo…** in the Audio CD editor.
///
/// The photo is decoded by ImageIO at most 2,400 pixels on its longer side (`maxPixelSize`; a
/// 12-megapixel photo is never decoded at full size) and read by Vision's accurate text
/// recognizer with language correction, in a detached task off the main actor. The picture and
/// Vision's request are let go when the task ends: nothing is cached. With Apple Intelligence on
/// (the Auto-Label switch), the on-device model then corrects misread letters in the titles; an
/// answer with a different number of titles, or a title far from what was read, is dropped.
@MainActor
enum CasePhotoReader {
    enum Failure: Error, Equatable {
        case notAPicture
        case noText
        case noTrackList
    }

    /// The longer side the photo is decoded at: small print on a back cover stays legible, and
    /// the decoded picture stays under about 23 MB.
    nonisolated static let maxPixelSize = 2_400
    /// Titles per model request; more go to a new session (Apple's TN3193).
    static let modelBatchSize = 25

    /// The model session for one photo; closed again as soon as the titles are back.
    static let slot = IntelligenceSessionSlot(instructions: """
        You correct text recognition errors in song titles read from a photo of a CD case. \
        Fix only misread letters, digits, punctuation and spacing. Keep every title's words, \
        language and order. Don't add, remove, merge or translate titles.
        """)

    /// The track list in the photo at `url`.
    static func readTrackList(from url: URL) async throws -> CaseTrackList {
        let lines = try await recognizeText(at: url)
        guard !lines.isEmpty else { throw Failure.noText }
        let list = CaseTrackListParser.parse(lines)
        guard !list.entries.isEmpty else { throw Failure.noTrackList }
        return await corrected(list)
    }

    // MARK: - Vision

    /// The lines of text in the photo, recognized off the main actor.
    static func recognizeText(at url: URL) async throws -> [RecognizedTextLine] {
        try await Task.detached(priority: .userInitiated) {
            try CasePhotoReader.recognizeTextNow(at: url)
        }.value
    }

    nonisolated static func recognizeTextNow(at url: URL) throws -> [RecognizedTextLine] {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        return try autoreleasepool {
            guard let image = decodedImage(at: url, maxPixelSize: maxPixelSize) else { throw Failure.notAPicture }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            try handler.perform([request])
            return (request.results ?? []).compactMap { observation -> RecognizedTextLine? in
                guard let candidate = observation.topCandidates(1).first else { return nil }
                return RecognizedTextLine(candidate.string, box: observation.boundingBox)
            }
        }
    }

    /// The photo turned upright as it was shot, at most `maxPixelSize` on its longer side.
    /// ImageIO scales while it decodes and, with caching off, keeps no full-size copy.
    nonisolated static func decodedImage(at url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixelSize),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    // MARK: - Corrections by the Model

    /// Letters, accents and digits, ignoring case: what a correction is measured on.
    nonisolated static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The number of single-character insertions, deletions and substitutions between two texts.
    nonisolated static func editDistance(_ first: String, _ second: String) -> Int {
        let a = Array(first), b = Array(second)
        guard !a.isEmpty else { return b.count }
        guard !b.isEmpty else { return a.count }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }

    /// True when `answer` differs from `original` by a few characters at most: two, or one in
    /// four for longer titles. Anything more is a new title, not a fixed misreading.
    nonisolated static func isSmallCorrection(_ answer: String, of original: String) -> Bool {
        let fixed = folded(answer), read = folded(original)
        guard !fixed.isEmpty else { return false }
        return editDistance(fixed, read) <= max(2, read.count / 4)
    }

    /// The model's titles where each is a small correction; the originals wherever one isn't,
    /// and all of them when the model answered with a different number of titles.
    nonisolated static func acceptedCorrections(_ answers: [String], for originals: [String]) -> [String] {
        guard answers.count == originals.count else { return originals }
        return zip(answers, originals).map { answer, original in
            let candidate = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            return isSmallCorrection(candidate, of: original) ? candidate : original
        }
    }

    nonisolated static func prompt(_ titles: [String]) -> String {
        "These \(titles.count) song titles were read from a photo by text recognition. Correct only recognition errors. "
            + "Answer with \(titles.count) titles, in this order.\n"
            + titles.map { "- " + $0 }.joined(separator: "\n")
    }

    /// `list` with the model's corrections where it's on, available and they're small;
    /// otherwise `list` unchanged, without loading the model.
    static func corrected(_ list: CaseTrackList) async -> CaseTrackList {
        guard !list.entries.isEmpty, LabelSuggester.isEnabled, IntelligenceSessionSlot.isModelAvailable else { return list }
        var result = list
        #if canImport(FoundationModels)
        if #available(macOS 26, *) {
            slot.open(prewarm: false)
            defer { slot.close() }
            let titles = list.entries.map(\.title)
            for start in stride(from: 0, to: titles.count, by: modelBatchSize) {
                let range = start..<min(start + modelBatchSize, titles.count)
                let originals = Array(titles[range])
                guard let answers = try? await askForCorrections(originals) else { continue }
                for (index, title) in zip(range, acceptedCorrections(answers, for: originals)) {
                    result.entries[index].title = title
                }
            }
        }
        #endif
        return result
    }

    #if canImport(FoundationModels)
    @available(macOS 26, *)
    private static func askForCorrections(_ titles: [String]) async throws -> [String] {
        let session = slot.takeSession()
        return try await session.respond(to: prompt(titles), generating: CorrectedTitlesAnswer.self).content.titles
    }
    #endif
}

#if canImport(FoundationModels)
@available(macOS 26, *)
@Generable
struct CorrectedTitlesAnswer {
    @Guide(description: "The same titles in the same order, with only text recognition errors corrected")
    var titles: [String]
}
#endif
