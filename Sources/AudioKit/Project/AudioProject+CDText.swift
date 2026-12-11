import Foundation
import OpticalCore

// MARK: - CD-Text of One Disc

extension AudioProject {
    /// What this project's CD-Text needs when it is burned as one disc, or nil when CD-Text is off
    /// or there are no tracks. Reads the same fields DiscRecording gets (title and performer, with
    /// the file name and the album performer standing in for empty ones).
    func cdTextUsage() -> CDTextUsage? {
        guard writeCDText, !tracks.isEmpty else { return nil }
        var albumFields: [CDTextField: String] = [:]
        if !albumTitle.isEmpty { albumFields[.title] = albumTitle }
        if !albumPerformer.isEmpty { albumFields[.performer] = albumPerformer }
        let trackFields: [[CDTextField: String]] = tracks.map { track in
            var fields: [CDTextField: String] = [:]
            let title = track.title.isEmpty ? track.source.deletingPathExtension().lastPathComponent : track.title
            if !title.isEmpty { fields[.title] = title }
            let performer = track.performer.isEmpty ? albumPerformer : track.performer
            if !performer.isEmpty { fields[.performer] = performer }
            return fields
        }
        let strings = Array(albumFields.values) + trackFields.flatMap { $0.values }
        let folded = strings.filter { CDTextBlockCompiler.encodeLatin1($0).lossy }.count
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
