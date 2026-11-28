import AudioKit
import Foundation
import Persistence

// MARK: - Saved Session

/// What Krouton saves of the open workspace so it can reopen it at launch or after a crash:
/// the task, the disc's text, the staged files, the Audio CD project and the destination queue.
struct PersistedSessionSnapshot: Codable, Sendable, Equatable {
    var selectedCategoryRaw: String
    var selectedTaskID: String
    var discVolumeTitle: String
    var discPerformer: String
    var discMCNBarcode: String
    var stagedFilePaths: [String]
    var fileReferences: [FileReference]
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
        self.audioProject = audioProject
        self.destinationQueue = destinationQueue
        self.savedAtISO8601 = savedAtISO8601
    }
}
