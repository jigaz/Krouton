import Foundation

/// Why preparing a disc image failed. The message is for the user.
enum DiscImageError: Error, LocalizedError, Sendable, Equatable {
    case staging(String)

    var errorDescription: String? {
        switch self {
        case .staging(let message): return message
        }
    }
}

/// Argument arrays for the "save as disc image" destination. No shell is involved.
enum DiscImageArguments {
    /// ".iso" and ".cdr" outputs are hybrid optical images; anything else is a .dmg.
    static func isOpticalImage(outputPath: String) -> Bool {
        let lower = outputPath.lowercased()
        return lower.hasSuffix(".iso") || lower.hasSuffix(".cdr")
    }

    /// The `hdiutil` arguments: `makehybrid` (HFS+, ISO 9660, Joliet and UDF) for .iso and .cdr,
    /// otherwise `create` with an HFS+ .dmg, compressed (UDZO) or read-write (UDRW).
    static func make(outputPath: String, sourcePath: String, volumeTitle: String, compress: Bool) -> [String] {
        if isOpticalImage(outputPath: outputPath) {
            return ["makehybrid", "-o", outputPath, "-hfs", "-iso", "-joliet", "-udf",
                    "-default-volume-name", volumeTitle, sourcePath]
        }
        return ["create", "-ov", "-srcfolder", sourcePath, "-volname", volumeTitle, "-fs", "HFS+",
                "-format", compress ? "UDZO" : "UDRW", outputPath]
    }
}
