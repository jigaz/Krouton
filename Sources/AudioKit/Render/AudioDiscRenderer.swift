import Foundation
import OpticalCore

// MARK: - Audio Disc Renderer

// Units in AudioKit: a bare "frames" counts CD frames (1/75 s, 588 sample frames, 2,352 bytes);
// a count of stereo samples says "sampleFrames" (`samplesPerFrame` converts one to the other).

/// One rendered track, ready for a Red Book burn: raw 16-bit little-endian stereo PCM at
/// 44.1 kHz, a whole number of 2,352-byte frames, and the pregap (silence) the drive writes
/// before it.
public struct RenderedAudioTrack: Sendable, Equatable {
    /// The track number.
    public let number: Int
    /// The rendered PCM file.
    public let pcm: URL
    /// Length in Red Book frames (1/75 s), without the pregap.
    public let frames: Int64
    /// Silence before the track, in frames: 150 (2 s) before track 1 as Red Book requires,
    /// the chosen pause before a later track, 0 for gapless joins and crossfades.
    public let pregapFrames: Int64
    /// CD-Text title.
    public let title: String
    /// CD-Text performer.
    public let performer: String
    /// The ISRC, or empty.
    public let isrc: String
}

/// Why rendering stopped. The descriptions are for the user.
public enum AudioRenderError: Error, LocalizedError, Sendable, Equatable {
    case blocked(String)
    case decodeFailed(String)
    case canceled

    public var errorDescription: String? {
        switch self {
        case .blocked(let why): return why
        case .decodeFailed(let file): return "Krouton couldn't read the audio in \(file)."
        case .canceled: return "Canceled."
        }
    }
}

/// Renders an `AudioProject` exactly as the disc will play: the project's layout gives every
/// track's start, pause and crossfade, and crossfades are mixed with `CrossfadeRenderParams` —
/// the same gains the montage editor's live audition uses — so what you previewed is what is
/// burned. The program is cut at each track's INDEX 01: a pause becomes the next track's
/// pregap, which the drive writes as digital silence, and a crossfade's mixed audio up to the
/// join point stays at the end of the earlier track.
///
/// Programmer's notes: the render walks the program a second at a time. Each track is streamed
/// from its file only while that second touches it (`TrackFeed`, at most three open at once for
/// back-to-back crossfades), so memory stays at a few buffers whatever the disc's length; mixing,
/// gain and the 16-bit rounding are vectorized with Accelerate (`MixBuffers`). Positions are in
/// samples (588 per frame); every cut is frame-aligned because the layout is.
public enum AudioDiscRenderer {
    static let samplesPerFrame: Int64 = 588
    static let firstTrackPregap: Int64 = 150

    /// Renders every track of `project` into `directory`, one PCM file each, reporting progress
    /// from 0 to 1. Throws `.blocked` while a track isn't analyzed or the layout has a blocking
    /// issue.
    public static func render(
        project: AudioProject,
        into directory: URL,
        progress: (Double) -> Void = { _ in },
        isCancelled: () -> Bool = { false }
    ) throws -> [RenderedAudioTrack] {
        let (layout, issues) = project.layout()
        guard let layout else {
            throw AudioRenderError.blocked("Some tracks are still being analyzed. Wait for their lengths, then burn.")
        }
        try check(issues: issues, project: project)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let tracks = project.tracks
        let n = tracks.count
        let spf = samplesPerFrame
        let start = layout.map { $0.audioStart * spf }
        let length = tracks.map { ($0.frameCount ?? 0) * spf }
        let overlap = layout.map { $0.overlapWithPrevious * spf }
        let params = tracks.map {
            CrossfadeRenderParams(spec: $0.transitionToNext, sampleRate: 44_100, suppressedAtDiscBoundary: false)
        }
        let end = start[n - 1] + length[n - 1]
        let buffers = MixBuffers(sampleFrames: Int(spf * 75)) // one second
        var feeds: [Int: TrackFeed] = [:]

        /// Track `j`'s samples from `offset` on, from the feed already open when it has not passed
        /// `offset`, else from a new one.
        func feed(_ j: Int, at offset: Int64) throws -> TrackFeed {
            let current: TrackFeed
            if let open = feeds[j], open.position <= offset {
                current = open
            } else {
                current = try TrackFeed(url: tracks[j].source, length: length[j])
                feeds[j] = current
            }
            try current.skip(to: offset, using: buffers.scratch, capacity: buffers.sampleFrames)
            return current
        }

        func gain(_ j: Int, at s: Int64) -> Double {
            var g = 1.0
            if j > 0, overlap[j] > 0, s < start[j] + overlap[j] {
                g *= params[j - 1].gains(at: Double(s - start[j]) / Double(overlap[j])).in
            } else if j > 0, overlap[j] > 0 {
                // The loudness match eases back to 0 dB after the overlap.
                g *= params[j - 1].easeBackGain(sampleFramesAfterOverlap: Int(s - start[j] - overlap[j]))
            }
            if j < n - 1, overlap[j + 1] > 0, s >= start[j + 1] {
                g *= params[j].gains(at: Double(s - start[j + 1]) / Double(overlap[j + 1])).out
            }
            return g
        }

        var rendered: [RenderedAudioTrack] = []
        let chunk = Int64(buffers.sampleFrames)
        for i in 0..<n {
            let from = i == 0 ? 0 : layout[i].index01 * spf
            let to = i < n - 1 ? (layout[i + 1].index00 ?? layout[i + 1].index01) * spf : end
            let url = directory.appendingPathComponent(String(format: "track%02d.pcm", i + 1))
            FileManager.default.createFile(atPath: url.path, contents: nil)
            let out = try FileHandle(forWritingTo: url)
            defer { try? out.close() }
            var s = from
            while s < to {
                if isCancelled() { throw AudioRenderError.canceled }
                let count = min(chunk, to - s)
                buffers.clear(sampleFrames: Int(count))
                for j in 0..<n where start[j] < s + count && start[j] + length[j] > s {
                    let lo = max(s, start[j]), hi = min(s + count, start[j] + length[j])
                    let sampleFrames = Int(hi - lo)
                    do {
                        try feed(j, at: lo - start[j]).read(into: buffers.scratch, sampleFrames: sampleFrames)
                    } catch {
                        throw AudioRenderError.decodeFailed(tracks[j].source.lastPathComponent)
                    }
                    let easeEnd = j > 0 ? start[j] + overlap[j] + Int64(params[j - 1].matchEaseSampleFrames) : 0
                    let fades = (j > 0 && overlap[j] > 0 && lo < easeEnd)
                        || (j < n - 1 && overlap[j + 1] > 0 && hi > start[j + 1])
                    if fades {
                        for k in 0..<sampleFrames { buffers.gains[k] = Float(gain(j, at: lo + Int64(k))) }
                        buffers.addScaled(at: Int(lo - s), sampleFrames: sampleFrames)
                    } else {
                        buffers.add(at: Int(lo - s), sampleFrames: sampleFrames)
                    }
                }
                try out.write(contentsOf: buffers.quantized(sampleFrames: Int(count)))
                s += count
                // Close the files the window has passed.
                for key in feeds.keys where start[key] + length[key] <= s { feeds[key] = nil }
                progress(Double(s) / Double(max(1, end)))
            }
            let pregap: Int64 = i == 0 ? firstTrackPregap
                : layout[i].index00.map { layout[i].index01 - $0 } ?? 0
            let track = tracks[i]
            rendered.append(RenderedAudioTrack(
                number: i + 1, pcm: url, frames: (to - from) / spf, pregapFrames: pregap,
                title: track.title.isEmpty ? track.source.deletingPathExtension().lastPathComponent : track.title,
                performer: track.performer.isEmpty ? project.albumPerformer : track.performer,
                isrc: track.isrc))
        }
        return rendered
    }

    /// True when `url` is a WAV file already in CD audio's own format (PCM, 44.1 kHz, 16-bit,
    /// stereo), so rendering copies its samples unchanged. DTS-CD depends on that: its DTS
    /// stream is hidden in the sample bits, and any conversion or fade would destroy it.
    public static func isRedBookWAV(_ url: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: 4096), head.count >= 12 else { return false }
        let b = [UInt8](head)
        func le16(_ at: Int) -> Int { Int(b[at]) | Int(b[at + 1]) << 8 }
        func le32(_ at: Int) -> Int { le16(at) | le16(at + 2) << 16 }
        guard String(decoding: b[0..<4], as: UTF8.self) == "RIFF", String(decoding: b[8..<12], as: UTF8.self) == "WAVE" else { return false }
        var at = 12
        while at + 8 <= b.count {
            let id = String(decoding: b[at..<(at + 4)], as: UTF8.self)
            let size = le32(at + 4)
            if id == "fmt ", at + 8 + 16 <= b.count {
                let f = at + 8
                return le16(f) == 1 && le16(f + 2) == 2 && le32(f + 4) == 44_100 && le16(f + 14) == 16
            }
            at += 8 + size + (size & 1)
        }
        return false
    }

    /// The 13-digit Media Catalog Number for a UPC-A (12 digits, given a leading 0) or an EAN-13,
    /// or "" when the field holds neither.
    public static func mediaCatalogNumber(_ upc: String) -> String {
        let digits = upc.filter(\.isNumber)
        switch digits.count {
        case 12: return "0" + digits
        case 13: return digits
        default: return ""
        }
    }

    /// Stops a burn the layout says would be wrong or impossible.
    static func check(issues: [AudioProjectIssue], project: AudioProject) throws {
        let plan = project.discPlan()
        if plan.discs.count > 1 {
            throw AudioRenderError.blocked("This project needs more than one CD. Remove tracks or split it into separate projects, then burn each.")
        }
        // A single track longer than the disc still plans to one disc; the plan reports it.
        for case .itemExceedsDisc(let id, let frames, let capacity) in plan.issues {
            let name = project.track(id)?.title ?? ""
            throw AudioRenderError.blocked("\(name.isEmpty ? "A track" : name) runs \(frames / 4500) minutes, longer than the whole disc (\(capacity / 4500) minutes). Choose a larger disc size or shorten the track.")
        }
        for issue in issues {
            switch issue {
            case .noTracks:
                throw AudioRenderError.blocked("Add audio tracks first.")
            case .tooManyTracks(let count), .tooManyTracksOnDisc(_, let count):
                throw AudioRenderError.blocked("A CD holds at most 99 tracks; this one has \(count).")
            case .trackTooShort(let id, _):
                let name = project.track(id)?.title ?? "A track"
                throw AudioRenderError.blocked("\(name.isEmpty ? "A track" : name) is shorter than the 4 seconds a CD track must last.")
            case .exceedsCapacity(let frames, let capacity):
                throw AudioRenderError.blocked("The tracks run \(frames / 4500) minutes; the disc holds \(capacity / 4500).")
            case .notAnalyzed:
                throw AudioRenderError.blocked("Some tracks are still being analyzed. Wait for their lengths, then burn.")
            case .trackExceedsDiscCapacity, .overlapTrimmed, .automaticBreakSplitsContinuousRun:
                continue
            }
        }
    }
}

// MARK: - BIN/CUE export

extension AudioDiscRenderer {
    /// Joins rendered tracks into one raw `.bin` and writes the `.cue` beside it, so the disc
    /// can be burned later (Burn Disc Image) or by another app. Track 1's two-second pregap is
    /// left implied, as every burner expects; later pauses are written as silence and marked
    /// with INDEX 00.
    public static func writeBinCue(
        _ tracks: [RenderedAudioTrack],
        project: AudioProject,
        cueURL: URL
    ) throws {
        let binURL = cueURL.deletingPathExtension().appendingPathExtension("bin")
        FileManager.default.createFile(atPath: binURL.path, contents: nil)
        let out = try FileHandle(forWritingTo: binURL)
        defer { try? out.close() }

        func msf(_ frames: Int64) -> String {
            String(format: "%02d:%02d:%02d", frames / 4500, (frames / 75) % 60, frames % 75)
        }
        func quoted(_ text: String) -> String {
            "\"" + CDTextSanitizer.sanitize(text).replacingOccurrences(of: "\"", with: "'") + "\""
        }

        var lines: [String] = []
        let mcn = mediaCatalogNumber(project.upc)
        if !mcn.isEmpty { lines.append("CATALOG \(mcn)") }
        if project.writeCDText {
            if !project.albumPerformer.isEmpty { lines.append("PERFORMER \(quoted(project.albumPerformer))") }
            if !project.albumTitle.isEmpty { lines.append("TITLE \(quoted(project.albumTitle))") }
        }
        lines.append("FILE \"\(binURL.lastPathComponent)\" BINARY")
        var position: Int64 = 0
        for track in tracks {
            lines.append(String(format: "  TRACK %02d AUDIO", track.number))
            let isrc = CDTextSanitizer.sanitizeISRC(track.isrc)
            if isrc.count == 12 { lines.append("    ISRC \(isrc)") }
            if project.writeCDText {
                if !track.title.isEmpty { lines.append("    TITLE \(quoted(track.title))") }
                if !track.performer.isEmpty { lines.append("    PERFORMER \(quoted(track.performer))") }
            }
            if track.number > 1, track.pregapFrames > 0 {
                lines.append("    INDEX 00 \(msf(position))")
                try out.write(contentsOf: Data(count: Int(track.pregapFrames) * 2352))
                position += track.pregapFrames
            }
            lines.append("    INDEX 01 \(msf(position))")
            let source = try FileHandle(forReadingFrom: track.pcm)
            defer { try? source.close() }
            while let chunk = try source.read(upToCount: 1 << 20), !chunk.isEmpty {
                try out.write(contentsOf: chunk)
            }
            position += track.frames
        }
        try (lines.joined(separator: "\r\n") + "\r\n").write(to: cueURL, atomically: true, encoding: .utf8)
    }
}
