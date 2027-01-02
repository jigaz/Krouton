# Deep analysis, January 2027: Tests, krouton-verify, build, CI and documentation

Part of [`README.md`](README.md). Read at `758e19f`; line numbers drift as the code changes.
Each finding was written by one AI agent from reading the code. **Status** says how far it has been
checked since: "not verified" means nobody else has looked yet; "confirmed" and "partly confirmed"
mean a second agent tried to refute it from the code and could not; "confirmed twice" means a third
agent re-derived it from scratch. None of this was run on a Mac.
Answer by id: Confirmed, Rejected (with the line that rules it out) or Unclear.

## krouton-verify

What was read: I read all 47 files in the scope list, plus the two Krouton Server test doubles named
in the hints, and judged each source-rule scan and several behavior suites by what input would make
them fail. I replayed Suite 28 (with comments and strings stripped) and the function-length scanner
in Python over Sources/, and used grep to follow calls into production code and tests. No Swift was
built or run.

- **Not covered:** The other 10 files in Sources/KroutonVerify/KroutonServer/ (Suites 27 and 29,
  about 900 lines): not in this scope list; the netspool scope file names this area; Server
  session-level refusals in krouton-server/crates/server-core/src/session.rs were only grepped, so
  the reference node was compared with the pipeline receiver alone
- **Could not be run here:** "No Swift toolchain here: I did not run swift test or krouton-verify.
  With one I would inject a late `import IOKit`, an `/usr/bin/env` Process call and a
  verify-dropping change to BurnSetScheduler and confirm the suites stay green, and time the suites
  to size the cost of running them twice in CI."

Worth keeping as it is:

- A failed check or a thrown suite error always raises `failed` and gives exit 1
  (VerifyHarness.swift:48, main.swift:13); one suite list feeds both the executable and XCTest, with
  a numbering test and a ran-no-checks assertion.
- The function-length scanner held up: replayed over Sources/, the only 18 of 2,169 matched
  declarations it did not measure are protocol requirements, and it has its own tests.
- The UDF checks compare the Swift writer byte for byte with vectors shared with Rust, and fail if
  the vector file is missing (AVCHDSuite.swift:207-211).
- Suite 28 ratchets in both directions (new unwired types fail, stale entries fail), and Suite 31
  self-tests its scanner on a sample (PortableCoreSuite.swift:52-58).
- Behavior checks and source-text lints are counted separately, so the summary says how much
  actually ran.

### VFY-01: Suite 1's DiscRecording/IOKit isolation rule only matches an import on the file's first byte

- **Where:**
  `Sources/KroutonVerify/SourceRules/VerifyHarness+ModulesAndBannedSymbolsSuite.swift:58`,
  `Sources/KroutonVerify/SourceRules/VerifyHarness+ModulesAndBannedSymbolsSuite.swift:59` (at
  `758e19f`)
- **Severity:** medium · test gap · confidence high · effort S
- **Status:** confirmed
- **How it happens:** The regexes run over the whole file and begin with ^ but have no (?m), so ^
  matches only at the start of the file. Add `import IOKit` after `import Foundation` in any
  BurnKit, ImageKit, VideoKit or KroutonApp file: both lints still pass. Imports must be
  alphabetical, so IOKit is practically never first. The IOKit pattern also ignores @preconcurrency.
- **Evidence:** src.range(of: #"^import\s+IOKit\b"#, options: .regularExpression) != nil
- **Suggested fix:** Prefix both patterns with (?m) and allow leading attributes, access modifiers
  and `import struct`-style forms. Add a self-test on a sample source, as Suite 31 does, with the
  banned import on a later line.
- **Checked:** Read the suite. Grepped all Sources for IOKit and DiscRecording imports (all in
  DriveKit) and SourceRules for other IOKit rules (only PortableCoreSuite.swift:13). Suite 28 line
  47 uses (?m) with the same API. Not run: the ^ behavior rests on the documented
  NSRegularExpression default (anchorsMatchLines is off).
- **Ask:** On a Mac, add `import IOKit` below `import Foundation` in a BurnKit file and confirm
  krouton-verify still passes.

### VFY-03: No test makes verification fail in BurnSetScheduler

- **Where:** `Sources/KroutonVerify/Burning/ScriptedOpticalDrive.swift:61`,
  `Sources/BurnKit/BurnSetScheduler.swift:211`,
  `Sources/KroutonVerify/Burning/VerifyHarness+BurnSetSchedulerSuite.swift:19` (at `758e19f`)
- **Severity:** medium · test gap · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Suite 30 is the only test of the scheduler (grep of Tests/ finds no
  BurnSetScheduler or OpticalDrive). Its double's verify() is an empty body and no Step can make it
  throw. If a change removed the verify call, used try?, or journaled success first, a disc that
  fails read-back would be reported done and every test would still pass.
- **Evidence:** func verify(againstSHA256 digest: String, byteCount: Int64) async
  throws(BurnFailure) { // Verify that the staged file matches... } (empty)
- **Suggested fix:** Add a Step.failVerify(firstBadSector:) that writes and then throws
  .verifyMismatch. Check that the disc is in failedIndices, that the journal has attemptFailed and
  no attemptSucceeded, and that run(only:) retries it. Also record the digest and byte count the
  double receives.
- **Checked:** Read ScriptedOpticalDrive.swift, the Suite 30 file and BurnSetScheduler.swift.
  Grepped all Swift files for BurnSetScheduler, OpticalDrive, verifyMismatch, failVerify and
  .verify( (no scheduler use under Tests/, no verifyMismatch in KroutonVerify).
- **Needs:** a Mac with Xcode 27.2
- **Related:** CONC-03, DRV-05, ERR-05

### VFY-06: Shell-injection gate misses most of what CLAUDE.md bans

- **Where:** `Sources/KroutonVerify/SourceRules/VerifyHarness+ShellInjectionSuite.swift:17` (at
  `758e19f`)
- **Severity:** medium · test gap · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** Any of these passes Suite 18: a bare `system(cmd)`; posix_spawn or execv;
  Process with /usr/bin/env and arguments ["sh","-c",s] (the pattern needs them in one string, which
  an argument array never produces); /bin/dash; osascript; Process running /usr/bin/curl, ssh, rsync
  or nc. CLAUDE.md bans system and subprocess networking explicitly. No production file does any of
  this today.
- **Evidence:** ["/bin/sh", "/bin/bash", "/bin/zsh", "/usr/bin/env sh", "Darwin.system(", "popen("]
- **Suggested fix:** Add word-boundary patterns for posix_spawn, exec*, a non-member `system(` (not
  preceded by a dot), /usr/bin/env, dash, ksh, osascript, curl, ssh, rsync and nc. Better, allowlist
  the executable paths and files that may create a Process.
- **Checked:** Read the suite; grepped Sources (excluding KroutonVerify) for posix_spawn, exec*,
  osascript, curl, rsync, ssh, nc, dash, ksh, non-member system(, /usr/bin/env, "/bin/ and
  Process(); grepped KroutonVerify for other process rules.
- **Correction:** Do not add a word-boundary 'dash' pattern: production code has about two dozen
  StrokeStyle(..., dash: [...]) arguments, local variables named dash and comments using the word,
  so the suite would fail at once. Match '/bin/dash' and '/bin/ksh' as paths. Keep 'Darwin.system('
  alongside the new non-member system( pattern. The allowlist alternative is workable: Process() is
  created only in Sources/ImageKit and Sources/VideoKit today.

### VFY-02: Pure-SwiftUI gate passes a real AppKit call in Features/ (NSApp.activate)

- **Where:** `Sources/KroutonApp/Features/AudioCD/Montage/MontageWorkspaceView.swift:107`,
  `Sources/KroutonVerify/SourceRules/VerifyHarness+ShellAndFeaturesHygieneSuite.swift:48` (at
  `758e19f`)
- **Severity:** low (the analyst said medium) · maintainability · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** The token list bans `NSApplication.shared` but not its alias `NSApp`, nor
  NSCursor, NSEvent, NSScreen, NSFont or NSSound. The montage view imports only AudioKit and
  SwiftUI, yet calls AppKit directly, so SwiftUI's re-export makes the missing `import AppKit` no
  barrier. The suite stays green while CLAUDE.md's rule is broken.
- **Evidence:** MontageWorkspaceView.swift:107 `NSApp.activate(ignoringOtherApps: true)`; the list
  has "NSApplication.shared" but no "NSApp".
- **Suggested fix:** Route the call through OSDesktopBridge to AppKitBridge.activate(). Match AppKit
  names by word-boundary regex, adding NSApp, NSCursor, NSEvent, NSScreen, NSFont, NSSound and
  NSMenu (NSApplicationDelegateAdaptor stays allowed).
- **Checked:** Grepped Sources/KroutonApp for NSApp, NSCursor, NSEvent, NSScreen, NSFont, NSSound,
  NSMenu and panel names (only this hit and AppKitBridge.swift:53). Read the view, the gate,
  AppKitBridge.swift, OSDesktopBridge and dev-notes/pure-swiftui-shell.md, which does not record
  this call.
- **Correction:** Severity low. Fix: call the existing OSDesktopBridge.bringKroutonForward()
  (Sources/KroutonApp/Shell/Services/System/OSDesktopBridge.swift:10), or delete the line, since the
  tap happens inside the already active app (whether openWindow alone raises the window needs a Mac
  check). Add \bNSApp\b and the other names, but keep the existing substring tokens: turning NSView
  into a word-boundary match would stop catching NSViewController and NSViewRepresentable in this
  gate.
- **Needs:** a Mac with Xcode 27.2
- **Already recorded:** dev-notes/pure-swiftui-shell.md:23 records activation as a bridge need, not
  this call outside the bridge

### VFY-04: Suite 21's preference-routing checks test a class written inside the test

- **Where:** `Sources/KroutonVerify/Domain/VerifyHarness+PersistenceSuite.swift:64`,
  `Sources/KroutonVerify/Domain/VerifyHarness+PersistenceSuite.swift:129`,
  `Sources/KroutonApp/Shell/StateAndModels/StateStore+SubStoreForwarding.swift:11` (at `758e19f`)
- **Severity:** low (the analyst said medium) · test gap · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** SubStoreRoutingHarness (lines 63-106) re-implements persistence side effects
  that the app does in AppearancePreferences, so the checks at lines 112-124 cannot fail for any app
  change. The source lint looks for `WritableKeyPath<AppearancePreferences, T>`, a substring of the
  ReferenceWritableKeyPath the app uses, so reverting to the coarse form also passes; Suite 24 only
  probes its own classes.
- **Evidence:** final class SubStoreRoutingHarness {...};
  forwardingSrc.contains("WritableKeyPath&lt;AppearancePreferences, T>")
- **Suggested fix:** Delete the fake. Test the real AppearancePreferences and LabelDocument with an
  injected defaults store in KroutonAppTests. Make the lint require `ReferenceWritableKeyPath<...>`
  and `let` for each sub-store in StateStore.
- **Checked:** Read Suites 21 and 24, the forwarding file and the PreferenceStorage/Defaults code;
  grepped for tintWindowWithWallpaper, and Tests/ for AppearancePreferences,
  ReferenceWritableKeyPath, withObservationTracking and isHydratingPreferences (tests only set the
  last one to suppress saving).
- **Correction:** The side effects are in
  Sources/KroutonApp/Shell/StateAndModels/StateStore+SubStoreForwarding.swift (appearance subscript
  line 11, label subscript line 21, syncAppearanceSideEffects line 46), not in AppearancePreferences
  or LabelDocument. The fake also models a tintWindowWithWallpaper property that does not exist
  anywhere in Sources/KroutonApp. Fix: test through StateStore in KroutonAppTests; those setters
  call the static Defaults, which is bound to PreferenceStorage.standard (UserDefaults.standard), so
  the store …
- **Needs:** a Mac with Xcode 27.2

### VFY-05: Suite 28 counts a comment or string as a production caller; two types pass only that way

- **Where:**
  `Sources/KroutonVerify/SourceRules/VerifyHarness+IntegrationReachabilitySuite.swift:99`,
  `Sources/AudioKit/Render/AudioSampleDecoder.swift:7`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:59` (at `758e19f`)
- **Severity:** low (the analyst said medium) · test gap · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** `source(_:mentions:)` does a whole-word search of raw text. AudioRenderError
  (AudioDiscRenderer.swift:31) and RunMarker (RunLock.swift:7) have no code reference outside their
  own file among non-verify sources; each passes only because of a comment in another file. A type
  whose last real use is deleted stays "wired" as long as any comment or string names it.
- **Evidence:** text.range(of: #"\b\#(name)\b"#, options: .regularExpression) != nil. Replayed in
  Python with comments and strings stripped: exactly these two lose their caller.
- **Suggested fix:** Strip comments and string literals (keeping interpolations) before matching,
  reusing the scanner in VerifyFunctionLengthScanner. Then list AudioRenderError and RunMarker under
  "Part of a used type's API".
- **Checked:** Read the suite and VerifyFunctionLengthScanner.swift, grepped both names, and ran my
  own Python comment/string stripper over a read of Sources (script in the scratch directory).
  Checked PENDING_INTEGRATION.md (neither is listed).
- **Correction:** Severity low. The scanner cannot be reused as it is:
  VerifyFunctionLengthScanner.codeOnly is private, drops whole string literals including
  interpolations, and does not handle raw strings (#"..."#), which could make it swallow or expose
  the wrong text. It needs to be extended first. Then list '`RunMarker` — `RunLock`' and
  '`AudioRenderError` — `AudioDiscRenderer`' in the API section; both owners satisfy the existing
  owner checks.
- **Related:** CONC-05, CORE-05, PROJ-08

## Unit tests

What was read: All 137 files of the ten XCTest targets in scope were read in full (484 test
functions, all XCTest, no Swift Testing, no performance tests), then checked against Sources,
krouton-verify's suite list and .github/workflows/ci.yml with greps and a name-based symbol scan.
Nothing was built or run: Swift is not available here, so every statement about test behavior is
from reading. The tests are strongest on data-loss regressions and pure planning logic; the gaps are
the crash-recovery chain, the Abort plumbing, all of NetworkSpool, hostile input to the file
parsers, and CI that measures no coverage and counts a skipped test as a pass.

- **Not covered:** The 40 krouton-verify suites were not read; only their titles, the files of
  Suites 21, 27 and 29 by grep, and which symbols they reference. A behavior I call untested means:
  no reference under Tests/ and none under Sources/KroutonVerify; The per-file 'no test reference'
  figures come from a name-based scan (declared type names, or function names for Foo+Role.swift
  files, searched as whole words under Tests/). It can miss indirect coverage and can count a name
  that only appears in a comment; Rust tests under krouton-server/ and the Python checks in Scripts/
  are outside this scope and were not examined; The 136 KroutonApp source files without a test
  reference were not examined one by one; only …
- **Could not be run here:** Nothing was run. swift build, swift test and swift run krouton-verify
  are not possible on this Linux machine, so no test was executed, no coverage was measured and no
  repeated-run check for flaky tests was made; the timing finding is from reading only. I ran no
  cargo command and no Python check, because this scope did not need them. Only read-only commands
  (grep, sed, wc, ls) and one scratch Python script that reads the sources were used; nothing under
  /home/user/Krouton was changed.

Worth keeping as it is:

- Data-loss regressions are pinned with directory-listing and byte assertions:
  OutputFileReplacementTests, the 'LeavesFoldersAlone' and 'KeepsEarlierImage' families,
  ImageFileSinkTests (fresh against resumed rescue) and the torn-line case in
  BurnJournalInterruptedBurnTests.swift:59.
- Burn integrity has real negative tests: UnreadableAudioFailsBurnTests and
  UnreadableImageTrackFailsBurnTests (a failed read must fail the burn, not write silence), and
  DiscReadbackVerifierTests (mismatched sector, short disc, trailing data, changed image, cancel).
- The DVD shrink code is tested from byte-built IFO and NV_PCK fixtures (DVDShrinkFixtures.swift),
  has a refusal table (DVDShrinkTableTests.swift:33) and an end-to-end ffmpeg test that CI runs in
  its own job.
- Several tests check against an independent model instead of restating the code: RescueMapMarkTests
  (3,000 seeded marks against a byte array), the WindowLayoutTests width sweep, the scalar DSP
  reference with a BS.1770 anchor, and hostile saved values in SavedProjectRangeTests.
- Isolation habits are good almost everywhere: UUID-named temp folders with defer cleanup, in-memory
  preference stores for the cloud and format-chooser tests, an injected runTool in
  CarAudioCancelTests, and KroutonVerifyTests running every verify suite under `swift test`.

### TEST-01: Crash recovery is tested only on the clean path: RunLock never returns .unclean in any test, and SessionStore and CrashRecoveryController have none

- **Where:** `Tests/PersistenceTests/RunLockTests.swift:19`,
  `Sources/KroutonVerify/Domain/VerifyHarness+PersistenceSuite.swift:18`,
  `Sources/Persistence/RunLock.swift:67`, `Sources/Persistence/RunLock.swift:138`,
  `Sources/Persistence/SessionStore.swift:94`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:70` (at `758e19f`)
- **Severity:** medium · test gap · confidence high · effort S
- **Status:** confirmed
- **How it happens:** testRunLockCrashDetectionLifecycle acquires, calls markCleanExit, acquires
  again and asserts .clean both times. Suite 21 does the same and checks restoreDecision only for
  .clean and .anotherInstanceRunning. `.unclean`, `diedWhileRestoring` and `repeatedUncleanExits`
  appear in no file under Tests/ or Sources/KroutonVerify. SessionStore (scheduleSave, flush, load,
  discard) is named in Suite 21's title but never called, and CrashRecoveryController has no
  reference in any test. If the marker stopped being read, or the crash-loop rule inverted, every
  check stays green and the user either loses the session after a crash or gets a restore loop.
- **Evidence:** RunLockTests.swift:28 `XCTAssertEqual(first.verdict, .clean)` and :33
  `XCTAssertEqual(second.verdict, .clean)` are the only verdict assertions; grep for `\.unclean` in
  Tests and Sources/KroutonVerify returns nothing.
- **Suggested fix:** PersistenceTests: acquire, markRunning, drop the lock without markCleanExit,
  acquire again and expect .unclean with phase .running; drop before markRunning and expect
  askFirst(.diedWhileRestoring); acquire twice while the first is held and expect
  .anotherInstanceRunning. Add a SessionStore save, flush, load round trip and a truncated-file
  load.
- **Checked:** Read RunLock.swift, RunLockTests.swift, Suite 21, SessionStore.swift and
  CrashRecoveryController.swift:40-150. Grepped Tests and Sources/KroutonVerify for unclean,
  diedWhileRestoring, repeatedUncleanExits, SessionStore, CrashRecovery and RunLock. Did not run
  Swift.
- **Needs:** a Mac with Xcode 27.2
- **Already recorded:** CORE-05
- **Related:** CORE-05

### TEST-03: NetworkSpool has no XCTest target; the pinned-TLS check, the client and the key store are outside Suites 27 and 29 too

- **Where:** `Sources/NetworkSpool/SpoolSecureTransport.swift:68`,
  `Sources/NetworkSpool/SpoolServerClient+Events.swift:39` (at `758e19f`)
- **Severity:** medium · test gap · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** The 19 NetworkSpool files (3,645 lines) are referenced from zero files under
  Tests/. Suites 27 and 29 (916 lines) check frames, the manifest and upload sender, pairing,
  endpoint policy, the paired-server store, bundles, telemetry and drive fit. Nothing references
  SpoolTLS, SpoolServerClient and its three extensions, SpoolServerConnection, NWSpoolChannel,
  SpoolRemoteError or SpoolServerChoice; SpoolClientIdentity is reached only through pin(of:). The
  TLS verify block is the only place the server is authenticated and it is an inline closure, so no
  test can hand it a certificate. Control-message decoding has one hostile case. The iPadOS CI job
  only compiles this module.
- **Evidence:** `sec_protocol_options_set_verify_block(options, { _, peerTrust, complete in` ...
  `complete(isPinnedPeerKey(pin))` has no caller in any test; ControlChannelChecks.swift:38 is the
  single rejected-message check.
- **Suggested fix:** Add NetworkSpoolTests. Move the pin extraction into `SpoolTLS.pin(ofLeafIn:
  SecTrust) -> Data?` and test it with SpoolSelfSignedCertificate.make: P-256 leaf gives SHA-256 of
  the X9.63 key, a non-P-256 leaf or empty chain gives nil. Table-test SpoolControl(frame:) with
  each field removed or mistyped.
- **Checked:** Read NET-08, SpoolSecureTransport.swift:47-82 and
  SpoolServerClient+Events.swift:28-48. Listed Tests/ and grepped Tests and KroutonVerify for the
  type names.
- **Correction:** Report only what is new: the TLS pin check has no test and cannot be handed a
  certificate, and cite NET-08 for the rest. Remove the 'only place' claim. On the fix:
  SpoolSelfSignedCertificate.make builds only P-256 certificates, so the non-P-256 case needs a
  fixture DER, and an empty-chain SecTrust cannot practically be built. Extracting the pin function
  itself would work.
- **Needs:** a Mac with Xcode 27.2
- **Already recorded:** NET-08
- **Related:** NET-05

### TEST-04: File and feed parsers get one well-formed sample each; no boundary table and no mutation test

- **Where:** `Sources/ImageKit/DiscImageClassifier.swift:65`,
  `Sources/KroutonVerify/Formats/VerifyHarness+DiscImageInspectionSuite.swift:21`,
  `Sources/RescueKit/RescueMap.swift:144`, `Sources/OpticalCore/Console/DiscJugglerImage.swift:78`,
  `Sources/KroutonApp/Shell/StateAndModels/Depot/DepotFeed.swift:88`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/ProjectFile.swift:174`,
  `Sources/AudioKit/Rip/AccurateRipVerifier.swift:100` (at `758e19f`)
- **Severity:** medium · test gap · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** parseCueSheet is called once in all checks, with one sample cue.
  RescueMap.parse has three cases, DiscJugglerImage.parse two, ProjectManifest.decode one round trip
  (ContentKindDeckTests.swift:227). DepotFeed.decode, which reads JSON fetched from the network, and
  AccurateRipVerifier.parse are called by no test or suite. Wave 1 found three arithmetic traps in
  exactly these parsers by reading. The only parser with a real refusal table is the DVD title-set
  reader (DVDShrinkTableTests.swift:33). A user who opens a damaged .cue, .cdi, mapfile or .krut
  reaches code no test has fed anything but a clean file.
- **Evidence:** DiscImageClassifier.swift:62 `return ((mm * 60) + ss) * 75 + ff` traps on a large
  minute value; grep for `DepotFeed` under Tests and Sources/KroutonVerify returns nothing.
- **Suggested fix:** One robustness test per module reusing the seeded generator in
  RescueMapMarkTests.swift:13: take a valid sample, truncate it at every length and overwrite random
  spans with 0x00, 0xFF and digit runs for 2,000 rounds, and require only a return or a throw. Add
  boundary rows: huge INDEX time, mapfile size near Int64.max, .cdi pointer past the end.
- **Checked:** Grepped Tests and KroutonVerify for every parser and Sources for their callers. Read
  DiscImageClassifier.swift:54-63, AccurateRipVerifier.swift:100-122 and DepotFeed.swift:88-96. The
  overflow trap in parseMMSSFFToLBA is visible by reading (Int64 mm * 60 on a huge minute value). I
  did not check the 'only refusal table' claim exhaustively, and could not see the private IMG-03
  report.
- **Correction:** Remove AccurateRipVerifier from the untested list. Note that DepotFeed and
  ProjectManifest are already recorded. RescueMap and DiscJugglerImage each have one rejection or
  misplacement case, so they are not fed only clean input. A trap in a mutation test would kill the
  whole test process, which still turns CI red but does not isolate the case.
- **Needs:** a Mac with Xcode 27.2
- **Already recorded:** IMG-03

### TEST-02: The Abort plumbing in DriveController has no test of any kind

- **Where:** `Sources/DriveKit/Controller/DriveController+BurnPreparation.swift:14`,
  `Sources/DriveKit/Controller/DriveController+BurnPreparation.swift:41`,
  `Sources/DriveKit/Controller/DriveController+BurnPreparation.swift:57`,
  `Sources/DriveKit/Controller/DriveController+BurnPreparation.swift:103`,
  `Tests/DriveKitTests/DriveActionGateTests.swift:67` (at `758e19f`)
- **Severity:** low (the analyst said medium) · test gap · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** abortActiveBurn, addAbortHandler, removeAbortHandler, cancelOnAbort,
  runStoppableDriveWork, beginDriveWork, endDriveWork, beginPreparingBurn and endPreparingBurn are
  referenced from no file under Tests/ or Sources/KroutonVerify. They are plain main-actor
  bookkeeping (a handler dictionary and an abort counter) that every long preparation step relies
  on. A regression such as a handler not removed, the counter compared the wrong way, or
  cancelOnAbort not canceling its task leaves Abort without effect during a long image build, or
  lets a stepped job continue to the burn after Abort and spend a disc. DriveActionGateTests already
  shows a DriveController can be built in a test without a drive.
- **Evidence:** `if abortRequestCount == abortCount { activeJobPhase = "Idle" } else {
  activeJobPhase = "Operation Aborted by User"` is the only place an abort between steps becomes
  visible, and nothing asserts it.
- **Suggested fix:** DriveKitTests, @MainActor: begin work, abortActiveBurn, endDriveWork(since:)
  and expect the aborted phase; cancelOnAbort around a 60 s sleep returns canceled within a second
  after abortActiveBurn; runStoppableDriveWork hands a token that reads canceled after Abort; a
  removed handler is not called.
- **Checked:** Read DriveController+BurnPreparation.swift, DriveActionGateTests.swift and
  stopActiveOperation (DriveController+BurnSession.swift:430-458). Grepped Tests and KroutonVerify
  for the symbols, and Sources for abortRequestCount. The code is correct as written today.
- **Correction:** Keep the test gap for the DriveController plumbing (counter increment, handler
  dispatch and removal, cancelOnAbort, runStoppableDriveWork). Drop the endDriveWork evidence
  sentence. Say that a disc would be spent only if abortActiveBurn stopped counting or a caller's
  comparison broke, and that the callers need their own tests. This is not BRN-07.
- **Needs:** a Mac with Xcode 27.2
- **Already recorded:** BRN-07

### TEST-05: CI measures no coverage, counts a skipped test as a pass, and never runs the hardware-encode test

- **Where:** `.github/workflows/ci.yml:34`, `.github/workflows/ci.yml:105`,
  `.github/workflows/ci.yml:107`, `Tests/VideoKitTests/AVCHDEncodeTests.swift:105`,
  `Tests/VideoKitTests/DVDShrinkRealEncodeTests.swift:23` (at `758e19f`)
- **Severity:** low (the analyst said medium) · build and CI · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** `swift test` runs in one job, verify-macos, which does not install ffmpeg, so
  four tests throw XCTSkip and the job is green. The avchd-real-encode job installs ffmpeg and runs
  them with --filter, but if ffmpeg is not found there the same skips are again green.
  testMediaEngineStreamIsBlurayShaped also skips without a hardware H.264 encoder, and its own
  comment says most runners have none, so the h264_videotoolbox stream is not checked anywhere. No
  job passes --enable-code-coverage. By a name scan, 136 of 186 KroutonApp files (23,465 of 32,277
  lines) declare nothing a test mentions, including CrashRecoveryController.swift and
  CLIRunner.swift.
- **Evidence:** AVCHDEncodeTests.swift:106 `guard VideoHardware.hasH264Encoder else { throw
  XCTSkip("this Mac has no hardware H.264 encoder") }`; ci.yml has no `code-coverage` or `llvm-cov`
  line.
- **Suggested fix:** In the avchd job set an environment variable that turns the ffmpeg XCTSkip into
  XCTFail. Add `swift test --enable-code-coverage` and write `xcrun llvm-cov report` per target into
  the job summary as a report, like the unused-code job. Run the hardware-encode test on a physical
  Mac before a release.
- **Checked:** Read ci.yml, the XCTSkip sites, VerifyHarness+AVCHDSuite.swift:35-55 and
  open-questions.md:458-467. I could not see CI logs, so the runner's encoder rests on that record
  and the ci.yml step name says 'where the runner has one'.
- **Correction:** Keep two points: no coverage measurement, and skips are not distinguished from
  passes. Drop the claim that the h264_videotoolbox stream is checked nowhere. The '136 of 186
  files, 23,465 lines' figure depends on the heuristic; my own name scan gave 112 of 186 files and
  19,981 lines, so leave the number out.
- **Needs:** a Mac with Xcode 27.2

### TEST-07: Tests in the mandatory gate depend on wall-clock timing, real IOKit registration and process-wide preferences

- **Where:** `Tests/DriveKitTests/DriveHardwareWatchingTests.swift:50`,
  `Sources/KroutonApp/Shell/StateAndModels/StateStore.swift:248` (at `758e19f`)
- **Severity:** low (the analyst said medium) · reliability · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** testABurstOfSignalsGivesOneChange sends ten signals, sleeps a fixed 600 ms and
  expects exactly one change; the watcher coalesces with a 250 ms Task.sleep on the main actor, so a
  runner stalled for 350 ms gives 0 and a red build. testWatcherStartsOnceAndStopsCleanly requires
  IOKit and DiskArbitration to accept registrations on the CI machine.
  UndoAnalyzesRestoredTracksTests asserts that a background analysis has not finished yet. Four
  KroutonAppTests build the real StateStore, whose init reads PreferenceStorage.standard
  (UserDefaults.standard and iCloud), sets StateStore.shared and calls CloudSettings.start; they
  suppress saving by setting the production flag isHydratingPreferences.
- **Evidence:** `try await Task.sleep(for: .milliseconds(600))` then `XCTAssertEqual(changes.count,
  1)`; DriveHardwareWatcher.swift:27 `static let coalescingDelay: Duration = .milliseconds(250)`;
  StateStore.swift:249-251 `Self.shared = self`, `hydratePreferencesFromUserDefaults()`,
  `CloudSettings.start(store: self)`.
- **Suggested fix:** Give DriveHardwareWatcher an injectable coalescing delay and poll with a
  deadline instead of one fixed sleep. Give StateStore an `init(storage:)` as
  FormatChooserPreferences.swift:60 already has, and pass the tests' MemoryPreferenceStore. Replace
  the 'not finished yet' assertion with a gate the test controls.
- **Checked:** Read the tests, DriveHardwareWatcher.swift:27-105, StateStore.swift init and hydrate,
  CloudSettings.swift:73-88 and AudioProjectController init and startAnalysis. Did not run Swift.
- **Correction:** What remains is minor: one fixed 600 ms sleep in the burst test with a narrow
  flake window, and four tests that build the real StateStore against the test process's
  UserDefaults.standard and set isHydratingPreferences to suppress saves. Remove the Undo test from
  the finding. An init(storage:) on StateStore is a larger change than implied, because its setters
  go through the static Defaults bound to PreferenceStorage.standard (see VFY-04).
- **Needs:** a Mac with Xcode 27.2
- **Ask:** Run `swift test` 50 times on a loaded Mac and on the CI runner and report which of these
  tests fail.
- **Related:** DRV-01, PROJ-08, SET-01

## Build, CI, scripts, Xcode host

What was read: I read the manifest, both workflows, the scripts, the Xcode host project,
entitlements, Info.plists, packaging and GitHub templates, and followed a few calls into CLIRunner,
WidgetBridge and KroutonL10n. I ran read-only Python probes of the string catalog and manual checks.
A web search showed that xcode-27 is a GitHub-hosted image
(github.blog/changelog/2026-10-15-xcode-27-runner-image-generally-available), so I found no
self-hosted runner risk for fork pull requests.

- **Not covered:** Binary assets (Resources/*.icns, KroutonLogo.svg, the .ase and .clr palette
  files) were not opened; Scripts/renames.tsv, Scripts/spelling-allow.txt, local-review-cases.json
  and build-server.sh-style server deploy scripts were not read (not in the file list; no
  build-server.sh exists under Scripts/ in the list); apply-renames.py was read but not exercised
- **Could not be run here:** swift build, swift test, krouton-verify, xcodebuild of XcodeHost,
  bundle-app.sh (codesign, notarization, a launch from a moved app), a Homebrew install of the
  formula and cask, and an outskirts scan. I did not run clippy for Windows or macOS targets.
- **Security:** 1 finding from this part (CI-04) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- Scripts/ci-select-xcode.sh fails with the list of installed Xcodes instead of building with
  another toolchain.
- Disc output is checked by readers that share no code with the writers (check-hfs-image.py, the
  Linux HFS mount, libbluray in check-avchd-disc.py, system mounts of server images).
- The server workflow unpacks each package as a user would and checks the executable bit, checksums,
  installer dry runs and, where possible, that the binary runs.
- bundle-app.sh checks the provisioning profile's app ID, iCloud grant and expiry before embedding
  it, and fails rather than shipping an app that will not launch.
- extract-strings.py is cross-checked in CI against the format keys swiftc itself emits, and fails
  if no .stringsdata is found.

### CI-03: Homebrew formula installs the bare binary without its resource bundle and declares no Xcode requirement

- **Where:** `Packaging/Homebrew/Formula/krouton.rb:15`, `Packaging/Homebrew/Formula/krouton.rb:14`,
  `Packaging/Homebrew/Formula/krouton.rb:18`, `Packaging/Homebrew/Formula/krouton.rb:10` (at
  `758e19f`)
- **Severity:** medium · crash · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** After `brew install --HEAD`, only `Krouton` is in bin/;
  krouton_KroutonApp.bundle stays in the deleted build folder. `krouton` with no arguments opens the
  app, which calls Bundle.module through KroutonL10n.tr, and the generated accessor traps when the
  bundle is missing. The formula's test runs only CLI subcommands, so it passes. It also asks only
  for macOS 14, while the project needs Xcode 27.2 to build.
- **Evidence:** `bin.install ".build/release/Krouton"` only. bundle-app.sh: "Without it the app only
  finds its resources on the machine that built it." Man page: "Run without arguments, it opens the
  app."
- **Suggested fix:** Install the resource bundle beside the binary in libexec with a wrapper in bin,
  or make the formula CLI-only and have a run without arguments print help there. Add `depends_on
  xcode: ["27.2", :build]`.
- **Checked:** Read the formula and bundle-app.sh. Read install_symlink_p in Homebrew/brew main
  (Library/Homebrew/extend/pathname.rb:454-460) and ln_s in Ruby 3.3 fileutils.rb:706-715. Simulated
  the same-path case in scratch: ln_sf("Krouton", dir/Krouton) leaves 'Krouton -> Krouton' and
  reading it gives 'Too many levels of symbolic links'. Bundle.module behavior and the brew run
  itself were not run.
- **Correction:** The formula is broken twice. (1) Line 15 destroys the binary on a case-insensitive
  volume, so brew install should fail. (2) Once that is fixed, the resource bundle is still not
  installed, so running with no arguments opens the app without its resources. Fix: remove the
  symlink line, install the binary and *.bundle into libexec, and write one bin/krouton wrapper that
  execs libexec/Krouton. Also check that .build/release/Krouton exists with Swift 6.4's default
  build system (bundle-app.sh asks --show-bin-path …
- **Needs:** a Mac with Xcode 27.2
- **Ask:** Install the formula with --HEAD and run `krouton` with no arguments; also check that
  .build/release/Krouton exists under Swift 6.4's default build system.

### CI-07: The widget shows a running task forever after Krouton crashes or loses power

- **Where:** `XcodeHost/Widgets/KroutonWidgets.swift:61`,
  `Sources/OpticalCore/Models/Project/WidgetSnapshot.swift:35`,
  `Sources/KroutonApp/Shell/Services/SystemSurfaces/WidgetBridge.swift:57` (at `758e19f`)
- **Severity:** low · user experience · confidence high · effort S
- **Status:** confirmed
- **How it happens:** The app writes a snapshot with a running task, then crashes or the Mac
  restarts. The widget reloads every 15 minutes, reads the same file and shows "Writing 40%" until
  Krouton is next opened. `writtenAt` is stored but nothing reads it. A user may think a burn is
  still in progress.
- **Evidence:** `if let tasks = entry.snapshot?.tasks, !tasks.isEmpty {` with no age check; `public
  var writtenAt: Date` has no reader.
- **Suggested fix:** Have the app rewrite the snapshot periodically while tasks run, and treat tasks
  older than a few intervals as stale (show "Open Krouton to check"). Also clear tasks on normal
  termination.
- **Checked:** Read WidgetBridge, WidgetSnapshot and the widget; grepped for writtenAt and terminate
  hooks. applicationShouldTerminate (AppKitBridge.swift:187) blocks quit only for a busy drive or a
  multi-disc set and nothing clears the snapshot on quit, so a normal quit during another task (such
  as a Depot download) would also leave it. The suggested heartbeat fix is sound.
- **Needs:** a Mac with Xcode 27.2

### CI-08: The String Catalog gate passes while dialog, window, App Intents and widget text is missing

- **Where:** `Scripts/extract-strings.py:49`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetSheetView.swift:55`,
  `Sources/KroutonApp/Shell/App/KroutonApp.swift:48`,
  `Sources/KroutonApp/Shell/Services/SystemSurfaces/KroutonShortcutsIntents.swift:45`,
  `XcodeHost/Widgets/KroutonWidgets.swift:78` (at `758e19f`)
- **Severity:** low · localization · confidence high · effort M
- **Status:** confirmed
- **How it happens:** CALLS lacks confirmationDialog, Window and `@Parameter(title:)`, and
  `LocalizedStringResource = "…"` declarations are not calls. A probe found "Stop every drive now?",
  two window titles, five intent titles and seven parameter titles absent from the catalog. The
  script scans only Sources/KroutonApp, and the widget target has no catalog, so its text cannot be
  translated.
- **Evidence:** `CALLS = (r"KroutonL10n\.tr|Text|Button|Label|...` has no `confirmationDialog` or
  `Window`; `SOURCES = ROOT / "Sources" / "KroutonApp"`.
- **Suggested fix:** Add those call forms and declaration patterns to the collector, scan
  XcodeHost/Widgets into a catalog in that target, and add the script's own test cases for each
  form.
- **Checked:** Ran a Python probe against the catalog: missing are 1 of 1 confirmationDialog titles
  (BurnSetSheetView.swift:55), 2 of 5 window titles (KroutonApp.swift:48, 74), 5 of 5 intent titles,
  7 of 8 @Parameter titles, and also the TypeDisplayRepresentation 'Optical Disc Size'
  (KroutonShortcutsIntents.swift:22). Listed XcodeHost/Widgets and read Q13. No user-visible effect
  today, since only 15 keys have any translation. Intent and widget strings would also need the
  bundle fix in #2 in the Xcode build.
- **Needs:** a Mac with Xcode 27.2
- **Already recorded:** Q13 (these cases are not listed there)
- **Related:** DATA-02, DRV-01

### CI-01: `krouton span --medium cd800` plans for 700 MB discs

- **Where:** `Sources/KroutonApp/Shell/CLI/CLIRunner.swift:231`,
  `Sources/KroutonApp/Shell/CLI/CLIRunner.swift:164`,
  `Sources/KroutonApp/Shell/CLI/CLIRunner.swift:239`, `Packaging/man/krouton.1:39` (at `758e19f`)
- **Severity:** low (the analyst said medium) · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** A user runs `krouton span --medium cd800 <files>`, a size the man page and
  manual list. parseMediumToken tests `contains("80")` before `contains("800")`. "cd800" contains
  "80", so the 700 MB medium is chosen and the disc count is computed for the wrong blank. The 800
  branch can only be reached through "90". A mistyped size also silently becomes DVD-5.
- **Evidence:** `if l.contains("700") || l.contains("80") || l == "cd" { return .cd80Min700MB }`
  precedes `if l.contains("800") || l.contains("90")`; the last line is `return .dvd5Single`.
- **Suggested fix:** Match the documented tokens exactly with a switch, return nil for anything
  else, and exit with status 2 and the usage line. Add a test that every size in the man page maps
  to its own medium.
- **Checked:** Traced every documented token (cd650, cd700, cd800, minidvd, dvd5, dvd9, bd25, bd50,
  bdxl100, bdxl128) through parseMediumToken; only cd800 maps wrongly. Grep found no other caller
  and no test in Tests or KroutonVerify.
- **Correction:** The defect holds; lower the severity to low. The suggested fix also needs the
  usage string at CLIRunner.swift:164 updated, because it omits cd800 and minidvd.

### CI-02: The Xcode-built app gets no .lproj folders, so SwiftUI literals stay English

- **Where:** `XcodeHost/project.yml:36`, `Scripts/bundle-app.sh:73`, `Scripts/bundle-app.sh:81`,
  `.github/workflows/ci.yml:135`, `.github/workflows/ci.yml:173` (at `758e19f`)
- **Severity:** low (the analyst said medium) · localization · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** Text("Burn") and other literals are looked up in the main bundle.
  bundle-app.sh copies the language folders there. The Xcode project adds only App sources, the
  privacy manifest and the icon, with no copy step. In that app, only KroutonL10n.tr text (package
  bundle) can be translated. The xcode-app job never checks for .lproj folders, unlike bundle-app.
- **Evidence:** bundle-app.sh: "SwiftUI looks literals such as Text(\"Burn\") up in the app's bundle
  and KroutonL10n.tr in the resource bundle, so both get the .lproj folders." project.yml sources:
  App, PrivacyInfo.xcprivacy, AppIcon.icns.
- **Suggested fix:** Add a build phase to the app target that puts the compiled language folders
  into Contents/Resources (or add the catalog as a target resource), and make the xcode-app job test
  for zh-Hans.lproj/Localizable.strings there.
- **Checked:** Read project.yml, bundle-app.sh and the ci.yml xcode-app job (no .lproj check).
  Parsed Localizable.xcstrings for translated keys and grepped each one's call sites. Xcode's
  packaging behavior could not be run here.
- **Correction:** Low severity. This is a latent gap that matters once more strings are translated
  and releases move to the Xcode project. Worth adding to Q17. Today only one translated SwiftUI
  literal would differ.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** Build the Xcode app, list Contents/Resources/*.lproj, and launch with -AppleLanguages
  '(zh-Hans)' to see whether a translated literal appears.
- **Already recorded:** Q17 (shipping from the Xcode project) does not mention this
- **Related:** CI-05

### CI-05: The version is hard-coded in several places; `--version` ignores the release VERSION

- **Where:** `Sources/KroutonApp/Shell/CLI/CLIRunner.swift:14`, `Scripts/bundle-app.sh:55`,
  `Scripts/bundle-app.sh:137`, `XcodeHost/Info.plist:37`, `XcodeHost/project.yml:24`,
  `XcodeHost/Widgets/Info.plist:16` (at `758e19f`)
- **Severity:** low (the analyst said medium) · build and CI · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** `VERSION=1.1.0 ./Scripts/bundle-app.sh` stamps Info.plist, but `krouton
  --version` still prints 1.0.0, which bug reports ask for. Separately, raising MARKETING_VERSION in
  project.yml changes only the widget: the app's Info.plist holds literal 1.0.0 and 100, so app and
  extension versions diverge. The script runs `--version` without comparing the output.
- **Evidence:** `static let versionString = "1.0.0"`; app plist `<string>1.0.0</string>`; widget
  plist `<string>$(MARKETING_VERSION)</string>`.
- **Suggested fix:** Read CFBundleShortVersionString in CLIRunner with a single fallback constant,
  use $(MARKETING_VERSION) and $(CURRENT_PROJECT_VERSION) in the app plist (bundle-app.sh overwrites
  them anyway), and make bundle-app.sh fail if `--version` does not contain $VERSION.
- **Checked:** Read the cited files, grepped the repository for 1.0.0 and versionString, and checked
  that .github/ISSUE_TEMPLATE/bug_report.yml:43 asks for krouton --version.
- **Correction:** Report it as low, cite the existing readability-pass note for the CLI constant,
  and keep the app and widget plist mismatch as the new part. Formula/krouton.rb:22 and the man page
  header also hard-code the version. If CLIRunner reads Bundle.main, check on a Mac that it resolves
  when run through the cask's symlink, or the fallback constant will still be printed.
- **Related:** CI-02, CI-06

### CI-06: No release workflow: app releases are manual and the signed zip is never notarized or stapled

- **Where:** `Scripts/bundle-app.sh:13`, `Scripts/bundle-app.sh:141`,
  `Packaging/Homebrew/Casks/krouton.rb:7`, `.github/workflows/krouton-server.yml:161`,
  `docs/server/index.html:42` (at `758e19f`)
- **Severity:** low (the analyst said medium) · build and CI · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** To cut a version, someone builds each architecture by hand, notarizes
  separately, must staple and re-zip (which changes the printed SHA-256), and pastes hashes into the
  cask. Server binaries exist only as Actions artifacts: they need a GitHub sign-in, expire under
  the retention setting, and are rebuilt only when server paths change.
- **Evidence:** "Notarize the zip separately with notarytool." No notarytool or stapler call exists.
  Server page: "There is no published release yet: each build is produced by the project's automated
  checks".
- **Suggested fix:** Add a tag-triggered workflow that builds, signs, notarizes, staples, zips,
  computes checksums and attestations, and attaches app and server archives to a draft GitHub
  Release that the owner publishes.
- **Checked:** Listed the workflows, grepped Scripts and .github for notarytool and stapler, read
  the cask, the server workflow, docs/server/index.html:42 and the open-questions entries.
- **Correction:** Present it as a process proposal that extends Q17 and the Q23 'Left' item: the new
  part is one tag-triggered workflow that notarizes, staples, checksums and attaches app and server
  archives to a draft release. It is not a newly found gap.
- **Needs:** the owner's decision
- **Already recorded:** Q17 covers only signing the Xcode build
- **Related:** CI-05, OPS-06

## Documentation and the manual

What was read: Checked README, ARCHITECTURE, CONTRIBUTING, SECURITY, the dev-notes, the 11 manual
chapters, the website, the schemas and the privacy manifests against Package.swift, the Swift
sources and the server, with grep and short reads into code. Ran a link and anchor check, a dry run
of the rename script on a copy, and one Rust probe test on a copy of the server.

- **Not covered:** CHANGELOG.md: searched and checked with git only, as the instructions asked;
  dev-notes/open-questions.md: headings, table and searches only, as the instructions asked;
  dev-notes/readability-pass/, naming-and-structure.md, original-specification.md: skimmed;
  docs/assets/site.css: first part only (styling, no claims);
  Sources/KroutonApp/Resources/depot-snapshot.json: printed in one pass and searched for URL
  schemes; entries not checked one by one; Published schemas: krut coreSpec compared with
  KroutCoreSpec; set-index and depot-feed types not compared field by field with their Swift types;
  Manual menu and control names: only a rough automated check of bold terms; shortcuts rely on the
  passing …
- **Could not be run here:** No Swift toolchain: swift test and krouton-verify were not run, and the
  app was not launched. Would have downloaded the Knoppix and Tiny Core Depot entries from a bundled
  Krouton.app to confirm the App Transport Security failure, and compared server-card controls and
  manual control names on screen. No burner or second computer for a live pair, unpair and reconnect
  run.
- **Security:** 2 findings from this part (DOC-01, DOC-03) are in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- The dependency rules in ARCHITECTURE.md section 2 match the target dependencies in Package.swift.
- A script over all tracked Markdown and HTML files found no broken relative link or anchor.
- The server.conf keys and commands in krouton-server/README.md match config.rs and main.rs.
- The manual says plainly what is not built or not tested on players and hardware; keep that.
- The 8 MiB frame and 256 KiB JSON caps in SECURITY.md exist on both the Rust and Swift sides.

### DOC-02: Two Depot downloads use plain HTTP, which the packaged app's transport security should block

- **Where:** `Sources/KroutonApp/Resources/depot-snapshot.json:124`,
  `Sources/KroutonApp/Resources/depot-snapshot.json:290`,
  `Sources/KroutonApp/Shell/StateAndModels/Depot/DepotFeed.swift:284`, `XcodeHost/Info.plist:126`
  (at `758e19f`)
- **Severity:** medium · wrong result · confidence medium · effort S
- **Status:** confirmed
- **How it happens:** The user picks Knoppix 9.1 CD or Tiny Core in the Depot. fetchImage passes the
  http:// URL unchanged to URLSession. The app's Info.plist, used by bundle-app.sh and the Xcode
  project, allows insecure loads only for accuraterip.com, so the download should fail with an ATS
  error. The manual says choosing an entry downloads it.
- **Evidence:** `"url": "http://ftp.knoppix.nl/..."`, `"url": "http://tinycorelinux.net/..."`; `try
  await URLSession.shared.download(from: download.url, ...)`; NSExceptionDomains holds only
  accuraterip.com.
- **Suggested fix:** Point both feed entries at HTTPS mirrors and make the depot's generator and a
  test reject non-HTTPS download URLs. If a project offers only HTTP, make it a `link` entry.
- **Checked:** Read both snapshot entries, fetchImage, the ATS dictionary in Info.plist and the
  scripts that use that plist. Grepped all plist, yml and sh files for other ATS settings (none) and
  grepped the depot feed schema.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** In a bundled Krouton.app, download the Tiny Core entry and report the error, if any. Also
  check whether both hosts serve HTTPS.

### DOC-04: The public home page is out of date and overstates verification

- **Where:** `docs/index.html:70`, `docs/index.html:29`, `docs/index.html:66`,
  `Sources/KroutonApp/Resources/Manual/manual-03-audio-cds.md:12` (at `758e19f`)
- **Severity:** medium · documentation · confidence high · effort S
- **Status:** confirmed
- **How it happens:** A visitor reads that rescue is still to come, although it ships and the manual
  and README list it. The same page says Krouton reads every sector back to prove the disc matches,
  but audio CDs are never read back and Verify can be turned off.
- **Evidence:** "Rescuing damaged discs is next on the list." "then reads every sector back to prove
  the disc matches". Manual: "Audio discs aren't read back afterwards".
- **Suggested fix:** Say that rescue works today, and limit the read-back claim to data discs and
  images with Verify on.
- **Checked:** Read docs/index.html in full and grepped README and the manual for rescue, read-back
  and Verify. No dev-note records the home page being out of date.

### DOC-05: CHANGELOG has no entry for any of pull requests 107 to 112

- **Where:** `CHANGELOG.md:5`, `CONTRIBUTING.md:127` (at `758e19f`)
- **Severity:** low (the analyst said medium) · documentation · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** Six merges dated 2026-12-13 changed user-visible behavior (refusing tracks
  under 4 seconds, failing burns on unreadable audio, keeping saved images, CD-Text counting, Erase
  and Eject gating, set planning). None touched CHANGELOG.md, so the first release notes will miss
  them.
- **Evidence:** `git diff --numstat <merge>^1 <merge> -- CHANGELOG.md` is empty for 35a0966,
  c236635, 7e75556, cb74dc6, 5560adf and 758e19f. CONTRIBUTING: "Add a line under Unreleased ... for
  anything a user ... would notice."
- **Suggested fix:** Add Unreleased entries for the six pull requests, and consider a CI warning
  when app or server sources change without a CHANGELOG line.
- **Checked:** Ran git diff --numstat and --name-only from the first parent for each of the six
  merges, grepped CHANGELOG.md for the changed topics, and read CONTRIBUTING section 9.
- **Correction:** Severity low, not medium. This is a missing-notes process gap with no effect on
  the product, and most of these are fixes to features that have never been published. The added
  entries still belong under the existing Unreleased 'Fixed' and 'Changed' sections. A CI warning is
  optional.
