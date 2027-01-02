import AudioKit
import Foundation
import ImageKit
import Observation
import OpticalCore
import SwiftUI
import VideoKit

// MARK: - StateStore

/// The app's state: what is on the deck, which task is chosen, the destination queue, and
/// every setting the interface shows. There is one, owned by `WindowRouter.shared`
/// and passed to the views.
///
/// Most feature state lives in sub-stores held as `let` properties (`appearance`, `depot`,
/// `label`, `labelWorkspace`, `rip`, `rescue`, `avchd`, `preparedBurnCache`, `formatChooser`), so a view that reads one of them is only redrawn when
/// that sub-store changes. `@dynamicMemberLookup` lets callers write `store.appLanguage`
/// for `store.appearance.appLanguage` (see `StateStore+SubStoreForwarding.swift`).
/// The work itself (staging, burning, exports, the queue) is in the `StateStore+*.swift`
/// extensions, one per role.
@Observable
@MainActor
@dynamicMemberLookup
final class StateStore {
    // MARK: - Sub-Stores
    let appearance = AppearancePreferences()
    let depot = DepotCatalog()
    let label = LabelDocument()
    /// The label designer's undo history and transient state (the document itself is `label`).
    let labelWorkspace = LabelWorkspaceStore()
    let rip = RipSettings()
    let rescue = RescueController()
    let avchd = AVCHDController()
    /// Each burner card's prepared disc, kept between its Auto-Load copies.
    let preparedBurnCache = PreparedBurnCache()
    /// Settings › Format Chooser's filter, sort and selected rows.
    let formatChooser = FormatChooserPreferences()

    static weak var shared: StateStore?
    var isHydratingPreferences: Bool = false

    // MARK: - Navigation, Deck and Destination Queue
    var savedQueuesByDomain: [String: [DestinationCard]] = [:]
    var selectedSettingsPane: SettingsCategory = .general
    var selectedCategory: SidebarGroup = .burn {
        didSet {
            guard !isHydratingPreferences, self.rememberLastTaskOnLaunch else { return }
            Defaults.set(selectedCategory.rawValue, for: .lastCategory)
        }
    }
    var selectedTaskID: String = FormatID.dataHybrid.rawValue {
        didSet {
            // Before the early return: the deck follows the format even while preferences load.
            if selectedTaskID != oldValue { switchContentKind(toTaskID: selectedTaskID) }
            guard !isHydratingPreferences, self.rememberLastTaskOnLaunch else { return }
            Defaults.set(selectedTaskID, for: .lastTaskID)
            scheduleSessionSave()
        }
    }
    var selectedFormatID: FormatID? { FormatID(rawValue: selectedTaskID) }
    var selectedCopyTaskID: CopyTaskID? { CopyTaskID(rawValue: selectedTaskID) }
    var autoLoadNextDiscBatchMode: Bool = true
    var autoLoadCountdownSeconds: Int = 5

    /// The deck: the files of `activeContentKind`. Switching to a format of another kind swaps in
    /// that kind's list (`StateStore+ContentKinds.swift`), so callers keep reading and writing this.
    var stagedFiles: [StagedFileEntry] = [] {
        didSet { scheduleSessionSave() }
    }
    /// The kind of content `stagedFiles` holds now.
    var activeContentKind: ContentKind = FormatID.dataHybrid.contentKind
    /// The decks of the other kinds, kept for when you come back to them. Empty decks aren't kept.
    var otherKindFiles: [ContentKind: [StagedFileEntry]] = [:] {
        didSet { scheduleSessionSave() }
    }
    /// CD-Extra: the files for the data session after the audio (the tracks are the Audio CD
    /// editor's project, as on an audio CD).
    var cdExtraDataFiles: [StagedFileEntry] = []
    var rejectedDropNotice: String? = nil

    @ObservationIgnored lazy var audioController = AudioProjectController { [weak self] _ in
        guard let self else { return }
        self.scheduleSessionSave()
    }

    var redBookTracks: [RedBookTrack] {
        get { audioController.project.derivedRedBookCubes }
        set { }
    }

    var discPerformer: String = ""
    var discMCNBarcode: String = ""
    var dualLayerBreakSectorLBA: Int64 = 2_086_912
    var enableCustomFinderLayoutTab: Bool = false
    var fitToDiscDVD9Shrink: Bool = true
    var preserveMenusAndExtras: Bool = true
    var cdTextAlbumTitle: String = ""
    var cdTextAlbumPerformer: String = ""
    var discVolumeTitle: String = "" {
        didSet { if discVolumeTitle != oldValue { scheduleSessionSave() } }
    }
    /// The MP3 CD workspace's switches; `burnInputFiles()` applies them before every MP3 CD burn.
    var carAudioOptions = CarAudioOptions()
    /// M-DISC recovery data as a percentage of the files (0 = none); see `burnInputFiles()`.
    var mdiscParityPercent: Double = 10
    var targetDiscMediumByTask: [String: SpanningDiscMedium] = [:]
    var dataDiscVolumeOverrides: [Int: String] = [:]
    var finderLayoutBlueprint = FinderLayoutBlueprint()
    /// The format catalog. Which formats are shown in the Format Chooser is saved at every change
    /// (`FormatChooserStorage.swift`), so it is the same after a relaunch.
    var discFormats: [FormatSpec] = FormatCatalog.all {
        didSet {
            guard !isHydratingPreferences, discFormats.map(\.showInTaskChooser) != oldValue.map(\.showInTaskChooser) else { return }
            Defaults.saveFormatVisibility(discFormats, defaults: FormatCatalog.all)
        }
    }

    var notificationMatrix: [NotificationEventSetting] = StateStore.defaultNotificationMatrix {
        didSet { if !isHydratingPreferences { Defaults.saveNotificationEvents(notificationMatrix) } }
    }
    /// Each drive's notifications sound at its own pitch (Settings › Notifications).
    var distinctDriveVoices: Bool = true {
        didSet { if !isHydratingPreferences { Defaults.set(distinctDriveVoices, for: .distinctDriveVoices) } }
    }
    /// Settings › Notifications › Tap the trackpad with each sound.
    var trackpadHaptics: Bool = true {
        didSet {
            HapticPulse.shared.isEnabled = trackpadHaptics
            if !isHydratingPreferences { Defaults.set(trackpadHaptics, for: .trackpadHaptics) }
        }
    }
    /// Settings › General › Expert Mode. Off, the workspaces show what's needed to make a disc;
    /// on, they also show the technical detail and the expert-only controls (`dev-notes/expert-mode.md`).
    var expertMode: Bool = false {
        didSet { if !isHydratingPreferences { Defaults.set(expertMode, for: .expertMode) } }
    }
    /// What the views check: Expert Mode, or a guided tour running (the tours show the expert
    /// tools, such as crossfades, the Phase Scope and the sector map).
    var showsExpertDetail: Bool { expertMode || TutorialController.shared.isRunning }
    /// Auto-Label tidies raw titles with the on-device model (Settings › Labels & Printers).
    var labelSuggestionsEnabled: Bool = true {
        didSet { if !isHydratingPreferences { Defaults.set(labelSuggestionsEnabled, for: .labelSuggestions) } }
    }
    /// When the menu bar shows Krouton's progress (Settings › Notifications).
    var menuBarStatusMode: LiveStatus.MenuBarMode = .whileWorking {
        didSet { if !isHydratingPreferences { Defaults.set(menuBarStatusMode.rawValue, for: .menuBarStatus) } }
    }

    var poolDispatchMode: PoolDispatchMode = .autoAssign
    var poolTotalCopies: Int = 1
    var waitingBurnPool: [PoolBurnTicket] = []
    var completedPoolTicketCount: Int = 0
    var completedPoolTicketSequences: Set<Int> = []
    /// What the burn pool was last filled or reconciled from (disc labels and sizes, copies,
    /// burner cards), so a drive's disc changing doesn't touch it mid-run.
    var burnPoolPlanKey: [String] = []
    /// Only the disc labels and sizes of the current pool, so adding a burner or changing Copies
    /// reconciles instead of dropping claims and finished tickets.
    var burnPoolDiscKey: [String] = []

    var destinationQueue: [DestinationCard] = StateStore.defaultDestinationQueue {
        didSet { if destinationQueue != oldValue { scheduleSessionSave() } }
    }

    // MARK: - Background Work
    /// The pending debounced session save (`scheduleSessionSave()`), and when the first change
    /// it covers was made.
    @ObservationIgnored var sessionSaveTask: Task<Void, Never>?
    @ObservationIgnored var sessionSaveFirstChange: ContinuousClock.Instant?
    /// The last batch of dropped or chosen files being read (`addStagedURLs`); the next batch
    /// waits for it, so files land in the order they were added.
    @ObservationIgnored var stagingTask: Task<Void, Never>?
    /// The audio CD macOS has mounted, read when the mounted volumes change
    /// (`refreshMountedAudioCD(drives:)`) rather than each time a view asks.
    var mountedAudioCD: MountedAudioCDSnapshot?
    @ObservationIgnored var mountedAudioCDVolumeKey: [String]?
    @ObservationIgnored var mountedAudioCDScan: Task<Void, Never>?

    // MARK: - Color Scheme and Accent
    func refreshOpticalDrives() { WindowRouter.shared.driveController.refreshDrives() }

    func multicolorPresetID(forTaskID taskID: String, category: SidebarGroup) -> Int {
        switch category {
        case .depot: return 4
        case .copy:  return 1
        case .label: return 0
        case .burn:
            if let spec = discFormats.first(where: { $0.id == taskID }) {
                switch spec.filterGroup {
                case .audio:   return 3
                case .video:   return 5
                case .console: return 7
                case .legacy:  return 8
                case .data, .all, .enabled:
                    return spec.id.contains("mdisc") ? 2 : 6
                }
            }
            return 6
        }
    }

    private var resolvedAccentPreset: AccentColorPreset {
        if self.selectedAccentIndex == -1 {
            let targetID = multicolorPresetID(forTaskID: selectedTaskID, category: selectedCategory)
            return AccentColorPreset.allPresets.first(where: { $0.id == targetID }) ?? AccentColorPreset.allPresets[1]
        }
        return AccentColorPreset.allPresets.first(where: { $0.id == self.selectedAccentIndex })
            ?? AccentColorPreset.allPresets.first(where: { $0.id == 8 })
            ?? AccentColorPreset.allPresets[0]
    }

    func effectiveColorForTask(id taskID: String, category: SidebarGroup) -> Color {
        if self.selectedAccentIndex == -1 {
            let pid = multicolorPresetID(forTaskID: taskID, category: category)
            let p = AccentColorPreset.allPresets.first(where: { $0.id == pid }) ?? resolvedAccentPreset
            return p.effectiveAccent(for: appearance.effectiveColorScheme)
        }
        return activeAccent
    }

    var activeAccent: Color {
        resolvedAccentPreset.effectiveAccent(for: appearance.effectiveColorScheme)
    }

    var activeOnAccentText: Color {
        resolvedAccentPreset.effectiveOnAccentText(for: appearance.effectiveColorScheme)
    }

    var activeLocale: Locale { appearance.activeLocale }
    var totalStagedBytes: Int64 { stagedFiles.reduce(0) { $0 + $1.byteSize } }
    var totalStagedSectors: Int64 { stagedFiles.reduce(0) { $0 + $1.dataSectorCount } }

    // MARK: - Session Saving

    /// Saves the session once changes stop for 0.6 s, or at least every 5 s while they go on,
    /// so a crash right after staging files, renaming the disc or editing the queue keeps them.
    func scheduleSessionSave() {
        guard !isHydratingPreferences else { return }
        let now = ContinuousClock.now
        let firstChange = sessionSaveFirstChange ?? now
        sessionSaveFirstChange = firstChange
        let delay: Duration = now - firstChange >= .seconds(5) ? .zero : .milliseconds(600)
        sessionSaveTask?.cancel()
        sessionSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, let self else { return }
            self.sessionSaveFirstChange = nil
            CrashRecoveryController.shared.saveCurrentState(from: self)
        }
    }

    init() {
        Self.shared = self
        hydratePreferencesFromUserDefaults()
        CloudSettings.start(store: self)
    }

    func hydratePreferencesFromUserDefaults() {
        isHydratingPreferences = true
        defer { isHydratingPreferences = false }
        appearance.load()
        notificationMatrix = Defaults.notificationEvents(defaults: Self.defaultNotificationMatrix)
        distinctDriveVoices = Defaults.bool(for: .distinctDriveVoices, default: true)
        trackpadHaptics = Defaults.bool(for: .trackpadHaptics, default: true)
        expertMode = Defaults.bool(for: .expertMode)
        labelSuggestionsEnabled = Defaults.bool(for: .labelSuggestions, default: true)
        label.labelPresets = LabelDocument.savedLabelPresets()
        label.selectedLabelPresetIndex = min(label.selectedLabelPresetIndex, max(0, label.labelPresets.count - 1))
        discFormats = Defaults.formatVisibility(applyingTo: FormatCatalog.all)
        formatChooser.load(knownIDs: Set(discFormats.map(\.id)))
        menuBarStatusMode = Defaults.string(for: .menuBarStatus).flatMap(LiveStatus.MenuBarMode.init(rawValue:)) ?? .whileWorking
        if let rawTpl = Defaults.string(for: .labelTemplate),
           let tpl = LabelTemplate(rawValue: rawTpl) {
            label.selectedLabelTemplate = tpl
        }
        if appearance.rememberLastTaskOnLaunch {
            if let rawCat = Defaults.string(for: .lastCategory),
               let cat = SidebarGroup(rawValue: rawCat) {
                selectedCategory = cat
            }
            if let lastTask = Defaults.string(for: .lastTaskID), !lastTask.isEmpty {
                selectedTaskID = lastTask
            }
        }
    }
}
