import AudioKit
import BurnKit
import DriveKit
import Foundation
import Observation
import OpticalCore
import Persistence
import SwiftUI

// MARK: - Crash Recovery

/// Saves the session as you work (`saveCurrentState`), holds a run lock so the next launch can
/// tell a crash from a normal quit, and offers to restore after a crash. It also reads the
/// burn journal, so a burn that a crash cut short is reported instead of forgotten.
@Observable
@MainActor
final class CrashRecoveryController {
    static let shared = CrashRecoveryController()

    /// `~/Library/Application Support/app.krouton/Sessions`, the one place sessions live.
    private let sessionDirectory: URL = KroutonDomainIdentity.sessionVaultDirectory()

    private var runLock: RunLock?
    @ObservationIgnored private lazy var sessionStore = SessionStore<PersistedSessionSnapshot>(
        directory: sessionDirectory,
        schemaVersion: 3
    )
    @ObservationIgnored lazy var burnJournal = BurnJournal(directory: sessionDirectory)
    /// One bookmark per staged file, made off the main actor and kept between saves.
    @ObservationIgnored private let referenceCache = FileReferenceCache()
    /// The save being prepared; the next one waits for it, so saves reach the store in order.
    @ObservationIgnored private var lastSaveTask: Task<Void, Never>?
    /// True while a saved session is being put back, so a half-restored workspace isn't saved
    /// over it.
    @ObservationIgnored private var isRestoringSession = false

    private var didEvaluateLaunch: Bool = false

    var showCrashRecoveryPrompt: Bool = false
    var crashReasonText: String = ""
    var pendingSnapshot: PersistedSessionSnapshot? = nil
    var missingStagedFilePaths: [String] = []
    var interruptedBurns: [BurnJournalRecord] = []

    private init() {
        NotificationCenter.default.addObserver(
            forName: OSDesktopBridge.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { _ in
            Task { @MainActor in
                if let save = CrashRecoveryController.shared.saveCurrentState(from: WindowRouter.shared.store) {
                    await save.value
                }
                await CrashRecoveryController.shared.flushNow()
            }
        }
        atexit {
            // Mark clean exit in the flock() RunMarker when process exits normally
            let lockPath = KroutonDomainIdentity.sessionVaultDirectory().appendingPathComponent("run.lock").path
            let fd = open(lockPath, O_WRONLY)
            if fd >= 0 {
                _ = ftruncate(fd, 0)
                _ = fsync(fd)
                close(fd)
            }
        }
    }

    func evaluateLaunchStateAndHydrateIfClean(store: StateStore) {
        guard !didEvaluateLaunch else { return }
        didEvaluateLaunch = true

        if !Defaults.has(.rememberLastTask) {
            Defaults.set(true, for: .rememberLastTask)
        }
        let rememberEnabled = Defaults.bool(for: .rememberLastTask, default: true)
        if store.rememberLastTaskOnLaunch != rememberEnabled {
            store.rememberLastTaskOnLaunch = rememberEnabled
        }

        let acquired = try? RunLock.acquire(in: sessionDirectory)
        self.runLock = acquired?.lock
        let verdict = acquired?.verdict ?? .clean

        Task { @MainActor in
            let loaded = await sessionStore.load()
            var loadedSnap: PersistedSessionSnapshot? = nil
            if case .loaded(let payload, _, _) = loaded {
                loadedSnap = payload
            }

            let decision = restoreDecision(
                verdict: verdict,
                hasSnapshot: loadedSnap != nil,
                rememberSession: store.rememberLastTaskOnLaunch
            )

            switch decision {
            case .startFresh:
                runLock?.markRunning()
            case .restoreSilently:
                if let snap = loadedSnap {
                    await applySnapshotAsync(snap, to: store)
                }
                runLock?.markRunning()
            case .askFirst(let reason):
                pendingSnapshot = loadedSnap
                crashReasonText = (reason == .diedWhileRestoring)
                    ? "Krouton exited while restoring the previous session."
                    : "Krouton detected repeated unexpected exits."
                showCrashRecoveryPrompt = true
            }

            let unfinished = await burnJournal.interruptedJobs()
            if !unfinished.isEmpty {
                interruptedBurns = unfinished
            }
            // Only after the last run's burns were read: a burn of this run is never reported as
            // interrupted while it is still going.
            BurnCoordinator.shared.journal = QueueBurnJournalWriter(journal: burnJournal)

            try? await Task.sleep(for: .seconds(30))
            runLock?.markStable()
        }
    }

    /// Hands the workspace to the session store, which writes it once changes stop. The
    /// staged files' bookmarks are made off the main actor, and only for files staged since the
    /// last save. Most callers go through `StateStore.scheduleSessionSave()`; await the
    /// returned task before `flushNow()` to write this state.
    @discardableResult
    func saveCurrentState(from store: StateStore) -> Task<Void, Never>? {
        guard store.rememberLastTaskOnLaunch, !showCrashRecoveryPrompt, !isRestoringSession else { return nil }
        let snap = snapshot(of: store, fileReferences: [])
        let urls = store.stagedFiles.map(\.url)
        let deckSizes = (snap.otherDecks ?? []).map(\.paths.count)
        let deckURLs = store.otherDecksForSaving.flatMap { $0.files.map(\.url) }
        let previous = lastSaveTask
        let cache = referenceCache
        let target = sessionStore
        let task = Task.detached(priority: .utility) {
            if let previous { await previous.value }
            var complete = snap
            // One call for every deck, so the cache forgets only files that are on no deck.
            let all = await cache.references(for: urls + deckURLs)
            complete.fileReferences = Array(all.prefix(urls.count))
            var offset = urls.count
            for (index, size) in deckSizes.enumerated() where complete.otherDecks?.indices.contains(index) == true {
                complete.otherDecks?[index].fileReferences = Array(all[offset..<(offset + size)])
                offset += size
            }
            await target.scheduleSave(complete)
        }
        lastSaveTask = task
        return task
    }

    /// The workspace as a saved session, with `fileReferences` as given.
    private func snapshot(of store: StateStore, fileReferences: [FileReference]) -> PersistedSessionSnapshot {
        PersistedSessionSnapshot(
            selectedCategoryRaw: store.selectedCategory.rawValue,
            selectedTaskID: store.selectedTaskID,
            discVolumeTitle: store.discVolumeTitle,
            discPerformer: store.discPerformer,
            discMCNBarcode: store.discMCNBarcode,
            stagedFilePaths: store.stagedFiles.map { $0.url.path },
            fileReferences: fileReferences,
            stagedFileFlags: store.stagedFiles.map { StagedFileFlags($0) },
            audioProject: store.audioController.project,
            destinationQueue: store.destinationQueue,
            activeContentKindKey: store.activeContentKind.storageKey,
            otherDecks: store.otherDecksForSaving.map { deck in
                SavedDeck(
                    kind: deck.key,
                    paths: deck.files.map { $0.url.path },
                    fileReferences: [],
                    flags: deck.files.map { StagedFileFlags($0) }
                )
            }
        )
    }

    func flushNow() async {
        await sessionStore.flush()
    }

    func startEmptySession(store: StateStore) {
        showCrashRecoveryPrompt = false
        pendingSnapshot = nil
        missingStagedFilePaths.removeAll()
        store.stagedFiles.removeAll()
        store.otherKindFiles.removeAll()
        store.audioController.clearAll()
        store.discVolumeTitle = ""
        store.selectedCategory = .burn
        store.selectedTaskID = "data-hybrid"
        runLock?.markRunning()
        runLock?.markStable()
        Task {
            await sessionStore.discard()
        }
    }

    /// Settings › Storage & Reset: deletes the saved session and its backup, leaving the open
    /// workspace as it is. The next save, if Remember is on, starts a new one.
    func forgetSavedSession() async {
        pendingSnapshot = nil
        showCrashRecoveryPrompt = false
        await sessionStore.discard()
    }

    /// The saved session and its backup on disk.
    var savedSessionBytes: Int64 {
        StorageAndReset.bytes(at: sessionDirectory, matching: { $0.hasPrefix("session") })
    }

    func restoreCrashedSession(store: StateStore) {
        showCrashRecoveryPrompt = false
        let snap = pendingSnapshot
        pendingSnapshot = nil
        Task { @MainActor in
            if let snap {
                await applySnapshotAsync(snap, to: store)
            }
            runLock?.markRunning()
        }
    }

    /// The banner's Dismiss: closes the burn's journal entry, so it isn't reported again, and
    /// shows the next interrupted burn, if there is one.
    func acknowledgeInterruptedBurn(_ job: BurnJournalRecord) {
        interruptedBurns.removeAll { $0.jobID == job.jobID }
        Task {
            try? await burnJournal.acknowledge([job])
        }
    }

    func simulateUncleanCrashFlagForTesting(store: StateStore) {
        pendingSnapshot = snapshot(of: store, fileReferences: store.stagedFiles.map { FileReference(url: $0.url) })
        crashReasonText = "Simulated crash-loop recovery prompt (RunLock + SessionStore)."
        showCrashRecoveryPrompt = true
    }

    private func applySnapshotAsync(_ snap: PersistedSessionSnapshot, to store: StateStore) async {
        isRestoringSession = true
        defer { isRestoringSession = false }
        if let cat = SidebarGroup(rawValue: snap.selectedCategoryRaw) {
            store.selectedCategory = cat
        }
        store.selectedTaskID = snap.selectedTaskID
        store.discVolumeTitle = (snap.discVolumeTitle == "KROUTON_VIDEO" || snap.discVolumeTitle == "KROUTON_DISC") ? "" : snap.discVolumeTitle
        store.discPerformer = snap.discPerformer
        store.discMCNBarcode = snap.discMCNBarcode
        if !snap.destinationQueue.isEmpty {
            store.destinationQueue = snap.destinationQueue
        }
        store.audioController.restore(snap.audioProject)

        // The deck on screen is the kind it was saved as; a session from before decks were kept
        // per kind holds the deck of the selected task's kind.
        let taskKind = FormatID(rawValue: snap.selectedTaskID)?.contentKind
        let savedKind = snap.activeContentKindKey.flatMap(ContentKind.init(storageKey:)) ?? taskKind
        let main = await restoredDeck(
            paths: snap.stagedFilePaths, references: snap.fileReferences, flags: snap.stagedFileFlags)
        var missingPaths = main.missing
        var otherDecks: [String: [StagedFileEntry]] = [:]
        for deck in snap.otherDecks ?? [] {
            let restored = await restoredDeck(paths: deck.paths, references: deck.fileReferences, flags: deck.flags)
            otherDecks[deck.kind] = restored.entries
            missingPaths.append(contentsOf: restored.missing)
        }
        let activeKind = taskKind ?? savedKind ?? store.activeContentKind
        let placed = StateStore.placeSavedDecks(main: main.entries, savedKind: savedKind, activeKind: activeKind, others: otherDecks)
        store.activeContentKind = activeKind
        if !placed.active.isEmpty {
            store.stagedFiles = placed.active
        }
        store.restoreOtherDecks(placed.others)
        // The audio deck isn't saved: it is the audio project's tracks, read again.
        if store.activeContentKind != .audio {
            let tracks = await StateStore.inspectedOffMain(existing: snap.audioProject.tracks.map(\.source))
            if !tracks.isEmpty { store.otherKindFiles[.audio] = tracks }
        }
        missingStagedFilePaths = missingPaths
    }

    /// A saved deck's files, found and read off the main actor, with the switches each was saved
    /// with, and the paths of those that couldn't be found.
    private func restoredDeck(
        paths: [String], references: [FileReference], flags: [StagedFileFlags]
    ) async -> (entries: [StagedFileEntry], missing: [String]) {
        let refs: [FileReference] = !references.isEmpty
            ? references
            : paths.map { FileReference(url: URL(fileURLWithPath: $0)) }

        let resolutions = await sessionStore.resolve(refs, timeoutPerFile: 2.0)
        var found: [(index: Int, url: URL)] = []
        var missingPaths: [String] = []
        for (index, res) in resolutions.enumerated() {
            switch res {
            case .found(let url):
                found.append((index: index, url: url))
            case .missing(let path):
                missingPaths.append(path)
            }
        }
        // Reading a folder walks all of it, so it happens off the main actor.
        let foundURLs = found.map { $0.url }
        let inspected = await Task.detached(priority: .userInitiated) {
            foundURLs.map { DriveController.inspectFileOrFolder(url: $0) }
        }.value
        let entries = zip(found, inspected).map { item, entry in
            flags.indices.contains(item.index) ? flags[item.index].applied(to: entry) : entry
        }
        return (entries, missingPaths)
    }
}
