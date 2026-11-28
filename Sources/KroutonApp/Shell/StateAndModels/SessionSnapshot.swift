import AudioKit
import Foundation
import OpticalCore
import Persistence

// MARK: - Saved Session

/// What Krouton saves of the open workspace so it can reopen it at launch or after a crash:
/// the task, the disc's text, the staged files with their switches, the Audio CD project and
/// the destination queue.
struct PersistedSessionSnapshot: Codable, Sendable, Equatable {
    var selectedCategoryRaw: String
    var selectedTaskID: String
    var discVolumeTitle: String
    var discPerformer: String
    var discMCNBarcode: String
    var stagedFilePaths: [String]
    var fileReferences: [FileReference]
    /// Each staged file's Mac/PC visibility and disc break, in the order of `fileReferences`.
    /// Optional so a session saved before it existed opens with the files' defaults.
    var stagedFileFlags: [StagedFileFlags]?
    var audioProject: AudioProject
    var destinationQueue: [DestinationCard]
    var savedAtISO8601: String

    init(
        selectedCategoryRaw: String,
        selectedTaskID: String,
        discVolumeTitle: String,
        discPerformer: String,
        discMCNBarcode: String,
        stagedFilePaths: [String],
        fileReferences: [FileReference] = [],
        stagedFileFlags: [StagedFileFlags]? = nil,
        audioProject: AudioProject = AudioProject(),
        destinationQueue: [DestinationCard],
        savedAtISO8601: String = ISO8601DateFormatter().string(from: Date())
    ) {
        self.selectedCategoryRaw = selectedCategoryRaw
        self.selectedTaskID = selectedTaskID
        self.discVolumeTitle = discVolumeTitle
        self.discPerformer = discPerformer
        self.discMCNBarcode = discMCNBarcode
        self.stagedFilePaths = stagedFilePaths
        self.fileReferences = fileReferences
        self.stagedFileFlags = stagedFileFlags
        self.audioProject = audioProject
        self.destinationQueue = destinationQueue
        self.savedAtISO8601 = savedAtISO8601
    }
}

// MARK: - Staged File Switches

/// The switches a staged file carries that its file on disk can't tell: which side of a hybrid
/// disc shows it, and whether a disc break comes before it. A field missing from the file
/// (saved by another version) takes the value a newly staged file starts with.
struct StagedFileFlags: Codable, Sendable, Equatable {
    var showOnMac: Bool
    var showOnPC: Bool
    var startsNewDisc: Bool

    init(showOnMac: Bool = true, showOnPC: Bool = true, startsNewDisc: Bool = false) {
        self.showOnMac = showOnMac
        self.showOnPC = showOnPC
        self.startsNewDisc = startsNewDisc
    }

    init(_ entry: StagedFileEntry) {
        self.init(showOnMac: entry.showOnMac, showOnPC: entry.showOnPC, startsNewDisc: entry.startsNewDisc)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showOnMac = try container.decodeIfPresent(Bool.self, forKey: .showOnMac) ?? true
        showOnPC = try container.decodeIfPresent(Bool.self, forKey: .showOnPC) ?? true
        startsNewDisc = try container.decodeIfPresent(Bool.self, forKey: .startsNewDisc) ?? false
    }

    /// `entry` with these switches. A file can't be hidden from both sides, so that reads as
    /// shown on both.
    func applied(to entry: StagedFileEntry) -> StagedFileEntry {
        var entry = entry
        let hiddenFromBoth = !showOnMac && !showOnPC
        entry.showOnMac = showOnMac || hiddenFromBoth
        entry.showOnPC = showOnPC || hiddenFromBoth
        entry.startsNewDisc = startsNewDisc
        return entry
    }
}
