import Foundation
import OpticalCore

// MARK: - Disc Image Operations (inspect, convert, mount, verify)

/// What the image inspector shows about one file.
public struct DiscImageInspectionReport: Sendable, Equatable {
    /// The file that was inspected.
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    public let fileURL: URL
    /// Its name.
    // periphery:ignore - read from the disc, drive or file and kept with its record; no view shows it yet.
    public let fileName: String
    /// The size of the data file (the .bin for a .cue).
    public let byteSize: Int64
    /// File systems, boot format and suggested blank.
    public let classification: DiscImageClassification
    /// The cue sheet's tracks, when there is one.
    public let cueTracks: [DiscImageCueTrack]
    /// The .bin a .cue names, when it was found.
    public let resolvedBinURL: URL?
}

/// File operations on disc images: inspect, convert between .bin and .iso and between .dmg and
/// .iso, mount, and verify. The `hdiutil` calls run as a `Process` with an argument array and block
/// until it exits.
public enum DiscImageInspector {
    static let hdiutilURL = URL(fileURLWithPath: "/usr/bin/hdiutil")

    /// Inspects any `.iso`, `.dmg`, `.cdr`, `.img`, `.bin`, or `.cue` file on disk using `DiscImageClassifier`.
    public static func inspectImageFile(at url: URL) -> DiscImageInspectionReport {
        let fm = FileManager.default
        let lowerExt = url.pathExtension.lowercased()
        var targetDataURL = url
        var cueTracks: [DiscImageCueTrack] = []
        var resolvedBinURL: URL? = nil

        if lowerExt == "cue", let cueText = try? String(contentsOf: url, encoding: .utf8) {
            cueTracks = DiscImageClassifier.parseCueSheet(cueText)
            if let binCandidate = resolveCompanionBinURL(forCueURL: url, cueText: cueText),
               fm.fileExists(atPath: binCandidate.path) {
                resolvedBinURL = binCandidate
                targetDataURL = binCandidate
            }
        } else if lowerExt == "bin" {
            let cueSibling = url.deletingPathExtension().appendingPathExtension("cue")
            if fm.fileExists(atPath: cueSibling.path),
               let cueText = try? String(contentsOf: cueSibling, encoding: .utf8) {
                cueTracks = DiscImageClassifier.parseCueSheet(cueText)
            }
        }

        let fileSize = Int64((try? targetDataURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        // The first 600 KB: sectors 0 to 299, which hold the ISO 9660 descriptors (16 on), an El
        // Torito record (17) and the UDF anchor (256).
        var headerData = Data()
        if let fh = try? FileHandle(forReadingFrom: targetDataURL) {
            defer { try? fh.close() }
            headerData = (try? fh.read(upToCount: 614_400)) ?? Data()
        }

        let asciiSample = String(decoding: headerData, as: UTF8.self)
        let classification = DiscImageClassifier.classifyDepotImage(
            byteSize: fileSize,
            signatureSampleASCII: asciiSample
        )

        return DiscImageInspectionReport(
            fileURL: url,
            fileName: url.lastPathComponent,
            byteSize: fileSize,
            classification: classification,
            cueTracks: cueTracks,
            resolvedBinURL: resolvedBinURL
        )
    }

    /// Resolves the `FILE "..." BINARY` path referenced inside a `.cue` sheet (or sibling `.bin`).
    static func resolveCompanionBinURL(forCueURL cueURL: URL, cueText: String) -> URL? {
        let dir = cueURL.deletingLastPathComponent()
        for rawLine in cueText.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.uppercased().hasPrefix("FILE "),
               let q1 = line.firstIndex(of: "\""),
               let q2 = line.lastIndex(of: "\""),
               q1 < q2 {
                let relName = String(line[line.index(after: q1)..<q2])
                let candidate = dir.appendingPathComponent(relName)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    return candidate
                }
            }
        }
        let sibling = cueURL.deletingPathExtension().appendingPathExtension("bin")
        return FileManager.default.fileExists(atPath: sibling.path) ? sibling : nil
    }

    /// Converts a raw 2,352-byte-sector `.bin` (or the `.bin` a `.cue` names) into a 2,048-byte-
    /// sector `.iso`, keeping each sector's user data. Returns the bytes written.
    public static func extractRawBinToISO(sourceURL: URL, outputISOURL: URL) throws -> Int64 {
        let fm = FileManager.default
        var binURL = sourceURL
        if sourceURL.pathExtension.lowercased() == "cue" {
            let cueText = (try? String(contentsOf: sourceURL, encoding: .utf8)) ?? ""
            if let resolved = resolveCompanionBinURL(forCueURL: sourceURL, cueText: cueText) {
                binURL = resolved
            }
        }

        if fm.fileExists(atPath: outputISOURL.path) {
            try fm.removeItem(at: outputISOURL)
        }

        let fileBytes = Int64((try? binURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        // A size that divides by 2352 isn't enough (one ISO in 147 has one): raw sectors start
        // with the CD-ROM sync pattern.
        let head: Data = try {
            let handle = try FileHandle(forReadingFrom: binURL)
            defer { try? handle.close() }
            return try handle.read(upToCount: 12) ?? Data()
        }()
        let isRaw2352 = fileBytes > 0 && fileBytes % 2352 == 0 && [UInt8](head) == DiscImageClassifier.cdRomSyncPattern
        guard isRaw2352 else {
            // Already 2,048-byte sectors: an APFS clone takes no time and no space.
            try StreamingFileIO.cloneOrCopy(from: binURL, to: outputISOURL)
            return Int64((try? outputISOURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
        return try StreamingFileIO.transformSectors(
            from: binURL, to: outputISOURL, inputSectorSize: 2352, outputSectorSize: 2048
        ) { _, raw, user in
            // Mode 2 Form 1 keeps its 2,048 bytes after the 8-byte subheader (24); Mode 1 after the header (16).
            let isMode2 = raw[15] == 0x02 && zip(raw[0..<12], DiscImageClassifier.cdRomSyncPattern).allSatisfy { $0 == $1 }
            let start = isMode2 ? 24 : 16
            user.copyMemory(from: UnsafeRawBufferPointer(rebasing: raw[start..<(start + 2048)]))
        }
    }

    /// Converts `.dmg` -> `.iso` (via `hdiutil convert -format UDTO -ov` + `.cdr` rename) or `.iso`/`.cdr` -> `.dmg` (`UDZO`).
    /// - Throws: `CancellationError` once `cancellation` stops hdiutil (Abort); what it had
    ///   written is deleted first.
    ///   An image already at `outputURL` stays until the new one is complete: hdiutil writes beside
    ///   it, and the result is moved into place (`OutputFileReplacement`); a folder there is refused.
    public static func convertDiskImageWithHdiutil(
        sourceURL: URL, outputURL: URL, cancellation: ImageBuildCancellation? = nil
    ) throws -> Int64 {
        let replacement = try OutputFileReplacement.begin(replacing: [outputURL])
        do {
            _ = try convertWithHdiutil(sourceURL: sourceURL, outputURL: replacement.stagedURL(for: outputURL),
                                       cancellation: cancellation)
            try replacement.commit()
        } catch {
            replacement.discard()
            throw error
        }
        return Int64((try? outputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    /// `convertDiskImageWithHdiutil`'s hdiutil run, writing to `outputURL` as given.
    private static func convertWithHdiutil(
        sourceURL: URL, outputURL: URL, cancellation: ImageBuildCancellation?
    ) throws -> Int64 {
        let fm = FileManager.default
        let targetExt = outputURL.pathExtension.lowercased()
        let formatArg = (targetExt == "iso" || targetExt == "cdr") ? "UDTO" : "UDZO"
        // hdiutil convert -format UDTO appends .cdr when target ends in .iso
        let cdrCandidate = URL(fileURLWithPath: outputURL.path + ".cdr")

        // stderr is drained while hdiutil runs (`runCapturing`), so a long error log can't stall it.
        let run: ImageToolProcess.CapturedRun
        do {
            run = try ImageToolProcess.runCapturing(
                executableURL: hdiutilURL,
                arguments: ["convert", sourceURL.path, "-format", formatArg, "-ov", "-o", outputURL.path],
                cancellation: cancellation)
        } catch is CancellationError {
            for partial in [outputURL, cdrCandidate] { try? fm.removeItem(at: partial) }
            throw CancellationError()
        }

        if !fm.fileExists(atPath: outputURL.path), fm.fileExists(atPath: cdrCandidate.path) {
            try fm.moveItem(at: cdrCandidate, to: outputURL)
        }

        guard run.status == 0, fm.fileExists(atPath: outputURL.path) else {
            let msg = run.errorText
            throw NSError(domain: "DiscImageInspector", code: Int(run.status), userInfo: [
                NSLocalizedDescriptionKey: msg.isEmpty ? "hdiutil convert failed (\(run.status))" : msg
            ])
        }
        return Int64((try? outputURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
    }

    /// Mounts an `.iso`, `.dmg`, `.cdr`, or `.img` in macOS Finder via `/usr/bin/hdiutil attach`.
    /// - Throws: `CancellationError` once `cancellation` stops hdiutil (Abort).
    public static func mountDiskImageInFinder(url: URL, cancellation: ImageBuildCancellation? = nil) throws -> String {
        // Both pipes are drained while hdiutil runs; reading them after it exits could deadlock.
        let run = try ImageToolProcess.runCapturing(
            executableURL: hdiutilURL, arguments: ["attach", url.path], captureStandardOutput: true,
            cancellation: cancellation)

        guard run.status == 0 else {
            let msg = run.errorText
            throw NSError(domain: "DiscImageInspector", code: Int(run.status), userInfo: [
                NSLocalizedDescriptionKey: msg.isEmpty ? "Unable to mount \(url.lastPathComponent)" : msg
            ])
        }
        let outText = String(decoding: run.standardOutput, as: UTF8.self)
        if let volLine = outText.components(separatedBy: .newlines).first(where: { $0.contains("/Volumes/") }),
           let range = volLine.range(of: "/Volumes/") {
            return String(volLine[range.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return "Mounted in Finder"
    }

    /// Writes a 36-sector test image with the signatures of an ISO 9660 primary volume
    /// descriptor, an El Torito boot record and boot catalog, and `manifestText` from sector 20.
    /// It is not a complete ISO 9660 volume (no volume size, root directory or path tables, no
    /// validation-entry checksum) and doesn't boot. Only krouton-verify uses it.
    public static func writeBootableDepotISO(volumeID: String, manifestText: String, destinationURL: URL) throws {
        let sectorSize = 2048
        let totalSectors = 36
        var image = Data(count: totalSectors * sectorSize)

        // LBA 16: Primary Volume Descriptor (PVD)
        let pvdOffset = 16 * sectorSize
        image[pvdOffset] = 0x01
        for (i, b) in Array("CD001".utf8).enumerated() { image[pvdOffset + 1 + i] = b }
        image[pvdOffset + 6] = 0x01
        let sysID = Array("KROUTON OPTICAL MASTERING ENGINE".padding(toLength: 32, withPad: " ", startingAt: 0).utf8)
        for (i, b) in sysID.prefix(32).enumerated() { image[pvdOffset + 8 + i] = b }
        let volIDClean = Array(volumeID.uppercased().replacingOccurrences(of: "-", with: "_").padding(toLength: 32, withPad: " ", startingAt: 0).utf8)
        for (i, b) in volIDClean.prefix(32).enumerated() { image[pvdOffset + 40 + i] = b }

        // LBA 17: El Torito Boot Record Volume Descriptor
        let brvdOffset = 17 * sectorSize
        image[brvdOffset] = 0x00
        for (i, b) in Array("CD001".utf8).enumerated() { image[brvdOffset + 1 + i] = b }
        image[brvdOffset + 6] = 0x01
        for (i, b) in Array("EL TORITO SPECIFICATION".utf8).enumerated() { image[brvdOffset + 7 + i] = b }
        // Boot Catalog pointer at LBA 18 (little-endian UInt32 at offset +71)
        image[brvdOffset + 71] = 18

        // LBA 18: El Torito Validation Entry + Default Boot Entry (LBA 20)
        let catOffset = 18 * sectorSize
        image[catOffset] = 0x01
        image[catOffset + 30] = 0x55
        image[catOffset + 31] = 0xAA
        image[catOffset + 32] = 0x88
        image[catOffset + 40] = 20

        // LBA 19: Volume Descriptor Set Terminator
        let termOffset = 19 * sectorSize
        image[termOffset] = 0xFF
        for (i, b) in Array("CD001".utf8).enumerated() { image[termOffset + 1 + i] = b }
        image[termOffset + 6] = 0x01

        // LBA 20+: Manifest & Disc Content Schematic payload
        let payloadOffset = 20 * sectorSize
        for (i, b) in Array(manifestText.utf8).prefix((totalSectors - 20) * sectorSize).enumerated() {
            image[payloadOffset + i] = b
        }

        try image.write(to: destinationURL, options: .atomic)
    }

    /// Verifies image container integrity and checksums via `/usr/bin/hdiutil verify`.
    public static func verifyDiskImageIntegrity(url: URL) -> (isValid: Bool, summary: String) {
        do {
            let run = try ImageToolProcess.runCapturing(executableURL: hdiutilURL, arguments: ["verify", url.path])
            if run.status == 0 {
                return (true, "Verified OK (hdiutil checksum valid)")
            }
            let msg = run.errorText
            return (false, msg.isEmpty ? "Verification failed (\(run.status))" : msg)
        } catch {
            return (false, error.localizedDescription)
        }
    }
}
