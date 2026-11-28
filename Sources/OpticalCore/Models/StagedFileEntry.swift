import Foundation

/// A file or folder staged for a data disc, with what the deck shows about it and where it goes.
public struct StagedFileEntry: Identifiable, Hashable, Sendable {
    public let id: UUID
    /// The source on this Mac.
    public let url: URL
    /// The name it gets on the disc.
    public let name: String
    /// True for a folder.
    public let isDirectory: Bool
    /// Size in bytes; for a folder, everything inside it.
    public let byteSize: Int64
    /// Items inside a folder; 1 for a file.
    public let itemCount: Int
    /// The permissions in octal, such as "0644", for display.
    public let posixPermissions: String
    /// When the source was last modified.
    public let modifiedDate: Date
    /// Visible in the HFS+ side of a hybrid disc.
    public var showOnMac: Bool
    /// Visible in the ISO 9660, Joliet and UDF side of a hybrid disc.
    public var showOnPC: Bool
    /// True when the user put a disc break before this entry.
    public var startsNewDisc: Bool

    public init(
        id: UUID = UUID(),
        url: URL,
        name: String,
        isDirectory: Bool,
        byteSize: Int64,
        itemCount: Int,
        posixPermissions: String,
        modifiedDate: Date,
        showOnMac: Bool = true,
        showOnPC: Bool = true,
        startsNewDisc: Bool = false
    ) {
        self.id = id
        self.url = url
        self.name = name
        self.isDirectory = isDirectory
        self.byteSize = byteSize
        self.itemCount = itemCount
        self.posixPermissions = posixPermissions
        self.modifiedDate = modifiedDate
        self.showOnMac = showOnMac
        self.showOnPC = showOnPC
        self.startsNewDisc = startsNewDisc
    }

    /// 2,048-byte sectors the entry needs, at least one. Directory records are not counted.
    public var sectorsLBA: Int64 {
        max(1, (byteSize + 2047) / 2048)
    }

    /// ISO 9660 records a file extent's size in 32 bits, so one extent holds up to 2^32 - 1
    /// bytes (4,294,967,295). A file of exactly that size still fits; one byte more doesn't.
    public var exceedsISO9660FourGiBLimit: Bool {
        byteSize > Int64(UInt32.max)
    }

    /// True when the name is longer than Joliet's 64 characters.
    public var exceedsJoliet64CharLimit: Bool {
        name.count > 64
    }

    /// True when the name is longer than ISO 9660 Level 2's 31 characters.
    public var exceedsISO9660ThirtyOneCharLimit: Bool {
        name.count > 31
    }

    /// True for a .bin, .iso or .cue file, which the deck offers to burn as an image.
    public var isConvertibleBinOrIso: Bool {
        let l = name.lowercased()
        return l.hasSuffix(".bin") || l.hasSuffix(".iso") || l.hasSuffix(".cue")
    }
}

// MARK: - .bin and .iso Conversion Labels

extension StagedFileEntry {
    /// The convert button's title for a staged .bin (to .iso) or .iso (to .bin/.cue).
    public var conversionTargetLabel: String {
        let ext = url.pathExtension.lowercased()
        if ext == "bin" {
            return "Convert .BIN -> .ISO (2,048 B/sec)"
        } else {
            return "Convert .ISO -> .BIN/.CUE (2,352 B/sec)"
        }
    }
}
