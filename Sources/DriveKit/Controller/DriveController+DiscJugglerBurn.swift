@preconcurrency import DiscRecording
import Foundation
import OpticalCore
import os

// MARK: - DiscJuggler (.cdi) burn

@MainActor
extension DriveController {
    /// Burns a self-booting Dreamcast `.cdi` as two sessions: the audio, then the data track,
    /// read straight from the image. `DiscJugglerImage.audioDataPlan` has checked that
    /// the data lands at the address the image was mastered for.
    ///
    /// Programmer's notes: a data track stored as 2,336-byte Mode 2 sectors (the usual case) is
    /// written as Mode 2 raw (`kDRBlockTypeMode2Data`), so the image's own subheaders and
    /// EDC/ECC go to the disc unchanged and the drive adds only sync and header. If this
    /// DiscRecording's Mode 2 block isn't 2,336 bytes, or the image keeps only 2,048 bytes a
    /// sector, the user data is written as Mode 2 Form 1 instead. Nothing here has been burned
    /// on real hardware yet.
    func beginDiscJugglerBurn(_ session: ActiveBurnSession, imageURL: URL) {
        let context = session.context
        func fail(_ title: String, _ summary: String, _ advice: String) {
            finishBurnSession(session, report: makeBurnReport(
                context, isSuccess: false, title: title, summary: summary, sectors: 0, bytes: 0, advice: advice))
        }
        guard context.mediaType.contains("CD") else {
            fail("Dreamcast Needs a CD", "A Dreamcast reads CD-R; \(context.driveName) holds \(context.mediaType).",
                 "Nothing was written. Insert a blank CD-R (not CD-RW, which a Dreamcast reads poorly) and burn again.")
            return
        }
        let plan: (audio: [DiscJugglerImage.Track], data: DiscJugglerImage.Track)
        do {
            plan = try DiscJugglerImage.read(imageURL).audioDataPlan()
        } catch {
            fail("Can't Burn This Image", error.localizedDescription, "Nothing was written.")
            return
        }
        var audioTracks: [DRTrack] = []
        for track in plan.audio {
            guard let made = makeTrack(session, imageURL: imageURL, track: track, layout: Self.audioLayout) else {
                fail("Could Not Prepare Burn", "Krouton couldn't read the audio in \(imageURL.lastPathComponent).", "Nothing was written.")
                return
            }
            audioTracks.append(made)
        }
        guard let dataTrack = makeTrack(session, imageURL: imageURL, track: plan.data, layout: Self.dataLayout(for: plan.data)) else {
            fail("Could Not Prepare Burn", "Krouton couldn't read the data track in \(imageURL.lastPathComponent).", "Nothing was written.")
            return
        }
        guard let burn = DRBurn(for: session.device) else {
            fail("Could Not Prepare Burn", "DiscRecording could not create a burn for \(context.driveName).",
                 "Nothing was written. Reconnect the drive and try again.")
            return
        }
        startWriting(session, burn: burn, layout: [audioTracks, [dataTrack]])
    }

    // MARK: - Tracks

    /// How a track's sectors are written: DiscRecording's block properties and where each
    /// block sits in a file sector.
    struct SectorLayout: Sendable {
        let blockSize: Int
        let blockType: Int
        let dataForm: Int
        let trackMode: Int
        let sessionFormat: Int
        let offsetInSector: Int
    }

    /// Red Book audio, as `beginAudioBurn` writes it.
    static var audioLayout: SectorLayout {
        SectorLayout(blockSize: 2_352, blockType: 0, dataForm: 0, trackMode: 0, sessionFormat: 0, offsetInSector: 0)
    }

    /// The TOC control nibble for a data track (digital data, recorded uninterrupted); the
    /// DiscRecording headers have no named constant for it.
    static var dataTrackMode: Int { 4 }

    static func dataLayout(for track: DiscJugglerImage.Track) -> SectorLayout {
        if track.mode == .mode1 {
            return SectorLayout(blockSize: Int(kDRBlockSizeMode1Data), blockType: Int(kDRBlockTypeMode1Data),
                                dataForm: Int(kDRDataFormMode1Data), trackMode: Self.dataTrackMode,
                                sessionFormat: Int(kDRSessionFormatMode1Data), offsetInSector: track.userDataOffset)
        }
        if track.sectorSize >= 2_336, Int(kDRBlockSizeMode2Data) == 2_336 {
            return SectorLayout(blockSize: 2_336, blockType: Int(kDRBlockTypeMode2Data),
                                dataForm: Int(kDRDataFormMode2Data), trackMode: Self.dataTrackMode,
                                sessionFormat: Int(kDRSessionFormatCDXA), offsetInSector: track.sectorSize == 2_352 ? 16 : 0)
        }
        return SectorLayout(blockSize: Int(kDRBlockSizeMode2Form1Data), blockType: Int(kDRBlockTypeMode2Form1Data),
                            dataForm: Int(kDRDataFormMode2Form1Data), trackMode: Self.dataTrackMode,
                            sessionFormat: Int(kDRSessionFormatCDXA), offsetInSector: track.userDataOffset)
    }

    private func makeTrack(_ session: ActiveBurnSession, imageURL: URL,
                           track: DiscJugglerImage.Track, layout: SectorLayout) -> DRTrack? {
        guard let producer = SectorTrackProducer(
            url: imageURL, firstByte: track.fileOffset, stride: track.sectorSize,
            offsetInSector: layout.offsetInSector, blockSize: layout.blockSize, blocks: track.frames,
            name: imageURL.lastPathComponent),
              let drTrack = DRTrack(producer: producer),
              let length = DRMSF(frames: UInt32(track.frames)),
              let pregap = DRMSF(frames: UInt32(track.pregapFrames)) else { return nil }
        session.audioProducers.append(producer)
        drTrack.setProperties([
            DRTrackLengthKey: length,
            DRPreGapLengthKey: pregap,
            DRBlockSizeKey: NSNumber(value: layout.blockSize),
            DRBlockTypeKey: NSNumber(value: layout.blockType),
            DRDataFormKey: NSNumber(value: layout.dataForm),
            DRSessionFormatKey: NSNumber(value: layout.sessionFormat),
            DRTrackModeKey: NSNumber(value: layout.trackMode),
            DRVerificationTypeKey: DRVerificationTypeNone,
        ])
        return drTrack
    }
}

// MARK: - Sector producer

/// Feeds one track from an image file: `blocks` blocks of `blockSize` bytes, each taken from
/// `offsetInSector` within a `stride`-byte sector, starting at `firstByte`. As with
/// `PCMTrackProducer`, only the track's last block may come up short and be padded; any other
/// short read or read error returns 0, which fails the burn.
final class SectorTrackProducer: NSObject, Sendable, TrackSourceReporting {
    private struct Progress: Sendable {
        var nextBlock: Int64 = 0
        var readFailed = false
    }

    private let descriptor: Int32
    private let firstByte: Int64
    private let stride: Int
    private let offsetInSector: Int
    private let blockSize: Int
    private let blocks: Int64
    let sourceName: String
    private let progress = OSAllocatedUnfairLock(initialState: Progress())

    init?(url: URL, firstByte: Int64, stride: Int, offsetInSector: Int, blockSize: Int, blocks: Int64, name: String) {
        guard offsetInSector + blockSize <= stride else { return nil }
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { return nil }
        descriptor = fd
        self.firstByte = firstByte
        self.stride = stride
        self.offsetInSector = offsetInSector
        self.blockSize = blockSize
        self.blocks = blocks
        sourceName = name
    }

    deinit { close(descriptor) }

    var sourceReadFailed: Bool { progress.withLock { $0.readFailed } }

    @objc(estimateLengthOfTrack:)
    func estimateLength(of track: DRTrack) -> UInt64 { UInt64(blocks) }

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

    /// The track's next blocks, as many as fit in `length`, or 0 when the image can't supply them.
    func produce(into buffer: UnsafeMutablePointer<CChar>, length: UInt32) -> UInt32 {
        let count = Int(length) / self.blockSize
        let first = progress.withLock { state in
            let current = state.nextBlock
            state.nextBlock += Int64(count)
            return current
        }
        for i in 0..<count {
            let block = first + Int64(i)
            let target = buffer + i * self.blockSize
            let at = firstByte + block * Int64(stride) + Int64(offsetInSector)
            let padsAfter = block == blocks - 1 ? at : Int64.max
            guard TrackSourceRead.fill(target, length: self.blockSize, from: descriptor, at: at, padsAfter: padsAfter) else {
                progress.withLock { $0.readFailed = true }
                return 0
            }
        }
        return UInt32(count * self.blockSize)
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
