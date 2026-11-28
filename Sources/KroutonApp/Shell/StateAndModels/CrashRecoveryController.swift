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

    private let sessionDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return base.appendingPathComponent("Krouton/Session", isDirectory: true)
    }()

    private var runLock: RunLock?
    @ObservationIgnored private lazy var sessionStore = SessionStore<PersistedSessionSnapshot>(
        directory: sessionDirectory,
        schemaVersion: 3
    )
    @ObservationIgnored public lazy var burnJournal = BurnJournal(directory: sessionDirectory)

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
                CrashRecoveryController.shared.saveCurrentState(from: WindowRouter.shared.store)
                await CrashRecoveryController.shared.flushNow()
            }
        }
        atexit {
            // Mark clean exit in the flock() RunMarker when process exits normally
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            let lockPath = base.appendingPathComponent("Krouton/Session/run.lock").path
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

    func saveCurrentState(from store: StateStore) {
        guard store.rememberLastTaskOnLaunch, !showCrashRecoveryPrompt else { return }
        let paths = store.stagedFiles.map { $0.url.path }
        let refs = store.stagedFiles.map { FileReference(url: $0.url) }
        let snap = PersistedSessionSnapshot(
            selectedCategoryRaw: store.selectedCategory.rawValue,
            selectedTaskID: store.selectedTaskID,
            discVolumeTitle: store.discVolumeTitle,
            discPerformer: store.discPerformer,
            discMCNBarcode: store.discMCNBarcode,
            stagedFilePaths: paths,
            fileReferences: refs,
            audioProject: store.audioController.project,
            destinationQueue: store.destinationQueue
        )
        Task {
            await sessionStore.scheduleSave(snap)
        }
    }

    func flushNow() async {
        await sessionStore.flush()
    }

    func startEmptySession(store: StateStore) {
        showCrashRecoveryPrompt = false
        pendingSnapshot = nil
        missingStagedFilePaths.removeAll()
        store.stagedFiles.removeAll()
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
        let paths = store.stagedFiles.map { $0.url.path }
        let refs = store.stagedFiles.map { FileReference(url: $0.url) }
        pendingSnapshot = PersistedSessionSnapshot(
            selectedCategoryRaw: store.selectedCategory.rawValue,
            selectedTaskID: store.selectedTaskID,
            discVolumeTitle: store.discVolumeTitle,
            discPerformer: store.discPerformer,
            discMCNBarcode: store.discMCNBarcode,
            stagedFilePaths: paths,
            fileReferences: refs,
            audioProject: store.audioController.project,
            destinationQueue: store.destinationQueue
        )
        crashReasonText = "Simulated crash-loop recovery prompt (RunLock + SessionStore)."
        showCrashRecoveryPrompt = true
    }

    private func applySnapshotAsync(_ snap: PersistedSessionSnapshot, to store: StateStore) async {
        if let cat = SidebarGroup(rawValue: snap.selectedCategoryRaw) {
            store.selectedCategory = cat
        }
        store.selectedTaskID = snap.selectedTaskID
        store.discVolumeTitle = (snap.discVolumeTitle == "KROUTON_VIDEO" || snap.discVolumeTitle == "KROUTON_DISC") ? "" : snap.discVolumeTitle
        store.discPerformer = snap.discPerformer
        store.discMCNBarcode = snap.discMCNBarcode
        if !snap.destinationQueue.isEmpty {
            store.destinationQueue = snap.destinationQueue.map { $0.repairingLegacyPresets() }
        }
        store.audioController.restore(snap.audioProject)

        let refs: [FileReference] = !snap.fileReferences.isEmpty
            ? snap.fileReferences
            : snap.stagedFilePaths.map { FileReference(url: URL(fileURLWithPath: $0)) }

        let resolutions = await sessionStore.resolve(refs, timeoutPerFile: 2.0)
        var restoredEntries: [StagedFileEntry] = []
        var missingPaths: [String] = []

        for res in resolutions {
            switch res {
            case .found(let url):
                restoredEntries.append(DriveController.inspectFileOrFolder(url: url))
            case .missing(let path):
                missingPaths.append(path)
            }
        }
        if !restoredEntries.isEmpty {
            store.stagedFiles = restoredEntries
        }
        missingStagedFilePaths = missingPaths
        let repairs = await sessionStore.lastLoadRepairs
        store.reportPersistedRepairs(repairs, opening: KroutonL10n.tr("Your last session"))
    }
}
