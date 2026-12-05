import AudioKit
import DriveKit
import Foundation
import ImageKit
import OpticalCore
import VideoKit

// MARK: - Prepared Burn

/// What `preparePhysicalBurn` built. `temporaryFolder` is removed after the burn, or kept in
/// `PreparedBurnCache` for the card's next Auto-Load copy.
struct PreparedPhysicalBurn: Sendable {
    var files: [StagedFileEntry]
    var audioDisc: AudioBurnDisc?
    var temporaryFolder: URL?

    /// Deletes what was built for the burn, off the main actor (`StateStore.removeTemporaryItem`).
    func removeTemporaryFolder() {
        StateStore.removeTemporaryItem(temporaryFolder)
    }
}

// MARK: - What the Prepared Burn Was Built From

/// Everything `preparePhysicalBurn` reads: the format, the label, the sources as they are on disk
/// now, and the settings that change what is built. Two equal values build the same disc.
struct PreparedBurnInputs: Equatable, Sendable {
    /// One staged file or folder: its path, and for a folder the count, size and newest change of
    /// everything inside it.
    struct Source: Equatable, Sendable {
        // periphery:ignore - part of the prepared-burn cache key, compared whole.
        var path: String
        // periphery:ignore - part of the prepared-burn cache key, compared whole.
        var name: String
        var itemCount: Int
        var byteSize: Int64
        var newestChange: Date?
    }

    // periphery:ignore - part of the prepared-burn cache key, compared whole.
    var support: BurnSupport?
    // periphery:ignore - part of the prepared-burn cache key, compared whole.
    var formatID: FormatID?
    // periphery:ignore - part of the prepared-burn cache key, compared whole.
    var volumeLabel: String
    // periphery:ignore - part of the prepared-burn cache key, compared whole.
    var sources: [Source]
    // periphery:ignore - part of the prepared-burn cache key, compared whole.
    var cdExtraSources: [Source]
    // periphery:ignore - part of the prepared-burn cache key, compared whole.
    var audioProject: AudioProject?
    // periphery:ignore - part of the prepared-burn cache key, compared whole.
    var carAudioOptions: CarAudioOptions
    // periphery:ignore - part of the prepared-burn cache key, compared whole.
    var parityPercent: Double
    // periphery:ignore - part of the prepared-burn cache key, compared whole.
    var finderLayout: FinderLayoutBlueprint?

    /// Walks the sources off the main actor; a folder is read item by item, so a file changed
    /// inside it changes the result.
    static func sources(of entries: [(url: URL, name: String)]) async -> [Source] {
        await Task.detached(priority: .userInitiated) {
            entries.map { Self.source(at: $0.url, name: $0.name) }
        }.value
    }

    private static func source(at url: URL, name: String) -> Source {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isDirectoryKey]
        var result = Source(path: url.path, name: name, itemCount: 0, byteSize: 0, newestChange: nil)
        func add(_ item: URL) {
            guard let values = try? item.resourceValues(forKeys: Set(keys)) else { return }
            result.itemCount += 1
            result.byteSize += Int64(values.fileSize ?? 0)
            if let changed = values.contentModificationDate, changed > (result.newestChange ?? .distantPast) {
                result.newestChange = changed
            }
        }
        add(url)
        if let walker = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys) {
            for case let item as URL in walker { add(item) }
        }
        return result
    }
}

// MARK: - Cache

/// Keeps a burner card's prepared disc (a UDF, HFS or Blu-ray image, rendered audio, an MP3 CD's
/// folder) between its Auto-Load copies, so each copy doesn't build many gigabytes again. A copy
/// reuses it only while the card's inputs are unchanged; it is deleted when the run ends, is
/// cancelled or aborted, or the inputs change.
@MainActor
final class PreparedBurnCache {
    private struct Entry {
        var inputs: PreparedBurnInputs
        var prepared: PreparedPhysicalBurn
    }

    private var entries: [UUID: Entry] = [:]

    /// The card's prepared disc, when it was built from `inputs`. Anything else kept for the card
    /// is deleted.
    func reusable(for cardID: UUID, inputs: PreparedBurnInputs) -> PreparedPhysicalBurn? {
        guard let entry = entries[cardID] else { return nil }
        if entry.inputs == inputs { return entry.prepared }
        discard(cardID: cardID)
        return nil
    }

    /// Keeps `prepared` for the card's next copy, replacing (and deleting) what was kept before
    /// unless it is the same folder.
    func keep(_ prepared: PreparedPhysicalBurn, for cardID: UUID, inputs: PreparedBurnInputs) {
        if let old = entries[cardID], old.prepared.temporaryFolder != prepared.temporaryFolder {
            old.prepared.removeTemporaryFolder()
        }
        entries[cardID] = Entry(inputs: inputs, prepared: prepared)
    }

    /// Deletes what was kept for the card.
    func discard(cardID: UUID) {
        entries.removeValue(forKey: cardID)?.prepared.removeTemporaryFolder()
    }
}
