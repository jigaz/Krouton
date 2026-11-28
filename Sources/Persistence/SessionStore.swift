import Foundation
import OpticalCore
import os

// Session persistence for Krouton. The app wires these up at launch, at quit and
// around burns in CrashRecoveryController.swift.
//
// Four pieces, each independent:
//
//   RunLock        Detects "the last run did not quit normally" with a file whose
//                  flock() the kernel releases on any kind of process death, plus
//                  a marker inside it that only a clean quit erases. No atexit.
//   SessionStore   Debounced, atomic, versioned snapshot of whatever Codable
//                  payload you give it, with a one-generation backup.
//   FileReference  Bookmark + path, so staged files survive renames and report
//                  "missing" instead of vanishing.
//   BurnJournal    Append-only, fsynced record of burn phases. After an unclean
//                  exit this is what tells the user which disc is suspect.
//
// Foundation only: nothing here touches AppKit or SwiftUI.

// MARK: - FileReference

/// A staged file saved as a bookmark plus its last known path, so it survives renames and reports
/// "missing" instead of vanishing.
public struct FileReference: Codable, Sendable, Equatable {
    var bookmark: Data?
    var lastKnownPath: String

    /// Where a reference points now.
    public enum Resolution: Sendable, Equatable {
        /// The file is reachable at this URL.
        case found(URL)
        /// Keep this in the staged list as a visible "missing" row. Never drop it
        /// silently: the user needs to know the disc layout changed.
        case missing(lastKnownPath: String)
    }

    /// Records `url`'s path and a bookmark to it.
    public init(url: URL) {
        lastKnownPath = url.path
        // Add `.withSecurityScope` to both calls if the app is sandboxed.
        bookmark = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    /// Touches the file system and can block on dead network volumes.
    /// Call it off the main actor (see `SessionStore.resolve`).
    public func resolve() -> Resolution {
        if let bookmark {
            var stale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                  relativeTo: nil, bookmarkDataIsStale: &stale),
               (try? url.checkResourceIsReachable()) == true {
                return .found(url)
            }
        }
        let url = URL(fileURLWithPath: lastKnownPath)
        return (try? url.checkResourceIsReachable()) == true ? .found(url) : .missing(lastKnownPath: lastKnownPath)
    }
}

// MARK: - FileReferenceCache

/// Keeps one `FileReference` per staged file between saves, so a save makes bookmarks only for
/// files staged since the last one. Making a bookmark touches the file system, so it happens on
/// this actor, off the main actor.
public actor FileReferenceCache {
    private var byPath: [String: FileReference] = [:]

    public init() {}

    /// References for `urls`, in their order, reusing the ones made before. Files no longer in
    /// the list are forgotten.
    public func references(for urls: [URL]) -> [FileReference] {
        var kept: [String: FileReference] = [:]
        let refs = urls.map { url -> FileReference in
            let path = url.standardizedFileURL.path
            let ref = kept[path] ?? byPath[path] ?? FileReference(url: url)
            kept[path] = ref
            return ref
        }
        byPath = kept
        return refs
    }
}

// MARK: - SessionStore

/// Reads only the schema version of a saved snapshot.
private struct SessionVersionProbe: Decodable { var schemaVersion: Int }

/// Saves a snapshot of the app's state (`Payload`) to `session.json`, debounced and atomic, keeping
/// the previous one as `session.previous.json`. `Payload` must hold everything expensive to redo,
/// with staged files as `FileReference`s.
public actor SessionStore<Payload: Codable & Sendable> {

    private struct Envelope: Codable {
        var schemaVersion: Int
        var savedAt: Date
        var payload: Payload
    }

    /// What `load()` found.
    public enum LoadResult: Sendable {
        /// Nothing saved, or nothing readable.
        case none
        /// A snapshot, when it was saved, and whether it came from the backup.
        case loaded(Payload, savedAt: Date, fromBackup: Bool)
        /// Written by a newer Krouton. Leave the file alone and start fresh.
        case newerSchema(Int)
    }

    private let schemaVersion: Int
    private let currentURL: URL
    private let backupURL: URL
    private let debounce: Duration
    private var pending: Payload?
    private var saveTask: Task<Void, Never>?
    /// Upgrade hook: (rawJSON, fromVersion) -> rawJSON at `schemaVersion`.
    private let migrate: (@Sendable (Data, Int) throws -> Data)?
    /// What the last `load()` had to fill in or leave out to read a session saved by another
    /// version (see `PersistedJSON`); empty when it read as saved.
    public private(set) var lastLoadRepairs: [String] = []

    /// Saves under `directory`. `migrate` upgrades a snapshot saved with an older `schemaVersion`.
    public init(
        directory: URL,
        schemaVersion: Int,
        debounce: Duration = .seconds(1),
        migrate: (@Sendable (Data, Int) throws -> Data)? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.currentURL = directory.appendingPathComponent("session.json")
        self.backupURL = directory.appendingPathComponent("session.previous.json")
        self.debounce = debounce
        self.migrate = migrate
    }

    /// Call on every model change. Cheap: the write happens once, after changes
    /// stop for `debounce`.
    public func scheduleSave(_ payload: Payload) {
        pending = payload
        saveTask?.cancel()
        saveTask = Task { [debounce] in
            try? await Task.sleep(for: debounce)
            guard !Task.isCancelled else { return }
            self.flush()
        }
    }

    /// Call from the will-terminate hook and before starting a burn.
    public func flush() {
        guard let payload = pending else { return }
        pending = nil
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(Envelope(schemaVersion: schemaVersion, savedAt: Date(), payload: payload))
            let fm = FileManager.default
            // Keep the last good generation, then write temp-file-and-rename.
            if fm.fileExists(atPath: currentURL.path) {
                _ = try? fm.removeItem(at: backupURL)
                try? fm.copyItem(at: currentURL, to: backupURL)
            }
            try data.write(to: currentURL, options: .atomic)
        } catch {
            // Surface this in your log. A save that fails silently is how people lose work.
            pending = payload
        }
    }

    /// Reads the current snapshot, or the backup when the current one can't be read.
    public func load() -> LoadResult {
        lastLoadRepairs = []
        for (url, isBackup) in [(currentURL, false), (backupURL, true)] {
            guard var data = try? Data(contentsOf: url) else { continue }
            guard let probe = try? JSONDecoder().decode(SessionVersionProbe.self, from: data) else { continue }
            if probe.schemaVersion > schemaVersion { return .newerSchema(probe.schemaVersion) }
            if probe.schemaVersion < schemaVersion {
                guard let migrate, let upgraded = try? migrate(data, probe.schemaVersion) else { continue }
                data = upgraded
            }
            // A session saved by another version opens with what it lacks filled in, rather
            // than being skipped for the older backup or for nothing.
            if let read = try? PersistedJSON.decode(Envelope.self, from: data, iso8601Dates: true) {
                lastLoadRepairs = read.repairs
                return .loaded(read.value.payload, savedAt: read.value.savedAt, fromBackup: isBackup)
            }
        }
        return .none
    }

    /// Forgets the pending snapshot and deletes both files.
    public func discard() {
        saveTask?.cancel()
        pending = nil
        try? FileManager.default.removeItem(at: currentURL)
        try? FileManager.default.removeItem(at: backupURL)
    }

    /// Resolves references off the main actor, giving up on any that take too long
    /// (a sleeping NAS should not hang launch). A file-system call that is stuck
    /// cannot be cancelled, so each lookup races a timer and the loser is ignored.
    public nonisolated func resolve(_ references: [FileReference], timeoutPerFile: TimeInterval = 2) async -> [FileReference.Resolution] {
        await withTaskGroup(of: (Int, FileReference.Resolution).self) { group in
            for (index, reference) in references.enumerated() {
                group.addTask { (index, await Self.resolveOne(reference, timeout: timeoutPerFile)) }
            }
            var results = references.map { FileReference.Resolution.missing(lastKnownPath: $0.lastKnownPath) }
            for await (index, resolution) in group { results[index] = resolution }
            return results
        }
    }

    private static func resolveOne(_ reference: FileReference, timeout: TimeInterval) async -> FileReference.Resolution {
        await withCheckedContinuation { continuation in
            let gate = OnceGate()
            DispatchQueue.global(qos: .userInitiated).async {
                let resolution = reference.resolve()
                if gate.claim() { continuation.resume(returning: resolution) }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if gate.claim() { continuation.resume(returning: .missing(lastKnownPath: reference.lastKnownPath)) }
            }
        }
    }
}

/// Lets exactly one of several racing callers win.
private final class OnceGate: Sendable {
    private let claimed = OSAllocatedUnfairLock(initialState: false)
    /// True for the first caller only.
    public func claim() -> Bool {
        claimed.withLock { flag in
            if flag { return false }
            flag = true
            return true
        }
    }
}
