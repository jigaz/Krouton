# Deep analysis, January 2027: OpticalCore, Persistence, DriveKit, BurnKit and ImageKit

Part of [`README.md`](README.md). Read at `758e19f`; line numbers drift as the code changes.
Each finding was written by one AI agent from reading the code. **Status** says how far it has been
checked since: "not verified" means nobody else has looked yet; "confirmed" and "partly confirmed"
mean a second agent tried to refute it from the code and could not; "confirmed twice" means a third
agent re-derived it from scratch. None of this was run on a Mac.
Answer by id: Confirmed, Rejected (with the line that rules it out) or Unclear.

## OpticalCore and Persistence

What was read: I read all 38 files of Sources/OpticalCore and Sources/Persistence in full, then
followed eight call paths into BurnKit, DriveKit and KroutonApp with Grep and short reads to see how
the code is used (session restore, burn refusal, the .cdi burn, the hex inspector, the burn pool).
Tests were grepped for names and assertions only. Nothing Swift was built or run; one claim (the
SHA256SUMS line format) was checked with GNU sha256sum 9.4 and Perl shasum in the scratch directory.

- **Not covered:** Tests/OpticalCoreTests/ and Tests/PersistenceTests/: grepped for test names and
  assertions only, as the brief asked; one test was read in part; Callers outside the scope were
  followed by Grep and short reads only, so statements about KroutonApp, BurnKit and DriveKit rest
  on the lines cited, not on whole files; How the open panel and the drop target consume
  FormatSpec.allowedFileExtensions was taken from its doc comment (FormatCatalog.swift:240), not
  traced in the views
- **Could not be run here:** No Swift toolchain here, so swift test and swift run krouton-verify
  were not run. With one I would have run: a unit test of SpanManifest.rootChecksumFiles with a '%'
  in a name; ConsoleDiscIdentifier.identify(url:) on a real audio-then-data .cdi;
  SectorInspector.readSectorHexDump(lba: 1 &lt;&lt; 53) to see the trap; DiscJugglerImage.read on a
  sparse file with a forged tail; two Krouton processes against one Sessions folder;
  SessionStore.resolve against 64 or more references on an unreachable SMB mount …
- **Security:** 1 finding from this part (CORE-06) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- FormatID.contentKind (ContentKind.swift:44-56) and FormatID.burnSupport
  (FormatBurnSupport.swift:45-117) are exhaustive switches with no default case, so a 30th format
  can't compile without a content kind and either a burn path or a stated .notYet refusal; the
  catalog's 29 rows match the 29 cases.
- DiscPlanner treats 'not measured' and 'estimated' as values: it refuses to invent disc boundaries
  from missing costs (DiscPlanner.swift:125-130), reports an oversize item as an issue, lets an item
  exactly at capacity fit (the '>' at :161) and ignores a manual break on the first item (:150-154).
  The …
- The MMC reply decoders check lengths before indexing (MMCCommands.swift:89, :158, :165-169, :212,
  :233), and MMCSectorSource.read validates the range before narrowing to UInt32 and UInt16 and
  insists on the exact byte count (SectorSource.swift:61 and :70).
- OutputFileReplacement never removes the existing file first: the new file is built in the same
  folder, so commit is a rename on one volume, an existing file is swapped with replaceItemAt (:97),
  a folder in the way is refused, and a .cue is placed last.
- RunLock takes its flock on a descriptor opened with O_CLOEXEC (RunLock.swift:40), so a child
  process such as ffmpeg or hdiutil can't keep the lock alive; BurnJournal.append repairs a torn
  last line before appending (BurnJournal.swift:75-79, pinned by
  testARecordAfterATornLastLineIsNotLost); and …

### CORE-02: A crash or force quit during an image save leaves a hidden staging folder of up to the image's size that nothing ever removes

- **Where:** `Sources/OpticalCore/Files/OutputFileReplacement.swift:50`,
  `Sources/OpticalCore/Files/OutputFileReplacement.swift:77`,
  `Sources/OpticalCore/Files/OutputFileReplacement.swift:82` (at `758e19f`)
- **Severity:** medium · reliability · confidence high · effort M
- **Status:** confirmed
- **How it happens:** A disc image save starts: begin() creates .krouton-partial-&lt;UUID> inside
  the folder the user chose and the writer fills it (4.7, 25 or 100 GB for a DVD, BD or BDXL image).
  Krouton crashes, is force-quit, or power fails before commit() or discard(). The folder stays. Its
  name starts with a dot, so Finder doesn't show it, and nothing records where it is. A search of
  the whole repository for 'krouton-partial' finds only line 50, so no later launch and no pane of
  Settings, Storage & Reset removes it. Six writers use begin(), for example
  ImageKit/UDFImageWriter.swift:76 and DriveKit/Controller/DriveController+DiscOperations.swift:202.
- **Evidence:** OutputFileReplacement.swift:50 `let staging =
  folder.appendingPathComponent(".krouton-partial-\(UUID().uuidString)", isDirectory: true)`. The
  only removals are in commit() (:77) and discard() (:83) of the run that created it.
- **Suggested fix:** Append each staging path to a small list in Application Support before creating
  the folder and remove the entry in commit() and discard(); at launch delete listed folders that
  still exist, and show them in Storage & Reset. Or make the folder visible and self-explaining,
  such as Backup.iso.krouton-partial.
- **Checked:** Read the whole file. Grepped the whole repository for 'krouton-partial' (only line
  50) and for begin(): six production writers, matching the claim. Grepped CHANGELOG.md, dev-notes
  and PENDING_INTEGRATION.md for staging or partial folder: nothing recorded.
- **Related:** DATA-03

### CORE-03: A real DiscJuggler .cdi is never recognized as a Dreamcast image: the identifier reads only the first 73,728 bytes

- **Where:** `Sources/OpticalCore/Console/ConsoleDiscIdentifier.swift:40`,
  `Sources/OpticalCore/Console/ConsoleDiscIdentifier.swift:87`,
  `Sources/OpticalCore/Console/DiscJugglerImage.swift:14`,
  `Sources/KroutonApp/Features/Retro/RetroConsoleWorkspaceView.swift:101`,
  `Sources/KroutonVerify/Formats/VerifyHarness+ConsoleDiscSuite.swift:33` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** The user stages a self-booting Dreamcast .cdi. identify(url:) reads the file's
  first 0x12000 bytes and searches them for 'SEGA SEGAKATANA'. A .cdi stores track data from byte 0
  in disc order, pregap first (DiscJugglerImage.swift:14), and every .cdi Krouton burns has audio in
  session 1, so IP.BIN, at the start of the session 2 data track, lies about 1 MB in ((150 + 302) x
  2,352 = 1,063,104 bytes for the usual layout). Nothing matches, the result is .unknown, and the
  row shows 'Krouton doesn't recognize this as a console disc image. It will be burned exactly as it
  is.' with media chosen by file size ('DVD-R or DVD+R' above 737,280,000 bytes). Advice.cdi is
  unreachable for real images.
- **Evidence:** ConsoleDiscIdentifier.swift:40 `public static let headerLength = 0x12000`; :87 `if
  let offset = find(header, Array("SEGA SEGAKATANA".utf8))`. The verify suite passes because it
  builds a header with IP.BIN at byte 16 and `fileExtension: "cdi"` (ConsoleDiscSuite:33-36).
- **Suggested fix:** For a .cdi, parse the descriptor with DiscJugglerImage.read and read the header
  at the data track's fileOffset + userDataOffset before calling identify(header:); when the layout
  parses but no IP.BIN is found, still answer .dreamcast with Advice.cdi. Add a verify case laid out
  as a real .cdi (audio, then data).
- **Checked:** Traced identify(url:) to its one UI caller (RetroConsoleWorkspaceView.swift:76), read
  the .cdi parser's offset math, and checked that console-dc accepts .cdi (its sourceSupport is
  'Image Only' and filterGroup .console, so FormatCatalog.swift:268-269 applies). No real .cdi file
  was available.
- **Needs:** nothing (a real .cdi file to confirm on a Mac)

### CORE-05: A second running copy of Krouton shares the first one's session file, burn journal and run marker

- **Where:** `Sources/Persistence/RunLock.swift:136`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:115`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:134`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:58`,
  `Sources/Persistence/SessionStore.swift:152`, `Sources/Persistence/BurnJournal.swift:70` (at
  `758e19f`)
- **Severity:** medium · reliability · confidence medium · effort M
- **Status:** confirmed
- **How it happens:** Krouton A is burning. A second copy B starts (swift run Krouton beside the
  app, open -n, or two copies of the bundle). RunLock.acquire returns (nil, .anotherInstanceRunning)
  and B carries on with the same Sessions folder. B reads the journal, finds A's burn without a
  final record and shows it as interrupted; Dismiss appends a 'failed' record for A's live job. B's
  first change saves its near-empty workspace over A's session.json (A's becomes the single backup,
  and the next save replaces that). When B exits, its atexit hook truncates run.lock, erasing A's
  marker, so a later crash of A reads as a clean quit. I did not check whether the app prevents a
  second copy elsewhere.
- **Evidence:** RunLock.swift:136 `case .anotherInstanceRunning: return .startFresh`.
  CrashRecoveryController.swift:115 `let unfinished = await burnJournal.interruptedJobs()` runs for
  every verdict; the guard at :134 tests `rememberLastTaskOnLaunch, !showCrashRecoveryPrompt,
  !isRestoringSession` but not `runLock`; :61-63 `open(lockPath, O_WRONLY)` then `ftruncate(fd, 0)`.
- **Suggested fix:** When the verdict is .anotherInstanceRunning, leave the shared state alone: skip
  interruptedJobs(), make saveCurrentState return nil while runLock is nil, and skip the atexit
  truncate. Or bring the first copy forward and quit. Open the journal with O_APPEND so two writers
  can't overwrite each other's lines.
- **Checked:** Read RunLock.swift, CrashRecoveryController.swift and BurnJournal.swift. Grepped the
  whole repository for LSMultipleInstancesProhibited, NSRunningApplication and
  anotherInstanceRunning: only RunLock and one verify check of restoreDecision. Nothing recorded in
  dev-notes.
- **Needs:** a Mac with Xcode 27.2; the owner's decision on whether a second copy may run
- **Ask:** Start two `swift run Krouton` processes while the first burns to a disc image or a drive:
  does the second show the first one's burn as interrupted, and whose session is restored after both
  quit?
- **Related:** CONC-05, PROJ-08, TEST-01, VFY-05

### CORE-04: Session restore: every file on a volume slower than 2 seconds is reported missing and dropped from the deck, and 64 stuck lookups can stop the timeouts from firing

- **Where:** `Sources/Persistence/SessionStore.swift:190`,
  `Sources/Persistence/SessionStore.swift:204`, `Sources/Persistence/SessionStore.swift:208`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:297`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:167` (at `758e19f`)
- **Severity:** medium · reliability · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** On restore, resolve() starts one lookup and one 2-second timer per saved file,
  all at the same moment. Files on a volume that needs longer to answer (an external disk spinning
  up, a NAS waking) all lose the race and come back .missing; restoredDeck leaves them out of the
  deck (CrashRecoveryController.swift:304-316) and the next save writes the shorter list (:167).
  With 64 or more lookups blocked on an unreachable mount, the timer closures need threads from the
  same GCD global pool that the blocked lookups have used up, so the timeouts may never run and the
  restore hangs instead. The code path is traced; the timing and the thread limit were not run.
- **Evidence:** SessionStore.swift:204 `DispatchQueue.global(qos: .userInitiated).async { let
  resolution = reference.resolve()` and :208 `DispatchQueue.global(qos:
  .utility).asyncAfter(deadline: .now() + timeout)`. FileReference's own rule (:33-35): 'Keep this
  in the staged list as a visible "missing" row. Never drop it silently'.
- **Suggested fix:** Run the lookups on one OperationQueue with a small limit (8), start each file's
  clock when its lookup starts, and take the timeout from Task.sleep inside the task group instead
  of a GCD block. Keep timed-out files in the deck as missing rows that can be tried again.
- **Checked:** Read SessionStore.swift, CrashRecoveryController.swift in full and the banner view
  via grep. Confirmed audio tracks are restored from audioProject and do not go through the timed
  lookup.
- **Correction:** Say: slow files are removed from the staged decks and listed in a banner as 'no
  longer there', which is false for a timeout. They are not kept as rows that can be retried,
  contrary to the comment at SessionStore.swift:33-34, and the next saves overwrite session.json and
  then the backup without them. This affects staged decks, not the audio project. Treat the GCD
  thread-exhaustion hang as unproven.
- **Needs:** a Mac with Xcode 27.2 and an external disk or a NAS
- **Ask:** With 64+ staged files on an SMB share whose server was unplugged after mounting, does
  SessionStore.resolve return after about 2 seconds or only when the stat calls give up?

### CORE-07: The Sector Hex Inspector crashes the app on a 16-digit LBA: the byte offset is multiplied before any bound is checked

- **Where:** `Sources/OpticalCore/Inspection/SectorInspector.swift:27`,
  `Sources/KroutonApp/Features/DiscImageInspector/DiscImageInspectorWorkspaceView.swift:220`,
  `Sources/KroutonApp/Features/DiscImageInspector/DiscImageInspectorWorkspaceView.swift:228` (at
  `758e19f`)
- **Severity:** low (the analyst said medium) · crash · confidence high · effort S
- **Status:** confirmed
- **How it happens:** In Expert Mode's Sector Hex Inspector, type 9999999999999999 (sixteen 9s) in
  the LBA field and press Return. onSubmit accepts any non-negative Int. The view body then calls
  readSectorHexDump, whose second statement multiplies UInt64(lba) by UInt64(sectorSize). For an lba
  of 2^53 (9,007,199,254,740,992) or more with 2,048-byte sectors the product exceeds UInt64.max,
  and Swift traps on the overflow before the file is opened or its size read. The app exits, and
  with it any burn that is running. Not run here; it follows from Swift's checked arithmetic.
- **Evidence:** SectorInspector.swift:26-27 `guard lba >= 0, sectorSize > 0 else { return [] }` then
  `let byteOffset = UInt64(lba) * UInt64(sectorSize)`. Caller :220-221 `if let val =
  Int(customLBAText.trimmingCharacters(in: .whitespaces)), val >= 0 { inspectedImageLBA = val }`.
- **Suggested fix:** Use multipliedReportingOverflow and return [] on overflow;
  sectorDumpUnavailableReason (:57) already answers 'past the end of the image' for such an LBA. Add
  a unit test with lba: .max.
- **Checked:** Read both files. Confirmed the inspector is shown only when store.showsExpertDetail
  (:151-153) and that there is no formatter, clamp or onChange on the value.

### CORE-08: The formats accept and advertise image types that Burn always refuses, and Burn Image can't pick two types that do burn

- **Where:** `Sources/OpticalCore/Models/Formats/FormatCatalog.swift:249`,
  `Sources/OpticalCore/Models/Formats/FormatCatalog.swift:288`,
  `Sources/DriveKit/Controller/DriveController+ImageFormats.swift:9`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+BurnPlan.swift:46`,
  `Sources/KroutonVerify/SourceRules/VerifyHarness+CatalogRoutingSuite.swift:45` (at `758e19f`)
- **Severity:** low (the analyst said medium) · user experience · confidence high · effort M
- **Status:** confirmed
- **How it happens:** Pick Wii and add a .wia, .ciso, .rvz or .wbfs: allowedFileExtensions lists
  them and the empty-deck hint names them. Press Burn: burnRefusal knows .gcm, six burnable
  extensions (iso, cdr, dmg, cue, toc, cdi) and four with advice (gdi, wbfs, rvz, chd). .wia and
  .ciso get 'Krouton can't burn a .wia file as a disc image'; .rvz and .wbfs get 'Convert ...
  first'. Of the Wii list only .iso burns. The same holds for .gcz, .mdf, .mds, .ccd, .img, .sub,
  .nrg, .toast, .xiso and .dvd in the other lists. The other way round, Burn Image's list has
  neither .toc nor .cdi, both burnable, and the refusal text at BurnPlan:39 asks for .toc.
- **Evidence:** FormatCatalog.swift:252 `return ["rvz", "wbfs", "iso", "wia", "ciso"]`; :289
  'Nintendo Wii disc images (.rvz, .wbfs, .iso, .wia, .ciso)'. ImageFormats.swift:9
  `burnableImageExtensions: Set<String> = ["iso", "cdr", "dmg", "cue", "toc", "cdi"]`. Suite 3 pins
  'Wii must allow .rvz and .wbfs'.
- **Suggested fix:** Keep one table in OpticalCore (extension: burnable, or refused with advice) and
  build both allowedFileExtensions and the burn check from it. Drop extensions that have neither,
  add toc and cdi to Burn Image, and reword the hints at lines 288-293 to name what burns.
- **Checked:** Read the three files and isURLCompatible (StateStore+StagingAndCatalog.swift:78-106,
  which enforces the list on the Burn tab). Checked that these console formats are .discImage
  (FormatBurnSupport.swift:74-82) and that the only in-app conversions cover dmg, cdr, bin, cue and
  iso (StateStore+ImageTools.swift:21-52), so none of the listed types can be converted first.
- **Needs:** the owner's decision on which unburnable types to keep accepting for their advice text

### CORE-01: SHA256SUMS percent-encodes file names, so shasum -c reports intact files as failed

- **Where:** `Sources/OpticalCore/Spanning/SpanManifest.swift:171`,
  `Sources/OpticalCore/Spanning/SpanManifest.swift:16`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:103` (at `758e19f`)
- **Severity:** low (the analyst said medium) · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** A burn set in root-checksum mode (BurnSetStager.swift:265) holds Docs/Doc
  100%.txt. rootChecksumFiles passes every path through encodePath, the BagIt escape, so SHA256SUMS
  lists 'Doc 100%25.txt'. No checksum tool decodes percent escapes: I ran GNU sha256sum 9.4 and Perl
  shasum on such a line and both print 'Doc 100%25.txt: FAILED open or read'. On a write-once
  archival disc the false failure is permanent. Names with CR or LF fail the same way. The BagIt
  manifest must keep the encoding, but the header comment (lines 16-17) saying both manifests are in
  the format shasum -c reads is untrue for these names.
- **Evidence:** SpanManifest.swift:171 `.map { "\($0.sha256) \(encodePath($0.path))\n" }`; :131
  `path.replacingOccurrences(of: "%", with: "%25")`. Only the bag manifest is pinned
  (Tests/BurnKitTests/BurnSetStagerTests.swift:37 expects %25); nothing tests SHA256SUMS.
- **Suggested fix:** In rootChecksumFiles write the path as it is; for a name with a backslash, LF
  or CR use the GNU escape (the line starts with a backslash and the name carries \\, \n, \r).
  Correct the comment at lines 16-17 and add a test with '%' in SHA256SUMS.
- **Checked:** Read SpanManifest.swift and BurnSetStager.swift:195-288, and grepped Sources, Tests
  and XcodeHost for rootSHA256Sums, rootChecksumFiles, manifestMode and freezeAndStageSet. Grepped
  the manual for shasum and SHA256SUMS (no mention). Did not rerun shasum.
- **Correction:** Latent defect in an unused public mode, not a bug on any disc Krouton has made. It
  should be fixed before rootSHA256Sums is ever wired up, or the mode removed. The one part that
  does apply to discs made today is the header comment (SpanManifest.swift:16-17):
  manifest-sha256.txt, encoded correctly per BagIt, also does not pass `shasum -c` for names
  containing %, CR or LF. That is a comment fix.
- **Ask:** On a Mac, confirm /usr/bin/shasum -a 256 -c gives the same 'FAILED open or read' for a
  line with %25.
- **Related:** DATA-07

## DriveKit and BurnKit

What was read: Read all 32 files of Sources/DriveKit and Sources/BurnKit in full (5,618 lines), then
followed eight call paths into KroutonApp and OpticalCore with Grep and short reads, and checked
test names in Tests/DriveKitTests and Tests/BurnKitTests to see what is pinned. Everything is
reasoned from source: no Swift build, no DiscRecording, no drive. Each finding was checked against
the known-issues digest and a grep of the Markdown notes; none is recorded there.

- **Not covered:** Tests/DriveKitTests and Tests/BurnKitTests were not read in full: only the test
  function names were listed, to see which behavior is pinned; BurnClaimLedger
  (Sources/OpticalCore/Burning/BurnPoolTickets.swift), which BurnPool.swift rebuilds for every
  change, was not read beyond one grep excerpt, so BurnPool's ticket logic was judged only for what
  BurnPool.swift itself does; ImageKit helpers called from scope (StreamingFileIO,
  HybridImageBuilder, ImageToolProcess, DiscJugglerImage) were not read; claims that depend on them
  are left out or put as questions; Whether the app validates a project's item names between loading
  a .krut and starting a burn was checked only by grep of …
- **Could not be run here:** No Swift toolchain here, so none of swift build, swift test or swift
  run krouton-verify was run, and nothing that needs DiscRecording, IOKit, DiskArbitration or a
  drive. With a Mac I would have run: (1) the List Optical Drives Shortcut under Address Sanitizer
  or Zombies, then inserted a disc, to confirm the dangling watcher callback; (2) a unit test that
  stages an item named "../x" through BurnFolderStager.stage; (3) a rescue with two burners of the
  same model; (4) a .cdi burn with Verify on; …
- **Security:** 1 finding from this part (DRV-02) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- Burn and erase sessions have one exit each (finishBurnSession at
  Sources/DriveKit/Controller/DriveController+BurnSession.swift:400, finishEraseSession at
  DriveController+EraseSession.swift:226): guarded by session identity, reservation released, timer
  invalidated, stage folder removed, completion …
- Track producers fail the burn instead of writing silence: only the track's last frame or block may
  be padded, any other short read or error returns 0 and the report names the unreadable source
  (Sources/DriveKit/Controller/DriveController+AudioBurn.swift:195-217, …
- DiscReadbackVerifier compares every byte of the image with the disc, treats a short or failed
  device read as a mismatch at a named sector, and re-hashes the image against the frozen digest in
  the same pass, so a byte count of 0 or a changed image can never pass …
- Erase and Eject are decided by one pure function that is asked in the same synchronous step as the
  act, with no await between check and act, and resolveDRDevice never substitutes another drive for
  a named one (Sources/DriveKit/Controller/DriveController+DriveActionGate.swift:90-99, …
- BurnSetScheduler writes the journal before state and UI, claims discs atomically on the actor,
  never retries write-once media by itself, and sits behind the OpticalDrive protocol so
  krouton-verify drives it with a scripted drive; BurnSetStager hashes the exact bytes it froze and
  image builds go …

### DRV-01: A throwaway DriveController leaves IOKit callbacks pointing at freed memory

- **Where:** `Sources/KroutonApp/Shell/Services/SystemSurfaces/KroutonShortcutsIntents.swift:54`,
  `Sources/DriveKit/Controller/DriveController.swift:94`,
  `Sources/DriveKit/Hardware/DriveHardwareWatcher.swift:49`,
  `Sources/DriveKit/Hardware/DriveHardwareWatcher.swift:77`,
  `Sources/DriveKit/Hardware/DriveHardwareWatcher.swift:139`,
  `Sources/DriveKit/Hardware/DriveHardwareWatcher.swift:182` (at `758e19f`)
- **Severity:** high · crash · confidence medium · effort S
- **Status:** confirmed
- **Fix:** Partly fixed in PR 113 (2027-01-02): `DriveHardwareWatcher` now stops itself in `isolated deinit`, which stopped the `DriveKitTests` crash and dangling callbacks. Still left: `KroutonShortcutsIntents.swift:54` and `CLIRunner.swift:78` still construct their own `DriveController`.
- **How it happens:** The List Optical Drives intent (in-process, openAppWhenRun false) creates a
  local DriveController. Its init starts a DriveHardwareWatcher, which registers IOKit matching and
  interest notifications and DiskArbitration callbacks with an unretained self pointer. When
  perform() returns, the controller and watcher are freed (every closure holds self weakly), but
  nothing calls stop(): there is no deinit, and the IONotificationPort is a plain pointer ARC does
  not destroy. The next drive plug, tray or disc event calls driveDriversMatched or
  driveDriverMessage with a dangling watcher or DriverInterest pointer. Each run of the intent also
  leaks a port and its notifications.
- **Evidence:** `let context = Unmanaged.passUnretained(self).toOpaque()` (watcher :49); `//
  periphery:ignore - the app watches for its whole run; used by tests.` above `func stop()`
  (:76-77); `let driveController = DriveController()` inside `perform()` (intent :54). grep finds no
  deinit in DriveKit except the producers and MMCDeviceSession.
- **Suggested fix:** Give DriveHardwareWatcher an `isolated deinit` that calls stop() (Swift 6.2 and
  later; the project builds with 6.4), or have DriveController stop it. Separately, make the intent
  and the CLI `drives` command read drives through a static snapshot function instead of
  constructing a controller that starts watchers and timers.
- **Checked:** Read DriveHardwareWatcher.swift, DriveController.init,
  DriveController+HardwareWatching.swift:51-87 and the intent. Grepped for deinit and for
  DriveController(). The constructors are the intent, WindowRouter, the CLI and one test.
  XcodeHost/App/KroutonAppMain.swift:17-18 includes KroutonAppIntentsPackage, so the Xcode build
  exposes the intent. Nothing was run.
- **Seen in CI:** The unit tests hit this. `DriveActionGateTests.testAReleasedHoldNoLongerRefuses`,
  added with `5560adf` (14 December 2026), is the only test that builds a `DriveController()`, and
  it lets it go at once. Of the six `verify-macos` runs looked at that contain that test, four
  crashed (signal 11 on `main` at `5560adf` and `758e19f`, signal 5 twice on pull request 113) and
  two passed. Three of the six, all on pull request 113, had identical Swift code: one passed and
  two crashed, so the outcome is chance. Each crash came in a later test that makes no controller,
  at its first `await` (when the main queue next runs) or about 270 ms after it, which fits the 250
  ms delay in `signal()`. There is no backtrace, and nobody has reproduced it on a Mac yet.
- **Settled from Apple's source:** The second question under Ask is answered.
  `DASessionSetDispatchQueue` retains the session until its queue is set to nil (`CFRetain( session
  )` in DiskArbitration's `DASession.c`), so dropping the Swift reference does not stop delivery.
  `diskarbitrationd` also queues an appeared callback for every existing disk when one is
  registered, so on a runner with no optical drive a freed watcher is still called.
- **Settled from the compiler's source:** `isolated deinit` can be used with this package's macOS 14
  target. Swift 6.4 requires macOS 15.4 for it only on classes isolated to some other actor; for a
  `@MainActor` class it back-deploys (`test/Concurrency/deinit_isolation_availability.swift`).
- **Fix:** Pull request 113 adds `isolated deinit { stop() }` to `DriveHardwareWatcher`, and a test
  that releases 50 running watchers. The other half of the suggested fix (the shortcut and the CLI
  reading drives without building a controller) is not done.
- **Needs:** a Mac with Xcode 27.2 (Address Sanitizer or Zombies), and a drive or disc event after
  the Shortcut has run
- **Ask:** Confirm on a Mac that the watcher is deallocated when perform() returns and that an IOKit
  media message afterwards reaches driveDriverMessage. Also check whether the DASession keeps
  delivering after its last Swift reference is dropped.
- **Related:** CI-08, TEST-07

### DRV-03: Rescue opens the first drive of the same model, not the drive asked for

- **Where:** `Sources/DriveKit/Controller/DriveController+Rescue.swift:27`,
  `Sources/DriveKit/Controller/DriveController+Rescue.swift:24`,
  `Sources/DriveKit/Hardware/MMCDirectAccess.swift:30` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort M
- **Status:** confirmed
- **How it happens:** With two burners of one model (DriveIdentity gives them "…" and "…#2"), the
  user rescues the disc in #2. openDriveForRescue resolves the right DRDevice and unmounts its disc,
  then picks the IOKit session by vendor and product only: the first authoring device with those
  strings. If that is the other drive, the session reads that drive: its disc is copied into the
  rescue image as if it were the damaged one, or the open fails with "The drive is in use" because
  its disc is still mounted. RescueController's Erase and Eject hold also covers #2 while #1 is
  being read.
- **Evidence:** `let match = drives.first { $0.vendor == vendor && $0.product == product } ??
  (drives.count == 1 ? drives.first : nil)` then `return try MMCDeviceSession(registryID: match.id)`
  (Rescue.swift:27-31).
- **Suggested fix:** Match on hardware identity instead of names: resolve
  `DRDeviceIORegistryEntryPathKey` from the DRDevice's info (already read in identifiedDevices) to a
  registry entry and find the authoring service on that path, or compare the media's BSD name.
  Refuse when two candidates remain.
- **Checked:** Read Rescue.swift, MMCDirectAccess.authoringDrives and RescueController.start, and
  grepped for the only caller. The wrong disc is read only if the other drive holds a disc that is
  not mounted. A mounted one makes exclusive access fail, and an empty one makes the rescue fail.
- **Needs:** a Mac with two burners of the same model, and discs
- **Ask:** Do IOKit's "Vendor Name" and "Product Name" in Device Characteristics always equal the
  trimmed DiscRecording strings? If not, the match also fails for two drives of different models.

### DRV-04: A DiscJuggler (.cdi) burn with Verify on is reported as verified, but nothing is compared

- **Where:** `Sources/DriveKit/Controller/DriveController+DiscJugglerBurn.swift:114`,
  `Sources/DriveKit/Controller/DriveController+DiscJugglerBurn.swift:211`,
  `Sources/DriveKit/Controller/DriveController+BurnSession.swift:236`,
  `Sources/DriveKit/Controller/DriveController+BurnSession.swift:308`,
  `Sources/DriveKit/Burning/ActiveBurnSession.swift:44` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Burn a .cdi with Verify on. Every track is created with DRVerificationTypeNone
  and the producer's verify methods return true without looking at the buffer. context.verifyDisc
  stays true (only an audio disc clears it, in adopt), so DRBurnVerifyDiscKey is set, the scope says
  "Event: Write + Verify", and on Done the report's advice reads "Session closed and verified
  against the source." No byte of the disc was compared with the image.
- **Evidence:** `DRVerificationTypeKey: DRVerificationTypeNone,` (DiscJugglerBurn.swift:114); `func
  verifyData(...) -> Bool { true }` (:211-213); `let advice = context.verifyDisc ? "Session closed
  and verified against the source. ...` (BurnSession.swift:308-309).
- **Suggested fix:** Either set `context.verifyDisc = false` for .cdi burns so the report says the
  data was not read back, or implement verifyData in SectorTrackProducer by comparing the buffer
  with the same blocks of the image and use DRVerificationTypeProduceAgain or the receive-data type.
- **Checked:** Traced verifyDisc from the card (StateStore+PhysicalBurn.swift:118) through
  BurnCoordinator to startPhysicalDataBurn:148. .cdi is not in unburnableImageExtensions, so the
  path is reachable. Neither the manual paragraph (manual-07-video-and-more.md:50) nor CHANGELOG or
  the dev-notes says .cdi burns are not verified.
- **Needs:** nothing for the report fix; a CD burner and a CD-RW to test real verification
- **Related:** ARCH-07, DATA-08

### DRV-05: The spin-up token is given back at the first poll, so drives are staggered by 10 seconds only

- **Where:** `Sources/DriveKit/Images/DiscImageBurner.swift:165`,
  `Sources/BurnKit/BurnSetScheduler.swift:200`,
  `Sources/BurnKit/BurnPowerAndBandwidthArbiter.swift:84`,
  `Sources/OpticalCore/Burning/BurnSet.swift:91` (at `758e19f`)
- **Severity:** medium · reliability · confidence high · effort S
- **Status:** confirmed
- **How it happens:** In a multi-drive set, a drive gets the token and calls DiscImageBurner.burn.
  The first poll, 0.4 s after writeLayout, sees DRStatusStatePreparing, which is mapped to
  BurnPhase.writing. The scheduler's onPhase then calls reachedSteadyWriting, clearing the holder
  before the drive has calibrated or written lead-in. From then on only spinUpSpacing (10 s since
  the last grant) holds the next drive back, and the 45 s spinUpTimeout never matters. The
  scheduler's comment promises one drive at a time through lead-in and power calibration; two
  bus-powered drives can overlap in exactly that phase.
- **Evidence:** `let writingStates = [DRStatusStatePreparing, DRStatusStateSessionOpen,
  DRStatusStateTrackOpen, DRStatusStateTrackWrite]` (DiscImageBurner.swift:165); `if arbitrated,
  phase == .writing { await self.arbiter.reachedSteadyWriting(drive.id) }`
  (BurnSetScheduler.swift:200).
- **Suggested fix:** Report a separate phase (for example `.preparing`) for Preparing, SessionOpen
  and TrackOpen, and `.writing` only at DRStatusStateTrackWrite; release the token on `.writing` as
  now. Make ScriptedOpticalDrive emit the new phase first so Suite 30 covers the order.
- **Checked:** Read DiscImageBurner.burn's poll loop, DiscRecordingOpticalDrive.write (passes
  onPhase straight through), the scheduler, the arbiter's grant logic, and
  BurnSetController.swift:253, which passes all connected drives, so the path is reachable with two
  burners. The effect on real hardware was not measured.
- **Needs:** two burners on one hub to measure the effect; nothing to change the mapping
- **Ask:** How long do real drives stay in DRStatusStatePreparing for CD, DVD and BD? If it is
  always under 10 s the spacing alone may be enough.
- **Related:** CONC-03, ERR-05, VFY-03

### DRV-06: Converting name.iso replaces name.bin and name.cue beside it without asking

- **Where:** `Sources/DriveKit/Controller/DriveController+SectorConversion.swift:114`,
  `Sources/DriveKit/Controller/DriveController+SectorConversion.swift:142`,
  `Sources/DriveKit/Controller/DriveController+SectorConversion.swift:144`,
  `Sources/KroutonApp/Shell/StateAndModels/Deck/StateStore+ImageTools.swift:42` (at `758e19f`)
- **Severity:** medium · data loss · confidence high · effort S
- **Status:** confirmed
- **How it happens:** A folder holds game.iso together with game.bin and game.cue (a raw dump and an
  .iso made from it is a common layout). The user stages game.iso and chooses Convert. The converter
  writes its output as game.bin and game.cue in the same folder, replacing both existing files in
  one move: the original raw dump, with real EDC/ECC and possibly audio tracks, is replaced by a
  single-track bin with zeroed EDC/ECC, and the cue by a one-track sheet. The caller shows no
  confirmation. The opposite direction is safe because it writes name_Converted.iso.
- **Evidence:** `let outBIN = parentDir.appendingPathComponent("\(baseName).bin")` (:114); `try
  OutputFileReplacement.place(tempBIN, at: outBIN)` (:142); `try cueText.write(to: outCUE,
  atomically: true, encoding: .utf8)` (:144).
- **Suggested fix:** Name the outputs like the other direction (`name_Converted.bin` and `.cue`,
  with the cue's FILE line to match), so only an earlier conversion is ever replaced. Or refuse when
  `name.bin` or `name.cue` exists and was not written by this conversion.
- **Checked:** Read convertBinAndIsoSectorImage and convertSectorImage, OutputFileReplacement.place,
  StateStore+ImageTools.convertStagedBinOrIso and both buttons that call it. Neither view file has a
  confirmationDialog or alert. No test or verify suite references the conversion.
- **Later check:** `testAnEarlierConvertedImageIsReplaced`
  (`Tests/DriveKitTests/SectorConversionLeavesFoldersAloneTests.swift:34`) converts `disc.iso` over
  an existing `disc.bin` and asserts that it succeeds. So the tests pin the .iso to .bin replacement
  this finding reports (the Ask below has the two directions the wrong way round), and a fix has to
  change that test. The unit-test analyst raised this as TEST-06, which is listed as already
  recorded in `09-smaller-notes-and-rejected.md`.
- **Needs:** the owner's decision on the naming; nothing else
- **Ask:** testAnEarlierConvertedImageIsReplaced pins replacement for the .bin to .iso direction;
  does any test pin the .iso to .bin output names?
- **Related:** ERR-07, FEAT-06

### DRV-07: An open, not-blank write-once disc is accepted for every kind of burn, including disc images

- **Where:** `Sources/DriveKit/Burning/BurnMediaPolicy.swift:38`,
  `Sources/DriveKit/Controller/DriveController+BurnSession.swift:83`,
  `Sources/DriveKit/Controller/DriveController+BurnSession.swift:147` (at `758e19f`)
- **Severity:** medium · wrong result · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** BurnMediaPolicy is asked before the burn kind is known and returns proceed for
  any appendable disc, with or without a person's approval. So a CD-R or DVD+R that already holds a
  session is accepted for an .iso, .cue or .cdi image and for an audio CD. An image written as a
  later session starts at a non-zero address while its file system was mastered for sector 0, so the
  disc is likely unreadable although the burn reports success. For a data burn the new session does
  not import the old one, so earlier files disappear from most readers. No refusal or notice
  mentions that the disc is not blank; the app never reads isMediaAppendable.
- **Evidence:** `if isAppendable { // Adding a session to open write-once media leaves the earlier
  sessions intact. return .proceed(overwriteExistingData: false) }` (BurnMediaPolicy.swift:38-41);
  the image and audio branches follow at BurnSession.swift:142-149 with no further media check.
- **Suggested fix:** Pass the burn kind to the policy: require a blank disc (or an approved
  overwrite of rewritable media) when `imageFileURL` or `audioDisc` is set, and refuse otherwise
  with a clear report. For data burns onto an appendable disc, say so in the report, or ask first.
- **Checked:** Read the policy, BurnSession.swift:80-150, the app's burn path, and
  DriveBurnPreflightTests, where testOpenWriteOnceDiscAppendsWithoutOverwrite pins the append
  behavior on purpose.
- **Correction:** Appending is deliberate and tested for data burns, so the defect is that the burn
  kind is not considered, for image and audio burns. The app is not completely silent: the card
  shows the drive's status badge, which reads 'Mounted CD-R (...)' for such a disc
  (OpticalDriveInfo.swift:193-199), though there is no refusal or warning. Whether an image layout
  appended at a non-zero address is unreadable, or DiscRecording refuses it, needs hardware. The fix
  must update the pinned test by passing the burn kind.
- **Needs:** a burner and an open CD-R to confirm what DiscRecording does with an image layout on
  appendable media
- **Ask:** Does DiscRecording itself refuse DRBurn.layout(forImageFile:) on a disc that already has
  a session? If it does, only the missing notice for data burns remains.
- **Related:** DATA-06, SBURN-01

### DRV-08: driveForID falls back to another drive, so Auto-Load can eject and wait on the wrong burner

- **Where:** `Sources/DriveKit/Controller/DriveController+DiscOperations.swift:91`,
  `Sources/DriveKit/Controller/DriveController+MultiCopyRuns.swift:22`,
  `Sources/DriveKit/Controller/DriveController+MultiCopyRuns.swift:36`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+PhysicalBurn.swift:150` (at `758e19f`)
- **Severity:** low (the analyst said medium) · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** A card's copy finishes on drive A and the app calls
  startBatchAutoLoadMonitor(for: A). If A is not in availableDrives at that moment (unplugged, or a
  USB drive that dropped off the bus when it ejected), driveForID returns the selected or first
  drive, B. The run's key becomes B: sendEject, which skips the Erase and Eject gate, ejects B's
  disc; B joins copyRunDriveIDs and shows the waiting banner; a blank put in B starts the countdown
  for A's card. isInCopyRun, endCopyRun, cancelBatchDuplication and acceptDiscAlreadyInDrive resolve
  ids the same way, and startPhysicalDataBurn takes its drive name and telemetry key from it.
- **Evidence:** `return selectedDrive ?? availableDrives.first` (DiscOperations.swift:91); `let
  resolved = driveForID(driveID)` / `let key = resolved?.id ?? driveID` (MultiCopyRuns.swift:22-23);
  `sendEject(toDrive: key)` (:36).
- **Suggested fix:** Add an exact lookup (`availableDrives.first { $0.id == id }`) and use it in the
  copy-run functions and startPhysicalDataBurn; when the drive is gone, call onCancel and end the
  run. Keep the falling-back version only where a display name is wanted.
- **Checked:** Read driveForID, the multi-copy functions, refreshDrives' reassignment of
  selectedDrive (DriveController.swift:311-314), and the only caller with its closure.
- **Correction:** The harm is limited to an unwanted eject and a stray banner or countdown on
  another drive, followed by an 'Optical Burner Disconnected' refusal. It needs two drives and A
  dropping in the short window between the burn's end and the monitor's start. In
  startPhysicalDataBurn the fallback only puts the wrong drive name in the refusal, since
  resolveDRDevice never substitutes a drive. The exact-lookup fix works.
- **Needs:** nothing to fix; a USB burner to reproduce by unplugging after a copy

## ImageKit

What was read: I read all 16 files of Sources/ImageKit in full, then the Rust twin of the UDF/ISO
writer (udf.rs, iso.rs, tree.rs, layout.rs, mod.rs in full; ecma.rs, image.rs, copy.rs, request.rs
and the test fixtures in part) and the callers and tests by grep. Swift could not be built here, so
Swift findings come from reading the source; I ran the Rust writer on edge-case folders and checked
the images with udfinfo, isoinfo and 7z, modeled the HFS size arithmetic in Python, and checked the
image classifier's signature test against a genisoimage ISO.

- **Not covered:** Tests/ImageKitTests: only HFSImageWriterTests.swift was read in full; the other
  ten test files were checked by test name and a few lines, as the ground rules asked;
  krouton-server disc/image.rs, copy.rs, request.rs, tests.rs and ecma.rs lines 201-294: read by
  grep only (comparison material, not in scope); OutputFileReplacement, BurnFolderStager and the
  DiscRecording burn path for .cdr images (outside ImageKit): not read, so what happens to an HFS
  image whose length is not a multiple of 2,048 bytes is a question, not a finding;
  Vectors/udf-bd-v1.sha256 and udf-dvd-v1.sha256: not recomputed; the baseline says cargo test
  passes
- **Could not be run here:** No Swift toolchain: swift test, swift run krouton-verify and any direct
  run of the Swift writers. With one I would have run HFSImageWriter.build on a folder holding a 40
  MB sparse file (finding 1), on 7,000 short-named files and on the 638 MB mix of finding 2, built a
  Swift image from the edge-case folder I gave the Rust writer and compared the bytes, and fed the
  inspector a cue sheet with a huge INDEX. No Mac: hdiutil makehybrid/convert/attach, Finder reading
  the written .DS_Store, F_NOCACHE …
- **Security:** 1 finding from this part (IMG-03) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- The UDF/ISO layout holds up on hard inputs. I ran the Rust twin on a 400-entry directory of
  100-character names, emoji, CJK, decomposed and 254-character names, an empty file and folder, a
  file of 0x3FFFF800 + 8,192 bytes and 150 colliding 8.3 names: udfinfo, isoinfo and 7z read
  everything, the big …
- UDFImageWriter.build is careful about failure: it stages the image through OutputFileReplacement
  so an earlier image survives a stopped build (UDFImageWriter.swift:76), checks every sector number
  with u32() before writing, and throws UDFError.changed when a file's copied length differs from
  the …
- ImageToolProcess runs tools with an explicit executable and argument array, closes the race
  between run and cancel (`if !cancellation.attach(process) { cancellation.cancel() }`, line 105),
  sends SIGKILL only while the same process is still attached, and drains both pipes on their own
  threads so a …
- StreamingFileIO handles short reads and EINTR, reuses one buffer, and closes every descriptor with
  defer on all paths; I found no descriptor leak.
- The HFS resource-fork parser (HFSImageWriter.swift:217-237) bounds-checks every read of untrusted
  fork data, and the catalog order uses Apple's RelString weight table with collisions resolved by
  the same comparison (HFSCatalog.swift:31, HFSImageWriter.swift:251).

### IMG-01: A Mac OS 9 (HFS) disc with any file over 32 MB crashes the app while the image is built

- **Where:** `Sources/ImageKit/HFSImageWriter.swift:88`,
  `Sources/ImageKit/HFSImageWriter+Records.swift:58`,
  `Sources/ImageKit/HFSImageWriter+Records.swift:48`, `Sources/ImageKit/HFSImageWriter.swift:93`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+BurnInput.swift:125` (at `758e19f`)
- **Severity:** high · crash · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Choose Mac OS 9 (HFS), add a file whose data fork is larger than 33,553,920
  bytes (65,535 x 512), and burn or build the image. build() first drafts the catalog with blockSize
  512 to count B-tree nodes (line 88). fileRecord then converts dataPhysical / blockSize, which is
  65,536 or more, with UInt16(...), and Swift traps. The 2 GB guard (line 93) and the real block
  size come only afterwards. A file of 4 GiB or more traps one step earlier at
  UInt32(item.dataLength) instead of throwing HFSError.tooLarge. The largest file any HFS test or
  krouton-verify Suite 38 builds is 3 MiB.
- **Evidence:** HFSImageWriter.swift:88 `HFSBTree.nodesNeeded(records: catalogRecords(items, stamp:
  stamp, blockSize: 512))`; HFSImageWriter+Records.swift:58 `ByteOrder.be16(UInt16(dataPhysical /
  blockSize))`; :48 `ByteOrder.be32(UInt32(item.dataLength))`. A 40 MB file gives 81,920 blocks of
  512 bytes.
- **Suggested fix:** Count the nodes from key and record lengths alone (file 102, folder 70, thread
  46 bytes) instead of building real records, or move the size guard and block-size choice ahead of
  the draft. Add a unit test that builds an image from a 40 MB sparse file and one that expects
  tooLarge for a 5 GiB sparse file.
- **Checked:** Read HFSImageWriter.swift, HFSImageWriter+Records.swift, HFSCatalog.swift, the only
  production caller, both HFS tests and Suite 38. Traced build -> scan -> catalogRecords(blockSize:
  512) -> fileRecord. ByteOrder.be16 takes a UInt16, so the conversion is the trapping initializer.
  Swift was not run.
- **Needs:** a Mac with Xcode 27.2 (to confirm by running; the fix needs nothing else)
- **Ask:** Run HFSImageWriter.build on a folder with one 40 MB file (truncate -s 40m) and confirm
  the trap at HFSImageWriter+Records.swift:58.
- **Related:** IMG-02

### IMG-02: The HFS writer refuses discs that fit: a node estimate caps the catalog near 6,000 items, and the block-size guess reports a 638 MB disc as over 2 GB

- **Where:** `Sources/ImageKit/HFSImageWriter.swift:89`, `Sources/ImageKit/HFSImageWriter.swift:92`,
  `Sources/ImageKit/HFSImageWriter.swift:109`, `Sources/ImageKit/HFSCatalog.swift:107`,
  `Sources/ImageKit/HFSImageWriter.swift:15` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort M
- **Status:** confirmed
- **How it happens:** (a) 7,000 files with 8-character names: the tree needs about 1,930 nodes, but
  catalogNodes takes the larger records / 3 + 16 = 2,350, and HFSBTree.build rejects any nodeCount
  above 2,048, so the user reads "too many files and folders for one classic HFS disc". The 2,048
  cap itself (one map record) limits a disc to roughly 6,000 to 8,000 files. (b) The block size is
  chosen from fork sizes rounded to 512 bytes, but forks are then rounded up to the block size. In a
  Python model of lines 85-109, 5,000 small two-fork files plus 480 files of 1.3 MB (638 MB) get
  blockSize 10,752 and 68,178 blocks, so line 109 throws tooLarge: "Classic HFS holds at most 2 GB
  per volume".
- **Evidence:** `let catalogNodes = max(8, records / 3 + 16, neededNodes)`; `while estimate /
  blockSize > 60_000 { blockSize += 512 }`; `guard totalBlocks <= 65_535 else { throw
  HFSError.tooLarge }`; HFSCatalog.swift:107 `guard used <= nodeCount, nodeCount <= 2048 else {
  throw HFSError.catalogTooLarge }`.
- **Suggested fix:** Drop records / 3 + 16 now that neededNodes is exact. Raise blockSize in a loop
  until the exact block count (forks rounded to that size) is at most 65,535, and give that failure
  its own message. Add B-tree map nodes so the catalog may exceed 2,048 nodes.
- **Checked:** Traced lines 85-117 and HFSBTree.pack/build, and ran my own Python model of the node
  packing and block arithmetic in the scratch directory. Swift was not run. The proposed fix (drop
  records/3+16 and loop on the exact block count) is sound. Rounding catalogBlocks up to the block
  size can also push nodeCount past 2,048, so the fix must handle that too.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** Part (b) comes from my Python model of the Swift arithmetic, not from a Swift run:
  rebuild the 638 MB case in a test and check totalBlocks.
- **Related:** IMG-01

### IMG-04: The image inspector names file systems that are not there and recommends a DVD for CD images in raw .bin form

- **Where:** `Sources/ImageKit/DiscImageClassifier.swift:148`,
  `Sources/ImageKit/DiscImageClassifier.swift:151`,
  `Sources/ImageKit/DiscImageClassifier.swift:162`,
  `Sources/ImageKit/DiscImageClassifier.swift:174`, `Sources/ImageKit/DiscImageInspector.swift:38`,
  `Sources/ImageKit/DiscImageInspector.swift:62` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort M
- **Status:** confirmed
- **How it happens:** (1) Classification searches the first 600 KB, decoded as text, for the
  substrings "UDF" and "HFS". An ISO made by genisoimage carries the application id "GENISOIMAGE ISO
  9660/HFS FILESYSTEM CREATOR", so it is listed as "Apple Partition Map / HFS+" (checked here: the
  string is in a fresh genisoimage image). (2) For .bin/.cue the blank is picked by comparing the
  raw 2,352-byte file size with 737,280,000, so a CD image longer than 69:40 (313,469 sectors; an
  80-minute CD holds 360,000) is told "DVD-5", and totalSectors2048 divides raw bytes by 2,048. (3)
  A cue sheet that is not UTF-8 fails `try?` silently and the .cue text file itself is classified.
- **Evidence:** `if signatureSampleASCII.contains("Apple_partition_map") ||
  signatureSampleASCII.contains("HFS") { fs.append("Apple Partition Map / HFS+") }`; `if byteSize <=
  737_280_000 { media = "CD-R (700 MB)" }`; `if lowerExt == "cue", let cueText = try?
  String(contentsOf: url, encoding: .utf8)`.
- **Suggested fix:** Test signatures at their places: "CD001" at byte 1 of sector 16, NSR02/NSR03 in
  the recognition sectors, "PM" at block 1, El Torito in sector 17, with the 16- or 24-byte offset
  for raw sectors. Size raw images in 2,352-byte sectors. Decode cue sheets with a Latin-1 fallback.
- **Checked:** Read classifier lines 142-182 and inspector lines 31-76, grepped every use of
  recommendedMediaBadge, detectedFilesystems and totalSectors2048 in KroutonApp, and built a
  genisoimage ISO and searched its first 600 KB with Python.
- **Related:** ARCH-08

### IMG-05: The manual promises a Finder layout (icon positions, background picture) that the written .DS_Store cannot deliver

- **Where:** `Sources/KroutonApp/Resources/Manual/manual-02-data-discs.md:19`,
  `Sources/ImageKit/FinderLayoutBlueprint.swift:247`,
  `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView.swift:68`,
  `Sources/KroutonApp/Resources/Manual/manual-02-data-discs.md:19` (at `758e19f`)
- **Severity:** medium · documentation · confidence medium · effort M
- **Status:** confirmed
- **How it happens:** The user turns on Customize Finder Layout, sets a background picture and drags
  icons, then builds an image or burns on a Krouton Server. serializeDSStore writes four record
  kinds (vstl, icvo, Iloc, cmmt) as a flat list after a Bud1 header; its own comment says a real
  .DS_Store keeps them in a buddy allocator and B-tree and that Finder reading it was never checked.
  The background, text size, grid spacing, sort order and list columns are never serialized at all.
  The manual states the layout "is written into disc images". krouton-verify only checks the writer
  against its own header.
- **Evidence:** Comment at FinderLayoutBlueprint.swift:244-246: "without the buddy allocator and
  B-tree a real `.DS_Store` stores them in, and no window bounds (`bwsp`) are written. It hasn't
  been checked that Finder reads it; treat the layout as unverified." Manual line 19: "icon
  positions, icon size and a background picture. It is written into disc images".
- **Suggested fix:** Either write a real .DS_Store (allocator header, DSDB B-tree, bwsp and icvp
  records with the background) and check it by mounting an image on a Mac, or mark the feature
  experimental in the manual and the interface and drop the background claim until then.
- **Checked:** Read serializeDSStore and its doc comment, both writers of the file
  (HybridImageBuilder.swift:138-143 and StateStore+BurnInput.swift:88-103), grepped dev-notes,
  CHANGELOG and PENDING_INTEGRATION, and grepped for any code that writes the background picture
  (none found in the serializer path). What Finder actually does was not observed; the missing
  background is certain from the code.
- **Needs:** a Mac with Xcode 27.2, and the owner's decision between the two
- **Ask:** Mount an image built with a custom layout on macOS and see whether Finder applies any of
  it; my claim that Finder ignores the file rests on the format description, not on a run.
- **Related:** PERF-01

### IMG-06: The Swift UDF writer's claim of the same bytes as Rust is pinned only by two small all-ASCII folders; one divergence is visible by reading

- **Where:** `Sources/KroutonVerify/Formats/VerifyHarness+AVCHDSuite.swift:207`,
  `Sources/KroutonVerify/Formats/VerifyHarness+AVCHDSuite.swift:243`,
  `Sources/ImageKit/UDFImageWriter+ISO9660.swift:85`,
  `krouton-server/crates/server-core/src/disc/iso.rs:273` (at `758e19f`)
- **Severity:** low (the analyst said medium) · test gap · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** The vectors come from bd_tree (five small files with ASCII names) and
  dvd_tree. No Swift check covers 16-bit CS0 names, a directory stream longer than one block, a file
  over 0x3FFFF800 bytes (several extents), 8.3 truncation with ~n collisions, or leaveOut. Reading
  shows a real difference: Swift looks for the extension dot by Character, Rust by byte, so for a
  name where a combining mark follows the dot ("a.\u{301}b") Swift records A__B.;1 and Rust A._B;1.
  The shared layout itself is sound: I ran the Rust writer on all of these inputs and udfinfo,
  isoinfo and 7z read every file back.
- **Evidence:** Swift: `if !isDir, let dot = name.lastIndex(of: "."), dot > name.startIndex {`
  (UDFImageWriter+ISO9660.swift:85). Rust: `match name.rfind('.') { Some(dot) if !is_dir && dot > 0
  => ...` (iso.rs:273-274). Fixture: tests.rs:55-59 writes index.bdmv, MovieObject.bdmv, 00000.mpls,
  00000.clpi, 00000.m2ts.
- **Suggested fix:** Add a third shared fixture for both profiles (CJK, emoji and Latin-1 names, 300
  long names in one folder, a sparse file of MAX_EXTENT + 4096 bytes, colliding 8.3 names) as
  Vectors/udf-edge-v1.sha256, checked on both sides. Search for the dot in name.unicodeScalars.
- **Checked:** Read UDFImageWriter+ISO9660.swift:66-104, iso.rs:266-291, both fixtures and the two
  Swift vector checks, and grepped Tests and KroutonVerify for UDFImageWriter uses, including
  BDMVFolderTests and ImageToolProcessTests. Neither writer was run.
- **Correction:** Drop leaveOut from the list of uncovered behavior (it is tested in
  BDMVFolderTests.swift:52-69, but not against the Rust bytes). The other gaps (16-bit CS0 names,
  multi-block directory, multi-extent file, 8.3 collisions) stand for the cross-implementation
  vectors. Severity low.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** Build the edge folder with both writers and compare the SHA-256; that settles whether
  anything besides the dot search differs.
- **Related:** ARCH-06
