import CryptoKit
import Foundation

// MARK: - Web Addresses

/// Web addresses written into saved projects.
public enum WebEndpoints {
    public static let homeURLString = "https://krouton.app"
    public static let krutSchemaURLString = "https://krouton.app/schema/krut/v1.json"
}

// MARK: - .krut Project Mastering Spec

/// The mastering part of a `.krut` project file: format, volume, image size and digest. The JSON
/// keys are snake_case and must not change.
public struct KrutCoreSpec: Codable, Hashable, Sendable {
    var specVersion: String
    /// The format, as a `FormatID` raw value.
    public var formatID: String
    /// The volume label.
    public var volumeTitle: String
    public var sectorSizeBytes: Int
    public var totalSectorsLBA: Int64
    public var expectedPayloadBytes: Int64
    /// Lowercase hex SHA-256 of the image, when one was built.
    public var payloadSHA256Hex: String
    /// The write method, as display text.
    public var writeMethod: String
    /// The layer break of a dual-layer image, when set.
    public var dualLayerBreakSectorLBA: Int64?
    /// Not acted on: Krouton sends no book-type (bitsetting) command, so this is always written
    /// false. Kept so older project files decode.
    public var forceDVDROMBookType: Bool
    /// Recorded in the project; Krouton sends no OPC command, so nothing acts on it.
    public var performOPCBeforeWrite: Bool
    /// Recorded in the project; nothing acts on it yet.
    public var ephemeralAutoPurgeOnComplete: Bool

    public init(
        specVersion: String = "1.0",
        formatID: String = "data-hybrid",
        volumeTitle: String = "KROUTON_DISC",
        sectorSizeBytes: Int = 2048,
        totalSectorsLBA: Int64 = 0,
        expectedPayloadBytes: Int64 = 0,
        payloadSHA256Hex: String = "",
        writeMethod: String = "DAO / SAO Sector-Exact",
        dualLayerBreakSectorLBA: Int64? = nil,
        forceDVDROMBookType: Bool = false,
        performOPCBeforeWrite: Bool = true,
        ephemeralAutoPurgeOnComplete: Bool = true
    ) {
        self.specVersion = specVersion
        self.formatID = formatID
        self.volumeTitle = volumeTitle
        self.sectorSizeBytes = sectorSizeBytes
        self.totalSectorsLBA = totalSectorsLBA
        self.expectedPayloadBytes = expectedPayloadBytes
        self.payloadSHA256Hex = payloadSHA256Hex
        self.writeMethod = writeMethod
        self.dualLayerBreakSectorLBA = dualLayerBreakSectorLBA
        self.forceDVDROMBookType = forceDVDROMBookType
        self.performOPCBeforeWrite = performOPCBeforeWrite
        self.ephemeralAutoPurgeOnComplete = ephemeralAutoPurgeOnComplete
    }

    enum CodingKeys: String, CodingKey {
        case specVersion = "spec_version"
        case formatID = "format_id"
        case volumeTitle = "volume_title"
        case sectorSizeBytes = "sector_size_bytes"
        case totalSectorsLBA = "total_sectors_lba"
        case expectedPayloadBytes = "expected_payload_bytes"
        case payloadSHA256Hex = "payload_sha256_hex"
        case writeMethod = "write_method"
        case dualLayerBreakSectorLBA = "dual_layer_break_lba"
        case forceDVDROMBookType = "force_dvdrom_book_type"
        case performOPCBeforeWrite = "perform_opc_before_write"
        case ephemeralAutoPurgeOnComplete = "ephemeral_auto_purge_on_complete"
    }
}

// MARK: - Project Path Checks and Payload Sealing

/// Path checks for files named inside a project, and passphrase sealing of `.krut` payloads.
public enum KrutSecurity {
    /// False for absolute paths, paths starting with `~`, and paths with a `..` component
    /// (backslashes count as separators). Drive letters such as `C:` are not checked.
    public static func isSafeRelativePath(_ relPath: String) -> Bool {
        let normalized = relPath.replacingOccurrences(of: "\\", with: "/")
        if normalized.hasPrefix("/") || normalized.hasPrefix("~") { return false }
        let parts = normalized.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        return !parts.contains("..")
    }

    /// Turns backslashes into slashes and the name into Unicode NFC, so a path saved on another
    /// system compares equal.
    public static func normalizeCrossFilesystemPath(_ rawPath: String) -> String {
        rawPath.replacingOccurrences(of: "\\", with: "/").precomposedStringWithCanonicalMapping
    }

    /// Seals `plainData` with ChaCha20-Poly1305 under a key derived from `passphrase` and `salt`
    /// with HKDF-SHA256. HKDF doesn't slow down guessing, so this is only as strong as the
    /// passphrase. Only krouton-verify calls it today.
    public static func sealKrutPayload(_ plainData: Data, passphrase: String, salt: Data) throws -> Data {
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(passphrase.precomposedStringWithCanonicalMapping.utf8)),
            salt: salt,
            info: Data("app.krouton.optical.krut.v1".utf8),
            outputByteCount: 32
        )
        return try ChaChaPoly.seal(plainData, using: key).combined
    }

    /// Opens a payload sealed by `sealKrutPayload`; nil for a wrong passphrase or changed bytes.
    public static func openKrutPayload(_ combinedData: Data, passphrase: String, salt: Data) -> Data? {
        let key = HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: Data(passphrase.precomposedStringWithCanonicalMapping.utf8)),
            salt: salt,
            info: Data("app.krouton.optical.krut.v1".utf8),
            outputByteCount: 32
        )
        guard let box = try? ChaChaPoly.SealedBox(combined: combinedData) else { return nil }
        return try? ChaChaPoly.open(box, using: key)
    }
}
