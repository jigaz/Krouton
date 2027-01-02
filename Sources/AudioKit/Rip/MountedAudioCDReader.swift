import AudioToolbox
import CryptoKit
import Foundation
import OpticalCore

// MARK: - Audio CD Ripping (from the volume macOS mounts)

/// One track of an audio CD as macOS mounts it: an AIFF file per track, with its place on the disc.
public struct MountedCDTrackDescriptor: Identifiable, Sendable, Equatable {
    public var id: Int { trackNumber }
    public let trackNumber: Int
    /// The AIFF file macOS shows for the track.
    public let sourceAIFFURL: URL
    /// The track's first frame on the disc.
    public let startBlockLBA: Int
    let frameCount75fps: Int
    /// Its length as MM:SS:FF.
    public let durationMMSSFF: String
    /// Its PCM size in bytes.
    public let byteSize: Int64
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    let preEmphasis: Bool
    public var title: String
    public var performer: String
}

/// A mounted audio CD: its table of contents (from `.TOC.plist`) and tracks.
public struct MountedAudioCDSnapshot: Sendable, Equatable {
    public let mountPath: String
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    public let volumeName: String
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    public let firstTrack: Int
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    let lastTrack: Int
    /// Where the lead-out starts.
    public let leadoutBlockLBA: Int
    /// The MusicBrainz disc ID computed from the table of contents.
    public let musicBrainzDiscID: String
    public var albumTitle: String
    public var albumPerformer: String
    public var tracks: [MountedCDTrackDescriptor]
    /// PCM bytes of every track together.
    public var totalPCMBytes: Int64 { tracks.reduce(0) { $0 + $1.byteSize } }
}

/// One ripped track: where it went, its CRC-32 and size.
public struct RippedTrackResult: Sendable {
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    public let trackNumber: Int
    public let outputURL: URL
    /// CRC-32 of the track's PCM, as rip logs print it.
    public let crc32Hex: String
    /// Bytes of the output file.
    public let bytesWritten: Int64
}

/// Rips audio CDs from the volume macOS mounts (its AIFF files and `.TOC.plist`), not by reading
/// the drive directly.
public enum MountedAudioCDReader {
    /// The mounted audio CD, at `preferredMountPath` or the first found under /Volumes; nil when
    /// there is none.
    public static func scanMountedAudioCD(preferredMountPath: String? = nil) -> MountedAudioCDSnapshot? {
        let fm = FileManager.default
        var mounts: [String] = []
        if let pref = preferredMountPath, !pref.isEmpty, fm.fileExists(atPath: (pref as NSString).appendingPathComponent(".TOC.plist")) {
            mounts.append(pref)
        }
        if fm.fileExists(atPath: "/Volumes/Audio CD/.TOC.plist") { mounts.append("/Volumes/Audio CD") }
        if let vols = try? fm.contentsOfDirectory(atPath: "/Volumes") {
            for v in vols.sorted() {
                let p = "/Volumes/\(v)"
                if !mounts.contains(p), fm.fileExists(atPath: "\(p)/.TOC.plist") { mounts.append(p) }
            }
        }
        return mounts.first.flatMap(audioCD(mountedAt:))
    }

    /// The audio CD mounted at `mountPath`, from its table of contents; nil when there is none.
    static func audioCD(mountedAt mountPath: String) -> MountedAudioCDSnapshot? {
        let fm = FileManager.default
        guard let plistData = try? Data(contentsOf: URL(fileURLWithPath: "\(mountPath)/.TOC.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any],
              let sessions = plist["Sessions"] as? [[String: Any]],
              let firstSession = sessions.first,
              let trackArray = firstSession["Track Array"] as? [[String: Any]] else { return nil }

        let firstTrack = firstSession["First Track"] as? Int ?? 1
        let lastTrack = firstSession["Last Track"] as? Int ?? trackArray.count
        let leadoutLBA = firstSession["Leadout Block"] as? Int ?? 333_000
        let volName = (mountPath as NSString).lastPathComponent

        let dirFiles = (try? fm.contentsOfDirectory(atPath: mountPath)) ?? []
        var aiffByTrack: [Int: URL] = [:]
        for f in dirFiles where f.lowercased().hasSuffix(".aiff") || f.lowercased().hasSuffix(".aif") {
            if let tNum = Int(f.prefix(while: { $0.isNumber })) {
                aiffByTrack[tNum] = URL(fileURLWithPath: mountPath).appendingPathComponent(f)
            }
        }

        var offsets99 = Array(repeating: 0, count: 100)
        offsets99[0] = leadoutLBA + 150
        var descriptors: [MountedCDTrackDescriptor] = []

        for (idx, item) in trackArray.enumerated() {
            let tNum = item["Point"] as? Int ?? (idx + 1)
            let startLBA = item["Start Block"] as? Int ?? 150
            let nextLBA = (idx + 1 < trackArray.count) ? (trackArray[idx + 1]["Start Block"] as? Int ?? leadoutLBA) : leadoutLBA
            let frames = max(75, nextLBA - startLBA)
            if tNum >= 1 && tNum <= 99 { offsets99[tNum] = startLBA + 150 }
            if (item["Data"] as? Bool) == true { continue }
            let preEmp = item["Pre-Emphasis Enabled"] as? Bool ?? false
            let aiffURL = aiffByTrack[tNum] ?? URL(fileURLWithPath: mountPath).appendingPathComponent("\(tNum) Audio Track.aiff")
            let fSize = (try? fm.attributesOfItem(atPath: aiffURL.path)[.size] as? Int64) ?? Int64(frames * 2352)
            let baseName = aiffURL.deletingPathExtension().lastPathComponent
            let cleanTitle = baseName.hasSuffix("Audio Track")
                ? String(format: "Track %02d (LBA %d)", tNum, startLBA)
                : baseName
            descriptors.append(MountedCDTrackDescriptor(
                trackNumber: tNum, sourceAIFFURL: aiffURL, startBlockLBA: startLBA,
                frameCount75fps: frames, durationMMSSFF: RedBookAudio.formatFramesToMMSSFF(Int64(frames)),
                byteSize: fSize, preEmphasis: preEmp, title: cleanTitle,
                performer: volName
            ))
        }

        var hexTOC = String(format: "%02X%02X", firstTrack, lastTrack)
        for off in offsets99 { hexTOC += String(format: "%08X", off) }
        let digest = Insecure.SHA1.hash(data: Data(hexTOC.utf8))
        let mbDiscID = Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: ".").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "-")

        return MountedAudioCDSnapshot(
            mountPath: mountPath, volumeName: volName, firstTrack: firstTrack, lastTrack: lastTrack,
            leadoutBlockLBA: leadoutLBA, musicBrainzDiscID: mbDiscID,
            albumTitle: volName == "Audio CD" ? "Audio CD (\(descriptors.count) Tracks)" : volName,
            albumPerformer: "", tracks: descriptors
        )
    }

    /// Whether `disc` is still the disc mounted where it was scanned.
    public static func isStillMounted(_ disc: MountedAudioCDSnapshot) -> Bool {
        audioCD(mountedAt: disc.mountPath)?.musicBrainzDiscID == disc.musicBrainzDiscID
    }

    // MARK: - Ripping a Track

    private static let opticalRipLock = NSLock()

    /// Rips one track of `disc` to `codec` in `folder`, one track at a time across the app. The
    /// track gets its name only when all of it was read and saved: until then it is written
    /// beside it, and an earlier rip of the track stays as it is when this throws.
    public static func extractSingleTrack(
        track: MountedCDTrackDescriptor,
        of disc: MountedAudioCDSnapshot,
        codec: RipCodec,
        into folder: RipFolder,
        fileStem: String? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil,
        onProgress: (@Sendable (Double, Int64) -> Void)? = nil
    ) throws -> RippedTrackResult {
        opticalRipLock.lock()
        defer { opticalRipLock.unlock() }

        let destURL = outputURL(track: track, codec: codec, folder: folder.url, fileStem: fileStem)
        try FileManager.default.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let output = try OutputFileReplacement.begin(replacing: [destURL])
        defer { output.discard() }

        let crc = try copyTrack(track, of: disc, codec: codec, to: output.stagedURL(for: destURL),
                                shouldCancel: shouldCancel ?? { false }, onProgress: onProgress)
        try output.commit()

        let finalSize = (try? FileManager.default.attributesOfItem(atPath: destURL.path)[.size] as? Int64) ?? track.byteSize
        onProgress?(1.0, finalSize)
        return RippedTrackResult(
            trackNumber: track.trackNumber,
            outputURL: destURL,
            crc32Hex: String(format: "%08X", crc),
            bytesWritten: finalSize
        )
    }

    /// Where the track goes. `fileStem` is the naming pattern's result; a "/" in it makes folders.
    static func outputURL(track: MountedCDTrackDescriptor, codec: RipCodec, folder: URL, fileStem: String?) -> URL {
        let parts = RipFolder.pathParts(fileStem ?? "")
        guard let last = parts.last else {
            let title = track.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return folder.appendingPathComponent(
                String(format: "%02d - %@.%@", track.trackNumber, title.isEmpty ? "Track" : title, codec.fileExtension))
        }
        return parts.dropLast().reduce(folder) { $0.appendingPathComponent($1, isDirectory: true) }
            .appendingPathComponent("\(last).\(codec.fileExtension)")
    }

    /// Copies all of the track to a new file at `destination` and returns the CRC-32 of its
    /// samples, or throws.
    private static func copyTrack(
        _ track: MountedCDTrackDescriptor,
        of disc: MountedAudioCDSnapshot,
        codec: RipCodec,
        to destination: URL,
        shouldCancel: () -> Bool,
        onProgress: (@Sendable (Double, Int64) -> Void)?
    ) throws -> UInt32 {
        let number = track.trackNumber
        var source: ExtAudioFileRef?
        var status: OSStatus = -1
        for attempt in 1...4 {
            status = ExtAudioFileOpenURL(track.sourceAIFFURL as CFURL, &source)
            if status == noErr, source != nil { break }
            Thread.sleep(forTimeInterval: Double(attempt) * 0.25)
        }
        guard status == noErr, let srcRef = source else { throw AudioRipError.cannotOpen(track: number, status: status) }
        defer { ExtAudioFileDispose(srcRef) }
        // Checked with the file open: every CD without a name mounts at the same path, and this
        // one can't be swapped now without the reads below failing.
        guard isStillMounted(disc) else { throw AudioRipError.discChanged }

        var clientDesc = AudioStreamBasicDescription(
            mSampleRate: 44100.0, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0
        )
        let descSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        status = ExtAudioFileSetProperty(srcRef, kExtAudioFileProperty_ClientDataFormat, descSize, &clientDesc)
        guard status == noErr else { throw AudioRipError.cannotOpen(track: number, status: status) }
        var fileFrames: Int64 = 0
        var fileFramesSize = UInt32(MemoryLayout<Int64>.size)
        status = ExtAudioFileGetProperty(srcRef, kExtAudioFileProperty_FileLengthFrames, &fileFramesSize, &fileFrames)
        guard status == noErr else { throw AudioRipError.cannotOpen(track: number, status: status) }
        // All of the file macOS shows for the track. The table of contents can give a longer
        // track than that, never a reason to read past it.
        let expected = min(fileFrames, Int64(max(75, track.frameCount75fps)) * 588)

        var destinationRef = try createFile(at: destination, codec: codec)
        defer { if let open = destinationRef { ExtAudioFileDispose(open) } }
        guard let dstRef = destinationRef else { throw AudioRipError.cannotCreate(file: destination.lastPathComponent, status: -1) }
        status = ExtAudioFileSetProperty(dstRef, kExtAudioFileProperty_ClientDataFormat, descSize, &clientDesc)
        guard status == noErr else { throw AudioRipError.cannotCreate(file: destination.lastPathComponent, status: status) }

        let framesPerChunk: Int64 = 14_700
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Int(framesPerChunk) * 4, alignment: 16)
        defer { buffer.deallocate() }
        func bufferList(frames: Int64) -> AudioBufferList {
            AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(frames * 4), mData: buffer))
        }
        var crc: UInt32 = 0xFFFFFFFF
        try RipTrackCopy.run(
            track: number, expected: expected, framesPerChunk: framesPerChunk, shouldCancel: shouldCancel,
            read: { wanted in
                var frames = UInt32(wanted)
                var list = bufferList(frames: wanted)
                let readStatus = ExtAudioFileRead(srcRef, &frames, &list)
                guard readStatus == noErr else { throw AudioRipError.readFailed(track: number, status: readStatus) }
                return Int64(frames)
            },
            write: { frames in
                let bytes = buffer.assumingMemoryBound(to: UInt8.self)
                for i in 0..<Int(frames * 4) { crc = CRC32.update(crc, bytes[i]) }
                var list = bufferList(frames: frames)
                let writeStatus = ExtAudioFileWrite(dstRef, UInt32(frames), &list)
                guard writeStatus == noErr else { throw AudioRipError.writeFailed(track: number, status: writeStatus) }
            },
            onProgress: { onProgress?(min(0.99, Double($0) / Double(expected)), $0 * 4) }
        )
        // Closing writes what the encoder still holds, so a disk can turn out full only here.
        destinationRef = nil
        status = ExtAudioFileDispose(dstRef)
        guard status == noErr else { throw AudioRipError.writeFailed(track: number, status: status) }
        return ~crc
    }

    private static func createFile(at url: URL, codec: RipCodec) throws -> ExtAudioFileRef? {
        let formatID: AudioFormatID
        let fileTypeID: AudioFileTypeID
        switch codec {
        case .flac: formatID = kAudioFormatFLAC; fileTypeID = kAudioFileFLACType
        case .alac: formatID = kAudioFormatAppleLossless; fileTypeID = kAudioFileM4AType
        case .wav: formatID = kAudioFormatLinearPCM; fileTypeID = kAudioFileWAVEType
        case .aiff: formatID = kAudioFormatLinearPCM; fileTypeID = kAudioFileAIFFType
        }
        let isPCM = formatID == kAudioFormatLinearPCM
        var flags: AudioFormatFlags = isPCM ? kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked : 0
        if codec == .aiff { flags |= kAudioFormatFlagIsBigEndian }
        var format = AudioStreamBasicDescription(
            mSampleRate: 44100.0, mFormatID: formatID, mFormatFlags: flags,
            mBytesPerPacket: isPCM ? 4 : 0, mFramesPerPacket: isPCM ? 1 : 0,
            mBytesPerFrame: isPCM ? 4 : 0, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0
        )
        var file: ExtAudioFileRef?
        let status = ExtAudioFileCreateWithURL(url as CFURL, fileTypeID, &format, nil, AudioFileFlags.eraseFile.rawValue, &file)
        guard status == noErr else { throw AudioRipError.cannotCreate(file: url.lastPathComponent, status: status) }
        return file
    }
}
