@preconcurrency import DiscRecording
import Foundation
import OpticalCore
import os

// MARK: - Audio CD burn input

/// One track of an audio CD: raw 16-bit little-endian stereo PCM at 44.1 kHz, a whole number of
/// 2,352-byte frames, as `AudioDiscRenderer` (AudioKit) writes it.
public struct AudioBurnTrack: Sendable, Equatable {
    /// The track's PCM file.
    public let pcm: URL
    /// The track's length in frames, without the pregap.
    public let frames: Int64
    /// Silence before the track, in frames.
    public let pregapFrames: Int64
    /// CD-Text title.
    public let title: String
    /// CD-Text performer.
    public let performer: String
    /// The ISRC, 12 characters, or empty for none.
    public let isrc: String

    public init(pcm: URL, frames: Int64, pregapFrames: Int64, title: String, performer: String, isrc: String) {
        self.pcm = pcm
        self.frames = frames
        self.pregapFrames = pregapFrames
        self.title = title
        self.performer = performer
        self.isrc = isrc
    }
}

/// A whole audio CD: its tracks in order, plus the disc-level CD-Text and catalog number.
public struct AudioBurnDisc: Sendable, Equatable {
    /// The tracks, in order.
    public let tracks: [AudioBurnTrack]
    /// CD-Text album title.
    public let albumTitle: String
    /// CD-Text album performer.
    public let albumPerformer: String
    /// 13 digits, or empty for none.
    public let mediaCatalogNumber: String
    /// Writes CD-Text when true.
    public let writeCDText: Bool
    /// CD-Extra: files and folders for a second, data session after the audio. Empty for a
    /// plain audio CD.
    public let dataSessionFiles: [URL]
    /// The data session's volume label.
    public let dataVolumeLabel: String

    public init(tracks: [AudioBurnTrack], albumTitle: String, albumPerformer: String,
                mediaCatalogNumber: String, writeCDText: Bool,
                dataSessionFiles: [URL] = [], dataVolumeLabel: String = "") {
        self.tracks = tracks
        self.albumTitle = albumTitle
        self.albumPerformer = albumPerformer
        self.mediaCatalogNumber = mediaCatalogNumber
        self.writeCDText = writeCDText
        self.dataSessionFiles = dataSessionFiles
        self.dataVolumeLabel = dataVolumeLabel
    }

    /// Frames of every track and pregap together.
    public var totalFrames: Int64 { tracks.reduce(0) { $0 + $1.frames + $1.pregapFrames } }
}

// MARK: - Audio burn

@MainActor
extension DriveController {
    /// Burns the disc session-at-once, so the pauses are written exactly and crossfaded tracks
    /// join with no gap. Every track is a DRTrack fed by `PCMTrackProducer`.
    ///
    /// Programmer's notes: the property values are the Mt. Fuji (INF-8090) audio codes Apple's
    /// AudioBurn sample uses — block size 2352, block type 0, data form 0, session format 0,
    /// track mode 0 (two-channel, no pre-emphasis). DiscRecording writes the pregap as digital
    /// silence by calling `producePreGap`, and puts CD-Text in the lead-in when `DRCDTextKey`
    /// is set; a drive that can't write CD-Text fails the burn with kDRDeviceCantWriteCDTextErr
    /// rather than leaving it out silently.
    func beginAudioBurn(_ session: ActiveBurnSession, disc: AudioBurnDisc) {
        let context = session.context
        func fail(_ title: String, _ summary: String, _ advice: String) {
            finishBurnSession(session, report: makeBurnReport(
                context, isSuccess: false, title: title, summary: summary, sectors: 0, bytes: 0, advice: advice))
        }
        guard context.mediaType.contains("CD") else {
            fail("Audio Needs a CD", "An audio disc can only be written to a CD-R or CD-RW; \(context.driveName) holds \(context.mediaType).",
                 "Nothing was written. Insert a blank CD-R and burn again.")
            return
        }
        var tracks: [DRTrack] = []
        for item in disc.tracks {
            guard let producer = PCMTrackProducer(url: item.pcm, frames: item.frames, name: item.title) else {
                fail("Could Not Prepare Burn", "Krouton couldn't open the rendered audio for \(item.title).",
                     "Nothing was written. Try the burn again.")
                return
            }
            session.audioProducers.append(producer)
            guard let track = DRTrack(producer: producer),
                  let length = DRMSF(frames: UInt32(item.frames)),
                  let pregap = DRMSF(frames: UInt32(item.pregapFrames)) else {
                fail("Could Not Prepare Burn", "DiscRecording refused track \(tracks.count + 1).", "Nothing was written. Try the burn again.")
                return
            }
            var props: [String: Any] = [
                DRTrackLengthKey: length,
                DRPreGapLengthKey: pregap,
                DRBlockSizeKey: NSNumber(value: 2352),
                DRBlockTypeKey: NSNumber(value: 0),
                DRDataFormKey: NSNumber(value: 0),
                DRSessionFormatKey: NSNumber(value: 0),
                DRTrackModeKey: NSNumber(value: 0),
                DRVerificationTypeKey: DRVerificationTypeNone,
            ]
            let isrc = item.isrc.uppercased().filter { $0.isLetter || $0.isNumber }
            if isrc.count == 12 { props[DRTrackISRCKey] = Data(isrc.utf8) }
            track.setProperties(props)
            tracks.append(track)
        }
        // CD-Extra: a layout of two sessions, the audio and then the data.
        var layout: Any = tracks
        if !disc.dataSessionFiles.isEmpty {
            guard let dataTrack = Self.cdExtraDataTrack(for: disc) else {
                fail("Could Not Prepare Burn", "Krouton couldn't read every file for the data session.",
                     "Nothing was written. Check that the CD-Extra files still exist, then burn again.")
                return
            }
            layout = [tracks, [dataTrack]]
        }
        guard let burn = DRBurn(for: session.device) else {
            fail("Could Not Prepare Burn", "DiscRecording could not create a burn for \(context.driveName).",
                 "Nothing was written. Reconnect the drive and try again.")
            return
        }
        var props = burn.properties() as? [String: Any] ?? [:]
        props[DRBurnStrategyKey] = DRBurnStrategyCDSAO
        props[DRBurnStrategyIsRequiredKey] = NSNumber(value: true)
        let mcn = disc.mediaCatalogNumber.filter(\.isNumber)
        if mcn.count == 13 { props[DRMediaCatalogNumberKey] = Data(mcn.utf8) }
        if disc.writeCDText, let block = Self.cdTextBlock(for: disc) { props[DRCDTextKey] = block }
        burn.setProperties(props)
        startWriting(session, burn: burn, layout: layout)
    }

    /// The CD-Extra data session: the files in place (DiscRecording reads them while it
    /// burns), under ISO 9660 + Joliet + HFS+, with the Blue Book's CDPLUS folder at the root.
    static func cdExtraDataTrack(for disc: AudioBurnDisc) -> DRTrack? {
        let name = disc.dataVolumeLabel.isEmpty ? "CD-Extra" : disc.dataVolumeLabel
        guard let root = DRFolder(name: name) as DRFolder? else { return nil }
        root.setExplicitFilesystemMask(DRFilesystemMask(UInt32(
            DRFilesystemInclusionMaskISO9660 | DRFilesystemInclusionMaskJoliet | DRFilesystemInclusionMaskHFSPlus)))
        let names = Set(disc.dataSessionFiles.map { $0.lastPathComponent.uppercased() })
        if !names.contains("CDPLUS"), let cdPlus = DRFolder(name: "CDPLUS") as DRFolder? {
            root.addChild(cdPlus)
        }
        for url in disc.dataSessionFiles {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else { return nil }
            if isDirectory.boolValue {
                guard let folder = DRFolder(path: url.path) as DRFolder? else { return nil }
                root.addChild(folder)
            } else {
                guard let file = DRFile(path: url.path) as DRFile? else { return nil }
                root.addChild(file)
            }
        }
        return DRTrack(forRootFolder: root)
    }

    /// Index 0 of the track dictionaries is the disc; 1...n are the tracks.
    static func cdTextBlock(for disc: AudioBurnDisc) -> DRCDTextBlock? {
        let encoding = UInt(DRCDTextEncodingISOLatin1Modified)
        guard let block = DRCDTextBlock(language: "en", encoding: encoding) else { return nil }
        var dictionaries: [[String: Any]] = [[
            DRCDTextTitleKey: CDTextSanitizer.sanitize(disc.albumTitle),
            DRCDTextPerformerKey: CDTextSanitizer.sanitize(disc.albumPerformer),
        ]]
        // Plain ASCII, as the sanitizer gives it, so older car stereos show it correctly.
        for track in disc.tracks {
            dictionaries.append([
                DRCDTextTitleKey: CDTextSanitizer.sanitize(track.title),
                DRCDTextPerformerKey: CDTextSanitizer.sanitize(track.performer),
            ])
        }
        block.setTrackDictionaries(dictionaries)
        return block
    }
}

// MARK: - Reading a track's source

/// Fills burn buffers from a track's source file, for the producers DiscRecording calls on its
/// own burn thread: no locks and no allocation.
enum TrackSourceRead {
    /// Reads `length` bytes at `offset` into `buffer`, retrying interrupted and partial reads.
    /// Only when the file ends past byte `padsAfter` (inside the track's last frame) is the rest
    /// filled with silence. A read error, or a file that ends anywhere else, returns false: the
    /// producer then returns 0, which is how a producer tells DiscRecording to fail the burn.
    static func fill(_ buffer: UnsafeMutablePointer<CChar>, length: Int, from descriptor: Int32,
                     at offset: Int64, padsAfter: Int64) -> Bool {
        var got = 0
        while got < length {
            let read = pread(descriptor, buffer + got, length - got, off_t(offset + Int64(got)))
            if read > 0 {
                got += read
            } else if read < 0 && errno == EINTR {
                continue
            } else if read == 0 && offset + Int64(got) > padsAfter {
                memset(buffer + got, 0, length - got)
                return true
            } else {
                return false
            }
        }
        return true
    }
}

/// A track producer that remembers when its source could not be read, so the burn's report
/// names the cause instead of DiscRecording's generic error (see `makeBurnReport`).
protocol TrackSourceReporting: AnyObject {
    /// What the user knows the source as: the track's title, or the image's file name.
    var sourceName: String { get }
    /// True once a read for this track failed and the burn was told to stop.
    var sourceReadFailed: Bool { get }
}

// MARK: - PCM producer

/// Feeds one track's PCM to DiscRecording, which calls it from its own burn thread.
///
/// Programmer's notes: the methods are found by Objective-C selector (`initWithProducer:` takes
/// an `id`), so each one is named with `@objc(...)` exactly as `DRTrackDataProduction` declares
/// it. DiscRecording asks for data in order, so a locked running offset is enough; `address`
/// is the on-disc address, not an offset into this file, so it isn't used. Only the track's
/// last frame may come up short and be padded with silence; any other short read or read
/// error returns 0, which fails the burn, so a disc never gets silence in place of audio.
final class PCMTrackProducer: NSObject, Sendable, TrackSourceReporting {
    private struct Progress: Sendable {
        var offset: Int64 = 0
        var readFailed = false
    }

    private let descriptor: Int32
    private let frames: Int64
    let sourceName: String
    private let progress = OSAllocatedUnfairLock(initialState: Progress())

    init?(url: URL, frames: Int64, name: String) {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { return nil }
        descriptor = fd
        self.frames = frames
        sourceName = name
    }

    deinit { close(descriptor) }

    var sourceReadFailed: Bool { progress.withLock { $0.readFailed } }

    @objc(estimateLengthOfTrack:)
    func estimateLength(of track: DRTrack) -> UInt64 { UInt64(frames) }

    @objc(prepareTrack:forBurn:toMedia:)
    func prepare(_ track: DRTrack, burn: DRBurn, media: NSDictionary) -> Bool {
        progress.withLock { $0 = Progress() }
        return true
    }

    @objc(cleanupTrackAfterBurn:)
    func cleanupAfterBurn(_ track: DRTrack) {}

    @objc(producePreGapForTrack:intoBuffer:length:atAddress:blockSize:ioFlags:)
    func producePreGap(_ track: DRTrack, buffer: UnsafeMutablePointer<CChar>, length: UInt32,
                       address: UInt64, blockSize: UInt32, flags: UnsafeMutablePointer<UInt32>) -> UInt32 {
        memset(buffer, 0, Int(length))
        return length
    }

    @objc(produceDataForTrack:intoBuffer:length:atAddress:blockSize:ioFlags:)
    func produceData(_ track: DRTrack, buffer: UnsafeMutablePointer<CChar>, length: UInt32,
                     address: UInt64, blockSize: UInt32, flags: UnsafeMutablePointer<UInt32>) -> UInt32 {
        produce(into: buffer, length: length)
    }

    /// The track's next `length` bytes, or 0 when the file can't supply them.
    func produce(into buffer: UnsafeMutablePointer<CChar>, length: UInt32) -> UInt32 {
        let start = progress.withLock { state in
            let current = state.offset
            state.offset += Int64(length)
            return current
        }
        let lastFrameStart = max(0, frames - 1) * 2352
        guard TrackSourceRead.fill(buffer, length: Int(length), from: descriptor, at: start, padsAfter: lastFrameStart) else {
            progress.withLock { $0.readFailed = true }
            return 0
        }
        return length
    }

    @objc(prepareTrackForVerification:)
    func prepareForVerification(_ track: DRTrack) -> Bool { true }

    @objc(verifyPreGapForTrack:inBuffer:length:atAddress:blockSize:ioFlags:)
    func verifyPreGap(_ track: DRTrack, buffer: UnsafePointer<CChar>, length: UInt32,
                      address: UInt64, blockSize: UInt32, flags: UnsafeMutablePointer<UInt32>) -> Bool { true }

    @objc(verifyDataForTrack:inBuffer:length:atAddress:blockSize:ioFlags:)
    func verifyData(_ track: DRTrack, buffer: UnsafePointer<CChar>, length: UInt32,
                    address: UInt64, blockSize: UInt32, flags: UnsafeMutablePointer<UInt32>) -> Bool { true }

    @objc(cleanupTrackAfterVerification:)
    func cleanupAfterVerification(_ track: DRTrack) -> Bool { true }
}
