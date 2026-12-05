# Shell/StateAndModels (KroutonApp)

Audited 46 files, 7,486 lines, read-only. Call-site counts are `grep -rnw` over `Sources` and `Tests`, declaration included.
"Other modules" means outside `Sources/KroutonApp` (Verify and Tests are named where they matter).
PR #92 touches `StateStore+BurnInput.swift` and `StateStore+PhysicalBurn.swift`: findings there are marked "after #92".

## Summary

The files read well one by one. Most have a file comment, MARK headers and doc comments that say what the code does.
The problems are the folder and the extension names. 46 files sit flat in one folder, and 21 of them are `StateStore+X` extensions.
Several of those hold a second, unrelated subject next to their named one. `StateStore+DepotCache` contains `clearStagedFiles()`, `StateStore+DestinationQueue` contains the mounted-audio-CD scan, and `StateStore.swift` holds the colour code under a MARK that also covers two drive calls.
Three concepts are split across files: colours (`StateStore.swift` + `StateStore+Colors`), the Depot (5 files) and the scratch-space/off-main helpers (`BurnInput` + `DiskReads` + `BurnSupport`).
Rule 7 leaves `compute…`, `…Live…`, `toBatchItem` and `*SubStore` names. The old `Bank` word survives in about 25 comments and three public `…BankWork` methods.
A folder split by subject (10 subfolders, below) is the biggest single help.

## Top 10 (most help to a reader first)

1. **Split the folder into 10 subjects** (see "File and folder placement"). 46 flat files, where `StateStore+PlannedBurnDisc` sits next to `UserManual`, can't be scanned. The split costs only `git mv` plus 4 path strings in krouton-verify.
2. **Rename the ProjectFile+OpenProject pair.** `ProjectFile+OpenProject.swift` is an extension of `StateStore`, not of `ProjectFile` (rule 5 / Suite 2 pairing). The `StateStore` extension in `ProjectFile.swift:209-336` (manifest building, save sheet) is a second subject inside the model file. Proposal: `ProjectFile.swift` keeps the model (lines 1-206); `StateStore+ProjectSaving.swift` (buildProjectManifest, presentSaveKrutProjectSheet, finishSavingProject) and `StateStore+ProjectOpening.swift` (the current OpenProject file, plus presentOpenKrutProjectSheet from line 333).
3. **Take the colour code out of `StateStore.swift`.** Lines 175-228 sit under `// MARK: - Colour Scheme and Accent` but start with `refreshOpticalDrives()` and `ejectActiveOpticalDisc()` (drive calls, 2 sites each). Then come `multicolorPresetID`, `resolvedAccentPreset`, `effectiveColorForTask`, `activeAccent` and `activeOnAccentText`, which are colour. Move the colour members to `StateStore+Colors.swift` and the two drive calls to a "Drives" section in `StateStore.swift`, or into the queue extension next to their callers. The core file shrinks and "where do accents come from" has one answer. Rename the Colors file's MARK from "Second Accent" to "Accent Colors".
4. **One colour-scheme resolver.** `StateStore.resolvedColorScheme` (`StateStore+Colors.swift:13`, 16 uses) duplicates `AppearancePreferences.effectiveColorScheme` (`AppearancePreferences.swift:164`, 5 uses). Both map the mode to light or dark, and both ask `OSDesktopBridge.isSystemDarkMode()`. Keep one. The store property can forward to `appearance.effectiveColorScheme`, and the `switch` goes. A reader currently can't tell which one is authoritative.
5. **Move the strays to the extension they belong to.**
   - `clearStagedFiles()` (`StateStore+DepotCache.swift:97`) belongs in `StateStore+StagingAndCatalog`; it has nothing to do with the Depot cache.
   - `announceForVoiceOver`, `resolvedFolderIconColor` and `parseSizeDisplayToBytes` (`StagingAndCatalog.swift:296-325`) don't concern staging. The first two go to `StateStore.swift` or `+Colors`; the third goes with the Depot item model (see Member renames).
   - `refreshMountedAudioCD` (`StateStore+DestinationQueue.swift:350-370`) goes with `mountedAudioCD` state, into a new `StateStore+MountedAudioCD.swift` or `StateStore+ContentKinds`.
   - `NotificationEventSetting` sits at the top of `DestinationCard.swift:6-18`. It is a Settings row, not a card. Give it its own file (`NotificationEventSetting.swift`), next to its `defaultNotificationMatrix`.
6. **Fix the stale "drive bank".** `KroutonOpticalDriveBank` became `DriveController`, but 25 comments in this folder still say "bank" or "drive bank" (list below under "Stale doc comments"). Also `beginBankWork`, `endBankWork` and `runStoppableBankWork` (21 sites in `DriveController` files) and the `bank:` argument label of `BurnCoordinator.burnOnThisMac(request, bank:)` (7 sites). Rename the methods to `beginDriveWork` / `endDriveWork` / `runStoppableDriveWork` in the DriveController pass.
7. **One name for the Format Chooser's row size and the folder-colour setting.** The type is `TrackIconSizeMode` and the property is `sidebarIconSize`. The doc says "The Format Chooser's row size (Settings › General › Sidebar icon size)", and the naming plan already called it `SidebarIconSize` (`dev-notes/naming-and-structure.md:619`). Likewise `StageFolderColorMode` vs property `folderColorMode`, and plan name `FolderColorMode`. Each is 4 sites, 2 persisted raw values. Types may be renamed; the cases may not. Also `iconWidgetStyle: IconStyle` should read `iconStyle` (20 sites; the Defaults key `.iconWidgetStyle` stays).
8. **`computeLive…` / `…Live…` names in `StateStore+BackendBridges.swift`.** `computeLiveVideoBitrateBudget` must become `videoBitrateBudget(…)` (rule 7 gives that exact example: `bitrateBudget(…)`). `compileLiveAudioCueSheet` becomes `audioCueSheet(…)`; `planLiveHybridDataLayout` becomes `hybridDataLayout(…)`; `stampProjectTracklistOrManifestOnDisc` becomes `applyAlbumDetails(albumTitle:performer:)`. "Live" says nothing, and `stamp…OrManifest…OnDisc` doesn't say what it does (it sets title and performer, then runs Auto-Label). Each of the first three has 2 sites (declaration plus one caller), the last has 4. The file name "BackendBridges" is fine but its MARK says "Calls Into the Audio, Image and Video Modules", which is clearer: consider `StateStore+ModuleCalls.swift`.
9. **`labelWorkspaceSubStore` → `labelWorkspace`.** The type was renamed `LabelWorkspaceStore`, the property kept "SubStore" (68 sites, all in KroutonApp). Every other sub-store property is a bare noun (`appearance`, `depot`, `label`, `rip`, `rescue`, `avchd`). Declared at `StateStore.swift:26`, in its own `// MARK: - Sub-Stores` group, but with a blank line and no comment, unlike its siblings. Better: `labelWorkspace`, with the other six listed under one comment. Also the word "sub-store" in `StateStore+SubStoreForwarding.swift`: that name is accurate, keep it.
10. **Split `FeatureStores.swift`** (199 lines, name says "stores", holds `LabelCanvasSnapshot` and `LabelWorkspaceStore`). The file name doesn't tell the reader it is only the label designer. Rename to `LabelWorkspaceStore.swift` and move `LabelCanvasSnapshot` (lines 7-119, with its `init(from: StateStore)`) to `LabelCanvasSnapshot.swift`. The MARK order is already "Label Canvas Undo" then the store, so it needs no re-sorting.

## Member renames

| File | Current | Proposed | Why | Call sites (count; other modules) | Saved/Codable? |
|---|---|---|---|---|---|
| StateStore+BackendBridges.swift:37 | `computeLiveVideoBitrateBudget(…)` | `videoBitrateBudget(…)` | rule 7: noun for a pure result; "Live" says nothing | 2; none | no |
| StateStore+BackendBridges.swift:11 | `compileLiveAudioCueSheet` | `audioCueSheet(…)` | noun for a result; drop "Live" | 2; none | no |
| StateStore+BackendBridges.swift:25 | `planLiveHybridDataLayout` | `hybridDataLayout(…)` | as above; wraps `HybridImagePlanner` | 2; none | no |
| StateStore+BackendBridges.swift:49 | `stampProjectTracklistOrManifestOnDisc` | `applyAlbumDetails(albumTitle:performer:)` | body sets title and performer, then runs Auto-Label; the name describes neither | 4; none | no |
| StateStore.swift:26 | `labelWorkspaceSubStore` | `labelWorkspace` | the type is already `…Store`; siblings are bare nouns | 68; none | no |
| AppearanceOptions.swift:106 | type `TrackIconSizeMode` | `SidebarIconSize` | doc, setting and property all say sidebar; "Track" is wrong | 4; none | raw values saved: keep cases |
| AppearanceOptions.swift:147 | type `StageFolderColorMode` | `FolderColorMode` | "Stage" is the old deck word; property is `folderColorMode` | 4; none | raw values saved: keep cases |
| AppearancePreferences.swift:~151 | `iconWidgetStyle` | `iconStyle` | type is `IconStyle`; "widget" is not what the setting is | 20; none | Defaults key `.iconWidgetStyle` stays; property is not saved by name |
| AppearancePreferences.swift:~149 | `enableSecondaryAccentUITints` | `usesSecondaryAccentTints` (or `isHarmonyEnabled`) | `enable…` reads as a command; the Defaults key and the UI call it "harmony" (`harmonyEnabled`) | 61; Tests/Verify use it | key `.harmonyEnabled` stays |
| AppearancePreferences.swift:~154 | `voiceOverSpokenTelemetry` | `announcesStatusToVoiceOver` | "telemetry" is the burn status; Bool reads as an assertion | 3 + 1 Settings toggle | key stays |
| AppearancePreferences.swift:~155 | `a11yIncreaseContrast` | `increasesContrast` | "a11y" abbreviation; Bool as assertion | grep before applying | key stays |
| StateStore+Colors.swift:13 | `resolvedColorScheme` | delete; use `appearance.effectiveColorScheme` | duplicate of `AppearancePreferences.effectiveColorScheme` | 16; none | no |
| StateStore+Colors.swift:23 | `secondaryHarmonyForPresetID(_:scheme:)` | `secondaryAccent(forPreset:scheme:)` | "ForPresetID" restates the label; the pair `activeSecondaryAccent`/`uiSecondaryAccent` is hard to tell apart (see below) | 7; none | no |
| StateStore+Colors.swift:55,64 | `activeSecondaryAccent` / `uiSecondaryAccent` | keep `activeSecondaryAccent`; rename `uiSecondaryAccent` → `tintAccent` (it is "secondary if harmony is on, else the main accent") | two near-identical names for different things | 36 / 73; none | no |
| StateStore.swift:179 | `multicolorPresetID(forTaskID:category:)` | `multicolorPresetID(task:category:)` and make it private to Colors after moving | only Colors and `effectiveColorForTask` call it (8 sites) | 8; none | no |
| StateStore.swift:209 | `effectiveColorForTask(id:category:)` | `accent(forTask:category:)` | "effective…ForTask" with `id:` is clumsy; 2 sites | 2; none | no |
| StateStore.swift:86-89 | `redBookTracks` with `set { }` | read-only (drop the empty setter) | a setter that silently does nothing misleads | 5; AudioKit has its own `redBookTracks`-like uses, unrelated | no |
| ProjectFile.swift:122 | `SavedDestinationRecord.toBatchItem()` | `makeCard()` (or `destinationCard`) | "BatchItem" is the old name of `DestinationCard` (rule 1); rule 7 `make…` for factories | 5; Tests/DestinationCardTests | no (method) |
| StateStore+StagingAndCatalog.swift:306 | `parseSizeDisplayToBytes(_:)` | move to `DepotCatalogItem` as `sizeBytes` | parses the Depot's "700 MB" text; the name says "Display" twice; the store method uses no store state | 2; none | no |
| StateStore+DestinationExecution.swift:176 | `copyDriveKey(_:_:)` | `driveClaimKey(for:)` | it returns a string key (used to avoid two copies on one drive), the name suggests copying | 7; none | no |
| StateStore+DestinationExecution.swift:104 | `runTargetDestination` | `runDestination(_:)` | "Target" is redundant: the parameter is already `target` | 4; OpticalCore hit is a comment | no |
| StateStore+DestinationQueue.swift:238,297 | `syncDefaultDestinationForCategory` / `appendContextAwareDestination` | `restoreQueue(forCategory:taskID:…)` / `appendDefaultDestination(…)` | first does restore + adapt, not "default"; second: "context aware" is empty | 8 / 4; none | no |
| StateStore+DestinationQueue.swift:10 | `updateQueueItem` | `updateCard(_:mutate:)` | "item" is the old BatchItem word | 13; none | no |
| StateStore+DestinationQueue.swift:227 | `snapshotCurrentDestinationQueue` | `saveQueueForCurrentDomain()` | "snapshot" is also `PersistedSessionSnapshot`; this one stores into `savedQueuesByDomain` | 4; none | no |
| StateStore+PlannedBurnDisc.swift:27,46 | `plannedBurnDisc(for:)` and `plannedDisc(number:of:volumeLabel:changed:)` | `plannedDisc(for ticket:)` and `plannedDisc(number:of:…)` | same concept spelled two ways within one file | 4 / 4; none | no |
| StateStore+DiscImageSet.swift:175,209 | `imageSetReport` / `imageSaveReport` | `imageSetReport` / `imageFileReport` | two names that differ by one verb for the same report family | 2 / 5; none | no |
| StateStore+DiskReads.swift:12-60 | `…OffMain` suffix on 5 statics | keep (it names the actor, not the action); but `replaceItem(at:with:)` and `removeTemporaryItem(_:)` have no `OffMain` although they are off-main too | the suffix is used inconsistently in one file | 15 / 3 / … | no |
| StateStore+StagingAndCatalog.swift:265,273 | `toggleMacVisibility` / `togglePCVisibility` | `toggleShowsOnMac` / `toggleShowsOnPC` (matches `showOnMac`/`showOnPC`) | the file property is `showOnMac`; two spellings of one idea | 4 / 4; none | no (property `showOnMac` is saved: leave) |
| DiscImageSet / StateStore | `discVolumeTitle` / `volumeLabel` / `discLabel` / `labelDiscTitle` / `cdTextAlbumTitle` | see note below | same concept in several spellings | 65 / 101 / 5 / 9; Tests, Verify, OpticalCore, ImageKit, AudioKit, BurnKit | `discVolumeTitle`, `discLabel`, `labelDiscTitle` are saved in `.krut` and sessions |

Note on the disc-name concept: `StateStore.discVolumeTitle` (the user's disc name), `PlannedBurnDisc.volumeLabel` and the many other `volumeLabel` parameters (the per-disc label, 101 sites), `ProjectManifest.discLabel` (an *embedded label design*, not a volume name!) and `labelDiscTitle` (title printed on the disc face) are different things with confusing names. The saved ones can't change. What can change now is the one misleading name: `ProjectManifest.discLabel` is the label artwork, so a reader takes it for the volume label. Document it (a one-line doc comment) and name the property for what it holds in the next schema change.

## File order

| File | Problem | Proposed section order |
|---|---|---|
| StateStore.swift | `init` and `hydratePreferencesFromUserDefaults` come last, after 55 lines of colour functions; the MARK "Colour Scheme and Accent" holds two drive calls. Stored properties sit in 4 groups with no MARK for the preferences block (lines 91-155: disc settings, notification settings, pool state). | Sub-Stores → Navigation (category, task) → Deck (stagedFiles, otherKindFiles, cdExtra, audioController) → Disc Settings (lines 91-110) → Format Catalog → Notification and Expert-Mode Settings (118-147) → Burn Pool State (149-155) → Destination Queue → Background Work → init and Preferences Loading → Session Saving. Colour members leave. |
| StateStore+DestinationQueue.swift (370) | Seven subjects under one MARK: queue editing, default image path, allowed kinds, unique drive assignment, card button titles and symbols, status text, domain keys, and the queue restore/append. | `// MARK: - Editing Cards` (updateQueueItem, appendContextAwareDestination) → `Which Cards a Task Offers` (defaultDiscImagePath, allowedDestinationsForCurrentCategory, reconcileUniqueDriveAssignments) → `Switching Task or Category` (domain key, snapshot, sync…) → `Button and Status Text` (cardAction…, primaryAction…, queueStatusSummaryText). Mounted audio CD part leaves. Split into `+DestinationQueue` and `+DestinationText` if >400. |
| StateStore+StagingAndCatalog.swift (385) | Four subjects: scanning dropped URLs, purging/adding/removing, the Format Chooser toggles, data-disc medium/plan/volume bindings. The second extension block "Staged files -> hybrid disc image" (line 321) is really "Data Disc Spanning" and has nothing to do with hybrid images. A trailing comment (lines 313-314) points to other files. | Scanning What Was Added (StagedURLScan, scan helpers) → Staging and Purging → Per-File Switches (Mac/PC visibility) → Format Chooser Toggles. Move the "Shared Data Disc Spanning Helpers" (lines 321-385) to `StateStore+DataDiscSpanning.swift` (or into `+SpannedDestinations`, which has "Data Span Repacking"). Keep the file under 300 lines. |
| StateStore+SpannedDestinations.swift | Three subjects (spanned disc labels/estimates, burn pool, data span repacking) under one file named for "Destinations". `activeSpannedDiscLabels()` sits above the first MARK without a header. The `withBurnPool` helper lies in the middle of the pool section, after its callers. | Spanned Disc Labels and Sizes → Syncing Destinations with the Plan (`syncSpannedDestinations`, `retireSpannedImageCards`) → Burn Pool (`syncBurnPoolTickets`, ranking, ticket moves, `withBurnPool`, `burnPoolSnapshot`) → Data Span Repacking. Consider `StateStore+BurnPool.swift` for the pool part (about 130 lines). |
| StateStore+DestinationExecution.swift | "Run All and Auto-Load Copy Runs" MARK sits at line 173 but `runTargetDestination` (104) is the entry the others call; private helpers `waitForDrive`, `freeDrive` are above `ripAudioCD`. | Running One Card (executeSingleDestination, runTargetDestination) → Run All (executeDestinationQueue, Auto-Load) → Ripping From the Queue (ripAudioCD). Fine otherwise. |
| StateStore+BurnInput.swift (after #92) | `cancellableDetached` and `ensureScratchSpace` (lines 246-275) are generic helpers living after the burn code, and `BurnInputError` is at the end. `ensureScratchSpaceOffMain` (in DiskReads) wraps `ensureScratchSpace` here, so the pair is two files apart. | Move the second extension block to `StateStore+DiskReads.swift` (rename that file's MARK to "Off the Main Actor"); keep `BurnInputError` here, directly under the file comment. |
| StateStore+BurnSupport.swift (166 lines of a 226) | Order is: `activeBurnSupport`, `burnRefusal`, Audio CD, Blu-ray Video, `folderBytes`, `refusalReport`, `BluRayRootError`. `refusalReport` (used by every destination) hides in the Blu-ray tail; `folderBytes` is a generic helper. | What a Burn Will Produce (activeBurnSupport, burnRefusal, refusalReport) → Audio CD → Blu-ray Video → `BluRayRootError`. Move `folderBytes` into DiskReads. |
| StateStore+PhysicalBurn.swift (after #92) | `// MARK: - Claiming the Card's Pool Ticket` and `Reusing a Card's Prepared Disc` come after the main function; the private helpers `notifyInsertNextBlank`, `cdExtraTooBigMessage`, `discTooSmallMessage` (258-291) have no MARK. | Order is already entry-first. Add a final `// MARK: - Messages` for the last three helpers. |
| StateStore+DiscImageSet.swift | `ImageSetOutcome` (enum, line 163) is declared between two extensions, "The Report". | Put `ImageSetOutcome` first under the file comment, then the saving extension, then the report extension. |
| StateStore+DepotFeed.swift | `depotFeedCacheURL` (a static) is first, then load/refresh/apply, then item download; `DepotFeedRead` at the end is used by `applyDepotFeed`. | Fine; move `DepotFeedRead` up beside `loadDepotFeed`. Low priority. |
| AppearancePreferences.swift | Holds three subjects: `DefaultsKey` + `PreferenceStore` + `PreferenceStorage` + `Defaults` (lines 5-137) and `AppearancePreferences` (139-226). `FormatChooserStorage.swift` adds two more extensions of `PreferenceStorage` and `Defaults`. The file name says one of the three. | Create `Defaults.swift` with the first four types and the two `FormatChooserStorage` extensions' shared part; leave `AppearancePreferences.swift` with the class. Verify `ArchitectureSuites.swift:245` names this path (it exempts it from a UserDefaults check): update the path to `Defaults.swift`. |
| AppearanceOptions.swift (248) | `LabelTemplate` (192) and `AppLanguage` (203) are unrelated to appearance; the MARK is only "Appearance Options". | AccentColorPreset → AppearanceMode → IconStyle → SidebarIconSize → FolderColorMode, then move `LabelTemplate` to `Label/LabelTemplate.swift` and `AppLanguage` to `Preferences/AppLanguage.swift` (it belongs to Settings › Accessibility & Language). |
| DestinationCard.swift | `NotificationEventSetting` is the first type under "Notification Events". | `DestinationKind` → `DestinationCard` (+ CodingKeys) → `BurnPoolCard` conformance; `NotificationEventSetting` leaves. |
| ProjectFile.swift (336) | The model (UTType, records, manifest, document, bridge) is followed by a 130-line `StateStore` extension with no MARK. | See Top 10 #2. After the split, `ProjectFile.swift` has MARKs: Project Type → Source Records → Destination Records → Manifest → File Document → Dialog State. |
| RescueController.swift | `MapSaver` (line 145) is a second type in a file named for the controller. | Move to `MapSaver.swift` (rule 5). |
| TutorialController.swift (311) | Holds the notification name, zone enum, tour IDs, step model and the controller. | Split `GuidedTutorialID`, `TutorialTargetZone`, `GuidedTutorialStep` into `GuidedTutorial.swift`; keep the controller. |
| UserManual.swift | Three types (`ManualChapter`, `ManualDocument`, `ManualLibrary`) and no `View`. Fine in content; the file is named for none of them. | Rename `ManualLibrary.swift`, or split in three. Placement is the larger issue (below). |
| DepotFeed.swift (313) | A Codable model plus `DepotCatalogItem` extensions plus the downloader (`DepotDownloader`, `DepotDownloadProgress`, `DepotDownloadError`), a different subject. | `DepotFeed.swift` (model, lines 1-199), `DepotDownloader.swift` (200-313). `DepotModels.swift` has no header comment and two small types; fold `DepotCatalogItem` and `DepotFeedSubscription` into `DepotCatalog.swift`, or keep. |

## File and folder placement

Proposed subfolders (all 46 files accounted for; each stays under 11 files):

| Folder | Files | Why |
|---|---|---|
| `Store/` (5) | `StateStore.swift`, `StateStore+SubStoreForwarding.swift`, `StateStore+BackendBridges.swift`, `StateStore+DiskReads.swift`, `SidebarGroup.swift` | the root store, how it forwards, and the small helpers every extension uses |
| `Preferences/` (6) | `AppearanceOptions.swift`, `AppearancePreferences.swift`, `StateStore+Colors.swift`, `FormatChooserPreferences.swift`, `FormatChooserStorage.swift`, `RipSettings.swift` | what Settings shows and `Defaults` saves; the colour extension reads only appearance settings |
| `Deck/` (3) | `StateStore+StagingAndCatalog.swift`, `StateStore+ContentKinds.swift`, `StateStore+ImageTools.swift` | the files on the deck, the deck per kind, and tools applied to staged images |
| `Destinations/` (5) | `DestinationCard.swift`, `DestinationCard+Presets.swift`, `StateStore+DestinationQueue.swift`, `StateStore+DestinationExecution.swift`, `StateStore+SpannedDestinations.swift` | the queue column: cards, editing, running, pool |
| `Burn/` (10) | `StateStore+BurnInput.swift`, `StateStore+BurnSupport.swift`, `StateStore+PhysicalBurn.swift`, `StateStore+NetworkBurn.swift`, `StateStore+PlannedBurnDisc.swift`, `StateStore+DiscImageSet.swift`, `StateStore+SectorCopyCard.swift`, `PreparedBurnCache.swift`, `DiscImageSet.swift`, `BurnSpeed.swift` | what a card does when it runs: build the disc, burn, save image, copy sectors |
| `Depot/` (5) | `DepotCatalog.swift`, `DepotFeed.swift`, `DepotModels.swift`, `StateStore+DepotFeed.swift`, `StateStore+DepotCache.swift` | the Depot is spread over five files today; one folder makes that visible |
| `Label/` (4) | `LabelDocument.swift`, `DiscLabelGeometry.swift`, `FeatureStores.swift` (→ `LabelWorkspaceStore.swift`), `StateStore+LabelExport.swift` | everything for the label designer |
| `Project/` (4) | `ProjectFile.swift`, `ProjectFile+OpenProject.swift` (→ `StateStore+ProjectOpening.swift`), `SessionSnapshot.swift`, `CrashRecoveryController.swift` | saved files: .krut projects and the session/crash recovery |
| `Workspaces/` (2) | `AVCHDController.swift`, `RescueController.swift` | per-workspace controllers (the two that are not label or depot) |
| `Shell/ModalsAndSettings/Help/` (2) | `TutorialController.swift`, `UserManual.swift` | neither is app state; their consumers are the Help windows. Does not fit "StateAndModels". If the ModalsAndSettings audit prefers, leave them in `Workspaces/` instead |

Individual moves of members (smaller than file moves):

| What | From | To | Why |
|---|---|---|---|
| `clearStagedFiles()` | StateStore+DepotCache.swift:97 | StateStore+StagingAndCatalog.swift | not Depot |
| `refreshOpticalDrives()`, `ejectActiveOpticalDisc()` | StateStore.swift:176-177 | `StateStore+DestinationQueue` or a "Drives" section in `StateStore.swift` | under a colour MARK |
| Colour members (`multicolorPresetID`, `resolvedAccentPreset`, `effectiveColorForTask`, `activeAccent`, `activeOnAccentText`) | StateStore.swift:179-224 | StateStore+Colors.swift | one place for accent colour |
| `announceForVoiceOver`, `resolvedFolderIconColor` | StateStore+StagingAndCatalog.swift:296-304 | StateStore+Colors.swift / StateStore.swift | not staging |
| `parseSizeDisplayToBytes` | StateStore+StagingAndCatalog.swift:306 | `DepotCatalogItem` extension (DepotFeed.swift or DepotModels.swift) | parses the Depot's size text |
| `refreshMountedAudioCD` | StateStore+DestinationQueue.swift:350 | StateStore+ContentKinds.swift or new `StateStore+MountedAudioCD.swift` | state is declared in StateStore.swift:171 |
| `cancellableDetached`, `ensureScratchSpace`, `folderBytes` | BurnInput:246-275, BurnSupport:204 | StateStore+DiskReads.swift | the three helpers `ensureScratchSpaceOffMain` already wraps |
| `NotificationEventSetting` | DestinationCard.swift:6-18 | `NotificationEventSetting.swift` (Preferences/) | Settings model, not a card |
| `defaultNotificationMatrix`, `defaultDestinationQueue` | `Shell/Services/StorageAndReset.swift:208,224` (a StateStore extension in another folder) | next to `NotificationEventSetting` and `DestinationCard+Presets` | both are StateStore members read at `StateStore.swift:118,157` but live outside this folder; outside this area, so flagged for the Services audit |
| `LabelTemplate`, `AppLanguage` | AppearanceOptions.swift:192,203 | `Label/LabelTemplate.swift`, `Preferences/AppLanguage.swift` | unrelated to appearance |
| `DefaultsKey`, `PreferenceStore`, `PreferenceStorage`, `Defaults` | AppearancePreferences.swift:5-137 | `Preferences/Defaults.swift` | the type that holds user defaults is not "appearance" |
| `MapSaver` | RescueController.swift:145 | `MapSaver.swift` | rule 5 |
| `PlannedBurnDisc` struct | StateStore+PlannedBurnDisc.swift:9 | stays: file is named for it. Rule 5 prefers `PlannedBurnDisc.swift` + `StateStore+…` (two files) | optional |
| `StagedURLScan`, `ImageSetOutcome`, `DepotFeedRead`, `BurnInputError`, `BluRayRootError` | at the ends of their StateStore extensions | leave: each is small and used only there | — |

Concepts split across several extensions (for the report's "flag" request):

- **Colours:** `StateStore.swift` (175-228) and `StateStore+Colors.swift` (+ `AppearancePreferences.effectiveColorScheme` and `StateStore.resolvedColorScheme`). Merge as in Top 10 #3 and #4.
- **Depot:** `DepotCatalog` (state), `DepotModels`, `DepotFeed`, `StateStore+DepotFeed` (load, download), `StateStore+DepotCache` (Internet Archive download and search; and the stray `clearStagedFiles`). "DepotCache" doesn't describe the content: it holds Internet Archive search and download, which is an alternate source of items. Rename `StateStore+InternetArchive.swift`. Note `ArchitectureSuites.swift:267` checks this file by path, so update that string.
- **Disc name and per-disc labels:** `StateStore.discVolumeTitle`, `StateStore+SpannedDestinations` (labels), `DiscImageSet.dataVolumeLabels`, `StateStore+StagingAndCatalog.dataDiscVolumeBinding`, `StateStore+PlannedBurnDisc`. The functions are in different extensions; one "Disc Names" section is better kept in `+SpannedDestinations`.
- **Pool tickets:** `StateStore+SpannedDestinations` (pool), `StateStore+PhysicalBurn` (claiming a ticket), `StateStore+DestinationExecution` (Auto-Load). Acceptable: the first owns the state; the others use it.
- **Project save/open:** `ProjectFile.swift` (build + save) and `ProjectFile+OpenProject.swift`; `SessionSnapshot` and `CrashRecoveryController` hold the session. Unavoidable, but name them together (folder `Project/`).
- **Off-main file helpers and scratch space:** `DiskReads`, `BurnInput`, `BurnSupport` (see File order).
- **Burn report building:** `refusalReport` (BurnSupport), `networkReport` (NetworkBurn, private), `imageSetReport` and `imageSaveReport` (DiscImageSet). Four builders of `BurnSessionReport`, each a different shape. Optional: gather them into `StateStore+BurnReports.swift`.

Extension names that don't say what the file holds:

| File | Holds | Proposed |
|---|---|---|
| `ProjectFile+OpenProject.swift` | `StateStore` extension (open a .krut) | `StateStore+ProjectOpening.swift` |
| `StateStore+DepotCache.swift` | Internet Archive search and download, `clearStagedFiles` | `StateStore+InternetArchive.swift` (+ move `clearStagedFiles`) |
| `StateStore+StagingAndCatalog.swift` | staging, chooser toggles, data-disc spanning | `StateStore+Staging.swift` (+ `+DataDiscSpanning`); "Catalog" is a stale half (the format catalogue is two toggles) |
| `StateStore+DestinationQueue.swift` | queue plus card text plus mounted CD | keep name; remove the stray; see order |
| `StateStore+SpannedDestinations.swift` | spanned labels, burn pool, repack | `+SpannedDiscs` plus `+BurnPool` |
| `StateStore+BackendBridges.swift` | four forwards to Audio/Image/Video modules | `+ModuleCalls` or leave; "Bridge" is reserved for platform wrappers (rule 4: `Bridge` wraps a platform API) |
| `StateStore+BurnSupport.swift` | what a burn will produce, audio and Blu-ray prep | `StateStore+BurnPlan.swift`: "Support" says nothing; it also collides with the type `BurnSupport` |
| `StateStore+SectorCopyCard.swift` | the Disc Image File card in Copy | fine |
| `StateStore+ImageTools.swift` | convert a staged .bin/.iso, mount in Finder | fine |
| `StateStore+LabelExport.swift` | planet photo decoding, export of PNG/PDF, alignment test | `+LabelExport` ok; the planet decode (lines 22-74, 4 statics) → `+LabelPlanet` or `LabelDocument` |
| `StateStore+ContentKinds.swift`, `+DiskReads`, `+Colors`, `+NetworkBurn`, `+PhysicalBurn`, `+PlannedBurnDisc`, `+DiscImageSet`, `+SubStoreForwarding`, `+DestinationExecution`, `+BurnInput`, `+DepotFeed` | match their content | keep |

## Stale doc comments

| File:line | Says | Actually |
|---|---|---|
| StateStore+BurnInput.swift:16, 94 (after #92) | "which the drive bank burns as an image / as it is" | `DriveController` burns it |
| StateStore+BurnSupport.swift:45, 123 | "refused by the drive bank", "What the drive bank burns" | `DriveController` / `BurnCoordinator` |
| StateStore+PhysicalBurn.swift:11, 49, 81, 153, 212, 239 (after #92); 109 `bank: driveController` | "goes to the drive bank", "the bank shows it as busy", "the bank's report" | `DriveController`; the label `bank:` is a live API name (7 sites) |
| StateStore+ImageTools.swift:8, 13, 55 | "holds the drive bank", "hold the bank" | the drive controller (`runStoppableBankWork`) |
| StateStore+SectorCopyCard.swift:11 | "The bank shows it as busy" | the drive controller |
| StateStore+DestinationExecution.swift:22-23, 184, 219 | "free bank", "took the bank", "the bank. Nil when Abort…", "The bank shows it as busy" | `DriveController`; some of these mean a free drive |
| StateStore.swift:15 | "sub-stores held as `let` properties (`appearance`, `label`, `depot`, `rip`, `rescue`, `avchd`)" | there are also `labelWorkspaceSubStore`, `preparedBurnCache` and `formatChooser` (3 more `let` holders); the list is incomplete |
| StateStore.swift:175 | `// MARK: - Colour Scheme and Accent` | the first two members are drive refresh/eject |
| StateStore+StagingAndCatalog.swift:313-314 | "Converting and mounting staged images live in StateStore+ImageTools.swift. Depot downloads and staging live in StateStore+DepotFeed.swift." | correct paths, but "Depot downloads and staging" is the Depot feed; it reads as if this file stages them; the comment is a navigation stub inside a `}`: remove after the folder split |
| StateStore+StagingAndCatalog.swift:321 | `// MARK: - Staged files -> hybrid disc image` | the block is data-disc spanning/medium/volume bindings; it builds no image |
| StateStore+DestinationQueue.swift:7 | "Destination Queue Management & Execution Helpers on StateStore" | execution is in `+DestinationExecution`; this file has no execution |
| StateStore+SpannedDestinations.swift:12-14 | "Computes the active spanning disc count & resolved per-disc volume labels" | returns only the labels array; the count is `labels.count` |
| StateStore+DepotCache.swift:4 | `// MARK: - StateStore — DepotCache` | there is no cache here: Internet Archive search + one download; the cache file lives in `DepotDownloader` |
| DepotCatalog.swift:3 | "Feature model owning the Disc Image Depot" | fine; but its member names repeat "depot" (`depotItems`, `depotChannels`, `depotFeedStatus` on type `DepotCatalog`): `store.depotItems` reads fine through forwarding, so keep (a rename would touch about 40 views); only note |
| AppearanceOptions.swift:104 | "The Format Chooser's row size (Settings › General › Sidebar icon size)" | type is `TrackIconSizeMode` |
| StateStore+LabelExport.swift:7 | "StateStore Label Export" | also contains planet photo decoding |
| ProjectFile.swift:10 | `// MARK: - .krut Project Files` | the file's second half is `StateStore` save/open dialog logic with no MARK |

## Estimate

A full pass touches about 40 of the 46 files directly, plus the call sites:

- **Folder split:** 46 `git mv` operations, no content change; 4 string paths in krouton-verify (`VerifyHarness+SavedDestinationChecks.swift:11` for `DestinationCard.swift`; `VerifyHarness+ArchitectureSuites.swift:245` for `AppearancePreferences.swift`; `:267` for `StateStore+DepotCache.swift`; `VerifyHarness+LabelAndPersistenceSuites.swift:167` for `StateStore+SubStoreForwarding.swift`) and `Scripts/local-review-cases.json` (paths of 5 files). Do the split and the path edits in one PR, before the renames, so later PRs diff cleanly. SwiftPM needs no change.
- **Extension moves and file splits:** about 12 files (StateStore.swift, +Colors, +DepotCache, +StagingAndCatalog, +DestinationQueue, +SpannedDestinations, +BurnInput, +BurnSupport, +DiskReads, ProjectFile, AppearancePreferences, AppearanceOptions, FeatureStores, DepotFeed, RescueController, TutorialController).
- **Member renames:** 3 files (BackendBridges, Colors, DestinationQueue) with at most 70 sites each; the big ones are `labelWorkspaceSubStore` (68, KroutonApp only), `enableSecondaryAccentUITints` (61, includes Tests and KroutonVerify), `uiSecondaryAccent` (73), `resolvedColorScheme` (16). Saved names (`Defaults` keys, Codable properties of `ProjectManifest`, `SavedDestinationRecord`, `StagedFileFlags`, `PersistedSessionSnapshot`) must not change.
- **Conflicts with other areas:**
  - `Shell/Services/StorageAndReset.swift` holds `defaultNotificationMatrix` and `defaultDestinationQueue` as `StateStore` extensions.
  - `DriveController` files (`beginBankWork`, `endBankWork`, `runStoppableBankWork`, `bank:` label) belong to the DriveController audit: rename together with the 25 comments.
  - `Views` in `Shell/NavigationAndRack` and `Shell/ModalsAndSettings` use `resolvedColorScheme`, `uiSecondaryAccent`, `activeSpannedDiscLabels` and `labelWorkspaceSubStore` (the 68 sites).
  - `FormatID.mdiscVault` (OpticalCore) and `KroutonDomainIdentity.sessionVaultDirectory()` still use the banned "Vault" word (rule 4 suffix list). They are used by `StateStore+BurnInput.swift:37` and `CrashRecoveryController.swift:21,60`; flagged for the OpticalCore pass.
  - PR #92 touches `+BurnInput`, `+PhysicalBurn`: apply the file moves and doc fixes there after #92 merges.
