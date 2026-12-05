import AudioKit
import Foundation

// MARK: - Destination Card Presets & Typed Settings

/// What each kind of destination card starts with, and the folders that rip and label cards
/// write into.
extension DestinationCard {
    static let ripRootFolder = "~/Music/Krouton Rips"
    static let videoExtractFolder = "~/Movies/Krouton Extracts"
    /// The label exports' folder when a card names none.
    static let labelExportFolder = "~/Downloads"

    static func ripFolder(for codec: RipCodec) -> String {
        "\(ripRootFolder)/\(codec.defaultFolderName)"
    }

    // MARK: - Rip Cards

    /// Changes the format, and moves the folder along with it while it is still a suggested one.
    mutating func setRipCodec(_ codec: RipCodec) {
        if Self.isSuggestedRipFolder(hardwareOrPath) {
            hardwareOrPath = Self.ripFolder(for: codec)
        }
        ripCodec = codec
    }

    static func audioRip(_ codec: RipCodec) -> DestinationCard {
        var card = DestinationCard(kind: .audioRip, hardwareOrPath: "",
                                        simulationMode: false, verifyAfterBurn: false, compressAfterCreation: false)
        card.becomeAudioRip(codec)
        return card
    }

    mutating func becomeAudioRip(_ codec: RipCodec = .flac) {
        kind = .audioRip
        targetDriveID = ""
        hardwareOrPath = Self.ripFolder(for: codec)
        ripCodec = codec
    }

    /// A folder Krouton suggested, as opposed to one the person chose.
    private static func isSuggestedRipFolder(_ path: String) -> Bool {
        path.isEmpty || path == ripRootFolder || RipCodec.allCases.contains { ripFolder(for: $0) == path }
    }

    /// The folder a rip card saves into: each album gets its own folder inside it.
    var ripFolderURL: URL {
        let path = hardwareOrPath.isEmpty ? Self.ripRootFolder : hardwareOrPath
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    // MARK: - Other Cards

    /// A burner on this Mac, on `driveID` (any free drive when empty), at the drive's maximum.
    static func physicalBurner(driveID: String = "", driveName: String = "", copies: Int = 1) -> DestinationCard {
        DestinationCard(kind: .physicalBurner, targetDriveID: driveID, hardwareOrPath: driveName,
                        simulationMode: false, verifyAfterBurn: true, compressAfterCreation: false, copiesToBurn: copies)
    }

    /// A Disc Image File card that saves to `path`.
    static func discImage(path: String, compress: Bool = false, spannedDiscNumber: Int? = nil) -> DestinationCard {
        DestinationCard(kind: .discImage, hardwareOrPath: path, simulationMode: false, verifyAfterBurn: true,
                        compressAfterCreation: compress, spannedDiscNumber: spannedDiscNumber)
    }

    static func videoExtract() -> DestinationCard {
        DestinationCard(kind: .videoExtract, hardwareOrPath: videoExtractFolder,
                             simulationMode: false, verifyAfterBurn: false, compressAfterCreation: false)
    }

    /// A Krouton Server card. An empty server means the first paired server, which is also
    /// what the card's picker shows.
    static func networkBurner() -> DestinationCard {
        DestinationCard(kind: .networkBurner, hardwareOrPath: "",
                             simulationMode: false, verifyAfterBurn: true, compressAfterCreation: false)
    }

    /// The label cards hold a folder: Label Print Sheet saves a PNG and a PDF there, Vector PDF
    /// Label only the PDF, both named after the disc title.
    static func label(_ kind: DestinationKind) -> DestinationCard {
        DestinationCard(kind: kind, hardwareOrPath: labelExportFolder,
                             simulationMode: false, verifyAfterBurn: false, compressAfterCreation: false)
    }

    /// The folder a label card saves into.
    var labelExportFolderURL: URL {
        let path = hardwareOrPath.isEmpty ? Self.labelExportFolder : hardwareOrPath
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }
}
