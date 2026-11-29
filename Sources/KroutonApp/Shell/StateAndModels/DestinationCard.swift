import BurnKit
import Foundation
import OpticalCore

// MARK: - Notification Events

/// One event in Settings › Notifications (a burn finished, a disc is needed…) with its banner,
/// sound and voice switches. `id` is the event's identifier, used to post it and to save it.
struct NotificationEventSetting: Identifiable, Hashable, Sendable {
    let id: String
    var eventTitle: String
    var eventSubtitle: String
    var bannerEnabled: Bool
    var soundEnabled: Bool
    var sound: NotificationSound
}

// MARK: - Destination Cards

/// Where a destination card sends the deck. The raw values are what saved sessions and
/// projects store; they're identifiers, never shown (`title` is). Two case names are older
/// than what the cards do now: `.videoExtract` remuxes to MKV or copies MPEG (no transcode),
/// and `.discPrinter` writes a PDF and PNG print sheet (it drives no printer).
enum DestinationKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case physicalBurner = "physical-burner"
    case networkBurner = "krouton-server"
    case discImage = "disc-image"
    case audioRip = "audio-rip"
    case videoExtract = "video-extract"
    case discPrinter = "label-print-sheet"
    case pdfVector = "label-pdf"
    var id: String { rawValue }

    /// What the destination does, in the words the card and the notifications use.
    var title: String {
        switch self {
        case .physicalBurner: return "Burner on This Mac"
        case .networkBurner: return "Krouton Server"
        case .discImage: return "Disc Image File"
        case .audioRip: return "Audio Rip (FLAC / ALAC / WAV / AIFF)"
        case .videoExtract: return "Video Extract (MKV / MPEG)"
        case .discPrinter: return "Label Print Sheet (PDF + PNG)"
        case .pdfVector: return "Vector PDF Label"
        }
    }

    var sfSymbol: String {
        switch self {
        case .physicalBurner: return "opticaldiscdrive.fill"
        case .networkBurner: return "server.rack"
        case .discImage: return "externaldrive.fill.badge.plus"
        case .audioRip: return "waveform.badge.plus"
        case .videoExtract: return "film.stack"
        case .discPrinter: return "printer.dotmatrix.fill"
        case .pdfVector: return "doc.richtext.fill"
        }
    }

    var compactBadgeTitle: String {
        switch self {
        case .physicalBurner: return "USB"
        case .networkBurner:  return "LAN"
        case .discImage:      return "ISO"
        case .audioRip:       return "Rip"
        case .videoExtract:   return "Video"
        case .discPrinter:    return "Print"
        case .pdfVector:      return "PDF"
        }
    }
}

/// One destination card in the queue: its kind, its drive or path, its speed or rip format,
/// and its copy and pool state. Saved with sessions and projects. `speedOrCodec` and
/// `hardwareOrPath` are text; use the typed accessors in `DestinationCard+Presets.swift`.
struct DestinationCard: Identifiable, Hashable, Codable, Sendable {
    var id: UUID = UUID()
    var kind: DestinationKind
    var targetDriveID: String = ""
    var hardwareOrPath: String
    var speedOrCodec: String
    var simulationMode: Bool
    var verifyAfterBurn: Bool
    var compressAfterCreation: Bool
    var copiesToBurn: Int = 1
    var completedCopies: Int = 0
    /// Which disc of a spanned set this card burns (1 is Disc 1), or nil when there is one disc.
    var spannedDiscNumber: Int? = nil
    /// The pool ticket this burner card is working on.
    var assignedPoolTicket: PoolBurnTicket? = nil
    /// True while the card burns its ticket; until then the ticket is only offered. Not saved:
    /// no burn outlives the app.
    var isPoolTicketClaimed: Bool = false
    /// The next ticket, waiting for you to approve it (Ask / Manual mode).
    var pendingApprovalTicket: PoolBurnTicket? = nil

    private enum CodingKeys: String, CodingKey {
        case id, kind, targetDriveID, hardwareOrPath, speedOrCodec, simulationMode, verifyAfterBurn
        case compressAfterCreation, copiesToBurn, completedCopies, spannedDiscNumber, assignedPoolTicket
        case pendingApprovalTicket
    }
}

// MARK: - Burn Pool

/// A physical burner card takes tickets from the destination queue's burn pool.
extension DestinationCard: BurnPoolCard {
    var isPooledBurner: Bool { kind == .physicalBurner }
}
