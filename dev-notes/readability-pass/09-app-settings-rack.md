# KroutonApp Shell: ModalsAndSettings and NavigationAndRack

Audited at main (a557222). 32 files, about 6,100 lines. Counts come from `grep -rnw` over `Sources Tests XcodeHost`.

## Summary
- Individual files read well. Comments say why, and views are mostly short. The problems are file names, folder names and a few repeated blocks.
- Both folder names are inaccurate. `ModalsAndSettings` holds 13 Settings files plus a banner, a tutorial overlay, two windows, a sheet, a popover and the Phase Scope. `NavigationAndRack` holds one navigation column, the whole destination queue, the Burn workspace and its capacity bar, and a sheet. Nothing in the code or the manual calls the queue a "rack": the UI says DESTINATIONS or QUEUE and the manual says "Destination queue". Section 1 proposes `Settings`, `DestinationQueue`, `PhaseScope`, `Help`, and moving four files into `Workspace`.
- The destination card repeats the same 14-line "which drive is mine" block four times, and two copies of the Phase Scope toggle button exist.
- Several files hold subjects other than their name: an ISO 9660 name helper in `PhaseScopeMiniViews.swift`, a drive-telemetry extension in the same file, `DestinationCardView` extensions inside `DestinationRackColumnView+WaitingPool.swift`, and the `SettingsCategory` enum in `SettingsWindow.swift`.
- Three settings view files are named `SettingsWindow+X.swift` but extend `SettingsWindowView`, which breaks the `Foo+Role.swift` rule. `AuxPanes` and `HardwareAndMediaPanes` do not describe their panes.
- Three doc comments are stale (drive bank, `KroutonSettingsWindow`, `KroutonUserManual`).

## 1. Do the folder names describe the contents? No. Proposal.

Current `ModalsAndSettings` (20 files):

| Kind | Files |
|---|---|
| Settings (14) | `SettingsWindow`, the 7 `SettingsWindow+*` files, `SettingsLayouts`, `SettingsControls`, `CloudSettingsRowView`, `NotificationSoundControlView`, `StorageAndResetPaneView` |
| Secondary windows | `UserManualWindowView`, `FloatingPhaseScopeView` |
| A sheet and a popover | `MasteringReportSheet`, `DiscMediaPopover` (plus `DiscArtworkView`, used by the popover and the scope) |
| Not modal | `CrashRecoveryBannerView` (a banner over the main window), `TutorialOverlayView` (an overlay), `PhaseScopeMiniViews` (an inline widget on a queue card) |

Current `NavigationAndRack` (12 files):

| Part of the window | Files |
|---|---|
| Left column | `FormatChooserColumnView` |
| Centre | `BurnWorkspaceView`, `CapacityBarView` |
| Right column (the queue) | `DestinationRackColumnView` and its `+WaitingPool`, `DestinationCardView` and its 2 extensions, `DestinationFolderRowView`, `DiscImageSetSummaryView`, `RipCodecPickerView` |
| A sheet | `BurnSetSheetView` |

Proposed layout. The new folder names follow existing wording (Settings window, Destination queue, Phase Scope, manual and guided tour):

| New folder | Files | Notes |
|---|---|---|
| `Shell/Settings/` | `SettingsWindowView.swift`, `SettingsPane.swift`, `SettingsWindowView+*` (panes), `SettingsLayouts`, `SettingsControls`, `CloudSettingsRowView`, `NotificationSoundControlView`, `StorageAndResetPaneView`, `PairingCodeSheet` | 16 files after the splits below. If that feels long, put the pane extensions in `Settings/Panes/`. |
| `Shell/DestinationQueue/` (was NavigationAndRack) | `DestinationQueueColumnView` (+`BurnPool`), `DestinationCardView` (+`Sections`, `+PhysicalBurner`, `+PoolTicket`), `DestinationFolderRowView`, `DiscImageTargetRowView`, `DiscImageSetSummaryView`, `ServerDriveSectionView`, `QueueJobProgressView`, `DiscMediaPopover`, `DiscArtworkView`, `BurnSetSheetView` | 12 files. `DiscMediaPopover` is opened only from `DestinationCardView+PhysicalBurner`. |
| `Shell/PhaseScope/` | `ScopeTraces.swift`, `MiniPhaseScopeView.swift`, `FloatingPhaseScopeView.swift`, `FloatingPhaseScopeView+Readouts.swift` | One feature, used from the card, the window and the command menu. |
| `Shell/Help/` | `UserManualWindowView`, `TutorialOverlayView` | Both are driven by the manual and `TutorialController`. |
| `Shell/Workspace/` (existing, 4 files) | add `BurnWorkspaceView`, `CapacityBarView`, `FormatChooserColumnView`, `MasteringReportSheet`, `CrashRecoveryBannerView` | `MainWorkspaceView` is the only user of each, and the folder already holds `HybridLBALayoutSheet` and `MasteringTelemetryPopovers`. Would be 9 files. |
| `RipCodecPickerView` | to `Features/Rip/` | Used by `CopyAndRipWorkspaces+AudioUX` and by the audio rip card. Not a queue-only control. |

Alternative if `Workspace` should stay small: `Shell/Columns/` for `FormatChooserColumnView`, `BurnWorkspaceView` and `CapacityBarView`.

Path strings to update with any folder rename:
- `CLAUDE.md:70` says "`Shell/NavigationAndRack/`".
- `VerifyHarness+ArchitectureSuites.swift:246` (the typed-preferences exemption) and `:355` (Suite 3, context-menu clusters). Only `FormatChooserColumnView` and `DestinationCardView` currently count from this folder. Suite 3 needs at least 6 clusters in total, and `Features/` alone has 12. If `FormatChooserColumnView` moves to `Workspace`, add `Shell/Workspace/` to the prefix test.
- `Scripts/renames.tsv` and `dev-notes/naming-and-structure.md` mention the old paths only as history. Leave them.

## Top 10 (most help to a reader first)
1. Rename the folders as in section 1. Today "Rack" and "Modals" mislead; a reader looking for the queue or for Settings goes to the wrong place.
2. Extract the drive-resolution block into one helper. It is copied at `DestinationCardView.swift:27-47`, `DestinationCardView+Sections.swift:8-31`, `DestinationCardView+PhysicalBurner.swift:16-31` and `:161-176`. Four identical "other cards' drives, my drive, `activeCardDriveID`" blocks. Add one computed `cardDrive` / `telemetryDriveID` on the card, which also shortens each body by about 15 lines. The literal `"network-spool-drive"` appears 4 times in the area and 4 more in `StateStore+NetworkBurn` (2), `KroutonApp.swift:56` and `WorkspaceCommands+EditAndView.swift:191`. Give it one constant.
3. Fix the file/type mismatches in the queue folder:
   - `DestinationRackColumnView+WaitingPool.swift` starts with `extension DestinationCardView` (the ticket banner) and only then extends the column. Split into `DestinationCardView+PoolTicket.swift` and `DestinationQueueColumnView+BurnPool.swift`.
   - `DestinationCardView.swift` also holds `DiscImagePlaceholderDocument` and `DiscImageTargetRowView` (both go to `DiscImageTargetRowView.swift`), and an extension with `speedPickerMenu`, `simCheckboxToggle`, `verifyCheckboxToggle` and `copiesStepperView` at the end. Only `+PhysicalBurner` uses those four, so move them there.
   - `DestinationRackColumnView.swift` holds three more types: `KroutonQueueJobProgressView` (still `Krouton`-prefixed, 1 use), `ServerDriveSectionView` (130 lines) and `PoolDispatchMode.title`/`helpText`. Give the first two their own files.
4. `PhaseScopeMiniViews.swift` holds five subjects:
   - the trace maths (`ScopeTraceBundle`, `buildSmoothScopeTraces`)
   - `MiniPhaseScopeView`
   - `StagedFileEntry.iso9660Level1Name` (line 333; used only by `DataAndArchivalWorkspaces.swift:162`, so move it to `Features/Data` or beside `StagedFileEntry`)
   - `FloatingPhaseScopeView.floatingTelemetryChannelGrid` (line 341)
   - `DrivePhaseScopeTelemetry.targetSpeedLabel` (line 382)

   The file name says "MiniViews" but it holds one mini view. Split as in section 1. The section header at line 331 names two unrelated things.
5. Name the settings files for their type and panes. `SettingsWindow+*.swift` extend `SettingsWindowView`, so they should be `SettingsWindowView+*.swift`. `+AuxPanes` holds Labels & Printers, Notifications and Accessibility & Language. `+HardwareAndMediaPanes` holds Disc Image Depot, Audio & Video and Ripping, none of which is hardware. Use one file per `SettingsPane` case, or at least `+LabelsNotificationsAccessibilityPanes` and `+MediaPanes`. Move the "Shared Controls" (`settingsCard`, `pillToggleButton`, `iconCircleToggle`, `AuxPanes:213-277`) to `SettingsWindowView+Controls.swift`. Every pane uses them, not just the aux panes.
6. Move `SettingsCategory` out of `SettingsWindow.swift` into `SettingsPane.swift`, rename it, and put the type first in a file named for it. The code already says "pane" in `selectedSettingsPane`, `paneView(for:)` and the file names, and "category" and `cat` elsewhere in the same file. `static let minimumSize` also sits after the stored properties here.
7. Rename `pillToggleButton` to `pillButton`. Most of its 27 uses are plain actions (Rescan, Cancel, Pair…, Base-10 choice), not toggles.
8. Remove the settings-view statics that the queue and other code call. `SettingsWindowView.describe(drive)` is called from `ServerDriveSectionView` (`DestinationRackColumnView.swift:251`). Three overloads named `describe` hide whether they format a server, a job or a drive. Move them to `extension SpoolPairedServer/SpoolJobInfo/SpoolDriveInfo` in one `SpoolDisplay.swift` with noun names (`detailLine`, `statusLine`, `summary`), plus `SpoolJobState.symbolName` (BurnServersCard:150) and a `hostAndPort(from:)` free function.
9. `FormatChooserColumnView.swift:187-285`: the row tap and the "Open … Workspace" context-menu item both select a task, but the tap also does `rejectedDropNotice = nil` and `purgeIncompatibleStagedFilesForCurrentTask()` and the menu item does not. Either a bug or an undocumented difference. Extract `select(taskID:in:)` so the two cannot drift. Also an empty `if` branch at `DestinationCardView.swift:110-112` (`if item.kind == .physicalBurner || … { } else if …`) reads like a deleted body.
10. Fix the three stale doc comments (see "Stale doc comments") and `BurnSetSheetView.swift:10`: it uses the raw string `"krouton.pref.burnSetMedium"` although `DefaultsKey.burnSetMedium` exists with the same value (`AppearancePreferences.swift:23`). That one file is also exempted in the typed-preferences suite (`VerifyHarness+ArchitectureSuites.swift:246`). Using `DefaultsKey.burnSetMedium.rawValue` lets the exemption go.

## Member renames

| File | Current | Proposed | Why | Call sites (count; other modules) | Saved/Codable? |
|---|---|---|---|---|---|
| `SettingsWindow.swift:12` | `SettingsCategory` | `SettingsPane` | "pane" is the word used by the property, the switch and the manual; "category" collides with `SidebarGroup`/`selectedCategory` | 8; `StateStore.swift:44`, `WindowRouter.swift:47` | Type name no; raw values saved as last pane, keep cases |
| `SettingsWindow.swift` | `matchingCategories`, `cat` | `matchingPanes`, `pane` | same | 9, all in `SettingsWindow.swift` | no |
| `SettingsWindow+AuxPanes.swift:233,239` | `pillToggleButton(title:/verbatim:)` | `pillButton(title:/verbatim:)` | Mostly actions, not toggles | 27; 0 | no |
| `SettingsWindow+BurnServersCard.swift:164,176,211` | `static describe(_ server/_ job/_ drive)` | `SpoolPairedServer.detailLine(welcome:)`, `SpoolJobInfo.statusLine`, `SpoolDriveInfo.summary` | Same verb for three nouns; lives on a view but used by the queue | 3 here + 1 in `DestinationRackColumnView.swift:251` | no |
| `…BurnServersCard.swift:150` | `static symbol(for:)` | `SpoolJobState.symbolName` | Pure mapping on the state | 2; 0 | no |
| `…BurnServersCard.swift:225` | `splitHostPort` | `hostAndPort(from:)` | Noun result, API guidelines | 2; 0 | no |
| `…GeneralPane.swift:200` | `TrackIconSizeMode` (declared `AppearanceOptions.swift:106`) | `SidebarIconSize` | Sets the sidebar's icon size (`sidebarIconSize`); has nothing to do with tracks. `naming-and-structure.md` line 619 already names it `SidebarIconSize`. | 4; all in KroutonApp | raw values saved; type name safe |
| `SettingsWindow.swift:97-99,…` | `spoolExportDocument`, `spoolExportDefaultFilename`, `isShowingSpoolFileExporter`, `burnServerAddressDraft`, `burnServersCard`, `PairingCodeSheet` | one word for the Krouton Server: `serverLog…`, `serverAddressDraft`, `serversCard` | The UI says "Krouton Server"; this code says spool, burn server and server in one file (`"Krouton Burn Server Log.txt"`). The `Spool*` types in NetworkSpool stay. | about 12; 0 | no |
| `StorageAndResetPaneView.swift:173` | `Action.touchesFiles` | `interruptsRunningWork` | Name says files, the doc and the use (`StorageAndReset.isBusy`) say running work | 2; 0 | no |
| `FormatChooserColumnView.swift:15` | `isLeftSidebarUltraSkinny` | `isSidebarNarrow` | It is `windowLayout.sidebar == .narrow`: three different words (Skinny, Compact, narrow) for one state | 5; `WindowLayout.swift:46` (comment), `VerifyHarness+WindowLayoutSuite.swift:115` (string-matched) | no |
| `DestinationRackColumnView.swift:13`, `DestinationCardView.swift:19` | `isRightQueueCompact` | `isQueueNarrow` | same, and "Right" is position, not meaning | 14; same two files as above | no |
| `DestinationRackColumnView.swift` and `DestinationRackColumnView+WaitingPool.swift` | `DestinationRackColumnView` | `DestinationQueueColumnView` | Folder rename; the manual and the header say queue | 3 (`MainWorkspaceView+DropAndSheets.swift:115` outside this folder) | no |
| `DestinationRackColumnView.swift:163` | `KroutonQueueJobProgressView` | `QueueJobProgressView` | Rule 3 prefix (not in tsv: the tier-4 pass missed it) | 2; 0 | no |
| `DestinationRackColumnView+WaitingPool.swift` | `activePoolTicketSlotBanner`, `waitingBurnPoolDividerAndZone`, `shouldShowBurnPoolZone` | `poolTicketBanner`, `waitingPoolSection`, `showsWaitingPool` | Four words that say where, not what; Bool without assertion form | 2 each; 0 | no |
| `DestinationCardView+Sections.swift:9` | `destinationCardTopHeaderBar` | `headerRow` | "Bar" is a view-suffix and the card is not a bar | 2; 0 | no |
| `DestinationCardView+PhysicalBurner.swift:13,158` | `physicalBurnerDriveAndSpeedSection`, `physicalBurnerBatchAndOptionsSection` | `driveAndSpeedRow`, `copiesAndAutoLoadRow` | "Batch" is Auto-Load and copies in the UI | 2 each; 0 | no |
| `DestinationCardView.swift:263-305` | `speedPickerMenu`, `simCheckboxToggle`, `verifyCheckboxToggle`, `copiesStepperView` | `speedMenu`, `simulateToggle`, `verifyToggle`, `copiesStepper` | The control kind is repeated in the suffix, `sim` is an abbreviation; `showsSimulate` already says Simulate | 3 each; 0 | no |
| `DestinationCardView.swift:225` | `DiscImageTargetRowView.onSaveAsURLSelected` | remove | Never passed by any caller | 1; 0 | no |
| `BurnWorkspaceView.swift:249` | `currentPreFlightSanityWarning(for:)` | `preBurnWarning(for:)` | "current" and "Sanity" hide the action; the UI calls these notices | 2; 0 | no |
| `BurnWorkspaceView.swift:107,153,221,232` | `formatTitleBlock`, `headerControls`, `addButtonTitle`, `addButtonSymbol` | `formatTitle`, `headerControls` (keep), `addButtonTitle`/`addButtonSymbol` (keep) | Only `formatTitleBlock` is vague, so the rename is optional | 3 | no |
| `BurnWorkspaceView.swift:15-16` | `onPromptToAddFiles`, `onHandleFinderDrop` | `onChooseFiles`, `onDropProviders` | "Handle" hides the action, "Prompt" hides that a file panel opens | 29 across Shell and Features, mostly pass-through parameters | no |
| `CapacityBarView.swift:13` | tuple `capacityTelemetry` | a small named struct `CapacityReadout` | Five unlabeled-in-use fields read through `.headerLabel`; also named "telemetry" though it is not drive telemetry | 1; 0 | no |
| `FloatingPhaseScopeView.swift:138` | `formatMMSS` | `clockText(seconds:)` (or share one `timecode(seconds:)`) | The guide's own example of a `format…` name | 2; 0 | no |
| `PhaseScopeMiniViews.swift:19` | free function `buildSmoothScopeTraces` | `ScopeTraceBundle(telemetry:size:maxScaleX:maxScaleRPM:)` | `build…` function returning the type next to it; an `init` reads as one thing | 3; 0 | no |
| `PhaseScopeMiniViews.swift:333` | `floatingTelemetryChannelGrid` | `channelGrid` in `FloatingPhaseScopeView+Readouts.swift` | Already inside the type | 2; 0 | no |
| `DiscArtworkView.swift:4-7` | `isErasable`, `isBlank` | `isMediaErasable`, `isMediaBlank` | The same two facts are called that on `OpticalDriveInfo` | 3; 0 | no |
| `DiscMediaPopover.swift:70` | `specTile` (internal) | `private` | Only the popover uses it | 1; 0 | no |
| `TutorialController.swift:16-21` (outside area, used by `TutorialOverlayView`) | `.leftFormatSidebar`, `.centerMasteringDeck`, `.rightBurnerPool`, `.centerCapacityBar` | `.formatChooser`, `.burnWorkspace`, `.destinationQueue`, `.capacityBar` | Four names for the three columns that differ from the type names; "BurnerPool" is the queue | about 18 (all KroutonApp) | enum has `String` raw value, not read from storage (check before applying) |
| `DestinationCard.hardwareOrPath` (outside area) | `hardwareOrPath` | `target` (keep the `CodingKeys` string) | Holds a drive name, a server id, or a path depending on `kind` (doc at `DestinationCard.swift:76`) | 50 (14 in this area) | Codable key `hardwareOrPath` is saved: keep it in `CodingKeys` |
| `BurnSetSheetView.swift:10` | raw `"krouton.pref.burnSetMedium"` | `DefaultsKey.burnSetMedium.rawValue` | Same value; removes a suite exemption | 1; `VerifyHarness+ArchitectureSuites.swift:246` | key unchanged |

## File order

| File | Problem | Proposed section order |
|---|---|---|
| `SettingsWindow.swift` | The enum (≈80 lines of `title`, `sfSymbol`, `searchKeywords`) comes first, then the view; `static let minimumSize` sits after the stored properties and `init`; `detailContentView` (≈55 lines, partly the search result list) hides inside `body`'s neighbors | Move enum to `SettingsPane.swift`. In the view: `minimumSize` → stored properties → init → search computed properties (`trimmedSearchQuery`, `isSearchingSettings`, `matchingPanes`) → `body` → sidebar list → `detailContentView` → `paneView(for:)`. MARK names: `Search`, `Sidebar`, `Detail` |
| `SettingsWindow+AuxPanes.swift` | Three unrelated panes plus shared controls plus `NotificationEventSetting.title/subtitle` | One file per pane. Controls to `+Controls`. `NotificationEventSetting.title/subtitle` to `NotificationEventSetting+Titles.swift` or the notifications pane file. |
| `SettingsWindow+BurnServersCard.swift` | View, then static formatters, then another section view, then `PairingCodeSheet` | `burnServersCard` → Paired → Nearby → Jobs → (formatters moved out) ; `PairingCodeSheet` to its own file |
| `SettingsWindow+FormatChooserPane.swift` | Fine, except `WorkflowFilterGroup.title` and `formatStatusTitle` are tacked on after the pane | Keep; they name the pane's own labels. Rename MARKs to `Pane`, `Filter Names`, `Status Names`. |
| `SettingsWindow+GeneralPane.swift`, `+BurnersNetworkPane.swift` | `generalPaneBottomSection` and `burnersNetworkBottomSection` are named by position; they exist to keep a body short. | Split by subject: General → appearance / interface / startup / temporary files; Burners → Auto-Load. Name each by what it holds. |
| `StorageAndResetPaneView.swift` | `Action` enum after `@State` properties; `touchesFiles` in a separate extension at the bottom | Nested enum first (with `touchesFiles` inside) → properties → `body` → Rows → Running |
| `DestinationCardView.swift` | Card, two unrelated disc-image types, then an extension of the card with four controls | Card only. See Top 10 item 3. |
| `DestinationRackColumnView.swift` | Column view, a progress view, a 130-line server section, an enum extension | Column view only; others to their own files |
| `DestinationRackColumnView+WaitingPool.swift` | Starts with the card's extension, then the column's | Split as above |
| `PhaseScopeMiniViews.swift` | See Top 10 item 4 | `ScopeTraces` → `MiniPhaseScopeView` (properties → body → helpers) |
| `BurnWorkspaceView.swift` | MARKs: `Format Header`, then `Subviews` (holds `addButtonTitle`/`Symbol`, which are strings), then `Game Console Deck and Pre-Burn Checks` (holds only the warning function) | `Format Header` (title, controls, button title/symbol) → `Pre-Burn Warning` |
| `BurnSetSheetView.swift` | No MARK before `body`; `Sections` MARK then `Row appearance`, which holds `symbol(for:)`, `color(for:)`, `detail(for:)` that read the disc row | Rename `Row appearance` to `Disc Rows`; move after `discRow` |
| `FormatChooserColumnView.swift:187` | Doc comment of `taskRowButton` is detached from the function by a blank line | Attach |
| `CapacityBarView.swift`, `TutorialOverlayView.swift`, `DestinationRackColumnView.swift`, `DiscMediaPopover.swift`, `SettingsControls.swift` | Over 60 lines, no one-paragraph file comment | Add one line each |

## File and folder placement

| What | From | To | Why |
|---|---|---|---|
| `SettingsCategory` | `SettingsWindow.swift` | `SettingsPane.swift` | Rule 5: file named for type |
| `PairingCodeSheet` | `SettingsWindow+BurnServersCard.swift` | `PairingCodeSheet.swift` | Separate type; only one user, but it is a sheet |
| `HarmonyToggle`, `PlainTextFileDocument` | `SettingsControls.swift` | `HarmonyToggle.swift`; `PlainTextFileDocument.swift` | Two unrelated types in one file. The first is a UI control used by one settings pane; the second is a log export document used by the servers card. Also the MARK says "Second Accent Switch" while the type is a Toggle. |
| `StagedFileEntry.iso9660Level1Name` | `PhaseScopeMiniViews.swift:333` | next to `StagedFileEntry` or `Features/Data` | Used only by the Data workspace |
| `DrivePhaseScopeTelemetry.targetSpeedLabel` | `PhaseScopeMiniViews.swift:382` | `PhaseScope/` folder | Used by both scope views |
| `DestinationCardView` pool ticket banner | `…RackColumnView+WaitingPool.swift` | `DestinationCardView+PoolTicket.swift` | File name says column |
| `DiscImagePlaceholderDocument`, `DiscImageTargetRowView` | `DestinationCardView.swift` | `DiscImageTargetRowView.swift` | One subject per file |
| `NotificationEventSetting.title/subtitle` | `SettingsWindow+AuxPanes.swift:280` | with the notifications pane | Shown only there |
| `BurnSetSheetView` | `NavigationAndRack` | `DestinationQueue` (opened from the column) | A sheet, opened by the queue |
| `CrashRecoveryBannerView` | `ModalsAndSettings` | `Workspace` | Banner of the main window, not a modal |
| `UserManual.swift` (outside; holds `ManualChapter`, `ManualDocument`, `ManualLibrary`) | `StateAndModels` | rename `ManualLibrary.swift` or split | No type named `UserManual` |

## Stale doc comments

| File:line | Says | Actually |
|---|---|---|
| `SettingsWindow.swift:91` | "Each pane is in its own `KroutonSettingsWindow+*.swift` extension." | Files are `SettingsWindow+*.swift`; three panes share a file; General and Burners panes have two parts each |
| `FloatingPhaseScopeView.swift:9` | "drawn from the drive bank's telemetry" | The drive bank is `DriveController` (renamed); same wording in `BurnSetController.swift:216,225` and `StateStore+BurnInput.swift:16,94` (outside area) |
| `UserManualWindowView.swift:6` | "see `KroutonUserManual`" | No such type; the chapters are `ManualChapter` / `ManualLibrary` in `StateAndModels/UserManual.swift` |
| `CapacityBarView.swift:14,31,45` | "Burn Station", "Selected Hero ISO Size" | Old themed names; the code is the Burn workspace and the Depot item (`selectedDepotHeroItemID`, 10 uses, could be `selectedDepotItemID`) |
| `BurnWorkspaceView.swift:246` | MARK "Game Console Deck and Pre-Burn Checks" | Contains only the warning function |
| `DestinationRackColumnView.swift:8` | MARK "Destination Queue Column"; `StateStore+SpannedDestinations.swift:41` says "Right Destination Rack Column" | The name should follow the folder decision |
| `DestinationCardView.swift:209` | MARK "Disc Image Card's Path Row" above a `FileDocument` and the row | Only the second type |

## Other readability notes
- `MiniPhaseScopeView` reads colors from `StateStore.shared?` six times (`PhaseScopeMiniViews.swift:113-141`) although its caller has the store. `FloatingPhaseScopeView` takes the store as a parameter, so the two scopes read the same data in two ways. `rpmColor`'s P3 orange constants are duplicated in both views (`FloatingPhaseScopeView.swift:26`, `PhaseScopeMiniViews.swift:140`).
- The Phase Scope toggle button is written twice: `DestinationCardView+Sections.swift:67-100` and `ServerDriveSectionView.scopeButton` (`DestinationRackColumnView.swift:~295`). They differ by one line (`runPhaseScopeTestSweep`), which is probably unintended.
- `store.discFormats.first(where: { $0.id == store.selectedTaskID }) ?? store.discFormats[0]` (`BurnWorkspaceView.swift:18`) and the variant at `DestinationRackColumnView.swift:21` duplicate `store.activeFormatSpec()`, which `CapacityBarView.swift:57` already uses.
- `selectedTaskID`/`taskRowButton` (82 and 13 uses) say "task" for what the UI and the type call a format. Out of scope for this pass; noted for the StateAndModels audit.

## Estimate
- Folder moves and file splits: about 32 files touched (every file moves or is edited), 8 new files (`SettingsPane`, `PairingCodeSheet`, `HarmonyToggle`, `PlainTextFileDocument`, `DiscImageTargetRowView`, `ServerDriveSectionView`, `QueueJobProgressView`, `ScopeTraces`) plus the pane files if split one per pane.
- Member renames: about 45 call sites inside the area and about 15 outside (`StateStore.swift`, `WindowRouter.swift`, `MainWorkspaceView+DropAndSheets.swift`, `TutorialController.swift`, `AppearanceOptions.swift`, `AppearancePreferences.swift`, `MenuBarStatusView.swift`, `WindowLayout.swift` comment, one verify suite).
- Conflicts: the `StateAndModels` audit (`TutorialTargetZone`, `TrackIconSizeMode`, `hardwareOrPath`, `UserManual.swift`) and the `Workspace` audit (new files land in that folder). `VerifyHarness+ArchitectureSuites.swift:246,355` and `VerifyHarness+WindowLayoutSuite.swift:115` are string-matched by path or name and must change in the same PR. `CLAUDE.md:70` needs the new folder name. Folder moves are a rename-only PR; do it before the member renames so the diffs stay readable.
- Nothing here changes saved data: the only saved names (`SettingsCategory` raw values, `DestinationCard` CodingKeys, `krouton.pref.*` keys, the `TutorialTargetZone` enum) keep their cases and strings.
