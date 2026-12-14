import Foundation
import OpticalCore

// MARK: - CD-Text of One Disc

extension AudioProject {
    /// What this project's CD-Text needs when it is burned as one disc, or nil when CD-Text is off
    /// or there are no tracks. Reads the same fields DiscRecording gets (title and performer, with
    /// the file name and the album performer standing in for empty ones), as the burn sends them:
    /// through `CDTextSanitizer.sanitize`, like the burn's block and both cue writers. A field is
    /// folded when that changed it.
    func cdTextUsage() -> CDTextUsage? {
        guard writeCDText, !tracks.isEmpty else { return nil }
        var folded = 0
        func burned(_ raw: String) -> String? {
            guard !raw.isEmpty else { return nil }
            let text = CDTextSanitizer.sanitize(raw)
            if text != raw { folded += 1 }
            return text.isEmpty ? nil : text
        }
        var albumFields: [CDTextField: String] = [:]
        albumFields[.title] = burned(albumTitle)
        albumFields[.performer] = burned(albumPerformer)
        var trackFields: [[CDTextField: String]] = []
        for track in tracks {
            var fields: [CDTextField: String] = [:]
            fields[.title] = burned(track.title.isEmpty ? track.source.deletingPathExtension().lastPathComponent : track.title)
            fields[.performer] = burned(track.performer.isEmpty ? albumPerformer : track.performer)
            trackFields.append(fields)
        }
        do {
            let block = try CDTextBlockCompiler.compile(CDTextInput(album: albumFields, tracks: trackFields))
            return CDTextUsage(packs: block.packs.count, foldedFields: folded)
        } catch CDTextError.tooManyPacks(let needed) {
            return CDTextUsage(packs: needed, foldedFields: folded)
        } catch {
            return nil
        }
    }

    /// The CD-Text usage of each disc of the plan, in disc order. Empty when CD-Text is off for every
    /// disc or there are no tracks.
    public func cdTextUsageByDisc() -> [CDTextUsage] {
        discPlan().discs.compactMap { disc in
            keeping(disc.tracks, as: disc.metadata).cdTextUsage()
        }
    }

    /// The usage of the disc whose CD-Text is fullest, or nil when no disc writes CD-Text.
    public func fullestCDTextUsage() -> CDTextUsage? {
        cdTextUsageByDisc().max { $0.packs < $1.packs }
    }
}
