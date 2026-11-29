import AudioToolbox
import CryptoKit
import Foundation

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
        guard let mountPath = mounts.first,
              let plistData = try? Data(contentsOf: URL(fileURLWithPath: "\(mountPath)/.TOC.plist")),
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

    private static let opticalRipLock = NSLock()

    /// Rips one track to `codec` in `outputDirectory`, one track at a time across the app.
    public static func extractSingleTrack(
        track: MountedCDTrackDescriptor,
        codec: RipCodec,
        outputDirectory: URL,
        fileStem: String? = nil,
        shouldCancel: (@Sendable () -> Bool)? = nil,
        onProgress: (@Sendable (Double, Int64) -> Void)? = nil
    ) throws -> RippedTrackResult {
        opticalRipLock.lock()
        defer { opticalRipLock.unlock() }

        let fm = FileManager.default
        try fm.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let safeTitle = track.title.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)

        let ext = codec.fileExtension
        let formatID: AudioFormatID
        let fileTypeID: AudioFileTypeID
        switch codec {
        case .flac: formatID = kAudioFormatFLAC; fileTypeID = kAudioFileFLACType
        case .alac: formatID = kAudioFormatAppleLossless; fileTypeID = kAudioFileM4AType
        case .wav: formatID = kAudioFormatLinearPCM; fileTypeID = kAudioFileWAVEType
        case .aiff: formatID = kAudioFormatLinearPCM; fileTypeID = kAudioFileAIFFType
        }

        // `fileStem` is the naming pattern's result; a "/" in it makes folders.
        var destURL: URL
        let parts = (fileStem ?? "").split(separator: "/").map {
            $0.replacingOccurrences(of: ":", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
        }.filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        if let last = parts.last {
            destURL = outputDirectory
            for folder in parts.dropLast() { destURL.appendPathComponent(folder, isDirectory: true) }
            try fm.createDirectory(at: destURL, withIntermediateDirectories: true)
            destURL.appendPathComponent("\(last).\(ext)")
        } else {
            let outName = String(format: "%02d - %@.%@", track.trackNumber, safeTitle.isEmpty ? "Track" : safeTitle, ext)
            destURL = outputDirectory.appendingPathComponent(outName)
        }
        if fm.fileExists(atPath: destURL.path) { try? fm.removeItem(at: destURL) }

        var inFile: ExtAudioFileRef?
        var openStatus: OSStatus = -1
        for attempt in 1...4 {
            openStatus = ExtAudioFileOpenURL(track.sourceAIFFURL as CFURL, &inFile)
            if openStatus == noErr, inFile != nil { break }
            Thread.sleep(forTimeInterval: Double(attempt) * 0.25)
        }
        guard openStatus == noErr, let srcRef = inFile else {
            throw NSError(domain: "MountedAudioCDReader", code: Int(openStatus), userInfo: [NSLocalizedDescriptionKey: "Cannot open optical track \(track.sourceAIFFURL.lastPathComponent) (OSStatus \(openStatus))"])
        }

        var clientDesc = AudioStreamBasicDescription(
            mSampleRate: 44100.0, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0
        )
        ExtAudioFileSetProperty(srcRef, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &clientDesc)

        var outDesc = AudioStreamBasicDescription(
            mSampleRate: 44100.0, mFormatID: formatID,
            mFormatFlags: formatID == kAudioFormatLinearPCM ? (fileTypeID == kAudioFileAIFFType ? (kAudioFormatFlagIsBigEndian | kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked) : (kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked)) : 0,
            mBytesPerPacket: formatID == kAudioFormatLinearPCM ? 4 : 0, mFramesPerPacket: formatID == kAudioFormatLinearPCM ? 1 : 0,
            mBytesPerFrame: formatID == kAudioFormatLinearPCM ? 4 : 0, mChannelsPerFrame: 2, mBitsPerChannel: 16, mReserved: 0
        )

        var outFile: ExtAudioFileRef?
        let createStatus = ExtAudioFileCreateWithURL(destURL as CFURL, fileTypeID, &outDesc, nil, AudioFileFlags.eraseFile.rawValue, &outFile)
        guard createStatus == noErr, let dstRef = outFile else {
            ExtAudioFileDispose(srcRef)
            throw NSError(domain: "MountedAudioCDReader", code: Int(createStatus), userInfo: [NSLocalizedDescriptionKey: "Cannot create output file \(destURL.lastPathComponent) (OSStatus \(createStatus))"])
        }
        ExtAudioFileSetProperty(dstRef, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout<AudioStreamBasicDescription>.size), &clientDesc)

        // The whole track as the TOC sizes it; the read stops early if the file is shorter.
        let maxAudioFrames = Int64(max(75, track.frameCount75fps)) * 588
        let totalExpectedBytes = max(1, maxAudioFrames * 4)
        let framesPerChunk: UInt32 = 14_700
        let bufBytes = Int(framesPerChunk * 4)
        let rawBuffer = UnsafeMutableRawPointer.allocate(byteCount: bufBytes, alignment: 16)
        defer { rawBuffer.deallocate() }

        var framesReadTotal: Int64 = 0
        var bytesProcessed: Int64 = 0
        var crc: UInt32 = 0xFFFFFFFF

        while framesReadTotal < maxAudioFrames {
            if shouldCancel?() == true {
                ExtAudioFileDispose(dstRef)
                ExtAudioFileDispose(srcRef)
                try? fm.removeItem(at: destURL)
                throw NSError(domain: "MountedAudioCDReader", code: -999, userInfo: [NSLocalizedDescriptionKey: "Canceled"])
            }
            let remainingFrames = UInt32(min(Int64(framesPerChunk), maxAudioFrames - framesReadTotal))
            var numFrames = remainingFrames
            let audioBuf = AudioBuffer(mNumberChannels: 2, mDataByteSize: UInt32(Int(remainingFrames) * 4), mData: rawBuffer)
            var bufList = AudioBufferList(mNumberBuffers: 1, mBuffers: audioBuf)
            let readErr = ExtAudioFileRead(srcRef, &numFrames, &bufList)
            if readErr != noErr || numFrames == 0 { break }

            let validBytes = Int(numFrames * 4)
            let bytePtr = rawBuffer.assumingMemoryBound(to: UInt8.self)
            for i in stride(from: 0, to: validBytes, by: 4) {
                crc = CRC32.update(crc, bytePtr[i])
                crc = CRC32.update(crc, bytePtr[i + 1])
                crc = CRC32.update(crc, bytePtr[i + 2])
                crc = CRC32.update(crc, bytePtr[i + 3])
            }

            let writeErr = ExtAudioFileWrite(dstRef, numFrames, &bufList)
            if writeErr != noErr { break }

            framesReadTotal += Int64(numFrames)
            bytesProcessed += Int64(validBytes)
            onProgress?(min(0.99, Double(bytesProcessed) / Double(totalExpectedBytes)), bytesProcessed)
        }

        ExtAudioFileDispose(dstRef)
        ExtAudioFileDispose(srcRef)
        Thread.sleep(forTimeInterval: 0.15)

        guard bytesProcessed > 0 else {
            try? fm.removeItem(at: destURL)
            throw NSError(domain: "MountedAudioCDReader", code: -5, userInfo: [NSLocalizedDescriptionKey: "Zero PCM frames readable on track \(track.trackNumber) (optical media error)"])
        }

        let finalSize = (try? fm.attributesOfItem(atPath: destURL.path)[.size] as? Int64) ?? bytesProcessed
        onProgress?(1.0, finalSize)
        return RippedTrackResult(
            trackNumber: track.trackNumber,
            outputURL: destURL,
            crc32Hex: String(format: "%08X", ~crc),
            bytesWritten: finalSize
        )
    }
}
