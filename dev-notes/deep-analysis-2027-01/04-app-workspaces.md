# Deep analysis, January 2027: App workspaces, the destination rack and Settings

Part of [`README.md`](README.md). Read at `758e19f`; line numbers drift as the code changes.
Each finding was written by one AI agent from reading the code. **Status** says how far it has been
checked since: "not verified" means nobody else has looked yet; "confirmed" and "partly confirmed"
mean a second agent tried to refute it from the code and could not; "confirmed twice" means a third
agent re-derived it from scratch. None of this was run on a Mac.
Answer by id: Confirmed, Rejected (with the line that rules it out) or Unclear.

## Destination rack, main workspace, phase scope

What was read: I read all 21 listed files (destination rack and cards, workspace views, phase scope)
in full. I then followed their actions into the burn pool, drive gate, burn start, staging and LBA
planner code with grep and short reads. Everything is reasoned from source; nothing was run.

- **Could not be run here:** No Swift toolchain, Mac or burner here. I would have run: a BurnPool
  unit test for 'Next mid-burn, then stepAfterBurn' and for 'add a faster burner mid-burn, then
  stepAfterBurn'; simulated burns on two drives to press those buttons; the app with a blank CD-R
  and an MP3 or 24-bit deck to read the capacity bar; VoiceOver on the capacity bar; and a drop of
  an unsupported file to watch for the shake.

Worth keeping as it is:

- KroutonQueueJobProgressView (DestinationRackColumnView.swift:160) isolates progress ticks so the
  rack and its disc plan are not recomputed many times a second; keep that split.
- Eject and Erase in cards, menus and Settings all ask one drive gate (driveActionRefusal), which
  never substitutes another drive for an unknown ID.
- The disc set sheet separates 'Stop After Current Discs' from a confirmed Abort and blocks
  dismissal while the set runs.
- Dropped files are read off the main actor, serialized behind earlier batches and sorted by name,
  so a large drop neither blocks the window nor lands in completion order.
- The phase scope draws in Canvas only when telemetry changes (no free-running TimelineView), with
  traces thinned to about 64 points.

### RACK-01: 'Next' stays live while its disc burns, so a disc of the set is counted done without being written

- **Where:**
  `Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView+WaitingPool.swift:88`,
  `Sources/BurnKit/BurnPool.swift:150`, `Sources/BurnKit/BurnCoordinator.swift:154` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort S
- **Status:** confirmed
- **How it happens:** One burner, a three-disc set, disc 1 burning. The card still shows 'Next'.
  Clicking it counts disc 1 done and offers disc 2. When the burn succeeds, stepAfterBurn calls
  advanceAfterBurn again, which claims the offered disc 2 and counts it done too. Disc 2 is never
  written; the card asks for disc 3. If disc 1's burn fails instead, returnClaim does nothing and
  disc 1 stays 'done'. Copies behave the same.
- **Evidence:** WaitingPool: `if !store.waitingBurnPool.isEmpty { Button { ...
  advancePoolAfterCardBurnCompleted(cardID:)`, with no busy or claimed check. BurnPool:158: `held =
  claims.committed[k] ?? (isOffered ? claims.commit(drive: k) : nil)`.
- **Suggested fix:** Hide or disable 'Next' and the move-down arrow while
  `item.isPoolTicketClaimed`, and disable card removal and kind change for that card. Also make
  stepAfterBurn finish only the ticket that was claimed when the burn started (pass its sequence
  number), with a BurnKit test.
- **Checked:** Read BurnPool.swift, BurnCoordinator.stepAfterBurn, the banner view,
  DestinationCardView, DestinationRackColumnView (no .disabled on the card list) and
  StateStore+PhysicalBurn.runPhysicalBurn (claim at line 37, stepAfterBurn at lines 126-129). Swift
  was not run.
- **Ask:** Trace advanceAfterBurn and stepAfterBurn with one card and tickets 1 to 3, calling
  advanceAfterBurn once by hand between claim and stepAfterBurn, and confirm completedTicketCount
  ends at 2.

### RACK-02: Adding a burner or changing Copies during a burn re-deals the pool and can skip a disc

- **Where:**
  `Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView+WaitingPool.swift:243`,
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+SpannedDestinations.swift:132`,
  `Sources/BurnKit/BurnPool.swift:73` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort M
- **Status:** confirmed
- **How it happens:** Disc 1 of a set burns on a 4x drive. The user clicks 'Pool +1 Drive' to add a
  16x drive (Add Output and the Copies stepper are also enabled). The burner card IDs are part of
  planKey, so fill() clears all claims and the done count, ranks the faster drive first, and offers
  it disc 1 and the burning card disc 2. When the disc 1 burn succeeds, disc 2 is marked done. It is
  never written.
- **Evidence:** `let planKey = ... + burnerCardIDs`; `guard planKey != burnPoolPlanKey ||
  poolIsEmpty else { return }`; fill: `completedTicketCount = 0; for index in burnerIndices {
  clearTickets(at: index) }`.
- **Suggested fix:** When only the burners or copy count change, have BurnPool add or remove tickets
  while keeping claimed tickets and the finished count; refill from scratch only when the disc
  labels or sizes change. Until then, disable these controls while any ticket is claimed.
- **Checked:** Traced poolAllConnectedBurners and setPoolTotalCopies into syncBurnPoolTickets,
  rankBurnerCardsFastestFirst, BurnPool.fill and then stepAfterBurn/advanceAfterBurn. CHANGELOG line
  90 fixes only the blank-insertion refill, not this. Swift was not run.
- **Ask:** Check whether anything between the button and BurnPool.fill preserves isPoolTicketClaimed
  during a burn; I found nothing.
- **Related:** BRN-04, BRN-07

### RACK-03: Quick and Full Erase start at once, with no confirmation, from three places

- **Where:** `Sources/KroutonApp/Shell/DestinationQueue/DestinationCardView.swift:200`,
  `Sources/KroutonApp/Shell/App/WorkspaceCommands.swift:232`,
  `Sources/KroutonApp/Shell/Settings/SettingsWindow+BurnersNetworkPane.swift:69` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort S
- **Status:** confirmed
- **How it happens:** A rewritable disc with data is in the drive. Right-click the burner card,
  Erase Rewritable Disc, Quick Erase (or use the Disc menu, or the single 'Quick Erase' pill in
  Settings). DriveController starts DRErase immediately. There is no dialog and no way back.
- **Evidence:** `Button(KroutonL10n.tr("Quick Erase")) {
  driveController.eraseRewritableDisc(driveID: activeCardDriveID, fullErase: false) { _ in } }`.
  eraseRewritableDisc checks only drive state and erasability before `erase.start()`.
- **Suggested fix:** Route all three entry points through one pending-erase value shown in a SwiftUI
  confirmationDialog naming the drive and disc type, with a destructive button and Cancel, as the
  disc set sheet does for Abort.
- **Checked:** Read the three call sites and the whole erase session file; grepped md, swift and
  xcstrings for an erase confirmation and found none.

### RACK-05: LBA map announces an El Torito boot record and exact file sectors that no writer produces

- **Where:** `Sources/KroutonApp/Shell/Workspace/MasteringTelemetryPopovers.swift:22`,
  `Sources/KroutonApp/Shell/Workspace/MasteringTelemetryPopovers.swift:54`,
  `Sources/ImageKit/HybridImagePlanner.swift:105` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** On the default Hybrid Data format, add files and press Control-Command-L. The
  sheet lists 'LBA 000017: El Torito Boot Record Volume Descriptor' and per-file LBA ranges, with
  Copy Map. A grep of ImageKit, DriveKit, BurnKit and the server finds no El Torito writer, and the
  planner's own comment says the real layout differs. A user can believe the disc will boot.
- **Evidence:** `isElToritoBootable: (activeSpec.id == "data-hybrid" || ...)`. Planner doc: 'Images
  are built by `hdiutil makehybrid`, whose layout differs; use this only to estimate size.'
- **Suggested fix:** Pass isElToritoBootable false until a writer exists, remove the boot line from
  Copy Map (it also prints LBA -1), and retitle the sheet as a size estimate without per-file sector
  ranges.
- **Checked:** Read the popover and planner, grepped Swift and Rust for El Torito and bootable, and
  checked the FormatCatalog ids.

### RACK-08: Pre-burn check calls any folder over 4 GiB a file that older computers cannot see

- **Where:** `Sources/KroutonApp/Shell/Workspace/BurnWorkspaceView.swift:266`,
  `Sources/OpticalCore/Models/Tracks/StagedFileEntry.swift:82`,
  `Sources/ImageKit/HybridImagePlanner.swift:133` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Add a 6 GB folder of small photos to a data disc. The banner says "'Photos' is
  over 4 GB: ... older computers won't see it" (Expert Mode cites the ISO 9660 file limit). A
  folder's byteSize is its total, and the limit applies to single files. Because the function
  returns on the first warning, this also hides the long-name warning. The LBA map repeats it.
- **Evidence:** `store.stagedFiles.first(where: { $0.exceedsISO9660FourGiBLimit })`; `byteSize >
  Int64(UInt32.max)` with no isDirectory test.
- **Suggested fix:** Have the off-main folder inspection record the largest file and longest name
  inside each folder, and test those; at minimum exclude directories from exceedsISO9660FourGiBLimit
  so the statement is never false.
- **Checked:** Read the folder inspection code, the property, the warning function and the planner;
  grepped Sources and Tests for other users of the property.

### RACK-04: Capacity bar compares source file sizes with the blank's data capacity, contradicting the burn's own check

- **Where:** `Sources/KroutonApp/Shell/Workspace/CapacityBarView.swift:48`,
  `Sources/KroutonApp/Shell/Workspace/CapacityBarView.swift:62`,
  `Sources/KroutonApp/Shell/Workspace/MainWorkspaceView.swift:40` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Audio CD with a blank CD-R inserted: 90 minutes of 128 kbit/s MP3 (about 86
  MB) reads as about 12% full, then Burn refuses it as too long. With no blank, 60 minutes of
  24-bit/96 kHz WAV shows red and full although it fits, because of max(usedB, usedAudioBytes). A
  three-disc data set turns red once a blank is inserted, since one disc is compared with the whole
  deck.
- **Evidence:** `if let drive = ..., drive.freeBytes > 0 { return (..., usedB, totalB, ...) }` where
  `usedB = store.totalStagedBytes`; later `max(usedB, usedAudioBytes)`.
- **Suggested fix:** For Red Book formats always use plan frames times 2352 against frames
  (drive.freeSectors when a blank is in), never file sizes. For spanned data keep the multi-disc
  total and show the inserted blank's capacity separately. Put the calculation in a testable
  non-view function.
- **Checked:** Read CapacityBarView, activeDiscCapacityBytes, syncAudioDeckWithProject,
  addStagedURLs, AudioProject.discPlan, audioDiscTooBigMessage and open-questions Q31.
- **Correction:** The audio project splits automatically at its target disc size
  (AudioDiscPlan.swift:70-92), and a burner card burns disc 1 of 2 through plannedBurnDisc (Q31), so
  there is no 'too long' refusal on the default 80-minute plan. The real symptom is a bar showing
  about 12% full while the music needs two discs. The refusal (StateStore+AudioDiscRoom.swift:15-16)
  happens only when the inserted blank is smaller than the planned disc.
- **Needs:** a burner and discs
- **Related:** SET-04

### RACK-06: 'Does not fit' is shown only by color; the percentage stops at 100% and VoiceOver says '100.0 percent full'

- **Where:** `Sources/KroutonApp/Shell/Workspace/CapacityBarView.swift:101`,
  `Sources/KroutonApp/Shell/Workspace/CapacityBarView.swift:170` (at `758e19f`)
- **Severity:** low (the analyst said medium) · accessibility · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** Stage 9 GB for a 4.7 GB disc. The bar turns red, Free reads zero and the
  percentage reads 100.0%, the same text as an exact fit. With VoiceOver, the explicit label and
  value replace the combined children, so neither Used nor any over-capacity wording is spoken. The
  value string is also not in the String Catalog.
- **Evidence:** `let ratio = min(1.0, Double(usedB) / Double(totalB))`;
  `.accessibilityValue(String(format: "%.1f percent full", ratio * 100.0))`.
- **Suggested fix:** When usedB exceeds totalB, show 'Over by &lt;size>' with a warning symbol in
  both layouts in place of Free, and build the accessibility value from whole KroutonL10n format
  strings that include used, total and the overage.
- **Checked:** Read the whole view and its capacity branches; grepped the String Catalog for
  'percent full' (no match). VoiceOver behavior was inferred from SwiftUI's override semantics, not
  observed.
- **Correction:** The compact layout prints 'used / total' as text (line 136), and the wide layout
  prints 'Used: 9 GB' beside a header naming the disc size, plus 'Free: Zero'. So a sighted user can
  read the overflow without color, though no words say it does not fit. Also, a data deck with no
  blank is planned as a set (total is capacity times disc count), so the red 9 GB on 4.7 GB case
  needs a blank in the drive or a non-splitting deck. The VoiceOver and localization defects are the
  real issue.
- **Needs:** a person

### RACK-07: Video bitrate popover presents invented figures as facts about the deck

- **Where:** `Sources/KroutonApp/Shell/Workspace/MasteringTelemetryPopovers.swift:214`,
  `Sources/KroutonApp/Shell/Workspace/MasteringTelemetryPopovers.swift:310` (at `758e19f`)
- **Severity:** low (the analyst said medium) · user experience · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Expert Mode, DVD-Video, add one VIDEO_TS folder, click 'Bitrate & Fit'. The
  video bitrate comes from a duration guessed as bytes / 750,000. It then reports '1 cells pointed
  at their new sectors' in VTS_01_0.IFO, where the 'cells' are just staged items, and menus of 0.00
  GB kept. The DVD-9 shrink blocks also appear for Blu-ray.
- **Evidence:** `max(300.0, min(14_400.0, Double(stagedBytes) / 750_000.0))`; `sampleCells =
  store.stagedFiles.enumerated().map { ... DVD9CellDescriptor(...) }`; `let extrasBytes: Int64 = 0`.
- **Suggested fix:** Compute duration from probed media (off the main actor), or ask for it, and
  show nothing when unknown. Remove the two shrink and IFO blocks from this popover; Duplicate Disc
  works from the real disc.
- **Checked:** Read the popover, VideoDiscPlanner's shrink plan and blueprint, the button in
  VideoAuthoringWorkspaceView.swift:46-57 and open-questions Q18.
- **Correction:** It does not present everything as fact: the shrink and IFO blocks are headed
  'ESTIMATE' (lines 272 and 303). The bitrate block is not, and the guessed duration is disclosed
  nowhere. The popover is read-only, behind an Expert Mode button, and computeLiveVideoBitrateBudget
  is used only here, so nothing on the disc depends on these figures. Removing the two blocks is
  reasonable but is the owner's call.
- **Needs:** owner's decision
- **Already recorded:** open-questions Q18 records the guessed duration for the shrink itself (fixed
  there); this popover still guesses.

## Settings, design system, Help

What was read: I read all 24 files under Shell/Settings, Shell/DesignSystem and Shell/Help in full,
and followed their calls with grep and short reads into preferences, iCloud sync, Storage & Reset,
server pairing, the tour's host views, column fitting and the manual sources. All findings come from
reading the source; nothing was built or run.

- **Could not be run here:** No Swift toolchain here, so I ran neither swift test nor
  krouton-verify, and did not launch the app. On a Mac I would: relaunch after changing each setting
  in finding 1; start each tour in a window narrower than 1366 points; pair while a second,
  unreachable pairing is pending; walk Settings with VoiceOver; and view the pill controls in Light
  appearance.
- **Security:** 1 finding from this part (SET-08) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- SpoolPairedServerStore.update never overwrites the keychain list with a partial one after a
  locked-keychain load, and removeAll clears it outright
  (Sources/NetworkSpool/SpoolServerDirectory.swift).
- Storage & Reset confirms each action with text saying what goes and what stays, disables
  file-touching actions while work runs, and reports a keychain that refused to delete keys.
- iCloud settings sync is driven by one key list, treats a missing key as the default only after
  something was saved there, and keeps device-local choices.
- Pairing verifies the server's signature over the TLS-bound transcript before any code is shown
  (Sources/NetworkSpool/SpoolServerClient+Pairing.swift:85).
- SettingsRow, WrappingLayout and FlowRow let panes and toolbars reflow at small widths without
  clipping, and the app and website share one manual source.

### SET-02: Starting the multi-burner tour sets every burner card to 4 copies and leaves it so

- **Where:** `Sources/KroutonApp/Shell/Help/TutorialController.swift:152`,
  `Sources/KroutonApp/Shell/Help/TutorialController.swift:120`,
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+SpannedDestinations.swift:169`
  (at `758e19f`)
- **Severity:** medium · user experience · confidence high · effort S
- **Status:** confirmed
- **How it happens:** With 1 copy set, choose Help > Guided Tours > Burning on Several Burners.
  Without any button press, each physical burner card goes to 4 copies. Finish or close the tour:
  stop() restores nothing. The next Command-B burn makes 4 discs. The tour's buttons also change
  real settings (copies +2, Auto-Load toggled).
- **Evidence:** `if store.poolTotalCopies < 3 { store.setPoolTotalCopies(4, driveController:
  driveController) }`; stop() only sets `activeTutorial = nil; currentStepIndex = 0`.
- **Suggested fix:** Snapshot poolTotalCopies, each card's copiesToBurn and
  autoLoadNextDiscBatchMode in start(), and restore them in stop(). Do not change copy counts while
  a burn is running.
- **Checked:** Read TutorialController.swift:90-262, StateStore+SpannedDestinations.swift:105-190,
  StateStore.swift:149-159; grepped copiesToBurn and autoLoad uses in BurnKit and the burn path.
  Swift not run.
- **Ask:** Check what starting this tour does to a copy run already in progress.

### SET-03: Deleting a disc-size preset in Settings can silently change which preset the label uses

- **Where:** `Sources/KroutonApp/Shell/Settings/SettingsWindow+AuxPanes.swift:39`,
  `Sources/KroutonApp/Shell/StateAndModels/Label/StateStore+LabelExport.swift:15` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Select Standard Inkjet (index 1, 23 mm hole) in the Label workspace. In
  Settings > Labels & Printers, delete the Epson preset above it. selectedLabelPresetIndex stays 1,
  which is now Non-Hub (41 mm hole). The canvas and export use that geometry. There is no
  confirmation or undo for the deletion.
- **Evidence:** `store.labelPresets.remove(at: idx)` with no change to selectedLabelPresetIndex; the
  export reads `self.labelPresets[idx]` with the clamped old index.
- **Suggested fix:** Remember the selected preset's id before any change to the list and restore the
  index from it (or store the selection as an id). Apply the same to iCloud pulls, which replace the
  list. Confirm the deletion.
- **Checked:** Read SettingsWindow+AuxPanes.swift:15-84, LabelDocument.swift:28-80,
  DiscLabelGeometry.swift, StateStore+LabelExport.swift:1-40, StateStore.swift:263-264; grepped
  every use of selectedLabelPresetIndex and labelPresets. Swift not run.

### SET-01: Several settings are never saved and revert at every launch

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/StateStore.swift:62`,
  `Sources/KroutonApp/Shell/StateAndModels/StateStore.swift:96`,
  `Sources/KroutonApp/Shell/StateAndModels/StateStore.swift:254`,
  `Sources/KroutonApp/Shell/StateAndModels/Preferences/RipSettings.swift:9`,
  `Sources/KroutonApp/Shell/StateAndModels/Depot/DepotCatalog.swift:15`,
  `Sources/KroutonApp/Shell/StateAndModels/Preferences/AppearancePreferences.swift:154`,
  `Sources/KroutonApp/Shell/StateAndModels/Preferences/AppearancePreferences.swift:175`,
  `Sources/KroutonApp/Shell/Services/Storage/StorageAndReset.swift:126` (at `758e19f`)
- **Severity:** medium (the analyst said high) · wrong result · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Turn Auto-Load off, set a rip naming pattern, turn off AccurateRip, VoiceOver
  read-outs or DVD menus, turn on Increase contrast, disable a Depot channel, or change the feed
  address. Quit and reopen. Every one is back at its default; Auto-Load is on again. Reset Settings
  also skips the Auto-Load, AccurateRip, naming, channel and feed values.
- **Evidence:** `var autoLoadNextDiscBatchMode: Bool = true`, `var autoLoadCountdownSeconds: Int =
  5`, `var namingTokens: [String] = [...]`. DefaultsKey (AppearancePreferences.swift:12-65) has no
  key for any of them, and hydratePreferencesFromUserDefaults never reads them.
- **Suggested fix:** Add a DefaultsKey for each, save on change, read in
  hydratePreferencesFromUserDefaults, and reset in resetSettings. Decide which also join
  CloudSettings.syncedKeys. Add a KroutonAppTests round-trip that sets each value, hydrates a fresh
  store and compares.
- **Checked:** Read StateStore.swift:40-169 and 254-281, AppearancePreferences.swift in full,
  RipSettings.swift, DepotCatalog.swift, StorageAndReset.swift:95-169, CloudSettings.swift:95-125;
  grepped Sources and Tests for every property name and for AppStorage; grepped
  dev-notes/open-questions.md and CHANGELOG.md for the topic (no entry). Swift not run.
- **Correction:** Severity medium. resetSettings is at StorageAndReset.swift:126; DefaultsKey is
  AppearancePreferences.swift:10-49. Mention that CloudSettings.swift:107-109 already calls
  VoiceOver read-outs and contrast 'not saved', and that fitToDiscDVD9Shrink, mdiscParityPercent and
  poolDispatchMode are also unsaved. The suggested fix fits the project's rules (all keys go through
  DefaultsKey/Defaults).
- **Ask:** Please search for any other save path (session snapshot, Codable restore) for these
  values; I found none under Shell/StateAndModels, Services or App.
- **Related:** PROJ-08, TEST-07, UX-05

### SET-06: VoiceOver cannot tell which option is selected in Settings, and several controls have no useful name

- **Where:** `Sources/KroutonApp/Shell/Settings/SettingsWindow+GeneralPane.swift:57`,
  `Sources/KroutonApp/Shell/Settings/SettingsWindow+AuxPanes.swift:243`,
  `Sources/KroutonApp/Shell/Settings/SettingsWindow.swift:171`,
  `Sources/KroutonApp/Shell/Settings/SettingsControls.swift:12`,
  `Sources/KroutonApp/Shell/Settings/SettingsWindow+FormatChooserPane.swift:79`,
  `Sources/KroutonApp/Shell/Settings/SettingsWindow+HardwareAndMediaPanes.swift:37` (at `758e19f`)
- **Severity:** medium · accessibility · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** Turn on VoiceOver (Command-F5) and open Settings > General. Color swatches
  read 'Accent Swatch 3'; swatches, icon styles, appearance and units pills and sidebar panes never
  say 'selected'. Second Accent reads as a plain button without on/off. Format and Depot channel
  switches have no name.
- **Evidence:** `.accessibilityLabel(... : "Accent Swatch \(preset.id)"))`; `Toggle("", isOn: ...)`.
  No `.isSelected` trait or accessibilityValue in these buttons, unlike PillPicker.
- **Suggested fix:** Add .accessibilityAddTraits(.isSelected) to the selected buttons, name swatches
  by color, give HarmonyToggle .accessibilityRepresentation as a Toggle, and give the hidden-label
  toggles the format or channel name.
- **Checked:** Read SettingsWindow+GeneralPane.swift:35-125, SettingsWindow.swift:160-210,
  SettingsControls.swift in full, SettingsWindow+AuxPanes.swift:233-276,
  FormatChooserPane.swift:70-90, HardwareAndMediaPanes.swift:12-50, PillControls.swift; grepped
  'accessibility' in Shell/Settings and VoiceOver in open-questions.md. No VoiceOver run.
- **Correction:** Keep the missing selected state and the empty toggle labels as facts from the
  code; mark the exact spoken text (HarmonyToggle's name, how the Table announces the 'Show' switch)
  as needing a VoiceOver pass on a Mac.
- **Needs:** a person (VoiceOver check)

### SET-04: Guided tour highlights empty space when a side column is hidden, which is the default below 1366 points

- **Where:** `Sources/KroutonApp/Shell/Help/TutorialOverlayView.swift:20`,
  `Sources/KroutonApp/Shell/Help/TutorialOverlayView.swift:23`,
  `Sources/KroutonApp/Shell/Workspace/MainWorkspaceView+DropAndSheets.swift:133`,
  `Sources/KroutonApp/Shell/Workspace/MainWorkspaceView.swift:24`,
  `Sources/OpticalCore/Models/Project/WindowLayout.swift:138` (at `758e19f`)
- **Severity:** low (the analyst said medium) · user experience · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** Make the window narrower than 1366 points: the format sidebar steps aside.
  Start the Audio CD, data or label tour: step 1 draws a 160-point box over the workspace and refers
  to the Format Chooser, which is not shown. With the queue hidden (Option-Command-S), every
  multi-burner step highlights a box beyond the window's right edge.
- **Evidence:** `@State var sideColumnKeptWhenCrowded ... = .queue`; the overlay gets
  `columns.drawnSidebar` (0 when hidden) and uses `width: max(160, leftWidth - 10)`. Nothing in the
  tour shows the column.
- **Suggested fix:** When a step's zone is a side column, have MainWorkspaceView show that column
  (set the collapsed flag false and sideColumnKeptWhenCrowded to it), and restore the previous
  arrangement when the tour ends.
- **Checked:** Read TutorialOverlayView.swift:1-110, MainWorkspaceView+DropAndSheets.swift:70-150
  and 215-236, MainWorkspaceView.swift:15-45 and 190-215, WindowLayout.swift:60-150, tour step zones
  in TutorialController.swift; grepped open-questions.md for tour/tutorial. Layout not rendered (no
  Swift here).
- **Correction:** Severity low (a misplaced highlight in a help feature). State that the default
  window (1,380 pt) shows both columns, so the condition is a window under 1,366 pt or a column
  hidden from the toolbar.
- **Needs:** a Mac with Xcode 27.2
- **Related:** RACK-04

### SET-05: A second, failing pairing attempt answers 'codes differ' for the pairing on screen

- **Where:** `Sources/NetworkSpool/SpoolServerClient+Pairing.swift:43`,
  `Sources/NetworkSpool/SpoolServerClient+Pairing.swift:97`,
  `Sources/NetworkSpool/SpoolServerClient.swift:54`,
  `Sources/KroutonApp/Shell/Settings/SettingsWindow+BurnServersCard.swift:36`,
  `Sources/KroutonApp/Shell/Settings/SettingsWindow+BurnServersCard.swift:204`,
  `Sources/NetworkSpool/SpoolServerConnection.swift:132` (at `758e19f`)
- **Severity:** low (the analyst said medium) · race · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** Click Pair by Address with a wrong or unreachable address; nothing visible
  happens beyond the banner. Click Pair on the right server; its code sheet opens. When the first
  attempt times out (up to 15 s), its catch block closes the sheet and resumes the second attempt's
  continuation with false, so it is rejected as a code mismatch.
- **Evidence:** catch: `pairingPrompt = nil; pairingDecision?.resume(returning: false);
  pairingDecision = nil`, all shared state on the client. Neither Pair button is disabled while an
  attempt runs.
- **Suggested fix:** Allow one attempt at a time: expose isPairing, disable both Pair buttons, and
  offer Cancel. Tag the prompt and continuation with an attempt id so a failing attempt only clears
  its own.
- **Checked:** Read SpoolServerClient+Pairing.swift in full, SettingsWindow+BurnServersCard.swift in
  full, SpoolServerConnection.swift:100-160; grepped all uses of pairingDecision, pairingPrompt and
  isPairing (no guard exists). Not run.
- **Correction:** Severity low: a timing-dependent, fail-closed rejection with a misleading message.
  Say that the first address must be a LAN or .local address and that most unreachable hosts fail
  sooner than 15 s. The suggested fix (one attempt at a time, or an attempt id on the prompt and
  continuation) works and stays inside NetworkSpool's rules.
- **Related:** NET-01

### SET-07: Shared pill controls all but disappear in Light appearance

- **Where:** `Sources/KroutonApp/Shell/DesignSystem/PillControls.swift:15`,
  `Sources/KroutonApp/Shell/DesignSystem/PillControls.swift:33`,
  `Sources/KroutonApp/Shell/DesignSystem/ColorHarmony.swift:98`,
  `Sources/KroutonApp/Features/AudioCD/Montage/MontageControlsBar.swift:262`,
  `Sources/KroutonApp/Features/AudioCD/RedBook/AudioMasteringBatchAndDiscViews.swift:34` (at
  `758e19f`)
- **Severity:** low (the analyst said medium) · user experience · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** Set Appearance Mode to Light and open the Audio CD workspace or the Track
  Montage Editor. Unselected pill buttons have an 8% white fill on a white or near-white surface, so
  they show no button shape. The selected segment is white 0.88 on white, about 1.3:1.
- **Evidence:** `static let activeFill = Color(white: 0.88)`; `static let inactiveFill =
  Color.white.opacity(0.08)`; neither depends on the color scheme, while kroutonControlSurface is
  pure white in Light.
- **Suggested fix:** Derive both fills from Color.primary with low opacity (or read colorScheme in
  the button style), and give the selected pill an accent fill or a border with at least 3:1
  contrast.
- **Checked:** Read PillControls.swift in full, ColorHarmony.swift:90-108,
  AudioMasteringBatchAndDiscViews.swift:20-45 and 99-103, MontageControlsBar.swift:256-266; grepped
  all PillButtonStyle/PillPicker/TogglePill uses, preferredColorScheme and the surface colors;
  computed the contrast ratios from the sRGB values. No rendering.
- **Correction:** Retitle to 'Pill controls lose their button shape and most of their selected fill
  in Light appearance'; text stays legible. Severity low. The fix (fills derived from Color.primary,
  or reading colorScheme in the style) is pure SwiftUI and within the rules.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** Screenshot the Audio CD batch buttons and the montage editor in Light appearance to
  confirm.

## Audio CD workspace

What was read: I read all 25 files under Sources/KroutonApp/Features/AudioCD in full. I followed
calls into AudioKit (project editing, disc plan, metadata, layout checks), VideoKit
(CarAudioDiscPreparer) and the Shell staging and burn-input code with grep and short reads. Nothing
was built; the only experiment was a Python replica of the Tidy Titles track-number regexes.

- **Not covered:** No file in scope was skipped; The related tests in Tests/KroutonAppTests were
  only grepped for the behavior behind each finding, not read in full; MontageDragSession,
  MontageCanvasGeometry, CrossfadeRenderer and the render mailbox live in AudioKit (outside scope)
  and were not reviewed, apart from the drag clamp lines
- **Could not be run here:** No Swift toolchain or Mac here, so no swift test, krouton-verify or UI
  run. With them I would: add a test that sets a manual break and round-trips
  discTitleBinding(forDisc: 2); plan and build an MP3 CD from FLAC and from 128 kbps sources and
  compare output size with the plan; drag a row across several rows and count undo steps; unplug
  headphones during an audition; run VoiceOver over the montage editor. No burner was available.

Worth keeping as it is:

- Every edit goes through AudioProjectController.edit, which skips no-op changes, registers one
  inverse, and reapplies measurements on undo, so analysis results are not rolled back.
- Edits and analysis results are addressed by track UUID, not index, and analysis tasks are
  canceled and checked before applying.
- Match Loudness re-reads the spec and the track pair when the measurement returns, so a figure is
  never committed for a different neighbor or overlap length (covered by tests).
- The photo and on-device model paths are conservative: review sheet before any change, typed titles
  left unticked, model answers rejected unless they are small corrections or keep exactly the same
  words, one undo step.
- Heavy work (PCM window decode, loudness measurement, Vision, file tag reads) runs off the main
  actor, and the render block is explicitly nonisolated and fed by a parameter mailbox.

### ACD-01: On a manual disc break, the disc 2+ title, artist and UPC fields read different storage from what they write

- **Where:** `Sources/KroutonApp/Features/AudioCD/AudioProjectController+Bindings.swift:66`,
  `Sources/KroutonApp/Features/AudioCD/AudioProjectController+Bindings.swift:69`,
  `Sources/AudioKit/Project/AudioDiscPlan.swift:188`,
  `Sources/AudioKit/Project/AudioDiscPlan.swift:268` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Use Start New Disc Here, then type a Disc 2 title. setMetadata stores it in
  anchoredDiscMetadata[firstTrackID]. The getters call metadata(forDisc: 2) without firstTrack, so
  they return the default "Album (Disc 2)" or empty. The field cannot show the saved value. Editing
  Disc 2 Artist next reads that default and writes the whole struct back, replacing the typed title
  and UPC. The burn reads the anchored value, so disc 2 gets the wrong CD-Text.
- **Evidence:** get: `self?.project.metadata(forDisc: discNumber).title`. metadata() consults
  anchored data only under `if let firstTrack, firstTrack.startsNewDisc`; firstTrack defaults to
  nil. Tests round-trip setMetadata only on automatic (capacity) discs.
- **Suggested fix:** Have all six getters and setters read the planned disc's metadata
  (project.discPlan().discs.first { $0.number == n }?.metadata), or add one AudioProject accessor
  that does. Add a test for a manual break: set title, then artist, and read both back.
- **Checked:** Traced the Bindings, metadata(forDisc:), metadata(for:), setMetadata, the disc header
  view that uses the bindings (AudioMasteringBatchAndDiscViews.swift:236-256) and the tests. Not run
  (no Swift here).
- **Ask:** On a Mac: does the focused TextField keep showing typed text while the getter returns the
  default? The artist-overwrites-title loss does not depend on the answer.

### ACD-02: MP3 CD disc splitting is planned from source file sizes, not the converted MP3 sizes

- **Where:** `Sources/KroutonApp/Features/AudioCD/CarAudio/CarSafeAudioWorkspaceView.swift:108`,
  `Sources/KroutonApp/Shell/StateAndModels/Deck/StateStore+StagingAndCatalog.swift:365`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+PlannedBurnDisc.swift:89`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+BurnInput.swift:42` (at `758e19f`)
- **Severity:** high · wrong result · confidence high · effort M
- **Status:** confirmed
- **How it happens:** Drop 2 GB of FLAC (about 5 hours) and choose Most Music (~115 kbps). The
  output is about 260 MB, but the plan splits the 2 GB of sources over three CDs and builds each
  disc from those items. The reverse also fails: 600 MB of 128 kbps MP3 with the default 320 kbps
  profile plans one CD, then converts to about 1.5 GB, which cannot fit after minutes of ffmpeg
  work.
- **Evidence:** `DiscPlanner<StagedFileEntry>(dataMedium: medium).plan(stagedFiles)` uses the source
  entries' byteSize; carMP3Files converts only afterwards. Default `profile = .cbr320`. I found no
  re-plan after conversion.
- **Suggested fix:** For conversion profiles, plan mp3-cd with an estimated size per item (duration
  from the audio project's frame counts times the profile bitrate, plus tag overhead); keep byte
  sizes for passthrough. Re-check the built folder against the medium and say which discs overflow.
- **Checked:** Traced staging plan, disc labels (StateStore+SpannedDestinations.swift:15-25),
  plannedBurnDisc, burnInputFiles and the preparer. Checked the analyst's arithmetic: 2 GB of FLAC
  is about 5 h, about 270 MB at 115 kbps; 600 MB at 128 kbps becomes about 1.5 GB at 320 kbps.
- **Ask:** Check what DriveKit or the burn path reports when the converted folder is larger than the
  disc, and whether the single-disc Burn path has any earlier check.
- **Related:** BRN-04

### ACD-04: Tidy Titles strips the number from numeric artist names (50 Cent becomes Cent, 112 disappears)

- **Where:** `Sources/KroutonApp/Features/AudioCD/TrackTitles/TrackTitleTidier.swift:80`,
  `Sources/KroutonApp/Features/AudioCD/TrackTitles/TrackTitleTidier.swift:86` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Untagged files named "50 Cent - In Da Club.mp3" and "50 Cent - P.I.M.P..mp3":
  every name starts with digits and a space, so the digits are removed as track numbers, and "Cent"
  is written as album artist in CD-Text. The same happens to 3 Doors Down, 2 Unlimited, 30 Seconds
  to Mars and 21 Pilots. "112 - Only You" matches the punctuated rule and loses the artist entirely.
- **Evidence:** `everyNameNumbered ... names.allSatisfy { $0.range(of: #"^\d{1,3}[\s.)\-]"#` then
  `^\d{1,3}\s+` is removed. A Python replica returned ['Cent - In Da Club', 'Cent - P.I.M.P.'] and
  ['Only You', 'Cupid'].
- **Suggested fix:** Treat leading numbers as track numbers only when they differ between the names
  (at least two distinct values). Apply the same check to the punctuated rule for lists of two or
  more, and add these names to TrackTitleTidierTests.
- **Checked:** Read the code and tests and ran a Python replica of stripTrackNumbers: ['Cent - In Da
  Club','Cent - P.I.M.P.'], ['Only You','Cupid'], ['Doors Down - Kryptonite','Doors Down - Loser'].

### ACD-07: INDEX 01, sub-index and fade-handle positions can only be set with the mouse, and VoiceOver text is English only

- **Where:** `Sources/KroutonApp/Features/AudioCD/Montage/MontageWaveformCanvas.swift:131`,
  `Sources/KroutonApp/Features/AudioCD/Montage/MontageWaveformCanvas+Accessibility.swift:8`,
  `Sources/KroutonApp/Features/AudioCD/Montage/MontageDragModifier.swift:52` (at `758e19f`)
- **Severity:** medium · accessibility · confidence high · effort M
- **Status:** confirmed
- **How it happens:** A keyboard or VoiceOver user can set overlap, pause and curve tension with
  sliders, but cannot move INDEX 01, place an added sub-index (only + Index at a preset ratio) or
  add and adjust the quarter fade handles: these exist only as drag and tap gestures on one canvas,
  exposed as a single static element. Its spoken value is built from English literals.
- **Evidence:** `.accessibilityElement()` with label and value only, no adjustable or custom
  actions; `String(format: "%.1f-second crossfade: %@ fade out, %@ fade in", ...)` bypasses
  KroutonL10n.
- **Suggested fix:** Add accessibilityActions, or a small disclosure of steppers, for INDEX 01
  ratio, each sub-index and the four quarter trims, all committing through onCommit. Build
  spokenDescription from KroutonL10n format strings and localized curve names.
- **Checked:** Grepped Montage/ for accessibility, gesture and menu modifiers and for the spec
  fields; read the accessibility file and the controls bar sliders; listed the catalog's languages.
  VoiceOver itself not run.
- **Needs:** a person (a listening or VoiceOver check)

### ACD-03: Drag reorder commits on every row crossed: many undo steps, and loudness matches and disc breaks are lost

- **Where:**
  `Sources/KroutonApp/Features/AudioCD/RedBook/AudioMasteringBatchAndDiscViews.swift:265`,
  `Sources/KroutonApp/Features/AudioCD/AudioProjectController.swift:98`,
  `Sources/AudioKit/Project/AudioProject.swift:253` (at `758e19f`)
- **Severity:** medium · data loss · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Drag track 8 up to row 2 and back to row 8, or release outside any row. Each
  dropEntered is a full edit: it registers its own undo step, persists, clears gainMatchOffsetDB on
  every pair temporarily broken, and clears the moved track's startsNewDisc. Returning to the start
  restores the order but not the matches or the break. Undoing one drag takes one Command-Z per row
  crossed.
- **Evidence:** dropEntered: `controller.moveTrack(from: fromIdx, to: toIdx)`; edit():
  `project.clearLoudnessMatches(whereNextTrackChangedSince: before)`; moveTrack: `item.startsNewDisc
  = false`.
- **Suggested fix:** Keep the hover order as view state (or a preview project on the controller),
  and commit one edit("Reorder Tracks") in performDrop, comparing against the pre-drag project.
  Discard the preview if the drag ends without a drop.
- **Checked:** Read the drop delegate, edit(), moveTrack, move() and
  AudioProject+LoudnessMatch.swift, and the onDrag/onDrop wiring at
  RedBookAudioWorkspaceView.swift:331-342.
- **Correction:** The loss is broader than stated: even a completed drag clears the loudness match
  on every pair the dragged track merely passes between, although those pairs are adjacent again at
  the end. The claim of one Command-Z per row crossed is unproven. NSUndoManager's by-event grouping
  closes groups in the default run loop mode, and an AppKit drag runs in event tracking mode, so the
  whole drag may well undo in one step. Undo restores the matches and the break, so nothing is lost
  for good if the user notices. The fix …
- **Needs:** a Mac with Xcode 27.2

### ACD-05: Trim Both can apply a clip trim measured for another transition, or apply the same trim twice

- **Where:** `Sources/KroutonApp/Features/AudioCD/Montage/MontageLoudnessModel.swift:158`,
  `Sources/KroutonApp/Features/AudioCD/Montage/MontageLoudnessBar.swift:70`,
  `Sources/KroutonApp/Features/AudioCD/Montage/MontageWorkspaceView.swift:242` (at `758e19f`)
- **Severity:** low (the analyst said medium) · race · confidence medium · effort S
- **Status:** confirmed
- **How it happens:** In the floating window, transition 1 shows "Trim Both -3.0 dB". Press the next
  chevron. The bar keeps its @State model, so the old figure stays visible through the 200 ms delay
  and the decode of the new pair; clicking lowers transition 2, which may not clip. Likewise, after
  one click the button remains until the new prediction arrives, so a second click trims again.
- **Evidence:** clipTrimDB is assigned only after `await edges(...)` and the peak prediction;
  nothing clears it when inputs change. The button runs `onCommit(spec.trimmingBothSides(byDB:
  trim))` with the current spec and the stored trim.
- **Suggested fix:** Store the PeakInputs (spec and both URLs) with the predicted trim and show the
  warning only while they equal the current inputs. Also reset the note when the pair changes, or
  give the bar .id(trackID).
- **Checked:** Traced the task id, the model's assignments to clipTrimDB, the floating window's
  onStepTransition and onCommit (MontageFloatingWindowView.swift:55-60).
- **Needs:** a Mac with Xcode 27.2

### ACD-06: The auditioner has no handling for audio device changes and keeps playing after its editor goes away

- **Where:** `Sources/KroutonApp/Features/AudioCD/Montage/MontageAudioAuditioner.swift:130`,
  `Sources/KroutonApp/Features/AudioCD/Montage/MontageAudioAuditioner.swift:159`,
  `Sources/KroutonApp/Features/AudioCD/Montage/MontageFloatingWindowView.swift:91` (at `758e19f`)
- **Severity:** low (the analyst said medium) · reliability · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** During an audition, unplug headphones or switch output. AVAudioEngine stops on
  a configuration change, so the render playhead never reaches totalFrames: isPlaying stays true,
  the button keeps showing Stop and the 60 Hz timer runs until clicked. Separately, closing the
  montage window, New Project or removing the auditioned track does not call stop(), so removed
  audio keeps playing to the end of the window.
- **Evidence:** No observer for AVAudioEngineConfigurationChange anywhere in Sources (grep).
  advancePlayhead stops only when `currentFrame >= totalFrames`. onDisappear only sets
  `isFloatingWindowOpen = false`.
- **Suggested fix:** Observe .AVAudioEngineConfigurationChange for this engine and call stop(). Call
  stop() from the window's onDisappear, and from the controller's clearAll, restore and remove when
  activeTrackID is affected.
- **Checked:** Read MontageAudioAuditioner.swift in full and grepped all auditioner calls,
  onDisappear and the observer name.
- **Correction:** The device-change half is overstated as written. AVAudioEngine stops on a
  configuration change when the hardware channel count or sample rate changes, not necessarily on
  every headphone unplug or output switch. If it does stop, the playhead freezes and the button
  stays on Stop until one click. Adding stop() on window close, clearAll and remove of the active
  track is a valid fix.
- **Needs:** a person (a listening or VoiceOver check)

## Copy and Rip, Data, Depot, Inspector, Retro and Video workspaces

What was read: I read all 21 files in scope in full, then followed the buttons into the rip reader,
rescue controller and sink, video disc scanner, staging and deck code, Depot and Internet Archive
download, image conversion and AVCHD controller. All conclusions come from reading the source;
nothing was built or run. The worst problems are in Copy and Rip (silent truncation, overwritten or
mixed outputs, wrong artist tag) and in how the Depot acts on the current deck.

- **Not covered:** Nothing in scope was skipped. Code outside the scope (rip reader, rescue, image
  tools, staging, Depot store) was read only around the called functions
- **Could not be run here:** No Swift toolchain here, so no swift build, swift test or
  krouton-verify, and no UI run. With a Mac and drive I would rip a scratched audio CD and a swapped
  pair of CDs, duplicate two same-size rewritable discs, press Stop during a DVD shrink and an MKV
  remux, and add a unit test for RipTrackOutcome with the AccurateRip status strings.
- **Security:** 1 finding from this part (FEAT-07) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- Image builds, hdiutil conversion, the sector converter and the UDF writer write beside the target
  and move into place (OutputFileReplacement), so a failed run keeps the old file.
- RescueController holds the drive against Erase and Eject while reading, and saves the newest
  mapfile when stopped or when the drive fails.
- AVCHD authoring works in a temporary folder that is always removed, supports Stop down to the
  image writer, and checks the result against the disc capacity.
- SectorInspector bounds-checks the requested sector and shows only bytes that are really in the
  file, and it hashes in 1 MiB pieces off the main actor.
- Nothing in the staged tree touches the original files: Remove from Stage, tags, comments and
  visibility toggles change only app state.

### FEAT-02: Rescue and Duplicate Disc overwrite an existing .iso, or resume another disc's mapfile and report success

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:46`,
  `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:120`,
  `Sources/RescueKit/DiscRescuer.swift:30`, `Sources/RescueKit/DiscRescuer.swift:100`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:53` (at `758e19f`)
- **Severity:** critical · data loss · confidence high · effort M
- **Status:** confirmed
- **Fix:** Fixed in PR 115 (2027-01-02): `RescueDestination` verifies a disc fingerprint before resuming and chooses a free name rather than truncating an existing `.iso`.
- **How it happens:** The name defaults to "Rescued Disc" (rescue) or the volume label (Duplicate,
  on the Desktop). The button reads Resume Rescue whenever .iso and .map exist. If the new disc has
  another size, the old image is truncated to zero. If the size matches (two DVD+RW or DVD-RAM
  discs, or a rewritten disc), the old map is reused: a finished map reads nothing and reports
  "Every sector was copied" over the old disc's data. A .iso without a map is also truncated,
  without asking.
- **Evidence:** `let resuming = previous?.totalBytes == totalBytes` is the only identity check. `if
  !keepingExistingData { try handle.truncate(atOffset: 0) }`. Duplicate: `store.rescue.imageName =
  activeDisc.volumeLabel...; store.rescue.start(...)`.
- **Suggested fix:** Record a disc fingerprint (size plus a hash of the volume descriptors) in the
  mapfile comment and resume only on a match. Otherwise choose a free name ("Name 2.iso") or ask.
  Duplicate Disc should never resume silently.
- **Checked:** Read RescueController.swift and DiscRescuer.swift in full, the Rescue deck
  (CopyAndRipWorkspaceView+RescueUX.swift:1-75), the Duplicate branch (VideoUX.swift:46-59),
  StateStore+SectorCopyCard.swift, RescueMap.parse and totalBytes (RescueMap.swift:61, 144-168) and
  MMCSectorSource.sectorCount (Sources/OpticalCore/DriveCommands/SectorSource.swift:44-56, READ
  CAPACITY); checked `git show --stat 758e19f` for the files PR #112 changed; ImageFileSinkTests pin
  the truncation as intended behavior. Not run; no drive here.
- **Needs:** nothing to fix; a drive and two discs to confirm
- **Related:** BRN-01, PROJ-06, UX-02, VID-01, VID-05

### FEAT-03: Every ripped file gets the volume name, usually "Audio CD", as its artist, ignoring the artist typed or looked up

- **Where:** `Sources/AudioKit/Rip/MountedAudioCDReader.swift:117`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:204`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:221` (at
  `758e19f`)
- **Severity:** high · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** The user presses Get Track Names (or types an artist) and rips. Only
  store.cdTextAlbumPerformer changes. The rip takes tracks from the TOC snapshot, whose performer is
  always the volume name and so never empty. The album-artist fallback is never used: the ARTIST tag
  and the default file name pattern ([Track] - [Artist] - [Title]) get "Audio CD".
- **Evidence:** Reader: `performer: volName`. Rip: `artist: trk.performer.isEmpty ? albPerf :
  trk.performer` and `tags.artist = trk.performer.isEmpty ? albPerf : trk.performer`. Only
  `copy.title` is overridden from the edited rows (line 126).
- **Suggested fix:** Leave the descriptor's performer empty in MountedAudioCDReader. Fill it from
  MusicBrainz per-track artist credits when present, so compilations work and otherwise the album
  artist applies. Add a test on the resulting tags and file stem.
- **Checked:** Read the scan and rip code in full; grepped every use of `.performer` in the Copy and
  Rip sources (only AudioExtraction.swift:204, :221 and a display line at AudioUX.swift:159) and the
  namingTokens default; grepped Tests/ for ripFileStem and MountedAudioCDReader (no hits). Not run.
- **Related:** SND-03, SND-08

### FEAT-05: The Depot's "Staged in burn queue" bar shows the current deck; its X can wipe the whole audio project

- **Where:** `Sources/KroutonApp/Features/Depot/DepotWorkspaceView.swift:172`,
  `Sources/KroutonApp/Features/Depot/DepotWorkspaceView.swift:218`,
  `Sources/KroutonApp/Shell/StateAndModels/Depot/StateStore+InternetArchive.swift:97`,
  `Sources/KroutonApp/Shell/StateAndModels/Depot/StateStore+DepotFeed.swift:143` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Build an Audio CD project, then open the Depot. Depot tasks keep the deck, so
  the bar shows track 1 as a staged image. Clicking "Unstage image" empties the deck and calls
  audioController.clearAll(), with no confirmation or undo. Also, a GET that finishes while the user
  is on a Data format switches the deck to the image slot under that view, hiding their files.
- **Evidence:** `if let stagedEntry = store.stagedFiles.first {` ... `store.clearStagedFiles()`; `if
  activeContentKind == .audio { audioController.clearAll() }`; stageDepotImage:
  `activateContentKind(.single(.imageBurn)); stagedFiles = [entry]`.
- **Suggested fix:** Show the bar only for the Depot item in the image slot, and remove just that
  slot's entry. On download completion, write into the image slot (otherKindFiles) without changing
  the active kind unless the user is on Burn Image or asked to jump.
- **Checked:** Read DepotWorkspaceView.swift:150-239, StateStore+ContentKinds.swift:1-100,
  clearStagedFiles, AudioProjectController.clearAll, stageDepotImage and its callers; checked
  ContentKindDeckTests (the test at :124 covers only clearing a data deck; nothing covers the Depot
  bar or a download finishing on another format). Not run.

### FEAT-01: Rip status is wrong both ways: a cut-short track passes as ripped, and an AccurateRip-verified track shows as Not Ripped

- **Where:** `Sources/AudioKit/Rip/MountedAudioCDReader.swift:236`,
  `Sources/AudioKit/Rip/MountedAudioCDReader.swift:248`,
  `Sources/AudioKit/Rip/MountedAudioCDReader.swift:259`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:383`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:263` (at
  `758e19f`)
- **Severity:** high (the analyst said critical) · data loss · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** A read error halfway through a scratched track, or a write error on a full
  disk, only breaks the loop. Any bytes already written count as success: the row gets a CRC, the
  banner says Ripped. Separately, after a successful AccurateRip check the status becomes "AR ✓ 12"
  or "AR ✗". RipTrackOutcome only recognizes the prefix "CRC ", so the results panel shows Ripped
  0/N, Not Ripped N. AccurateRip is on by default.
- **Evidence:** `if readErr != noErr || numFrames == 0 { break }`, `if writeErr != noErr { break }`,
  then only `guard bytesProcessed > 0`. `} else if status.hasPrefix("CRC ") {` versus `arStatus =
  result.confidence > 0 ? "AR ✓ \(result.confidence)" : "AR ✗"`.
- **Suggested fix:** Throw on any read or write error, and on end of file well short of the track's
  frame count; delete the partial file. Replace the status-string parsing with an outcome enum
  stored on RipTrackItem, and test it with the AccurateRip states. Show "no database entry"
  separately from "NOT accurate".
- **Checked:** Read MountedAudioCDReader.swift in full, the rip loop in
  CopyAndRipWorkspaceView+AudioExtraction.swift:114-302, RipTrackOutcome in
  CopyAndRipWorkspaceView.swift:371-398 and the row badge in
  CopyAndRipWorkspaceView+AudioUX.swift:165-172; grepped Tests/ and Sources/KroutonVerify for
  RipTrackOutcome, extractSingleTrack and MountedAudioCDReader (no hits). Swift could not be built
  or run here.
- **Correction:** Severity high, not critical: the truncation needs a fault (a read error surfaced
  by the mounted volume, or a write error such as a full disk), the source disc is untouched, and
  how cddafs reports a damaged sector to ExtAudioFileRead was not observable here (the write-error
  case does not depend on that). When the disc is in AccurateRip and every track was ripped, a
  truncated track would also end as "AR ✗" with "NOT accurate" in the log, which partly exposes it.
  The AccurateRip half is narrower than stated: the …
- **Needs:** a Mac with Xcode 27.2; a scratched audio CD to confirm how cddafs reports the error
- **Ask:** On macOS, does ExtAudioFileRead on a mounted audio CD return an error, a short read, or
  zero-filled frames for an unreadable sector?
- **Related:** SND-01

### FEAT-04: After swapping audio CDs without Scan, the new disc is ripped with the old disc's track list and lengths

- **Where:** `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:116`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:243`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:18`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:21`,
  `Sources/AudioKit/Rip/MountedAudioCDReader.swift:213` (at `758e19f`)
- **Severity:** high · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **Partly fixed in PR 120 (2027-01-02):** a changed disc is noticed before and during a rip. The album title and artist of the last disc still stay until they are edited or looked up.
- **How it happens:** Scan CD A, rip, press Eject (the snapshot is kept), insert CD B, press Rip
  Selected. B mounts at the same "/Volumes/Audio CD" paths. Reading stops at A's frame count, so
  longer tracks of B are truncated and extra tracks are missed, with success shown. Even after Scan,
  A's album title and artist stay, because they are replaced only when the title is empty or starts
  with "Audio CD".
- **Evidence:** `let snap = mountedCDSnapshot ?? MountedAudioCDReader.scanMountedAudioCD()`; `let
  maxAudioFrames = Int64(max(75, track.frameCount75fps)) * 588`; `if store.cdTextAlbumTitle.isEmpty
  || store.cdTextAlbumTitle.hasPrefix("Audio CD")`.
- **Suggested fix:** Rescan the TOC at rip start and stop if the disc ID differs from the one shown.
  Clear the snapshot and per-disc metadata (title, artist, composer, genre, year) on eject or when
  the disc ID changes.
- **Checked:** Grepped all uses of mountedCDSnapshot and all callers of rescanOpticalDiscForCopyTask
  across Sources/; read the scan function, the rip function and the reader. Not run; needs two CDs
  on a Mac to observe.
- **Correction:** Two corrections. (1) The silent case needs both discs to mount with the same file
  names, that is two unnamed discs ("/Volumes/Audio CD/N Audio Track.aiff"); if either has CD-Text
  names the paths differ and every track shows Read Error instead. (2) "Even after Scan, A's album
  title and artist stay" is true only when MusicBrainz has no match for B or the Mac is offline: the
  Scan button calls the lookup (fetchMetadata: true), which replaces title, artist and year on a
  match (AudioExtraction.swift:89-98). Without a …
- **Needs:** a Mac and two audio CDs to confirm
- **Related:** UX-04

### FEAT-06: Rip, extract and shrink delete or replace earlier good outputs; Stop leaves a partial video file

- **Where:** `Sources/AudioKit/Rip/MountedAudioCDReader.swift:177`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:274`,
  `Sources/VideoKit/OpticalDiscVolumeScanner.swift:312`,
  `Sources/VideoKit/OpticalDiscVolumeScanner.swift:333`,
  `Sources/VideoKit/OpticalDiscVolumeScanner.swift:361`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:122` (at `758e19f`)
- **Severity:** medium (the analyst said high) · data loss · confidence high · effort M
- **Status:** partly confirmed
- **Fixed in PR 120 (2027-01-02)**; the shrink part in PR 115.
- **How it happens:** Retry one track of a good rip: the old file is deleted before the source is
  opened (gone if the retry fails or is stopped), and Album.cue and Extraction.log are rewritten
  listing only that track. Two discs with the same label overwrite each other's videos. An oversize
  shrink replaces an existing Desktop ISO, then deletes the replacement. A stopped MPEG extraction
  keeps the truncated .mpg under its final name.
- **Evidence:** `if fm.fileExists(atPath: destURL.path) { try? fm.removeItem(at: destURL) }`;
  `cueLines` holds only this run; `try? FileManager.default.removeItem(at: isoURL)` runs after
  `buildOpticalISOImage` has already committed over the old file.
- **Suggested fix:** Use OutputFileReplacement for tracks and video titles, commit only on success,
  and pick a free folder or name on collision. Merge or skip the .cue/.log on partial rips. Check
  the DVD-5 size on the staged file before committing.
- **Checked:** Read the reader, the rip loop, OpticalDiscVolumeScanner.swift:295-447 and the whole
  of CopyAndRipWorkspaceView+VideoUX.swift; confirmed the single-track entry points by grep; checked
  `git show --stat 758e19f`. Not run.
- **Correction:** Severity medium, not high. Every case needs a second run onto the same names, and
  all outputs can be made again from the disc or the source folder. Replacing a file of the same
  name on a successful re-rip is ordinary behavior; the defects are the ordering (delete first, so a
  failed or stopped retry loses the earlier file), the .cue/.log reduced to one track, the
  part-written .mpg left under its final name, and the replace-then-delete of a Desktop ISO. The
  last one is rare: the shrink already refuses an oversize …
- **Already recorded:** PR 112 covered saving images; these outputs are not covered
- **Related:** DRV-06, FEAT-08, SND-06

### FEAT-08: Stop does nothing during a DVD shrink, image build or MKV remux, and leaving Copy forgets a running rip

- **Where:** `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:80`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:170`,
  `Sources/VideoKit/OpticalDiscVolumeScanner.swift:358`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:111`,
  `Sources/KroutonApp/Shell/Workspace/MainWorkspaceView.swift:244` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Stop appears whenever isRippingCD is true, but the shrink task never reads the
  token and ffmpeg is not terminated; the work runs for its full time and then reports success. Rip
  state lives in view @State, so switching to Burn or Depot destroys it: work continues with no
  progress or Stop, and returning allows a second run on the same outputs. Global Abort has no
  handler for these jobs.
- **Evidence:** The shrink `Task.detached` never references `token`; `remuxTitleToMKV` ends in
  `process.waitUntilExit()` with no cancel parameter; `@State var isRippingCD`; `case .copy:
  CopyAndRipWorkspaceView(...)` inside a `switch`.
- **Suggested fix:** Move rip and extract jobs into an @Observable controller on the store, as
  AVCHDController does. Pass a cancellation to the shrink, hdiutil and ffmpeg processes, and
  register it with driveController.addAbortHandler.
- **Checked:** Read CopyAndRipWorkspaceView+VideoUX.swift in full, the view's state and Stop
  buttons, remuxTitleToMKV and buildISOImage, and MainWorkspaceView.swift:229-262; grepped
  Sources/KroutonApp for addAbortHandler; grepped dev-notes/open-questions.md and CHANGELOG.md
  (CHANGELOG.md:107 and the Q21 notes cover Abort for burns, image builds and a queue card's rip,
  not these workspace jobs). Not run, so the loss of @State on leaving the view rests on SwiftUI's
  documented behavior for a view removed from a switch.
- **Correction:** "Runs for its full time and then reports success" is right for the shrink and the
  image build. For MKV extraction Stop is delayed, not ignored: the loop checks the token before
  each title (VideoUX.swift:170), so the current title's ffmpeg run finishes, later titles are
  skipped and the banner says "Canceled video extraction." (:204-205); with one title that is the
  whole job. For a second audio rip started after returning to Copy, the two runs do not write at
  once: extractSingleTrack holds a process-wide lock …
- **Needs:** a Mac with Xcode 27.2
- **Related:** FEAT-06, UX-03, UX-06, VID-06
