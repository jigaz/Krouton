import AudioKit
import Foundation

// MARK: - Destination Card Presets & Typed Settings

/// What each kind of destination card starts with, and typed access to the settings that
/// `speedOrCodec` and `hardwareOrPath` hold as text.
extension DestinationCard {
    static let ripRootFolder = "~/Music/Krouton Rips"
    static let videoExtractFolder = "~/Movies/Krouton Extracts"
    /// The label exports' folder when a card names none.
    static let labelExportFolder = "~/Downloads"
    static let burnSpeedAuto = "Max Safe (Auto)"

    static func ripFolder(for codec: RipCodec) -> String {
        "\(ripRootFolder)/\(codec.defaultFolderName)"
    }

    // MARK: - Rip Cards

    /// The rip card's format, stored in `speedOrCodec` as a `RipCodec` raw value. Anything
    /// else reads as FLAC, which is what the card then shows.
    var ripCodec: RipCodec {
        RipCodec(rawValue: speedOrCodec) ?? .flac
    }

    /// Changes the format, and moves the folder along with it while it is still a suggested one.
    mutating func setRipCodec(_ codec: RipCodec) {
        if Self.isSuggestedRipFolder(hardwareOrPath) {
            hardwareOrPath = Self.ripFolder(for: codec)
        }
        speedOrCodec = codec.rawValue
    }

    static func audioRip(_ codec: RipCodec) -> DestinationCard {
        var card = DestinationCard(kind: .audioRip, hardwareOrPath: "", speedOrCodec: "",
                                        simulationMode: false, verifyAfterBurn: false, compressAfterCreation: false)
        card.becomeAudioRip(codec)
        return card
    }

    mutating func becomeAudioRip(_ codec: RipCodec = .flac) {
        kind = .audioRip
        targetDriveID = ""
        hardwareOrPath = Self.ripFolder(for: codec)
        speedOrCodec = codec.rawValue
    }

    /// A folder Krouton suggested, as opposed to one the person chose.
    private static func isSuggestedRipFolder(_ path: String) -> Bool {
        path.isEmpty || path == ripRootFolder || RipCodec.allCases.contains { ripFolder(for: $0) == path }
    }

    // MARK: - Other Cards

    static func videoExtract() -> DestinationCard {
        DestinationCard(kind: .videoExtract, hardwareOrPath: videoExtractFolder, speedOrCodec: "Lossless MKV Remux",
                             simulationMode: false, verifyAfterBurn: false, compressAfterCreation: false)
    }

    /// A Krouton Server card. An empty server means the first paired server, which is also
    /// what the card's picker shows.
    static func networkBurner() -> DestinationCard {
        DestinationCard(kind: .networkBurner, hardwareOrPath: "", speedOrCodec: burnSpeedAuto,
                             simulationMode: false, verifyAfterBurn: true, compressAfterCreation: false)
    }

    /// The label cards hold a folder: Label Print Sheet saves a PNG and a PDF there, Vector PDF
    /// Label only the PDF, both named after the disc title.
    static func label(_ kind: DestinationKind) -> DestinationCard {
        DestinationCard(kind: kind, hardwareOrPath: labelExportFolder, speedOrCodec: "",
                             simulationMode: false, verifyAfterBurn: false, compressAfterCreation: false)
    }

    /// The folder a label card saves into.
    var labelExportFolderURL: URL {
        let path = hardwareOrPath.isEmpty ? Self.labelExportFolder : hardwareOrPath
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }
}
