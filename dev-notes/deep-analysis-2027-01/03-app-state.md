# Deep analysis, January 2027: App state: burning, projects, preferences and services

Part of [`README.md`](README.md). Read at `758e19f`; line numbers drift as the code changes.
Each finding was written by one AI agent from reading the code. **Status** says how far it has been
checked since: "not verified" means nobody else has looked yet; "confirmed" and "partly confirmed"
mean a second agent tried to refute it from the code and could not; "confirmed twice" means a third
agent re-derived it from scratch. None of this was run on a Mac.
Answer by id: Confirmed, Rejected (with the line that rules it out) or Unclear.

## App state for burning

What was read: App state for burning at commit 758e19f: StateStore and its burn, deck and
destination extensions, Run All and single-card execution, the burn pool, PreparedBurnCache,
BurnSetController, RescueController and AVCHDController. All 28 in-scope files were read in full and
the callees that matter (DriveController busy model, BurnPool, BurnCoordinator, ImageFileSink,
SpoolServerClient burn path, the rack and card views) were checked by excerpt. Everything below
comes from reading source; nothing was built or run.

- **Not covered:** Sources/KroutonVerify suites were not read, so I do not know which of these paths
  krouton-verify already exercises; the test-gap finding is about Tests/ only (file list plus grep);
  Callees outside the scope list (DriveKit, BurnKit, NetworkSpool, ImageKit, RescueKit, the views)
  were checked by excerpt only, not read in full; StateStore extensions outside the scope list
  (labels, audio, depot, session save) were not read, apart from 9 lines of
  StateStore+LabelExport.swift; dev-notes/open-questions.md and CHANGELOG.md were not read in full;
  only the Q13 and Q21 entries and the known-issues digest were consulted
- **Could not be run here:** Nothing was executed: no swift build, swift test or swift run
  krouton-verify (no Mac or Swift toolchain here), no burner or disc tests, and no cargo or Python
  checks. Every finding is traced from source text only and none was reproduced.

Worth keeping as it is:

- Physical burns and image sets work from a PlannedBurnDisc/BurnFormatChoice snapshot taken at plan
  time, so format, label and files cannot drift during preparation
  (StateStore+PlannedBurnDisc.swift, StateStore+PhysicalBurn.swift).
- Disk reads run off the main actor and return Sendable results (StateStore+DiskReads.swift), and
  staging is serialized through one stagingTask with task-changed checks.
- Image writers build beside the target and move into place, so a failed or canceled run keeps the
  earlier file (OutputFileReplacement, UDFImageWriter.swift:79-84).
- The busy and abort plumbing for local work is consistent: counted beginDriveWork/releaseDriveWork,
  abort handlers, and a pool ticket is returned when a burn stops before writing.
- Decision logic sits in small pure helpers with tests (DiscImageSet, BurnSpeed,
  sectorCopyDestination, reconcileUniqueDriveAssignments), which is the seam the missing tests can
  reuse.

### BRN-01: Sector copy and rescue empty or wrongly resume an existing image of the same name

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:46`,
  `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:120`,
  `Sources/RescueKit/DiscRescuer.swift:30`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:53`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+SectorCopyCard.swift:20` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort M
- **Status:** confirmed
- **Fix:** Fixed in PR 115 (2027-01-02): `RescueDestination`, `FreeFileName`, and `OutputFileReplacement` prevent overwriting or wrongly resuming another disc's image.
- **How it happens:** Duplicate Disc names the image after the volume label on the Desktop; the Copy
  queue's image card and the Rescue workspace also reuse a fixed name. Copy disc A labeled
  DVD_VIDEO, then disc B with the same label. B's size differs from A's map, so `resuming` is false
  and ImageFileSink truncates A's finished image to zero, with no question asked. An existing .iso
  that has no .map beside it is emptied the same way. If B reports the same size (for example two
  formatted rewritable discs), A's finished map is resumed instead: nothing is read and A's image is
  reported as the copy of B; a partial map yields an image mixing both discs.
- **Evidence:** `let resuming = previous?.totalBytes == totalBytes` (RescueController.swift:120) and
  `if !keepingExistingData { try handle.truncate(atOffset: 0) }` (DiscRescuer.swift:30). The map's
  only identity is the byte count; start() has no confirmation step.
- **Suggested fix:** Before opening the sink, if the image exists and the run is not a resume,
  refuse with a report or pick a free name ("Name 2.iso"). Store a disc fingerprint (for example a
  SHA-256 of the first sectors) in the mapfile and require it, not only the size, to resume. Add a
  RescueController test with a fake SectorSource.
- **Checked:** Read RescueController, ImageFileSink, DiscRescuer.run, the Duplicate Disc branch and
  its button (CopyAndRipWorkspaceView.swift, 'Duplicate to .ISO'), and the sector-copy card. Grepped
  open-questions, CHANGELOG and the manual: not recorded. Manual chapter 7 documents resuming by the
  same name, which any fix must keep. Not run.
- **Needs:** a Mac with Xcode 27.2
- **Related:** FEAT-02, PROJ-06, UX-02, UX-03, UX-06, VID-01, VID-05

### BRN-02: A network burn never marks the drive controller busy, so a second click starts a duplicate run and Abort never appears

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:38`,
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:64`,
  `Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView.swift:110`,
  `Sources/KroutonApp/Shell/App/WorkspaceCommands.swift:178`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:101` (at `758e19f`)
- **Severity:** high · wrong result · confidence medium · effort M
- **Status:** confirmed
- **How it happens:** `runNetworkBurn` and `runNetworkFolderBurn` never call `beginDriveWork` or
  `beginPreparingBurn`; `isBusy = true` is set only at DriveController+BurnPreparation.swift:118,
  +BurnSession.swift:132 and +EraseSession.swift:116. While files are prepared, the image is built
  and uploaded and the server burns, `driveController.isBusy` stays false. The rack's main button
  keeps its start title and Cmd-B stays enabled. A second click passes the only guard and starts a
  second preparation, upload and server job for the same disc. The button never turns into Abort, so
  preparation and upload cannot be stopped from it.
- **Evidence:** `if driveController.isBusy { driveController.abortActiveBurn(); return }` is the
  only guard (DestinationExecution.swift:64-67); the button shows `driveController.isBusy ?
  KroutonL10n.tr("ABORT OPERATION") : store.primaryActionTitle`; the spool client sets only
  `isSpoolingImage = true`.
- **Suggested fix:** Hold `beginDriveWork`/`releaseDriveWork` around the whole network run and
  register an abort handler that cancels preparation and calls `SpoolServerClient.cancelJob`. Add a
  test with a stub client showing a second `executeDestinationQueue` during a network run does not
  start another.
- **Checked:** Grepped every isBusy assignment and begin/releaseDriveWork caller. Read NetworkBurn,
  burnUpload, the upload event handler, startUpload, the rack button, DestinationCardView buttons
  and the Cmd-B command. Not run.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** NetworkSpool analyst: what happens on two overlapping burnUpload calls? `uploadWaiter`
  and `telemetryTarget` are single slots (SpoolServerClient.swift:53,
  SpoolServerClient+Burn.swift:99 and :139) and I saw no guard in lines 95-103. Also: does anything
  hold a sleep assertion during a spool? BurnSetController.swift:231-232 says the drive controller's
  busy flag holds it.
- **Related:** BRN-03, BRN-07, NET-04

### BRN-04: Editing a multi-disc data deck between discs is not noticed by the burn pool; remaining discs use the new plan or the set is silently re-dealt

- **Where:**
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+SpannedDestinations.swift:137`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+PlannedBurnDisc.swift:93`,
  `Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView.swift:84`,
  `Sources/BurnKit/BurnPool.swift:74` (at `758e19f`)
- **Severity:** medium · wrong result · confidence medium · effort M
- **Status:** confirmed
- **How it happens:** `syncBurnPoolTickets` runs only on changes of disc labels, the audio project,
  `availableDrives` and card kinds, not of `stagedFiles`. Three-disc set, disc 1 burned; remove or
  move a file so the plan still has three discs with the same labels. If disc 2 is claimed before
  another trigger, `plannedDisc` accepts it (it checks only `plan.discs.count == total`) and builds
  disc 2 from the new plan; a file that shifted onto disc 1's number is on no disc. If a drive
  change comes first, the byte estimates differ, the pool is refilled and the completed count
  resets, so disc 1 is dealt again without a message.
- **Evidence:** `guard plan.discs.count == total, let disc = plan.discs.first(where: { $0.number ==
  number })` (PlannedBurnDisc.swift:93-94); `guard planKey != burnPoolPlanKey || poolIsEmpty else {
  return }` then `withBurnPool { $0.fill(with: allTickets) }`; fill sets `completedTicketCount = 0`.
  Not checked: whether deck edits are blocked between discs.
- **Suggested fix:** Freeze each disc's file list (or a hash of it) in its ticket when dealt and
  have `plannedDisc` refuse with "the set changed" when it differs. When a started set's plan key
  changes, ask before refilling instead of resetting the done count silently.
- **Checked:** Read SpannedDestinations, BurnPool.fill, plannedBurnDisc/plannedDisc, dataDiscPlan,
  DiscPlanner.plan and the rack's onChange handlers. Grepped for other sync callers (only
  setPoolTotalCopies and poolAllConnectedBurners). Not recorded: open-questions Q31 says a plan
  changed after dealing is refused, but only a changed count is. Not run.
- **Needs:** a Mac with Xcode 27.2
- **Related:** ACD-02, RACK-02

### BRN-05: Run All runs a stale copy of a card after waiting for the drive

- **Where:**
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:93`,
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:190`,
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:206`
  (at `758e19f`)
- **Severity:** medium · wrong result · confidence medium · effort S
- **Status:** confirmed
- **How it happens:** The loop reads the card once, then `waitForDrive` sleeps in 1-second steps
  while an Auto-Load copy run holds the drive or the controller is busy, which can last for many
  copies. Each pass starts from `var target = card`, the value captured before the wait, and that
  value is what runs. Changes made to the card during the wait (simulate, verify, speed, copies,
  drive, image path) are ignored, and a card removed from the queue meanwhile still runs. The
  comment above the loop says "Each card is read as it is when its turn comes".
- **Evidence:** `guard let card = destinationQueue.first(where: { $0.id == id }) else { continue }`
  then `guard let target = await waitForDrive(card, ...)`; inside: `while ... { var target = card
  ... return target }`. Not checked: which card controls stay enabled during the wait.
- **Suggested fix:** Inside the `waitForDrive` loop re-read the card by id from `destinationQueue`
  on every pass (return nil or skip if it is gone) and apply only the free-drive substitution on
  top. Add a test that edits a card while a fake copy run holds the drive.
- **Checked:** Read executeDestinationQueue, waitForDrive, runTargetDestination, runPhysicalBurn,
  claimPoolTicket, BurnPool.claim and the disabled modifiers in the card views (Remove at
  DestinationCardView.swift:216-220 has none). Not run.
- **Needs:** a Mac with Xcode 27.2
- **Related:** BRN-06

### BRN-07: No unit tests for Run All, the burn pool sync, the prepared-burn cache, network burns or the three controllers

- **Where:**
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:60`,
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+SpannedDestinations.swift:108`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/PreparedBurnCache.swift:93`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:212`,
  `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:46` (at `758e19f`)
- **Severity:** medium · test gap · confidence high · effort L
- **Status:** confirmed
- **How it happens:** Tests/KroutonAppTests covers card settings, drive reassignment, image sets,
  the sector-copy destination and format snapshots, but a grep of Tests/ finds no reference to
  `executeDestinationQueue`, `waitForDrive`, `syncBurnPoolTickets`, `PreparedBurnCache`,
  `runNetworkBurn`, `BurnSetController`, `RescueController` or `AVCHDController`. The sequencing
  logic where the findings above sit (wait, re-deal, resume, busy state) is therefore unguarded
  against regressions in swift test. Whether krouton-verify suites cover any of it was not checked.
- **Evidence:** `grep -rn "syncSpannedDestinations\|hardwareOrPath" Tests/KroutonAppTests` returns
  only DestinationCardSettingsTests.swift:40-43; the folder has no file named for Run All, the pool,
  the cache, rescue, AVCHD or network burns.
- **Suggested fix:** Add tests at the existing seams: `PreparedBurnInputs` equality and `reusable`,
  the pool plan key and refill, `waitForDrive` with a fake copy run, RescueController resume and
  overwrite with a scripted SectorSource, and a stub SpoolServerClient for the network path.
- **Checked:** Grepped Tests and Sources/KroutonVerify for all the listed symbols plus
  ImageFileSink, .rescue and .avchd. Did not run the tests.
- **Needs:** a Mac with Xcode 27.2
- **Related:** BRN-02, DATA-02, RACK-02

### BRN-03: Network burns and Blu-ray image building read the live deck and format after long awaits instead of the burn's snapshot

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:55`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:80`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:129`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+PhysicalBurn.swift:263` (at `758e19f`)
- **Severity:** medium · wrong result · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** (a) Network: after `await burnInputFiles()` (line 38, minutes for MP3, PAR2 or
  UDF work, during which the app is not busy) lines 55, 80 and 81 read `activeBurnSupport`,
  `discVolumeTitle` and `networkDiscFamilies` live. Switching format or retitling meanwhile changes
  the label and the disc family requested for files already prepared for the old format. (b) Both
  paths: `bluRayVideoRoot()` reads the live `stagedFiles`; if it returns `.failure` then (BDMV
  folder removed or deck changed), the `if ... case .success` falls through and the snapshot files
  are burned as a plain data disc or hybrid ISO and reported as success.
- **Evidence:** `if disc.format.support == .bluRayVideo, case .success(let root) = await
  bluRayVideoRoot() {` (PhysicalBurn.swift:263) has no else; network passes `at: image, label:
  discVolumeTitle, ... needs: networkDiscFamilies` (NetworkBurn.swift:80-81). Not checked: whether
  an earlier refusal covers every failure of bluRayVideoRoot.
- **Suggested fix:** Capture `BurnFormatChoice`, the label and the disc families at the top of
  `runNetworkBurn`, as `PlannedBurnDisc` does for physical burns. Turn the Blu-ray branch into
  `guard case .success` with a refusal report, and pass `disc.files` and `disc.volumeLabel` into
  `bluRayVideoRoot`/`buildBluRayImage`.
- **Checked:** Read runNetworkBurn and runNetworkFolderBurn, burnInputFiles, burnRefusal,
  bluRayVideoRoot, runPhysicalBurn and preparePhysicalBurn. The Disc Image File path
  (StateStore+DiscImageSet.swift:127-130) already handles .failure by throwing. Not run.
- **Correction:** The larger risk is in (a): during a long MP3 or PAR2 preparation, switching to
  Blu-ray Video swaps stagedFiles to the video deck. Line 55 then sees .bluRayVideo and, if that
  deck holds a BDMV folder, builds and sends that other deck instead of the prepared files. Treat
  (b) as a defensive guard fix.
- **Needs:** a Mac with Xcode 27.2
- **Related:** ARCH-05, BRN-02, PERF-02

### BRN-06: Run All keeps only the last card's report, and label cards post a notification built from another job's report

- **Where:**
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:117`,
  `Sources/KroutonApp/Shell/StateAndModels/Label/StateStore+LabelExport.swift:110`,
  `Sources/KroutonApp/Shell/Workspace/MainWorkspaceView.swift:73` (at `758e19f`)
- **Severity:** medium · user experience · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** `completionReport` is one optional shown as a sheet. Run All goes on after a
  failed card and every card overwrites it, so with burner, image and network cards an early failure
  is replaced by a later success and the user sees only the last outcome. The per-card `defer`
  builds the finished notification from whatever `completionReport` holds. Label cards never set one
  (`executeLabelDestinationExport` only sets a status banner), so their notification repeats the
  previous card's title and result, or says "Mastering Task Complete" when the export itself failed.
- **Evidence:** `let rep = driveController.completionReport; let ok = rep?.isSuccess ?? true`
  (DestinationExecution.swift:118-119); label export is only
  `self.labelWorkspace.transientStatusBanner = exportDiscLabel(...)`. I saw no reset of the report
  in lines 113-127; not checked whether it is cleared earlier in the function.
- **Suggested fix:** Have each card return its own outcome (label export included) and use that for
  its notification. For Run All, collect the outcomes and show one summary report listing every
  card, with failures first.
- **Checked:** Read runTargetDestination, the label export, the sheet binding
  (MainWorkspaceView.swift:73-77) and NotificationPoster.dispatchEvent and its request identifier.
  Grepped every completionReport assignment. Not run.
- **Correction:** An earlier card's failure is lost from the report sheet but still posted as its
  own notification (when banners are on and permitted, in a bundled app). The false notification
  after a label card is the clearer defect. The suggested fix works.
- **Needs:** a Mac with Xcode 27.2
- **Related:** BRN-05

### BRN-08: AVCHD checks disc capacity only after replacing the earlier image, then deletes it

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Workspaces/AVCHDController.swift:89`,
  `Sources/KroutonApp/Shell/StateAndModels/Workspaces/AVCHDController.swift:94` (at `758e19f`)
- **Severity:** low · data loss · confidence medium · effort S
- **Status:** partly confirmed
- **Fix:** Fixed in PR 116 (2027-01-02): `AVCHDController.saveImage` chooses a free name, builds beside it, and commits only after the capacity check passes.
- **How it happens:** The image path is the output folder plus the project name (default "HD
  Video"). Make "HD Video.iso" from a project that fits. Later add clips under the same name so the
  result is too long for the disc. `UDFImageWriter.build` writes the whole image (up to tens of GB)
  and commits it over the earlier file; only then is the size compared with the capacity, and on
  failure the file at that path is removed. The user gets the "too long" error and the earlier,
  valid image is gone. A successful second run also replaces the earlier image without asking.
- **Evidence:** `guard Int64(built.sectors) * 2048 <= capacity else { try? fm.removeItem(at: image);
  throw AVCHDError.tooLong(...) }` comes after `UDFImageWriter.build(folder: disc.root, output:
  image, ...)`; the commit-by-replacement in UDFImageWriter.swift:79-84 was seen by excerpt only.
- **Suggested fix:** Compare the authored folder's size (plus UDF overhead) with the capacity before
  calling `UDFImageWriter.build`, or build to a temporary name and move into place only after the
  check passes. If the target exists, say so or pick a free name.
- **Checked:** Read AVCHDController.make, AVCHDAuthoring.author and fittingBitrate, and
  UDFImageWriter.build. Checked that probe does not throw. Not run.
- **Correction:** Deleting the earlier image needs an encoder overshoot or a source whose duration
  ffprobe cannot read (duration stays 0, so the bit rate is planned too high). Adding too many clips
  alone does not do it. The second point holds: a successful rerun under the same name replaces the
  earlier image without asking. The fix is to check size before commit, or to build to a temporary
  name and move it only after the check passes.
- **Needs:** a Mac with Xcode 27.2

## Projects, preferences, Depot, services, app shell and command line

What was read: Read all 43 files of the app-state area in full (project files and session restore,
preferences, the Depot and Internet Archive, storage/iCloud/sound/system services, App Intents and
widget bridge, the app shell entry points, AppKitBridge and the command line), plus the out-of-scope
lines needed to trace each finding. The main weaknesses in the public part are .krut files not
opening from Finder and gaps around quit, sleep and saving the session; the others are in the
private report. Nothing was built or run; all findings are from source reading.

- **Not covered:** Tests/KroutonAppTests: files were listed and grepped for type names only, not
  read; test-gap statements rest on those greps; Out-of-scope callers (DriveKit burn staging,
  RescueController, SessionStore, RunLock, OpticalDiscVolumeScanner, DiscImageInspector+Archives,
  XcodeHost/Info.plist, the two JSON schemas) were read only at the lines cited, not in full;
  dev-notes/open-questions.md was grepped for related terms, not read; an item could be recorded
  there under wording I did not search for; Localizable.xcstrings was not checked; 'unlocalized'
  means the string is assigned as a plain Swift literal without KroutonL10n.tr; The widget extension
  (XcodeHost/Widgets) was only grepped; Whether the …
- **Could not be run here:** No Swift toolchain here: `swift build`, `swift test`, `swift run
  krouton-verify` and the three Python check scripts were not run. Nothing was tried on a Mac, so
  these remain unconfirmed by execution: a crafted Depot manifest with `download.file` containing
  `../`; a .krut whose source `name` contains `../` followed by a burn or image save; a .krut with
  `byteSize` 9223372036854775807; double-clicking a .krut in Finder with the Xcode-built app; Cmd-Q
  within about 1.6 s of an edit; idle sleep and …
- **Security:** 4 findings from this part (PROJ-01, PROJ-02, PROJ-03, PROJ-05) are in the private
  report, not here (see `SECURITY.md`)

Worth keeping as it is:

- Depot images are verified twice by SHA-256 (the download and the extracted image) and cached under
  a checksum-bearing folder (DepotFeed.swift:251-311); the Internet Archive path checks for HTTP 200
  before caching (StateStore+InternetArchive.swift:26-29).
- Project loading drops unknown destination kinds rather than mapping them to a burner
  (ProjectFile.swift:121-123), and relative paths are screened by `KrutSecurity.isSafeRelativePath`
  (OpticalCore KrutProject.swift:83-88).
- Eject and erase go through one drive-action gate shared by the menu, the cards, Settings and the
  App Intent (WorkspaceCommands.swift:227-241, KroutonAppIntents.swift:57), so a Shortcut cannot
  eject a drive that is in use.
- Session restore is careful: file lookups run off the main actor, saves are chained in order, a
  restore in progress is not saved over, and RunLock breaks crash loops by asking before restoring
  (CrashRecoveryController.swift:133-157, Persistence/RunLock.swift:131-143).
- Storage & Reset deletes only fixed app-owned folders, keeps deck files and resumable set images,
  and its file-touching actions are disabled while drives, sets, rescue, AVCHD builds or downloads
  are active (StorageAndReset.swift:53-58); preferences use injectable stores with tests.

### PROJ-04: A .krut opened from Finder is put on the deck as a file instead of being opened as a project

- **Where:** `Sources/KroutonApp/Shell/App/AppKitBridge.swift:209`,
  `Sources/KroutonApp/Shell/StateAndModels/Deck/StateStore+StagingAndCatalog.swift:193`,
  `XcodeHost/Info.plist:83` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** The Xcode app's Info.plist claims the `app.krouton.project` document type
  (extension `krut`), so Finder offers Krouton for double-clicks and Dock drops.
  `application(_:open:)` sends every URL to `stageOpenedFiles`, which special-cases only disc images
  (`opensAsDiscImage`) and otherwise appends the file to `stagedFiles`. The project's deck, label
  and queue are not loaded; the JSON file itself sits on the current deck and would be burned with
  it. The manual tells users to keep layouts as .krut files, so this is the expected way back in.
- **Evidence:** AppKitBridge.swift:211 `WindowRouter.shared.store.stageOpenedFiles(urls)`;
  StateStore+StagingAndCatalog.swift:204-205 appends every entry not already staged;
  `opensAsDiscImage` (:216-218) lists iso, dmg, cdr, bin, cue, mds, nrg only.
- **Suggested fix:** In `application(_:open:)`, split the URLs: pass those with extension `krut` to
  the existing project-opening path (`openProjectFile`), and the rest to `stageOpenedFiles`. Add a
  test on the split helper.
- **Checked:** Grepped Sources and XcodeHost for openProjectFile, onOpenURL, handlesExternalEvents
  and DocumentGroup (no other handler). Checked NSApplicationDelegateAdaptor at KroutonApp.swift:11
  and the document types in XcodeHost/Info.plist.
- **Needs:** A Mac with the XcodeGen project built: double-click a saved .krut and watch the deck.
- **Related:** CONC-05, PROJ-06, PROJ-08

### PROJ-06: The sleep hold and the Quit guard cover drive-controller jobs and multi-disc sets only, not a disc rescue, AVCHD build or download

- **Where:** `Sources/KroutonApp/Shell/App/AppKitBridge.swift:165`,
  `Sources/KroutonApp/Shell/App/AppKitBridge.swift:187`,
  `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:50`,
  `Sources/KroutonApp/Shell/Services/Storage/StorageAndReset.swift:56`,
  `Sources/KroutonApp/Shell/Services/System/PowerAndBurnAssertion.swift:8` (at `758e19f`)
- **Severity:** medium · reliability · confidence medium · effort M
- **Status:** confirmed
- **How it happens:** `bindBurnTelemetryAndPowerGuard` takes the no-idle-sleep activity only when
  `dm.isBusy` or a multi-disc set is active, and `applicationShouldTerminate` refuses Quit for the
  same two cases. A rescue claims its drive through `holdDrives(..., for: .rescue)`, and the app
  tracks `store.rescue.isRunning`, `store.avchd.isRunning` and Depot downloads separately from
  `dm.isBusy` (StorageAndReset.isBusy lists them side by side). So during an hours-long rescue of a
  damaged disc the Mac may idle-sleep, and Cmd-Q ends the rescue, an AVCHD build or a download with
  no warning. A grep of Sources found no other sleep assertion (`beginActivity` elsewhere only in
  BurnSetController.swift:233; no `IOPMAssertion`).
- **Evidence:** AppKitBridge.swift:165-169 `if dm.isBusy { PowerAndBurnAssertion.shared.acquire(...`
  … `} else if isMultiDiscSetActive {`; :205-206 `PowerAndBurnAssertion.shared.releaseAssertion()` /
  `return .terminateNow`. PowerAndBurnAssertion's doc comment says it covers a burn, image master or
  extraction.
- **Suggested fix:** Give the app one 'long work is running' predicate (reuse
  `StorageAndReset.isBusy(store)` or move it to the store) and use it for both the sleep hold and
  the Quit guard, with a message naming the task. Keep the Dock badge on burns only if preferred.
- **Checked:** Grepped the whole repository for beginActivity and IOPMAssertion (only
  PowerAndBurnAssertion and BurnSetController). Grepped isBusy = true (burn preparation, erase and
  burn session only) and RescueController and AVCHDController for busy or assertion calls. Checked
  dev-notes and CHANGELOG: Q30 and CHANGELOG line 58 cover burns and display sleep only.
- **Needs:** Confirmation from the rescue code that a running rescue leaves `dm.isBusy` false and
  holds no assertion of its own; a Mac run with a short display-sleep/idle-sleep setting during a
  rescue.
- **Ask:** Rescue analyst: does the rescue set `dm.isBusy` or hold an idle-sleep assertion, and can
  an interrupted rescue resume from a saved map? Network analyst: do Krouton Server uploads set
  `dm.isBusy`?
- **Already recorded:** Q25/Q30 decided that the display may sleep during burns; this is idle system
  sleep and Quit during non-burn long tasks, which those notes do not cover as far as my greps show.
- **Related:** BRN-01, DATA-02, DATA-07, FEAT-02, PROJ-04, PROJ-08, VID-01

### PROJ-07: The Shortcuts 'Build Hybrid ISO' action replaces any file at the typed output path without confirmation, against the intents' stated policy

- **Where:** `Sources/KroutonApp/Shell/Services/SystemSurfaces/KroutonShortcutsIntents.swift:146`,
  `Sources/KroutonApp/Shell/Services/SystemSurfaces/KroutonAppIntents.swift:9`,
  `Sources/VideoKit/OpticalDiscVolumeScanner.swift:396`,
  `Sources/KroutonApp/Shell/CLI/CLIRunner.swift:191` (at `758e19f`)
- **Severity:** low (the analyst said medium) · data loss · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** `KroutonBuildHybridISOIntent` takes free-text `sourceFolderPath` and
  `outputISOPath` and calls `buildOpticalISOImage`, which begins an `OutputFileReplacement` for the
  output URL, so an existing file there is replaced when the build succeeds. The intent asks for no
  confirmation and does not check the extension or that the output is outside the source folder. The
  app is not sandboxed, so any user-writable file can be the target of a shortcut step, including a
  shared shortcut the user imported. The CLI `iso` command has the same behavior for its default
  `~/Desktop/KROUTON_DISC.iso`. The disc-image card in the app does run a path refusal check first.
- **Evidence:** KroutonAppIntents.swift:9-10 comment: "They only read status or eject, never start a
  burn"; OpticalDiscVolumeScanner.swift:396-402 `OutputFileReplacement.begin(replacing:
  [outputISOURL])` with the note that an existing image stays only if the build fails.
- **Suggested fix:** In the intent's `perform`, call
  `OutputFileReplacement.refusal(forOutputPath:defaultExtension:)` as `DiscImageSet.pathRefusal`
  does, and `requestConfirmation` when the output file exists. In the CLI, refuse an existing output
  unless a `--force` flag is given. Correct the policy comment.
- **Checked:** Read the intent, buildOpticalISOImage, OutputFileReplacement (begin, commit, place,
  refusal), CLIRunner's iso case and the image path in DiscOperations. Grepped the destination and
  burn code and the manual for an overwrite confirmation and found none.
- **Correction:** Drop the suggestion to call refusal(), since it already runs and does not protect
  existing files. What remains is a low-severity choice: confirm before replacing in the intent, and
  perhaps --force in the CLI. The "never start a burn" comment is about spending blanks. Only its
  "only read status or eject" wording is inaccurate for the ISO intent. A folder as output is
  already refused.
- **Needs:** A check of what `OutputFileReplacement.begin` itself refuses (I read only lines 389-429
  of the caller); a Mac run of the shortcut over an existing file.

### PROJ-08: The saved session is not flushed when the app quits, so an edit made just before Cmd-Q is missing after relaunch

- **Where:** `Sources/KroutonApp/Shell/App/AppKitBridge.swift:205`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:46`,
  `Sources/KroutonApp/Shell/StateAndModels/StateStore.swift:231`,
  `Sources/Persistence/SessionStore.swift:121`, `Sources/Persistence/SessionStore.swift:142` (at
  `758e19f`)
- **Severity:** low (the analyst said medium) · reliability · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** A change schedules a session save after 0.6 s in
  `StateStore.scheduleSessionSave`, and `SessionStore.scheduleSave` waits another 1 s before
  writing. `SessionStore.flushNow` is documented for the will-terminate hook and before a burn, but
  its only caller is the resign-active observer, which runs in an async Task fed by a scenePhase
  change. `AppDelegate` has no `applicationWillTerminate`, and `applicationShouldTerminate` returns
  `.terminateNow` without flushing. Quitting within about 1.6 s of adding files or editing the queue
  exits with the save still pending; the `atexit` handler marks the run clean, so the next launch
  silently restores the older session.
- **Evidence:** SessionStore.swift:142 comment: "Call from the will-terminate hook and before
  starting a burn."; AppKitBridge.swift:205-206 `PowerAndBurnAssertion.shared.releaseAssertion()`
  then `return .terminateNow`, with no save call on the path.
- **Suggested fix:** In `applicationShouldTerminate`, when quitting is allowed, return
  `.terminateLater`, run `saveCurrentState` plus `flushNow()` in a Task with a short timeout, then
  call `reply(toApplicationShouldTerminate: true)`. Also call `flushNow()` when a burn starts, as
  the comment says.
- **Checked:** Grepped Sources for flushNow, applicationWillTerminate, willTerminate and atexit.
  Read CrashRecoveryController, SessionStore.scheduleSave and flush, scheduleSessionSave and the
  scenePhase posting in WindowRouter.swift:82-85. Q24 has no entry about a flush at quit. The
  quit-and-relaunch behavior was not run.
- **Correction:** Only edits made in roughly the last 1.6 to 1.9 s before quitting are lost. They
  are deck, label or queue arrangement in the autosaved session, not source files or discs, so this
  is minor. The proposed terminateLater fix fits the rules, since AppKitBridge.swift is where Quit
  handling lives.
- **Needs:** A Mac run: add a file, press Cmd-Q at once, relaunch. A SessionStore test that a
  pending save is written by flushNow already exists or is easy to add.
- **Already recorded:** Q24 (session saves; 'mostly settled') covers ordering and main-thread work,
  not the missing flush at quit.
- **Related:** CONC-05, CORE-05, PROJ-04, PROJ-06, SET-01, TEST-07, VFY-05
