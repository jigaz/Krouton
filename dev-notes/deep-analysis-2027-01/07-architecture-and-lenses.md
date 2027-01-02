# Deep analysis, January 2027: Architecture, product and cross-cutting lenses

Part of [`README.md`](README.md). Read at `758e19f`; line numbers drift as the code changes.
Each finding was written by one AI agent from reading the code. **Status** says how far it has been
checked since: "not verified" means nobody else has looked yet; "confirmed" and "partly confirmed"
mean a second agent tried to refute it from the code and could not; "confirmed twice" means a third
agent re-derived it from scratch. None of this was run on a Mac.
Answer by id: Confirmed, Rejected (with the line that rules it out) or Unclear.

## Architecture and product

What was read: Cross-cutting read of the Swift package and the Rust server for structure, duplicated
facts, compatibility and pending decisions. I built inventories with grep (imports per module,
capacity and sector constants, error types, log call sites, version strings, vector users, Codable
enums), then read in full the files the inventories pointed at: project and session saving, the KRSP
control decoder and connection loop, the burn coordinator and both image-burn paths, the six files
behind the nine PENDING_INTEGRATION entries, and the shared UDF vector tests. Nothing was built or
run; every claim rests on the source lines cited.

- **Not covered:** The Merkle manifest and endpoint policy twins (SpoolTransferManifest.swift / krsp
  manifest.rs, SpoolEndpointPolicy.swift / krsp endpoint.rs): located, not compared line by line;
  Bundle name rules (SpoolBundleWriter.swift / krsp bundle.rs): only the vector tests' existence was
  checked; krouton-server session.rs, connection.rs and jobs/: grepped for error handling only; line
  265's surrounding code was not read; The other 22 StateStore extension files and 14
  DriveController extension files: counted and grepped, not read in full; Most of KroutonApp's 186
  files, all of Features/, and the Xcode host project; Suite 28's source and the other verify
  suites, beyond the lines that use the vectors; …
- **Could not be run here:** No Swift toolchain here, so nothing was compiled or run: swift test,
  swift run krouton-verify, and the project save-and-reopen check for the first finding. I ran no
  cargo command either; the Rust claims come from reading the source and the given baseline. With a
  Mac I would have saved and reopened an Audio CD project, removed the three SwiftUI imports in
  DriveKit to see whether the build still passes, and built one tree with both UDF writers to
  compare hashes outside the two fixed vectors.

Worth keeping as it is:

- Shared vectors are checked from both languages with documented regeneration commands: KRSP frames,
  control messages, pairing, bundles and two UDF image hashes (Vectors/,
  krouton-server/crates/krsp/tests/, Sources/KroutonVerify/KroutonServer/).
- The reachability ratchet: Suite 28 with PENDING_INTEGRATION.md makes unwired public types visible,
  dated and only able to shrink.
- The portable core is enforced twice, by Suite 31 and by an iPadOS CI build, and NetworkSpool
  depends only on OpticalCore (Package.swift:43).
- Burn decisions are pure and testable without hardware: BurnCoordinator.stepAfterBurn takes the
  pool inout, and BusArbitrationState takes time as a parameter
  (Sources/BurnKit/BurnCoordinator.swift:139,
  Sources/BurnKit/BurnPowerAndBandwidthArbiter.swift:83).
- Wire input is bounded and partly tolerant already: control frames capped at 256 KiB, text fields
  at 256 characters, unknown media states and error codes mapped to safe defaults
  (Sources/NetworkSpool/SpoolControlMessages.swift:25, :34, :267).

### ARCH-01: Save Project leaves out the Audio CD editor's project, so track edits are gone when a .krut is reopened

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Project/ProjectFile.swift:138`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/ProjectFile.swift:283`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/StateStore+ProjectOpening.swift:69`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/SessionSnapshot.swift:21`,
  `Sources/AudioKit/Project/AudioProject.swift:145`,
  `Sources/KroutonApp/Resources/Manual/manual-01-getting-started.md:54` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort M
- **Status:** confirmed
- **How it happens:** Stage tracks for an Audio CD, edit titles and performers, set crossfades,
  album CD-Text and a UPC, then choose File › Save Project. `buildProjectManifest` stores only the
  file list (`stagedSources`); `ProjectManifest` and docs/schema/krut/v1.json have no audio field.
  Opening the file later runs `audioController.clearAll()` and `add(urls)`, which makes new tracks
  from the paths alone. `AudioTrack.title`, `performer`, `transitionToNext` and
  `AudioProject.albumTitle`, `albumPerformer`, `upc`, `writeCDText`, `defaultTransition` and
  `discMetadata` are not restored. The launch session does save `audioProject`, so nothing looks
  wrong until a project is reopened. The manual says a project stores 'the file list', with no
  warning that edits are left out.
- **Evidence:** `audioController.clearAll()` then `audioController.add(audioDeck.map(\.url))`
  (StateStore+ProjectOpening.swift:69-70). `var audioProject: AudioProject` is a field of
  PersistedSessionSnapshot only (SessionSnapshot.swift:21); ProjectManifest's fields end at
  `otherDeckSources` (ProjectFile.swift:138-162).
- **Suggested fix:** Add an optional `audioProject` to ProjectManifest and the schema, with each
  track's source stored as a ProjectSourceRecord so relative paths and bookmarks still work; restore
  it with `audioController.restore(_:)` as CrashRecoveryController.swift:258 does. Add a
  save-and-open round-trip test in KroutonAppTests. Do it before the format is frozen.
- **Checked:** Read buildProjectManifest, decode, applyProjectManifest, syncAudioDeckWithProject,
  AudioProject.append, AudioProjectController add/restore/clearAll, grepped every startsNewDisc
  writer, and saw that the only manifest round-trip test (ContentKindDeckTests.swift:224) is about
  decks.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** On a Mac: edit one track title and one crossfade, save the project, clear the deck, open
  the .krut. Are the edits back? Also check what `AudioProject.append(urls)` fills in from file
  tags.
- **Related:** ARCH-03, LBL-04

### ARCH-03: The first release would freeze inert .krut fields, an unchecked schema version and English display text as saved values

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Project/ProjectFile.swift:141`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/ProjectFile.swift:174`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/ProjectFile.swift:233`,
  `Sources/OpticalCore/Models/Project/KrutProject.swift:31`, `docs/schema/krut/v1.json`,
  `Sources/OpticalCore/Spanning/SpanningDiscMedium.swift:7`,
  `Sources/VideoKit/VideoDiscPlanner.swift:6` (at `758e19f`)
- **Severity:** medium · architecture · confidence high · effort M
- **Status:** confirmed
- **How it happens:** Q7 records that saved names can't change once a release ships. Three things
  would be frozen by accident. (1) docs/schema/krut/v1.json requires `perform_opc_before_write`,
  `ephemeral_auto_purge_on_complete` and `write_method`; the writer always stores true, true and one
  fixed phrase, and nothing reads them back. (2) `schemaVersion` and `spec_version` are written but
  never checked: `ProjectManifest.decode` accepts any value, so a later 2.x file with extra optional
  fields opens in 1.x and loses them at the next save. (3) Eighteen Codable string enums use English
  display text as raw values; `SpanningDiscMedium`'s own comment says they are saved in projects,
  for example 'CD-R 90 min / 800 MB (Overburn)'.
- **Evidence:** `performOPCBeforeWrite: true, ephemeralAutoPurgeOnComplete: true`
  (ProjectFile.swift:233-234). 'Recorded in the project; Krouton sends no OPC command, so nothing
  acts on it.' (KrutProject.swift:31). `return try JSONDecoder().decode(ProjectManifest.self, from:
  data)` with no version test (ProjectFile.swift:178).
- **Suggested fix:** While one format is still allowed: remove the three inert fields from
  KrutCoreSpec and the schema; refuse a project whose `schemaVersion` major isn't 1 with 'made by a
  newer Krouton'; give saved enums short stable raw values (`cd80`, `dvd5`) and keep the wording in
  their `title`.
- **Checked:** Grepped every use of the three fields and of schemaVersion/spec_version, read the
  schema head and Q7, and counted Codable String enums with display-text raw values by script (about
  18-19, consistent with the claim).
- **Needs:** the owner's decision
- **Ask:** Which of the 18 enums (FinderSortKey, Projection, Seam, VectorBackgroundStyle,
  KaleidoscopeMirrorRig, GPUSeedPattern, VectorShapeKind, TrackPregapStyle, SpanningDiscMedium,
  PoolDispatchMode, VideoTargetMedium, CrossfadeCurve and others) actually reach a saved project or
  session?
- **Already recorded:** open question 7
- **Related:** ARCH-01, LBL-03

### ARCH-06: The Swift and Rust UDF writers are compared on two small fixed trees only; the multi-extent, long-directory and Unicode paths are never cross-checked

- **Where:** `krouton-server/crates/server-core/src/disc/tests.rs:51`,
  `krouton-server/crates/server-core/src/disc/tests.rs:543`,
  `Sources/KroutonVerify/Formats/VerifyHarness+AVCHDSuite.swift:194`,
  `krouton-server/crates/server-core/src/disc/udf.rs:94`,
  `Sources/ImageKit/UDFDescriptors.swift:109`,
  `krouton-server/crates/server-core/src/disc/tree.rs:14` (at `758e19f`)
- **Severity:** medium · test gap · confidence high · effort M
- **Status:** confirmed
- **How it happens:** Each side builds a hard-coded tree in its own test code and compares the
  image's SHA-256 with one stored line. The Blu-ray tree is five ASCII-named files, the largest
  307,200 bytes; the DVD tree is eight files up to 300,000 bytes. Byte agreement is therefore never
  checked for a file longer than one extent (0x3FFFF800 bytes, the normal case for a real .m2ts), a
  directory longer than one block, non-ASCII names or an empty file. Rust's `data_tree` covers the
  last three for the Rust writer alone. A change to `extents`, name encoding or directory packing on
  one side passes both suites. The tree itself is written twice, once per language.
- **Evidence:** Swift: `("BDMV/STREAM/00000.m2ts", 6144 * 50, 5)`
  (VerifyHarness+AVCHDSuite.swift:196). Rust: `fs::write(root.join("BDMV/STREAM/00000.m2ts"),
  pattern(6144 * 50, 5))` (tests.rs:59) and `check_vector("udf-bd-v1", bd_tree, UDF_VECTOR)`
  (tests.rs:570).
- **Suggested fix:** Describe the trees once in `Vectors/udf-trees-v1.json` (path, size, pattern
  seed, sparse flag), read by both sides. Add cases: a sparse 1.5 GiB stream, 90 long names in one
  folder, Unicode names, an empty file. In the verify-macos job, build each tree with both writers
  and compare the hashes directly.
- **Checked:** Read data_tree, dvd_tree, bd_tree, check_vector and udf_vector in tests.rs, the Swift
  vector checks in VerifyHarness+AVCHDSuite.swift:185-250, listed Tests/ImageKitTests, and grepped
  both writers and the CI workflows for other UDF comparisons.
- **Needs:** a Mac with Xcode 27.2 (the macOS CI runner has both toolchains)
- **Related:** IMG-06

### ARCH-02: KRSP has no version negotiation, and the app ends the session on any control message or job state it doesn't know

- **Where:** `Sources/NetworkSpool/SpoolServerConnection.swift:169`,
  `Sources/NetworkSpool/SpoolControlMessages.swift:326`,
  `Sources/NetworkSpool/SpoolControlMessages.swift:362`,
  `Sources/NetworkSpool/SpoolWireFrame.swift:106`,
  `Sources/NetworkSpool/SpoolSecureTransport.swift:41`,
  `Sources/NetworkSpool/SpoolServerClient+Events.swift:131`,
  `krouton-server/crates/krsp/src/frame.rs:158`, `krouton-server/crates/krsp/src/control.rs:580`,
  `krouton-server/crates/server-core/src/session.rs:265` (at `758e19f`)
- **Severity:** medium · architecture · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Nothing negotiates a version. `hello` carries the app and device names;
  `welcome` carries a version string the client only prints. Both sides require the frame header's
  version byte to equal 1, and the Bonjour `pv` hint is parsed in Swift but never read. The server
  answers a control message it can't read with `badRequest`. The client does the opposite:
  `SpoolControl(jsonObject:)` returns nil for an unknown `type` or an unknown job `state`, and
  `route` throws, which ends the event stream. So the first server that adds one message type or one
  job state disconnects every older app with 'Unreadable control message' while its job keeps
  burning.
- **Evidence:** `guard let message = SpoolControl(frame: frame) else { throw
  Failure.protocolError("Unreadable control message") }` (SpoolServerConnection.swift:169). `let
  state = (o["state"] as? String).flatMap(SpoolJobState.init(rawValue:))`
  (SpoolControlMessages.swift:362). `SpoolMediaState(wire:)` already falls back to `.unknown`.
- **Suggested fix:** Before the first release: have the client skip unknown control types and read
  an unknown job state as a non-terminal `.unknown`; add `protocol` and `minProtocol` numbers to
  `hello` and `welcome` and regenerate krsp-control-v1.txt; show 'update Krouton' or 'update Krouton
  Server' for `unsupportedVersion` and for a `pv` mismatch in the browse list.
- **Checked:** Read route, receiveLoop, SpoolControl(jsonObject:) and job(), runEvents
  (SpoolServerClient.swift:244-259), the follow loop, SpoolFrameHeader.decode, and grepped for
  readers of protocolVersion and for the server's badRequest path (session.rs:265).
- **Correction:** The app does not simply stay disconnected. waitForTerminalState
  (SpoolServerClient+Burn.swift:185-206) reconnects and re-sends watch every 2 s. A one-off unknown
  message costs one reconnect, and a later known state such as done still ends the job correctly.
  The harm is repeated: a persisting unknown state, or a new message sent on every connection, gives
  a connect/disconnect loop. A successful send resets `failures` to 0, so that loop never gives up.
  It is still worth fixing before the first release, while old …
- **Needs:** nothing for the Rust side; a Mac with Xcode 27.2 for the Swift side
- **Ask:** Confirm in session.rs around line 265 that the server keeps the connection open after
  replying badRequest to an unknown control type, and check what text the app shows for
  SpoolWireError.unsupportedVersion (it falls to `default: error.localizedDescription`).
- **Related:** NET-07, WIRE-07

### ARCH-07: Burning one image file is implemented twice with different rules, and multi-disc sets always burn at maximum speed

- **Where:** `Sources/DriveKit/Images/DiscImageBurner.swift:122`,
  `Sources/DriveKit/Controller/DriveController+BurnSession.swift:217`,
  `Sources/DriveKit/Controller/DriveController+BurnSession.swift:234`,
  `Sources/BurnKit/BurnSetScheduler.swift:64`, `Sources/BurnKit/BurnCoordinator.swift:95`,
  `Sources/DriveKit/Controller/DriveController+AudioBurn.swift:131`,
  `Sources/DriveKit/Controller/DriveController+DiscJugglerBurn.swift:50` (at `758e19f`)
- **Severity:** medium · architecture · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** `DRBurn` is created in five places. The image burn exists twice. The queue
  path (`beginImageBurn`, then `startWriting`) takes the card's speed, simulate, verify, overwrite
  and leave-open settings and ejects. The set path (`DiscImageBurner.burn`) hard-codes maximum
  speed, no simulation and blank media only, and mounts the disc for its own SHA-256 read-back. So
  an archival multi-disc set always burns at the drive's top speed; BurnSetSheetView and
  BurnSetController contain no speed setting. `OpticalDrive.write(image:onPhase:)` has no options
  parameter, so the `BurnPayload` step proposed in open question 11 would carry this split along
  unless options are added first.
- **Evidence:** `props[DRBurnRequestedSpeedKey] = NSNumber(value: Float(65535.0))`
  (DiscImageBurner.swift:127) against `props[DRBurnRequestedSpeedKey] = NSNumber(value:
  Self.requestedSpeedKBs(from: context.requestedSpeedLabel))`
  (DriveController+BurnSession.swift:240).
- **Suggested fix:** Smallest next step, with no change in what the hardware is asked to do: one
  DriveKit function that builds the image `DRBurn` from a `BurnWriteOptions` value; both paths call
  it with today's values. Then add `options:` to `OpticalDrive.write` and a speed picker to the set
  sheet.
- **Checked:** Grepped every DRBurn( and DiscImageBurner use, read both property blocks, grepped the
  BurnSet files for speed, simulate and eject, and read open questions 11 and 31.
- **Correction:** Only sets burned through the burn-set sheet (BurnSetController) are fixed at
  maximum speed. Burner cards also burn multi-disc Audio CD and data sets, one disc per ticket (Q31,
  StateStore.plannedBurnDisc), through the drive-controller path, which honors the card's speed,
  simulate and verify settings. The two unmerged paths are already recorded in open question 11; the
  new part is that the set path silently lacks speed and simulate options.
- **Needs:** a Mac with Xcode 27.2; a burner and discs to confirm unchanged behavior
- **Already recorded:** open question 11
- **Related:** CONC-03, DRV-04

### ARCH-04: PENDING_INTEGRATION.md: of the nine entries due 2027-01-31, the code supports deleting eight and wiring in PeakPyramid

- **Where:** `PENDING_INTEGRATION.md:30`,
  `Sources/OpticalCore/Console/ConsoleMasteringConfig.swift:3`,
  `Sources/LabelKit/DiscHubGeometry.swift:27`,
  `Sources/KroutonApp/Shell/StateAndModels/Label/LabelDocument.swift:57`,
  `Sources/AudioKit/Analysis/AudioAnalysisService.swift:228`,
  `Sources/RescueKit/RescuePolicy.swift:45`, `Sources/RescueKit/DiscRescuer.swift:66`,
  `Sources/BurnKit/BurnPowerAndBandwidthArbiter.swift:190`,
  `Sources/AudioKit/Crossfade/PeakPyramid.swift:30` (at `758e19f`)
- **Severity:** low (the analyst said medium) · architecture · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** `ConsoleMasteringConfig`: only a Codable round-trip check uses it, and its
  comment says no bitsetting or OPC command is sent. `DiscHubGeometry`: the label canvas uses
  `DiscLabelGeometry` presets (118/23 and 118/41 mm), and `canvasPixelDimension` ignores `self`,
  giving 120 mm for the 80 mm case. `TrackAutoIdentifier` and `IdentifiedTrackMetadata`:
  `AudioAnalysisService` already calls `FilenameTitleGuess.guess`. `RescuePolicy` and its two types:
  `DiscRescuer` copies, trims, scrapes and retries on read errors and has no C2 counts to pass in.
  `DriveBufferSample`: the only DRStatus keys the code reads are state, percent, speed and track, so
  nothing reports buffer fill. `PeakPyramid`: tested against a scalar reference and gives real
  waveforms.
- **Evidence:** 'Retro-console burn options. Not wired to any burn yet ... Krouton sends no
  bitsetting or OPC commands.' (ConsoleMasteringConfig.swift:3-4). `Int(((120.0 / 25.4) *
  dpi).rounded())` (DiscHubGeometry.swift:28). `let guess = FilenameTitleGuess.guess(from: url)`
  (AudioAnalysisService.swift:228).
- **Suggested fix:** Delete the eight types with their checks (Suite 16, RescuePolicyTests, the
  round-trip and pixel checks) and update the suite list; remove `record` and the starvation state
  with `DriveBufferSample`, unless a two-burner test shows a need. Build `PeakPyramid` at staging in
  `AudioAnalysisService` and draw it in the montage editor.
- **Checked:** Grepped every listed type across Sources and Tests, read DiscHubGeometry, the label
  presets, readTags, the arbiter, PeakPyramid, the montage canvas draw loop, SuiteList and the
  reachability suite.
- **Correction:** The montage editor already draws real waveforms.
  MontageWaveformCanvas.swift:310-350 samples the FramePeaks head and tail windows computed by
  AudioAnalysisService (framePeaks), fed at MontageWorkspaceView.swift:58-59, and there is no
  synthetic fallback. So the PENDING_INTEGRATION plan ('replace the synthetic waveform bars') is
  stale, and building PeakPyramid at staging would largely duplicate this. PeakPyramid should be
  deleted too, or wired only if a zoomable full-track view is wanted. Deleting also means …
- **Needs:** the owner's decision; a Mac with Xcode 27.2
- **Ask:** Does DiscRecording expose any buffer-fill status key? I know of none; if there is one,
  DriveBufferSample could be wired instead of deleted.
- **Already recorded:** PENDING_INTEGRATION.md

### ARCH-05: A failed burn leaves almost no trace: five log statements in all the Swift code and no diagnostic export

- **Where:** `Sources/OpticalCore/Models/Project/DiagnosticLog.swift:7`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:150`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/StateStore+ProjectOpening.swift:28`,
  `Sources/KroutonApp/Shell/App/WorkspaceCommands+EditAndView.swift:221`,
  `Sources/KroutonApp/Shell/Workspace/MasteringReportSheet.swift:124`,
  `Sources/NetworkSpool/SpoolServerClient.swift:103`,
  `Sources/KroutonApp/Shell/CLI/CLIRunner.swift:14` (at `758e19f`)
- **Severity:** low (the analyst said medium) · reliability · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** A local burn fails. The report sheet shows DiscRecording's error and sense
  text, and Expert Mode can copy a telemetry log. After the sheet closes nothing is left: a search
  finds three `Logger` declarations and five calls, all in KroutonApp; DriveKit, BurnKit, ImageKit,
  AudioKit, VideoKit and RescueKit log nothing, though `KroutonDomainIdentity.Module` names a
  subsystem for each. Help › Report a Problem is a plain link to the issue page, so a report carries
  no app or macOS version, drive model, firmware, media ID or log unless the user types them. Only
  the burn-server card can export a log (200 lines kept in memory). The CLI prints a hard-coded
  1.0.0.
- **Evidence:** `Link(KroutonL10n.tr("Report a Problem"), destination:
  KroutonDomainIdentity.problemReportURL)` (WorkspaceCommands+EditAndView.swift:221). `if
  recentEvents.count > 200 { recentEvents.removeLast() }` (SpoolServerClient.swift:106). `static let
  versionString = "1.0.0"` (CLIRunner.swift:14).
- **Suggested fix:** Log each job's start, phase changes and failure text through a per-module
  Logger in DriveKit and BurnKit. Keep the last reports on disk beside BurnJournal. Add Help › Save
  Diagnostic Report… writing versions, drives, recent reports and the app's own unified-log entries
  to one text file the user can attach.
- **Checked:** Grepped all Logger/os_log/signpost uses in Sources, read BurnJournal.swift and
  QueueBurnJournalWriter.swift and their installation, the problemReportURL, the issue template, and
  the export and clipboard call sites.
- **Correction:** Every local queue burn is appended to burn-journal.jsonl with drive name, media
  description, volume label, date, phase and the failure reason (QueueBurnJournalWriter.swift:17-36;
  Persistence/BurnJournal.swift). It is installed at CrashRecoveryController.swift:121, is never
  trimmed, and is removed only by Settings > Storage & Reset. Multi-disc sets write their own
  BurnEventJournal (BurnSetController.swift:69). The real gap is that nothing shows or exports these
  records, there are no versions or firmware or …
- **Needs:** a Mac with Xcode 27.2
- **Related:** BRN-03, LBL-04, PERF-02

### ARCH-08: Disc capacities are written in eleven places with four conventions, and two pairs disagree in ways a user can see

- **Where:** `Sources/OpticalCore/Spanning/SpanningDiscMedium.swift:26`,
  `Sources/VideoKit/VideoDiscPlanner.swift:16`, `Sources/ImageKit/DiscImageClassifier.swift:162`,
  `Sources/OpticalCore/Console/ConsoleDiscIdentifier.swift:166`,
  `Sources/KroutonApp/Shell/StateAndModels/Workspaces/AVCHDController.swift:24`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:46`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:120`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+PhysicalBurn.swift:320`,
  `Sources/OpticalCore/Models/Drives/BurnTelemetry.swift:131`,
  `Sources/AudioKit/Rip/MountedAudioCDReader.swift:84`,
  `Sources/NetworkSpool/SpoolControlMessages+DriveFit.swift:16`,
  `krouton-server/crates/krsp/src/capabilities.rs:15` (at `758e19f`)
- **Severity:** low (the analyst said medium) · maintainability · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** DVD-5 is 2,292,000 sectors for spanning, 2,295,104 for video budgets and the
  image classifier, and 4,700,000,000 bytes for AVCHD and the shrink decision. An 80-minute CD is
  359,775 frames in the audio plan, 360,000 in the CD-Extra fallback, 359,847 in a telemetry
  default, 358,800 data sectors for spanning, and 737,280,000 bytes in the classifier and console
  advice. Two visible effects: the copy view decides to shrink above 4,700,000,000 bytes but accepts
  results up to 4,700,372,992; and the inspector recommends a 700 MB CD-R for an image up to
  737,280,000 bytes, 2.4 MB more than the spanning planner allows on that disc. The three server
  limits agree with their Swift copies today, by hand.
- **Evidence:** `activeDisc.totalBytes > 4_700_000_000` (VideoUX.swift:46) and
  `VideoTargetMedium.dvd5SingleLayer.capacityBytes` (VideoUX.swift:120) in one file. `case
  .cd80Min700MB: return 358_800` (SpanningDiscMedium.swift:38). `if byteSize <= 737_280_000`
  (DiscImageClassifier.swift:162).
- **Suggested fix:** One `DiscCapacity` table in OpticalCore: exact user sectors per medium plus a
  named planning reserve. SpanningDiscMedium, VideoTargetMedium, the classifier, console advice,
  AVCHDController and the fallbacks read it. A unit test pins the numbers, including the three
  limits mirrored from capabilities.rs.
- **Checked:** Grepped all capacity literals in Sources and krsp, read VideoUX.swift:36-130, the
  classifier, both SpanningDiscMedium tables, VideoTargetMedium, DriveFit and capabilities.rs, and
  CapacityBarView.
- **Correction:** MountedAudioCDReader.swift:84 (333_000) is a lead-out fallback for reading a TOC,
  not a capacity, so drop it. The analyst missed a more visible case in
  Shell/Workspace/CapacityBarView.swift:36-38: a Depot image counts as CD up to 734,003,200 bytes
  but is shown against a 700,000,000-byte target, so 700,000,001 to 734,003,200 bytes reads as over
  capacity on a CD-R. Line 26 there repeats the DVD-5 literal.
- **Needs:** a Mac with Xcode 27.2
- **Related:** IMG-04

## Concurrency lens

What was read: I looked for concurrency and cancellation defects in the Rust server's job manager,
connection threads and tool runner, and in the Swift burn, network, drive, audio preview, staging,
restore and process-running code. Each candidate was checked against the 179 wave-1 findings;
duplicates (NET-05, SRV-07, CORE-04, VID-04, FEAT-08) were dropped. Both server cancel races were
reproduced in a scratch copy of the server; the Swift findings come from reading only.

- **Not covered:** DriveController +AudioBurn, +DiscJugglerBurn, +SectorConversion, +DiscOperations
  and +Rescue; MountedAudioCDReader, CrossfadeLoudnessMatch, HybridImageBuilder and
  MontageLoudnessModel internals; AudioProjectController, MemoryPressureRelief and most of
  SoundCuePlayer; RunLock, SpoolServerDirectory, CloudSettings and DiscImageInspectorWorkspaceView;
  StateStore +DestinationQueue, +DiscImageSet, +DiskReads and +ProjectOpening; Server main.rs,
  store.rs, the Windows backend, session.rs after line 460 and pairing_window.rs after line 130;
  Whether any caller runs the semaphore-blocking helpers in AccurateRipVerifier and AudioTagWriter
  from a Swift task; the one caller read (the audio CD rip) runs …
- **Could not be run here:** Swift cannot be built or run on this Linux machine, so every Swift
  finding is from reading, with no test or drive behind it. No optical hardware was available. In
  Rust I ran only my own two scratch tests; I did not rerun the full cargo, clippy or Python checks.

Worth keeping as it is:

- A search of Sources found no use of `@unchecked Sendable` or `nonisolated(unsafe)` in the code,
  and krouton-verify bans both; the unchecked lock uses I found are all guarded by the lock itself.
- The audio preview's render path only tries the parameter lock and never waits for it, and I saw no
  allocation there.
- In the code I read, burn and erase sessions resume their continuation through a single exit, and
  connection readiness uses a lock-protected once-only gate.
- The server documents its lock order, re-checks conditions under the lock after each wake-up,
  recovers poisoned locks, bounds its event queues and sets socket write time-outs.
- ImageToolProcess handles cancellation fully: it drains the pipes on their own threads, sends
  SIGTERM and then falls back to SIGKILL.

### CONC-01: Canceling a folder job while its disc image is being finished is acknowledged, but the disc is burned anyway

- **Where:** `krouton-server/crates/server-core/src/jobs/mastering.rs:56-80`,
  `krouton-server/crates/server-core/src/jobs/client_actions.rs:27-31`,
  `krouton-server/crates/server-core/src/disc/mod.rs:185-186` (at `758e19f`)
- **Severity:** high · race · confidence high · effort S
- **Status:** confirmed
- **How it happens:** 1. The mastering worker copies the last file; `copy_contents` is the last step
  that checks the cancel flag. 2. The worker runs `sync_all` on the whole image, then renames it and
  deletes `tree/`; for a multi-gigabyte disc this can take seconds or longer. 3. The user cancels.
  `cancel` sees Mastering with a flag present, sets the flag and returns true. 4. `master_job` gets
  `Ok` and never reads the flag in that branch. It removes the flag and sets Queued. 5. The drive
  worker burns the disc. A cancel that lands after line 60's state check is also lost, because the
  update sets Queued over Canceled.
- **Evidence:** `Ok(systems) => { ... j.state = JobState::Queued;` has no `cancel.load`; only `Err`
  reads it. Scratch test, canceling just before `master` returned Ok: `cancel() -> true`, then `burn
  j1 on sim-1: Done`, `state=Done burns=1`.
- **Suggested fix:** Inside one lock hold, remove the flag, check it and check that the state is
  still Mastering, then set Queued or Canceled. Add a regression test in `tests/jobs.rs` with a
  backend that cancels before `master` returns, next to
  `finishing_an_upload_does_not_revive_a_canceled_job`.
- **Checked:** Read mastering.rs, client_actions.rs, events.rs update(), the end of disc::build and
  copy_contents, session.rs:302-310 and the app's Cancel button. Saw no other guard between Ok and
  the drive worker: next_job_for takes any Queued job. Did not rerun the analyst's scratch test; the
  path is fully visible in the code. The cited Rust files are the same as at 758e19f (the checkout
  is now at 3e21950).
- **Needs:** Nothing; testable on any machine with a scripted backend.
- **Related:** CONC-02, CONF-02, ERR-03, SBURN-04, SRV-02, SRV-03

### CONC-03: Stopping or aborting a multi-disc set makes drives still waiting to spin up start writing their blank discs

- **Where:** `Sources/BurnKit/BurnSetScheduler.swift:196-203`,
  `Sources/BurnKit/BurnPowerAndBandwidthArbiter.swift:162-186`,
  `Sources/DriveKit/Images/DiscImageBurner.swift:130-141`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:185-198` (at `758e19f`)
- **Severity:** medium · race · confidence high · effort S
- **Status:** confirmed
- **How it happens:** 1. A set starts on several drives. Drive A holds the spin-up token; B and C
  wait in `acquireSpinUp` (at least 10 seconds between grants). 2. The user chooses Stop After
  Current Discs, which cancels the task. 3. The cancellation handler calls `withdraw`, which resumes
  B and C without a grant. 4. The scheduler checks nothing and calls `drive.write`. 5. `burn` calls
  `writeLayout` and ignores task cancellation. B and C each write a whole unstarted disc, at the
  same time. With Abort Now, the abort switch is first read after `writeLayout` and a pause, so
  blanks that were still clean can be spoiled.
- **Evidence:** `if arbitrated { await arbiter.acquireSpinUp(for: drive.id) }` is followed directly
  by `try await drive.write(...)`. `burn.writeLayout(layout)` (line 132) comes before the first
  `abort.isRequested` (line 138). The stop function promises "No disc is spoiled."
- **Suggested fix:** Throw `.canceledByUser` after `acquireSpinUp` if the task is canceled, and
  check `abort.isRequested` just before `writeLayout`. Record `attemptStarted` only after both, so
  the disc stays unclaimed. Add a two-drive scripted case to krouton-verify.
- **Checked:** Read BurnSetScheduler.swift, BurnPowerAndBandwidthArbiter.swift,
  DiscRecordingOpticalDrive.swift, DiscImageBurner.swift and BurnSetController.swift (stop, abort
  and run). Not run: no Swift toolchain here, and the effect of abort() right after writeLayout on a
  blank needs hardware.
- **Needs:** A Mac to run krouton-verify; two burners to confirm on hardware.
- **Already recorded:** Near DRV-05 (when the token is returned); this is a different defect.
- **Related:** ARCH-07, DATA-02, DRV-05, ERR-05, VFY-03

### CONC-04: A burn running on one Krouton Server keeps closing the connection to a second server, so the second upload fails

- **Where:** `Sources/NetworkSpool/SpoolServerClient+Burn.swift:187-203`,
  `Sources/NetworkSpool/SpoolServerClient.swift:200-206`,
  `Sources/NetworkSpool/SpoolServerClient.swift:232-240`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:119-166` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort M
- **Status:** confirmed
- **How it happens:** 1. Job 1 is uploaded to server A, and `waitForTerminalState` checks it every 2
  seconds. 2. The user starts a card for server B; network burns do not mark the app busy (BRN-02).
  3. `ensureSession(B)` closes A's session and opens B's in the only session slot. 4. Within 2
  seconds job 1's loop sees that the session is not A's and calls `ensureSession(A)`. 5. That closes
  B and fails B's upload waiter. 6. B retries after a delay, closing A, and A takes the slot back.
  After six attempts B reports that the upload failed, unless an attempt fits in the gap.
- **Evidence:** `if session?.server.nodeID != server.nodeID || session?.phase != .ready { ... try
  await ensureSession(for: server).send([.watch(job: job)])` and, in `ensureSession`, an
  unconditional `await closeSession()`. There is one `session` property for all servers.
- **Suggested fix:** Keep one session per server (a dictionary by node ID, each with its own
  waiters, upload and telemetry target). Until then, refuse a burn or refresh on another server
  while a job is being sent or watched, and say why.
- **Checked:** Read SpoolServerClient.swift, SpoolServerClient+Burn.swift, the session event
  handling, StateStore+NetworkBurn.swift and the card execution path. Not run. Also saw that
  SpoolServerConnection.swift:152-155 cancels every connection after 15 s (NET-01), as the finding
  notes.
- **Needs:** Two servers with simulated drives and a Mac. NET-01 (connections canceled after 15
  seconds) has to be fixed first to see this clearly.
- **Ask:** Is burning on two servers at once meant to be supported?
- **Already recorded:** NET-05 covers two callers racing to open a session; BRN-02 covers the
  missing busy state. This is the steady two-server conflict.
- **Related:** NET-04, NET-05, SRV-03, WIRE-03

### CONC-05: Files opened or dropped while the last session is being restored are replaced by the restored deck

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:70-110`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:245-279`,
  `Sources/KroutonApp/Shell/StateAndModels/Deck/StateStore+StagingAndCatalog.swift:193-213`,
  `Sources/KroutonApp/Shell/App/WindowRouter.swift:80` (at `758e19f`)
- **Severity:** medium · race · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** 1. Krouton is closed with a saved deck; Remember is on by default. 2. The user
  double-clicks an .iso. 3. Launch starts the restore, which sets the saved task and then waits
  while it finds every saved file (up to 2 seconds each) and walks saved folders. 4.
  `stageOpenedFiles` runs in `stagingTask`, which the restore neither joins nor waits for. It
  selects Burn Disc Image and appends the .iso. 5. The restore resumes and assigns the saved deck to
  `stagedFiles`. The .iso is gone without a message, and Burn Disc Image can show another task's
  files.
- **Evidence:** After several awaits: `store.activeContentKind = activeKind; if
  !placed.active.isEmpty { store.stagedFiles = placed.active }`. Nothing re-reads `stagedFiles`
  first. If the restore finishes before the opened file is read, the file is kept.
- **Suggested fix:** Run the restore as the first link of `stagingTask`, so opened and dropped files
  land after it, as every other staging path does. Alternatively, merge files added since the
  restore began instead of assigning.
- **Checked:** Read CrashRecoveryController.swift, stageOpenedFiles, application(_:open:),
  selectedTaskID's didSet, switchContentKind, activateContentKind, placeSavedDecks and
  restoreOtherDecks. The actual launch ordering on macOS was not observed.
- **Correction:** The first suggested fix is not enough on its own. The restore starts from a
  window's onAppear, and on a cold launch application(_:open:) can be delivered before that.
  stageOpenedFiles would then already be the first link of stagingTask, and the restore chained
  after it would still overwrite the file. Either hold opened URLs until the launch evaluation and
  any restore have finished (a gate set up before AppKit delivers open events, covering the await on
  sessionStore.load()), or merge files added since launch into …
- **Needs:** A Mac: save a deck with a large folder, quit, then double-click an .iso.
- **Already recorded:** Near CORE-04 (slow lookups) and PROJ-04 (.krut opened as a file); the
  overwrite is new.
- **Related:** CORE-05, PROJ-04, PROJ-08, VFY-05

### CONC-02: Canceling a queued job just as its drive takes it marks it canceled while the disc is burned to the end

- **Where:** `krouton-server/crates/server-core/src/jobs/client_actions.rs:39-52`,
  `krouton-server/crates/server-core/src/jobs/burning.rs:19-37`,
  `krouton-server/crates/server-core/src/jobs/burning.rs:58-61` (at `758e19f`)
- **Severity:** low (the analyst said medium) · race · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** 1. `cancel` reads state Queued under the lock. 2. It drops the lock. 3. The
  drive worker takes the lock, sets Burning, inserts a fresh cancel flag and unlocks. 4. `cancel`
  calls `update`, which sets Canceled without checking the state again and never sets the flag. 5.
  The client is told Canceled, but the burn continues because its flag is false. Until the next
  progress report the drive also does not count as busy, so a probe or eject is allowed. Later
  progress sets Burning again and the job ends as Done.
- **Evidence:** `drop(state); self.update(job_id, |j| { j.state = JobState::Canceled; ...` Scratch
  stress test that canceled within 60 microseconds of queuing: 20 of 1500 jobs for which `cancel()`
  returned true were burned to the end.
- **Suggested fix:** Change the state inside the same lock hold that read it, and save and notify
  afterward. Or have the update closure re-check the state and, if the job is now Burning, set its
  cancel flag instead.
- **Checked:** Read client_actions.rs, burning.rs, events.rs:118-134 and drives.rs and traced the
  interleaving. Did not rerun the stress test.
- **Correction:** Keep the first suggested fix (change the state inside the lock hold that read it,
  then save and notify). Drop the alternative: update() runs its closure while holding the state
  lock and passes only &mut Job, so the closure cannot reach state.cancels, and locking again would
  deadlock. Fix it in the same change as #1.
- **Needs:** Nothing; fix together with the mastering race.
- **Related:** CONC-01, ERR-03, SBURN-04, SRV-03

## Data-integrity lens

What was read: Traced the main places the app and Krouton Server write, replace, move or delete
files: disc image output, burn staging, multi-disc sets, temporary folders, caches, journals, saved
sessions, label and project files, server uploads, mastering and job folders. Each was checked
against failure, abort, a full disk, existing names, links and relaunch, along with what is compared
after a burn. Everything was read at commit 758e19f; no Swift was built or run.

- **Not covered:** Writers already reported in wave 1 (rescue and sector copy images, rip, MKV and
  shrink outputs, AVCHD output) were not traced again; VideoDiscPlanner shrink and
  copy-without-menus internals, and DVDVideoPlayAllNavigation; HFSImageWriter output path, RunLock
  internals, CloudSettings and CloudDocuments; DepotDownloader download, resume and hash steps;
  Shortcuts (App Intents) actions that write files; The server's backend verify step, key and
  pairing files, and the Windows and installer paths beyond write_atomically
- **Could not be run here:** No Swift build or test is possible on this Linux machine, so every
  Swift finding comes from reading the code. No burner or discs were available, so what
  DiscRecording verifies and how drives behave were not observed. I ran no cargo tests or
  experiments; the server conclusions are also from reading. The behavior of
  FileManager.replaceItemAt on links, network volumes and iCloud placeholders needs a Mac.

Worth keeping as it is:

- OutputFileReplacement builds beside the final name, refuses folders and swaps the finished file
  in, and the deck's disc image writers use it consistently, so an aborted or failed build leaves
  the earlier file
- Multi-disc sets freeze their sources, hash the frozen bytes, and read every burned disc back in
  full against the image while checking the image's own SHA-256 again
- The set scheduler journals each event before the interface shows it, and never retries write-once
  media on its own
- The server journals an upload extent only after its bytes are flushed, trims a torn journal tail
  on restart, and seals the image with a rename and folder sync
- The prepared-burn cache compares the paths, sizes, item counts and newest change dates of all
  sources before it reuses a built disc for the next copy

### DATA-01: Save As on a Disc Image File card deletes an existing image as soon as it is chosen, before anything replaces it

- **Where:** `Sources/KroutonApp/Shell/DestinationQueue/DestinationCardView.swift:262`,
  `Sources/KroutonApp/Shell/DestinationQueue/DestinationCardView.swift:269`,
  `Sources/KroutonApp/Shell/DestinationQueue/DestinationCardView.swift:236`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+DiscImageSet.swift:74` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort S
- **Status:** confirmed
- **Fix:** Fixed in PR 115 (2027-01-02): Save As on a Disc Image File card no longer uses a placeholder `fileExporter` that overwrites and deletes an existing image.
- **How it happens:** The card's Save As button only needs a path, but it uses a file exporter with
  an empty document. The person picks last month's Backup.iso and accepts the system's Replace
  prompt, expecting it to be replaced when the new image is ready. The exporter writes an empty file
  over it, and the completion handler then deletes that file. The image is built only later, when
  the card runs. If the run is never started, fails, is aborted or runs out of space, the old image
  is already gone. The run's careful staging, and its comment that an earlier image stays, can't
  help because the loss came first.
- **Evidence:** `document: DiscImagePlaceholderDocument()` ... `case .success(let savedURL)` ...
  `try? FileManager.default.removeItem(at: savedURL)`; `pathText = savedURL.path`. The document's
  wrapper is `FileWrapper(regularFileWithContents: Data())`.
- **Suggested fix:** Choose the folder with a folder-only fileImporter and keep the name in the
  card's text field, so no file is created or removed. Ask about replacing when the card runs. That
  stays pure SwiftUI. Remove the placeholder document.
- **Checked:** Read DestinationCardView.swift:227-277, StateStore+DiscImageSet.swift and
  OutputFileReplacement.swift; grepped dev-notes, Tests and CHANGELOG for DiscImagePlaceholder,
  fileExporter and Save As. No test covers it. Not run on a Mac: that the Save panel asks Replace
  and then overwrites before the handler is standard fileExporter behavior, which the code comment
  also relies on.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** On a Mac, confirm that fileExporter overwrites the chosen file before the completion
  handler runs, and whether the old file goes to the Trash (I expect not).
- **Related:** DATA-03

### DATA-03: A Disc Image File card replaces an earlier image at its path without asking, and untitled decks all default to the same file

- **Where:**
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationQueue.swift:18`,
  `Sources/OpticalCore/Files/OutputFileReplacement.swift:92`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+DiscImageSet.swift:35`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+DiscImageSet.swift:140` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort M
- **Status:** confirmed
- **Fix:** Fixed in PR 115 (2027-01-02): `StateStore+DiscImageSet` and `FreeFileName` choose a free file name and `OutputFileReplacement.commitReplacingNothing()` refuses to overwrite an existing image.
- **How it happens:** An untitled deck saves to ~/Desktop/KROUTON_DISC.iso. The person clears the
  deck, adds other files, leaves the title empty and runs the card again: the second image replaces
  the first and the report says success. Two cards of one queue with the same default path do the
  same, as do two projects with the same title. The checks before the run refuse only folders and
  empty names. The replaced file may not even be the one shown: the UDF, DVD, Blu-ray and audio
  paths drop the typed extension, so "Photos v1.2" and "Photos v1.3" both become "Photos v1.iso".
- **Evidence:** `? (selectedFormatID == .dvdVideo ? "DVD_VIDEO" : "KROUTON_DISC")`; `return
  "~/Desktop/\(cleanTitle).iso"`; `_ = try fm.replaceItemAt(output, withItemAt: finished)`;
  `job.url.deletingPathExtension().appendingPathExtension(image.pathExtension)`. No overwrite
  confirmation exists in KroutonApp.
- **Suggested fix:** Before the run, resolve the real output files and, when one exists, ask once to
  replace it or use a free name ("KROUTON_DISC 2.iso"). Make new cards' default paths unique. Refuse
  two cards with one output in the same run. Append the extension unless a known image extension was
  typed.
- **Checked:** Read StateStore+DiscImageSet.swift, DiscImageSet.swift, OutputFileReplacement.swift,
  DriveController+DiscOperations.swift:150-280 and the card-creation code; grepped KroutonApp for
  callers of saveDiscImageSet and defaultDiscImagePath and found no overwrite confirmation.
  Replacing on success is the documented design of OutputFileReplacement, so the fix is an owner
  decision about asking first.
- **Needs:** owner's decision
- **Already recorded:** BRN-01 and FEAT-02 cover the rescue and sector-copy path only; this is the
  deck's image writer.
- **Related:** CORE-02, DATA-01

### DATA-04: An MP3 CD is burned without tracks whose files have gone missing, and reported as a success

- **Where:** `Sources/VideoKit/CarAudioDiscPreparer.swift:113`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+BurnInput.swift:212`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/StateStore+ProjectOpening.swift:97` (at
  `758e19f`)
- **Severity:** medium · data loss · confidence high · effort S
- **Status:** confirmed
- **How it happens:** The deck lists 120 tracks, some from an external drive or a folder that was
  renamed after they were added. The drive is unplugged, or a project is opened while it is offline
  (missing entries stay on the deck after a passing notice). When the card runs, the preparer skips
  each source that does not exist. It stops only if no audio is left at all. The disc is written,
  compared with the staged folder and reported complete with tracks missing. Ordinary data discs
  fail with a copy error in the same case.
- **Evidence:** `guard fm.fileExists(atPath: source.path, isDirectory: &isDir) else { continue }` in
  audioFiles(in:); carMP3Files passes `deck.map(\.url)` with no check of its own before the burn.
- **Suggested fix:** Make audioFiles(in:) throw for a listed source that does not exist, naming the
  files, so the burn stops before a disc is used. Report listed items that are not audio, too. Add a
  CarAudioDiscPreparer test with one missing file among several.
- **Checked:** Read CarAudioDiscPreparer.swift:104-250, StateStore+BurnInput.swift,
  StateStore+BurnPlan.swift burnRefusal and ProjectOpening; grepped the burn, queue and DriveKit
  code for missing-file guards and found none. Not recorded in dev-notes. Not run.

### DATA-05: Symbolic links vanish from UDF and multi-disc set discs without a message, so Mac apps and frameworks on them are broken

- **Where:** `Sources/ImageKit/UDFImageWriter.swift:128`, `Sources/BurnKit/BurnSetPlanner.swift:89`,
  `Sources/DriveKit/Burning/BurnFolderStager.swift:38`,
  `Sources/NetworkSpool/SpoolBundleWriter+Folder.swift:51`,
  `krouton-server/crates/server-core/src/disc/tree.rs:103` (at `758e19f`)
- **Severity:** medium · data loss · confidence high · effort M
- **Status:** confirmed
- **How it happens:** The person backs up a folder holding Mac applications to a BD-R (large-file
  UDF) or a multi-disc set. Frameworks inside an application depend on links such as
  Versions/Current. The staging copy keeps the links, but the UDF writer and the set planner skip
  everything that is neither a folder nor a regular file. The image is then hashed or read back
  against the image that already lacks them, so the burn is reported verified. After the original is
  deleted, the restored application does not open. Nothing in the report, manifest or set index says
  items were left out. The server's folder upload refuses a link by name instead.
- **Evidence:** UDF writer: `guard isDir || values.isRegularFile == true else { continue }`. Set
  planner: `guard values.isRegularFile == true else { return }`. Bundle writer: `if
  values.isSymbolicLink == true { throw SpoolBundleError.unsupportedItem(path) }`.
- **Suggested fix:** Collect skipped items in both scanners and refuse, or ask before the burn,
  listing the first few and suggesting a .zip or .dmg for applications. List them in the set index
  as well. Writing UDF symbolic link entries could follow later. Keep the Rust tree reader in step.
- **Checked:** Read UDFImageWriter.swift:111-147, BurnSetPlanner.swift:78-113,
  SpoolBundleWriter+Folder.swift:40-60, tree.rs:85-130; grepped Sources for isSymbolicLink and
  dev-notes for symlink. Not run on a Mac.
- **Needs:** owner's decision
- **Already recorded:** Raises the minor note on BurnSetPlanner.swift:89 in
  dev-notes/deep-analysis-2027-01/09-smaller-notes-and-rejected.md; new here: the UDF writer path,
  the verified report and the effect on applications.
- **Related:** DATA-08, ERR-01

### DATA-07: Staging left by a crash is never swept at launch, and the manual sweep misses some of it

- **Where:** `Sources/KroutonApp/Shell/Services/Storage/StorageAndReset.swift:29`,
  `Sources/KroutonApp/Shell/Services/Storage/StorageAndReset.swift:34`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:120`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:62` (at `758e19f`)
- **Severity:** medium · reliability · confidence high · effort M
- **Status:** confirmed
- **How it happens:** Krouton crashes or loses power while building a disc. Its Krouton... temporary
  folders (up to 50 GB for a Blu-ray) stay, and only the Empty Caches button looks for them. A
  multi-disc set that dies while its images are built is worse: it is journaled only after staging
  finishes, so its folder in Caches/BurnSets belongs to no known set, is never offered for discard,
  and is kept by Empty Caches whenever any other set is resumable. A folder upload's bundle is named
  krouton-&lt;UUID>.krspbundle in lower case, which the case-sensitive prefix test never matches, so
  Settings neither counts nor removes it.
- **Evidence:** `url.lastPathComponent.hasPrefix("Krouton")` against
  `.appendingPathComponent("krouton-\(UUID().uuidString).krspbundle")`.
  `journal.append(.setCreated(burnSet))` follows freezeAndStageSet. leftoverWorkFolders is called
  only from StorageAndReset.
- **Suggested fix:** Once the run lock is acquired at launch, remove old Krouton work folders in the
  background and delete BurnSets folders whose ID no journaled incomplete set holds. Name every
  temporary item through one helper so the prefix always matches. Cover it with a test using
  injected folders.
- **Checked:** Read StorageAndReset.swift and BurnSetController.swift; grepped Sources for
  leftoverWorkFolders, ephemeralBurnCacheDirectory and UUID-named temporary items; grepped the
  deep-analysis notes.
- **Already recorded:** CORE-02 covers .krouton-partial-* folders beside outputs; this is the
  temporary folder and the burn-set cache.
- **Related:** CORE-01, PERF-02, PROJ-06

### DATA-02: Empty Caches deletes the images of a half-burned multi-disc set after a relaunch, although its text promises to keep them

- **Where:** `Sources/KroutonApp/Shell/Services/Storage/StorageAndReset.swift:78`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetSheetView.swift:52`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:201` (at `758e19f`)
- **Severity:** medium (the analyst said high) · data loss · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** Two discs of a five-disc set are burned, then Krouton quits or crashes. At the
  next launch nothing looks for the set: loadResumableSet runs only when the Multi-Disc Set sheet
  opens, though BurnSet.swift says it runs at launch. The person opens Settings, sees many gigabytes
  of caches and chooses Empty Caches. The guard checks only in-memory state, which is empty, so the
  whole BurnSets folder goes. Discs 3 to 5 can no longer be burned with the same set ID and
  manifests, and the set is never offered again. Closing a finished but incomplete set
  (dismissFinishedSet) leads to the same loss without a relaunch.
- **Evidence:** `if burnSet.resumable != nil || burnSet.hasUnfinishedDiscs {
  keep.insert(...BurnSets...) }`. The only caller of loadResumableSet is `.task { await
  controller.loadResumableSet() }` in the sheet. The dialog says "so do ... a disc set you can still
  resume".
- **Suggested fix:** In emptyCaches, replay the burn-set journal first and keep the folders of every
  incomplete set whose images exist, by set ID. Delete the other set folders. Also load the
  resumable set at launch, as the comment says. Add a test with a temporary journal and staging
  root.
- **Checked:** Read StorageAndReset.swift and BurnSetController.swift in full; grepped Sources for
  loadResumableSet, emptyCaches, dismissFinishedSet, resumable and ephemeralBurnCacheDirectory.
  StorageAndResetTests covers leftover folders only.
- **Correction:** Severity is medium, not high. What is lost are the app's staged images. The source
  files are untouched, so the cost is rebuilding the set and re-burning the discs already done, and
  it needs a half-finished set plus an explicit Empty Caches before the Multi-Disc Set sheet has
  been reopened. The fix works; it needs the journal and staging root to be injectable into
  StorageAndReset for the proposed test.
- **Related:** BRN-07, CI-08, CONC-03, PROJ-06

### DATA-06: Most burn paths copy the whole deck to the startup disk with no free-space check, and two of the checks come after the copy

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+BurnInput.swift:117`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+BurnInput.swift:162`,
  `Sources/DriveKit/Controller/DriveController+BurnSession.swift:155`,
  `Sources/DriveKit/Controller/DriveController+DiscOperations.swift:194`,
  `Sources/BurnKit/BurnSetStager.swift:276` (at `758e19f`)
- **Severity:** medium · reliability · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Sources on an external or network volume can't be cloned, so staging makes
  full copies on the startup disk. Plain data burns, disc image files, parity, MP3 conversion and
  network burns never check free space. The HFS and UDF paths check only after BurnFolderStager has
  copied everything. A multi-disc set stages every disc and its image at once, so a 200 GB set from
  a NAS can need up to twice that. The startup disk fills, which can make other programs' saves and
  Krouton's own session and journal writes fail, and the burn ends late with a generic copy error.
  The output volume of a disc image file is not checked either.
- **Evidence:** ensureScratchSpaceOffMain is called only at BurnInput:123 and :168, after
  `BurnFolderStager.stage(items, into: tree)` at :117 and :162, and ensureScratchSpace at
  BurnPlan:192. It measures only `FileManager.default.temporaryDirectory`.
- **Suggested fix:** Add one helper that takes the bytes to copy, the image bytes and the two target
  volumes, treats sources on the staging volume as free clones, and runs before any staging. Call it
  from each path. Build a set's images a disc at a time and remove each tree once its image is
  hashed.
- **Checked:** Grepped Sources for ensureScratchSpace and volume capacity keys; read the staging
  call sites and BurnSetStager.swift:197-287.
- **Correction:** A multi-disc set does not need up to twice its size. Pass 1 copies the whole set,
  and pass 2 builds one image and then deletes that disc's tree, so the peak is about the set size
  plus one disc (about 200 GB plus one disc for a 200 GB set from a NAS). Drop the suggestion to
  remove each tree once its image is hashed, which already happens. The HFS and UDF checks that run
  after staging do correctly size the image; what is unchecked is the staging copy itself. The rest
  (no pre-copy check anywhere, output volume …
- **Related:** DRV-07, PERF-02

### DATA-08: Single-disc staging does not notice a file changing while it is copied, yet the report says it was verified against the source

- **Where:** `Sources/DriveKit/Burning/BurnFolderStager.swift:38`,
  `Sources/DriveKit/Controller/DriveController+BurnSession.swift:309`,
  `Sources/BurnKit/BurnSetStager.swift:172`, `Sources/ImageKit/StreamingFileIO.swift:74` (at
  `758e19f`)
- **Severity:** low · data loss · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** The person burns a folder from an external or network volume while another
  program still writes into it: a growing recording, a mail database, a virtual machine. The copy is
  not a clone there, so it reads the file over minutes and holds a mix of old and new parts.
  BurnFolderStager compares nothing before and after. The disc is then compared with that staged
  copy, not with the original, so it matches and the report says it was verified against the source.
  The multi-disc stager and the UDF writer do detect such changes, so only the most used path lacks
  it.
- **Evidence:** `try fm.copyItem(at: item.source, to: stageURL.appendingPathComponent(item.name))`
  is the whole step. The report says "Session closed and verified against the source." BurnSetStager
  uses a SourceFileStamp before and after each copy.
- **Suggested fix:** Record size and modification time for each file before the copy and compare
  after it, reusing the set stager's stamp moved to a shared module. Name the changed files and stop
  before a disc is used. Word the report as verified against the copy made for the burn.
- **Checked:** Read BurnFolderStager.swift, DriveController+BurnSession.swift:130-330,
  BurnSetStager.swift:111-195, StreamingFileIO.copy and UDFImageWriter.copyContents. Not run.
- **Correction:** It is not only the most used path that lacks detection: the multi-disc stager also
  misses changes during a cross-volume streamed copy, and the UDF path misses growth and in-place
  rewrites. The fix cannot just move the set stager's stamp: the comparison has to be added around
  the streamed copy as well, and for folder items it has to be done per file by walking the tree
  before and after copyItem. The report wording change is valid.
- **Related:** DATA-05, DRV-04

## Error-handling lens

What was read: Error-handling lens over the whole repository: swallowed errors, and traps and panics
that real input can reach. Inventory from a pattern search: - Swift has 656 sites in 169 files; Rust
has 461 sites in 63 files. - Swift, by first tag per line: try? 402, narrowing conversions 164,
removeFirst/removeLast 47, Int-from-Double 25, try! 8 (all in KroutonVerify), trap calls 3,
uniqueKeysWithValues 3, force-unwrapped calls 3. - KroutonVerify holds 125 of the tagged try? sites;
the app and its libraries hold 278. - Rust, by first tag per line: index/range 145, unwrap_or 114,
casts 79, discarded results 55, allow 44. Judgment: most app try? sites are cleanup of temporary
files, optional metadata or best-effort caches, and harmless. About 20 sites hide something the
person should know; they are in the findings and minor notes. I triaged from the list and read the
risky files in full, so the rest are judged from context, not traced one by one. Rust allow
attributes outside test code, all reasonable: - krsp/src/json.rs:85 (truncation and sign loss,
guarded by a finite and range check) and :127 (precision loss). - krsp/src/sha256.rs:193
(indexing_slicing). - server-core: backend/probe.rs:97, backend/verify.rs:57, extract.rs:102 and
jobs/submission.rs:162 (precision loss in progress fractions). - server-core/src/jobs/burning.rs:74
(casts on a telemetry sector number, then clamped). The workspace lints deny unwrap, expect, panic
and cast_possible_truncation, but not indexing_slicing or arithmetic_side_effects. Release builds
use panic = abort without overflow-checks. I found no panic reachable from the network in the Rust
files read.

- **Not covered:** Most SwiftUI view files: their try? sites were judged from the inventory line
  only; Sources/LabelKit/LabelGeometry+Export.swift and the other LabelKit sites;
  Sources/Persistence/SessionStore.swift after about line 130; Depot files (DepotFeed,
  StateStore+DepotFeed, Internet Archive) and Sources/NetworkSpool/SpoolServerConnection.swift; Rust
  backends: linux, macos, windows, tool, probe, verify, simulate; Rust disc writer files udf.rs,
  ecma.rs, layout.rs, image.rs and copy.rs, and extract.rs after line 80; Rust pairing_window.rs,
  connection.rs and session.rs beyond search hits, and the rest of the krsp crate and the
  krouton-server binary crate; KroutonVerify sites (156 tags): counted, not …
- **Could not be run here:** No Swift build, swift test or krouton-verify is possible here, so every
  Swift conclusion comes from reading the source. No drive, discs, full disk or Raspberry Pi were
  available to reproduce a failure. I ran no Rust experiment or cargo command; the Rust findings are
  also from reading.
- **Security:** 1 finding from this part (ERR-02) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- StreamingFileIO checks every read, write and fsync, and OutputFileReplacement keeps the old file
  until the new one is complete.
- The audio burn producer fails the burn on a short read instead of writing silence
  (Sources/DriveKit/Controller/DriveController+AudioBurn.swift:200-217).
- The M2TS, DVD IFO and KRSP bundle parsers bound-check every field; krsp/src/bundle.rs:413 even
  guards the padding calculation against a size near the 64-bit limit.
- The server records an upload extent only after it is flushed to disk and cuts torn journal tails
  on restart (krouton-server/crates/server-core/src/store.rs:110-131 and 73-79).
- SpoolBundleWriter+Folder refuses links and special files by name instead of dropping them, and the
  Rust lints deny unwrap, expect and panic across the workspace.

### ERR-01: A multi-disc set silently leaves out unreadable folders and symbolic links, then says every disc was burned and verified

- **Where:** `Sources/BurnKit/BurnSetPlanner.swift:101`, `Sources/BurnKit/BurnSetPlanner.swift:89`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:289`,
  `Sources/ImageKit/UDFImageWriter.swift:128` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** 1. Someone burns a large folder as a set. One subfolder cannot be listed
  (permissions, macOS privacy protection, a network error), or some items are symbolic links. 2.
  expand() walks the folder with an enumerator that has no errorHandler, so the unreadable subfolder
  is skipped and the walk goes on. 3. Links fail the isRegularFile test and are dropped. 4. Only the
  remaining files are planned, staged, hashed and verified. 5. The final notice says all discs were
  burned and verified; nothing lists what is missing. The person may then delete the originals. The
  single-disc UDF writer drops links the same way at line 128, but it does throw on an unreadable
  folder.
- **Evidence:** BurnSetPlanner.swift:89 `guard values.isRegularFile == true else { return }`;
  :101-103 `fm.enumerator(at: entry.url, includingPropertiesForKeys: keys, options:
  [.producesRelativePathURLs])` passes no errorHandler. The skip is documented only in a code
  comment (line 79). The network path refuses such items: SpoolBundleWriter+Folder.swift:51-52 and
  64-65 throw unsupportedItem.
- **Suggested fix:** Pass an errorHandler that stores the first error and stops the walk, then throw
  it from expand(). Collect skipped links and special files, and refuse them by name as
  SpoolBundleWriter+Folder does, or list them before burning. Do the same at
  UDFImageWriter.swift:128. Add tests with an unreadable folder and a link.
- **Checked:** Read BurnSetPlanner.swift and BurnSetController.swift in full and
  UDFImageWriter.scan. Grepped Sources for errorHandler, isSymbolicLink and enumerator( and found no
  guard. Read the two expand() tests in BurnSetPlannerTests.swift (neither covers links or
  unreadable folders). Grepped the deep-analysis note. The nil errorHandler behavior (enumeration
  continues) is from Foundation's documented API; Swift was not run.
- **Correction:** The symbolic-link and empty-folder half is already in
  dev-notes/deep-analysis-2027-01/09-smaller-notes-and-rejected.md (entry for
  BurnSetPlanner.swift:89). What is new is that an unreadable folder is silently omitted, and that
  the set is then reported as fully burned and verified. That should lead the entry.
  UDFImageWriter.swift:128 drops links but not unreadable folders, because contentsOfDirectory
  throws at line 125. On the fix: refusing every link would block folders that hold .app bundles or
  frameworks, so …
- **Ask:** Do the hdiutil makehybrid and DiscRecording paths keep, follow or drop symbolic links and
  unreadable files, and do they report it?
- **Related:** DATA-05, ERR-05

### ERR-05: A disc that burned and verified is reported as spoiled when the journal cannot be written

- **Where:** `Sources/BurnKit/BurnSetScheduler.swift:209`,
  `Sources/BurnKit/BurnSetScheduler.swift:213`, `Sources/BurnKit/BurnSetScheduler.swift:221`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:279`,
  `Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:148` (at `758e19f`)
- **Severity:** medium · reliability · confidence high · effort M
- **Status:** confirmed
- **How it happens:** 1. The Mac's disk fills during a set burn; staged images make this plausible.
  2. The disc is written and verified. 3. Appending attemptSucceeded throws. 4. The catch block
  treats that as a burn failure; its own attemptFailed append fails too and is dropped by try?. 5.
  The disc is ejected with "was not completed. Set that disc aside." 6. In memory it stays in
  progress, so the end notice does not count it among the discs left. 7. At the next launch it is
  marked interrupted and offered again, costing another blank. If the append at line 209 fails,
  verification is skipped as well.
- **Evidence:** Line 213 `try await record(.attemptSucceeded(...))` sits in the same do block as
  write and verify. Line 217 maps any error to `.writeError(sense: error.localizedDescription)`.
  Line 221 is `try? await record(.attemptFailed(...`.
- **Suggested fix:** Handle journal errors apart from drive errors. After a successful write, always
  verify. If only the success event cannot be saved, mark the disc done in memory, retry the append,
  and show that progress could not be saved. Test with a journal double that throws on
  attemptSucceeded.
- **Checked:** Read BurnSetScheduler.swift:90-231, BurnSetController.handle(.finished), and
  BurnJobState.canStart, remaining, isComplete and DiscJob.apply in
  OpticalCore/Burning/BurnSet.swift. Not run.
- **Related:** CONC-03, DRV-05, ERR-01, VFY-03

### ERR-03: The server drops a failed job-state save without logging it, so a restart can queue a canceled or finished job again

- **Where:** `krouton-server/crates/server-core/src/jobs/model.rs:88`,
  `krouton-server/crates/server-core/src/jobs/model.rs:113`,
  `krouton-server/crates/server-core/src/jobs/client_actions.rs:39`,
  `krouton-server/crates/server-core/src/jobs/burning.rs:133` (at `758e19f`)
- **Severity:** medium · reliability · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** 1. The spool disk fills up, or a failing SD card is remounted read-only. 2. A
  queued job is canceled, fails or finishes. save_job cannot write job.json and discards the error;
  nothing is logged. 3. job.json still says `queued`, and the image may still be there because
  failed deletes are ignored too. 4. After a restart, load_jobs reads `queued`, finds the image and
  queues the job again, so it burns onto whatever blank is in that drive. 5. If the last saved state
  was burning or verifying, a good disc is instead reported as failed: "The server restarted during
  this burn; check the disc".
- **Evidence:** model.rs:88 `let _ = crate::store::write_atomically(&dir.join(JOB_FILE),
  value.to_json().as_bytes());`. On load, :113 `JobState::Queued =>
  Some(Self::burn_file(job.content))` keeps the job queued whenever that file exists.
- **Suggested fix:** Make save_job return the error and log it with the job id. Refuse to start a
  burn when its Burning state could not be saved. When a final state cannot be saved, retry the
  save, and tell the client that the server cannot write to its spool.
- **Checked:** Read model.rs in full, burning.rs next_job_for and run_job, events.rs update,
  client_actions.rs cancel, and grepped every remove_file and remove_dir_all under jobs. Traced from
  code; not run.
- **Correction:** Not every finished job can come back. A Done job has its image removed
  (burning.rs:133-137): after a full disk, where the delete still works, a restart shows it as
  Failed ('restarted during this burn' or 'staged image is missing') and does not burn it again.
  Re-burning a Done job needs the Burning save, the final save and the delete all to fail, as on a
  read-only remount. With a full disk the realistic re-burn is a canceled queued job, or a failed
  job whose Burning save was also lost. No Raspberry Pi is needed to …
- **Needs:** a Raspberry Pi
- **Ask:** Should the server refuse new jobs altogether once it cannot write its spool?
- **Related:** CONC-01, CONC-02, SBURN-04, SRV-02, SRV-03

### ERR-07: Converting a .bin that is not whole 2,352-byte sectors copies it unchanged and reports a completed extraction

- **Where:** `Sources/DriveKit/Controller/DriveController+SectorConversion.swift:87`,
  `Sources/DriveKit/Controller/DriveController+SectorConversion.swift:99`,
  `Tests/DriveKitTests/SectorImageConversionTests.swift:131` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** 1. Someone converts a raw dump whose size is not a multiple of 2,352: one with
  96 bytes of subchannel data per sector (2,448 bytes), or a dump cut short. 2. The code assumes any
  such file already has 2,048-byte sectors and clones it to `name_Converted.iso`. 3. The report says
  2,048-byte payloads were extracted and that the image can be mounted or burned immediately. 4. The
  .iso still holds raw sectors, so it will not mount, and burning it wastes a disc. A raw dump that
  contains audio tracks is also cut up as if it were data, with the same success report.
- **Evidence:** Lines 87-91: the else branch `// Already 2,048-byte sectors: clone it` checks
  nothing. Line 99, used for both branches: "Extracted 2,048-byte user payloads from 2,352-byte raw
  sectors into…".
- **Suggested fix:** Before cloning, require a size that is a multiple of 2,048 and no raw sync
  pattern at offset 0; otherwise fail with the size found. Check the sync pattern on raw sectors
  too, and refuse audio. When the file was only copied, say that nothing needed converting.
- **Checked:** Read the conversion file in full and the pinning test; grepped dev-notes,
  CHANGELOG.md and the manual for the limit and found no dev-note entry for this half. Not run.
- **Correction:** The copy and the audio-as-data behavior are stated as known limits in the doc
  comment at lines 24-27, so the new defect is the false success report. The copy is also pinned by
  testBinThatIsNotWholeRawSectorsIsCopiedUnchanged
  (Tests/DriveKitTests/SectorImageConversionTests.swift:131-138), which uses 3,000 bytes. Requiring
  a multiple of 2,048 would break that test, so the fix has to change it too. The reverse
  misdetection (a 2,048-byte .bin treated as raw) is already in 09-smaller-notes and can be fixed
  together …
- **Already recorded:** Same file as DRV-06, a different defect
- **Related:** DRV-06

### ERR-04: One line cut inside a non-ASCII character makes a burn journal unreadable for good

- **Where:** `Sources/BurnKit/BurnSetStager.swift:45` (at `758e19f`)
- **Severity:** low (the analyst said medium) · reliability · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** 1. A set title, volume label or path holds a non-ASCII character, such as
  "Fotos München". 2. Power fails or the disk fills while a journal line is being appended, and the
  write ends inside that character. 3. The file is no longer valid UTF-8, so
  String(contentsOf:encoding:) fails for the whole file and the reader returns an empty list. 4. An
  interrupted set is not offered for resume, and the interrupted-burn warning does not appear. 5.
  append() only adds a newline after the torn line, so the bad bytes stay and every later event is
  unreadable too, until the journal is cleared.
- **Evidence:** BurnSetStager.swift:43-45: the comment says "A torn or unreadable line is skipped.",
  but the code is `guard let text = try? String(contentsOf: url, encoding: .utf8) else { return []
  }`. BurnJournal.swift:88 has the same line.
- **Suggested fix:** Read the file as Data, split it on 0x0A and decode each line on its own, so a
  bad line costs only itself. Treat only a missing file as empty and log other read errors. Add a
  test for each journal with a line cut inside a two-byte character.
- **Checked:** Read both actors in full and the caller BurnSetController.swift:141-159. Read the
  recorded entry in 09-smaller-notes. Not run.
- **Correction:** The BurnJournal half is already recorded, with the same fix, in
  dev-notes/deep-analysis-2027-01/09-smaller-notes-and-rejected.md (first entry under OpticalCore
  and Persistence). Only BurnEventJournal (BurnSetStager.swift:44-45, including its comment that an
  unreadable line is skipped) is new; add it to that entry. In that journal the image paths are
  URLs, encoded as percent-escaped ASCII, so the trigger is a non-ASCII title, volume label or error
  text (macOS messages often hold a curly apostrophe), not a path. It …

## Performance lens

What was read: I grepped the repository for whole-file reads, per-row disk and sort work, timers and
hashing, then read the server's staging, extraction and mastering paths and the app paths that
looked risky. In release builds on a 4-vCPU Intel Xeon at 2.30 GHz with SHA-NI (ext4, page cache
warm, so not a Pi): SHA-256 was 273 MB/s portable and 1770 MB/s with ring; 100,000 files of 100 B
extracted at about 70,000 files/s and mastered in about 1 s; a 400 MB, two-file bundle extracted at
3350 MB/s and mastered at 1343 MB/s; the server side showed no new performance defect.

- **Not covered:** Most other files in scope were read only in the ranges the searches pointed to,
  to stay within the budget; Label rendering, video encoding and audio rendering: covered by open
  questions 28 and 29 and by other analysts; not re-examined; The Windows and macOS burn backends
  and the Linux burn command line beyond a search; Launch-time work (feed fetch, cache loading,
  keychain reads) was not traced
- **Could not be run here:** No Swift toolchain, so no swift test, krouton-verify or Instruments:
  app-side costs are from reading the source. No Raspberry Pi, SD card, burner or discs, so the Rust
  throughput figures say nothing about a Pi's disk or CPU, and burn and verify times were not
  measured.

Worth keeping as it is:

- The server's receive path keeps one extent per connection in memory, bounds its channels, and
  wakes on events instead of polling (recorded in open question 27).
- The binary installs ring's SHA-256 for extent, Merkle and journal hashing
  (krouton-server/crates/krouton-server/src/main.rs:45), 6.5 times the portable speed on this
  machine.
- Bundle extraction streams file data with no per-file write buffer, and the Rust UDF writer stayed
  linear and small in memory with 100,000 files (about 66 MB peak).
- Both sides hash and upload images one extent at a time; `readSpan` fills the payload array with
  pread, so memory use does not grow with image size.
- Staging added files walks folders off the main actor and keeps the order of successive drops.

### PERF-01: Finder View filters and sorts the whole deck again for every visible cell, on every drag event

- **Where:** `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView.swift:21`,
  `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView.swift:47`,
  `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView+CellsAndMenus.swift:11`,
  `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView+CellsAndMenus.swift:104`,
  `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView+ColumnAndGallery.swift:99`,
  `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView.swift:243` (at `758e19f`)
- **Severity:** medium · performance · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Stage 2,000 photos individually, turn on Finder View, drag an icon. Each drag
  change writes `@State dragOffsets`, so body runs again. Every visible cell calls `selectedEntry`,
  which calls the computed `filteredEntries`: a full filter plus `localizedStandardCompare` sort.
  The toolbar, status bar and ForEach sort again. About 40 visible cells mean over 40 sorts per
  event.
- **Evidence:** `func iconCell(entry:)` starts with `let isSelected = (selectedEntry?.id ==
  entry.id)`; `selectedEntry` reads `filteredEntries.first(where:)` / `.first`; `filteredEntries` is
  `return base.sorted { ... }`, uncached.
- **Suggested fix:** Compute the sorted list and selected ID once in body (or cache them on deck,
  query and sort-key changes) and pass them to the cells, list rows and status bar.
- **Checked:** Read all three FinderDiscStageView files and traced each call to filteredEntries.
  Grepped the repository for other callers, caches and prior records (no entry at 758e19f). Swift
  was not built or run, so the per-event delay was not measured.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** Profile with Instruments' SwiftUI and Time Profiler templates with 2,000 staged files and
  report body time per drag event. My estimate of hundreds of milliseconds assumes about 1
  microsecond per comparison and was not measured.
- **Related:** IMG-05

### PERF-02: Network burns skip the scratch-space check and report every staging or mastering failure as 'Add files to the disc'

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:69`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:143`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:149`,
  `Sources/NetworkSpool/SpoolServerClient+Burn.swift:61`,
  `Sources/DriveKit/Burning/BurnFolderStager.swift:35` (at `758e19f`)
- **Severity:** medium · user experience · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** Burn a 50 GB data deck on a Server card with too little free space, or a deck
  holding two files named IMG_0001.JPG from different folders. `masterImageForNetworkBurn` stages
  and builds without `ensureScratchSpace`, logs the real error and returns nil. The report says
  'Could Not Build the Disc Image. Add files to the disc, then try again.' Folder jobs also pack the
  temporary bundle without a space check.
- **Evidence:** `if let stagingError = await BurnFolderStager.stage(...) {
  DiagnosticLog...error(...); return nil }`, then `summary: "Add files to the disc, then try
  again."`. Local paths call `ensureScratchSpaceOffMain` (StateStore+BurnInput.swift:123, 168).
- **Suggested fix:** Make `masterImageForNetworkBurn` throw, show the error's text in the report,
  and call `ensureScratchSpaceOffMain` before building the image and before packing a folder bundle.
- **Checked:** Traced runNetworkBurn through burnInputFiles for each format (writesUDF250DataImage
  in FormatBurnSupport.swift:36-40), read burnRefusal for an earlier duplicate-name guard (the
  data-disc case has none), read BurnFolderStager and addStagedURLs, and grepped for every
  scratch-space check. Swift was not built or run.
- **Correction:** BD-25, BD-50, BDXL and UDF 2.50 data formats do not reach
  masterImageForNetworkBurn. burnInputFiles builds their image through asUDFImage, which checks
  scratch space (StateStore+BurnInput.swift:49 and 168), and the error text is shown as 'Could Not
  Prepare the Disc' (NetworkBurn.swift:39-42). The Blu-ray video path also checks
  (StateStore+BurnPlan.swift:192). The missing check applies to hybrid, Apple, M-DISC, DVD-RAM and
  MP3 CD decks; hybrid and M-DISC allow media up to 128 GB (SpanningDiscMedium.swift:103-117), …
- **Related:** ARCH-05, BRN-03, DATA-06, DATA-07

## User experience, accessibility and localization lens

What was read: I traced the disc-copy, rescue, audio-rip, video, Finder-layout, Audio CD undo and
crash-recovery flows through their views and stores, built grep inventories of gestures,
confirmations and accessibility modifiers, and analyzed Localizable.xcstrings with a script. Nothing
was built or run, so all behavior is reasoned from source.

- **Not covered:** Label editor views, Montage editor views, Depot workspace and hero, Phase Scope
  views: only searched; earlier findings (LBL, ACD, RACK) already cover much of them; Settings
  panes, guided tour, pairing sheet and menu bar view: only searched; SET findings cover them; User
  Manual chapters: only searched for specific terms, not compared line by line with the interface;
  Localizable.xcstrings was analyzed by script (counts, translation states, integer keys,
  near-duplicate keys), not reviewed string by string; Library-module user text: left out apart from
  what open question 13 records
- **Could not be run here:** No Swift toolchain, Mac, burner or disc: swift test, krouton-verify,
  the app itself, VoiceOver and keyboard navigation checks, Command-Z behavior, the two-disc
  Duplicate sequence, and a live MusicBrainz query were not run.

Worth keeping as it is:

- The Disc Image File card's sector copy sets the busy state, honors Abort, posts a success or
  failure report and reveals the file only when every sector copied
  (StateStore+SectorCopyCard.swift:25); the workspace copy should reuse it.
- Rescue wording says what happened and what to do next for unreadable sectors, a silent drive and a
  stop (RescueController.swift:73).
- The multi-disc set sheet separates Stop After Current Discs from a confirmed Abort that says discs
  will be spoiled, and blocks dismissal while busy (BurnSetSheetView.swift:53).
- The interrupted-burn row names the project, disc type, time and drive and gives advice that
  differs for rewritable media (CrashRecoveryBannerView.swift:90).
- Drawn maps and custom controls that were checked carry accessibility labels and values (rescue
  map, rip results, write-speed menu), and Reduce Motion is honored through kroutonMotion.

### UX-02: Copying a second disc without pressing Scan names it after the first disc and empties the first image

- **Where:** `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:34`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:54`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:143`,
  `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:120`,
  `Sources/RescueKit/DiscRescuer.swift:30` (at `758e19f`)
- **Severity:** critical (the analyst said high) · data loss · confidence high · effort S
- **Status:** partly confirmed
- **Fix:** Fixed in PR 115 (2027-01-02): Duplicate Disc refreshes the drive/disc before naming the copy and picks a free file name instead of truncating an existing image.
- **How it happens:** Duplicate disc A (label MOVIE_A). Eject, insert disc B, click Duplicate to
  .ISO. The cached scan of A is reused, so the target is ~/Desktop/MOVIE_A.iso. If B's size differs,
  the rescue engine truncates A's finished image and writes B into it. If the sizes match, it
  resumes A's finished map, likely reading nothing and reporting success.
- **Evidence:** `let disc = scannedVideoDisc ?? ...scanMountedVideoOrDataDisc(...)`;
  `store.rescue.imageName = activeDisc.volumeLabel...`; `let resuming = previous?.totalBytes ==
  totalBytes`; onAppear scans only when `scannedVideoDisc == nil`.
- **Suggested fix:** Rescan at the start of every copy instead of trusting the cached scan, and
  clear the scan when drives or volumes change. Never reuse an existing image name for a new copy
  without asking; pick "MOVIE_A 2.iso".
- **Checked:** Read VideoUX.swift, RescueController.swift, DiscRescuer.swift and
  CopyAndRipWorkspaceView.swift; grepped every assignment of scannedVideoDisc.
  preserveMenusAndExtras defaults to true (StateStore.swift:96), so data discs and unshrunk video
  discs take the sector-copy branch. Not run.
- **Correction:** Severity is critical (silent data loss). Rescanning alone does not fix it: two
  different discs with the same volume label (for example DVD_VIDEO) produce the same name even
  after a fresh scan, so the unique-name or ask part of the fix is required. While the copy runs the
  banner shows rescue.status, so the reused file name is barely visible. The shared truncation and
  resume defect is already written up as FEAT-02 and BRN-01 in dev-notes/deep-analysis-2027-01
  (added after 758e19f). The stale cached scan as a trigger …
- **Needs:** a burner and discs
- **Already recorded:** FEAT-02/BRN-01 (same truncation; this trigger needs no name typed by the
  user)
- **Related:** BRN-01, FEAT-02, UX-03, UX-06, VID-01

### UX-01: Edit > Undo is wired only to the label editor, so Audio CD and disc-repack undo can't be invoked

- **Where:** `Sources/KroutonApp/Shell/App/WorkspaceCommands+EditAndView.swift:11`,
  `Sources/KroutonApp/Features/AudioCD/AudioProjectController.swift:243`,
  `Sources/KroutonApp/Resources/Manual/manual-03-audio-cds.md:45` (at `758e19f`)
- **Severity:** high · wrong result · confidence high · effort M
- **Status:** confirmed
- **How it happens:** In Audio CD, run Tidy Titles or Read Track List from Photo, then press
  Command-Z. The menu replaces the system Undo/Redo with label-only actions. The audio edits sit in
  the window's UndoManager, which nothing calls. Undo is disabled, or, if a label was edited
  earlier, silently undoes that off-screen label. Repack to Use Fewer Discs is the same. Text-field
  undo is probably lost too.
- **Evidence:** `CommandGroup(replacing: .undoRedo) { Button("Undo") {
  wm.store.labelWorkspace.undo(into: wm.store) } ... .disabled(!wm.store.labelWorkspace.canUndo)`. A
  search finds no `undoManager.undo()` call. The manual says "Edit › Undo puts the old titles back."
- **Suggested fix:** Route Undo and Redo by workspace: call labelWorkspace only when the label
  workspace is shown, otherwise the key window's UndoManager (pass it through focusedSceneValue),
  with its action name in the menu title. Add a test that an audio edit can be undone through the
  menu's action.
- **Checked:** Grepped all of Sources for undoManager, UndoManager, .undo(, .redo(, undoRedo,
  focusedSceneValue and for undo selectors in AppKitBridge. The only .undo( calls are the label ones
  (menu and DiscLabelWorkspaceView+BarsAndRails.swift:177). The tests (UndoKeepsAnalysisTests,
  UndoAnalyzesRestoredTracksTests, LoudnessMatchReorderTests) call UndoManager.undo() directly, so
  none covers the menu. Not run. Note: the checkout HEAD is 3e21950, not 758e19f, but the diff
  touches no file cited in these findings.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** On a Mac, confirm that Command-Z is disabled after Tidy Titles, and check whether it
  still works while typing in a track title field.
- **Already recorded:** ACD-03 (assumes its undo steps are reachable)

### UX-03: Duplicate Disc never shows how the sector copy ended, and offers no Stop or Abort

- **Where:** `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:99`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:56`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+SectorCopyCard.swift:25` (at `758e19f`)
- **Severity:** high · user experience · confidence high · effort S
- **Status:** confirmed
- **Fix:** Partly fixed in PR 115 (2027-01-02): the banner now shows how the copy ended. Still left: Duplicate to .ISO still runs without `beginDriveWork`, Stop/Abort handling, or a completion report.
- **How it happens:** Click Duplicate to .ISO on a scratched data disc. While it runs, the banner
  mirrors rescue.status. When it ends (unreadable sectors zeroed, drive failure, or success) the
  banner reverts to "Copying every sector to X.iso on the Desktop…" and stays. No report appears.
  Stop exists only in the Rescue task, and Command-period is disabled.
- **Evidence:** `Text(verbatim: isShrinkTask && store.rescue.isRunning ? store.rescue.status :
  copyStatusBanner)`. The queue-card path calls `beginDriveWork`, `addAbortHandler` and posts "The
  Copy Didn't Finish"; the workspace path does none of that.
- **Suggested fix:** Start the workspace copy through the same path as the card (copyDiscSectors),
  so it gets the busy state, Abort and a completion report, and show rescue.status until the next
  action.
- **Checked:** Grepped every use of rescue.stop, rescue.isRunning and rescue.start: the only Stop is
  CopyAndRipWorkspaceView+RescueUX.swift:49, the only abort handler is
  StateStore+SectorCopyCard.swift:26, and LiveStatus.swift:79 only mirrors progress. Compared with
  copyDiscSectors. Not run.
- **Needs:** a burner and discs
- **Related:** BRN-01, FEAT-08, UX-02, UX-06, VID-01

### UX-04: Track-name lookup takes a release's first disc, and reports network failures as an unlisted CD

- **Where:** `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:99`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:78` (at `758e19f`)
- **Severity:** medium · wrong result · confidence medium · effort S
- **Status:** confirmed
- **How it happens:** Insert disc 2 of a two-CD album and click Get Track Names. The release lists
  both discs, and the code takes media[0], so disc 2's tracks get disc 1's titles and are ripped and
  tagged with them. Separately, offline or on a rate-limit reply the banner says the CD is
  Custom/Unlisted; the URL error is discarded.
- **Evidence:** `if let media = firstRel["media"]..., let tracks = media.first?["tracks"]`;
  `URLSession.shared.dataTask(with: req) { data, _, _ in ... guard let data, ... let releases ...
  else { ... "(Custom/Unlisted CD ...)" } }`
- **Suggested fix:** Choose the medium whose discs[].id equals the disc ID (fall back only for
  single-medium releases). Treat a URL error or non-200, non-404 status as "MusicBrainz didn't
  answer, try again". Move parsing into a tested function with a two-disc fixture.
- **Checked:** Read lines 68-128. That a disc ID lookup returns all media of a multi-disc release,
  each with its discs list, comes from my knowledge of the MusicBrainz API; musicbrainz.org is
  blocked by the proxy here, so I did not observe it. No test under Tests mentions MusicBrainz.
- **Ask:** Confirm from the MusicBrainz /ws/2/discid response for a multi-CD release that `media`
  includes every medium, not only the matching one.
- **Related:** FEAT-04

### UX-05: "Send to Video Author" leaves you in Copy but says the stream was routed

- **Where:** `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:341`,
  `Sources/KroutonApp/Shell/StateAndModels/StateStore.swift:51`,
  `Sources/KroutonApp/Shell/Workspace/MainWorkspaceView.swift:232` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** In Copy > Extract Video Disc (or Duplicate), click "Send to Video Author ->".
  Only selectedTaskID changes; selectedCategory stays .copy, so the Video workspace never opens. The
  banner says the stream was routed. Nothing is staged, and because the task ID is no longer a copy
  task, a Duplicate screen turns into the extract screen.
- **Evidence:** `store.selectedTaskID = FormatID.dvdVideo.rawValue; copyStatusBanner = "Routed
  Extracted Stream to DVD/BDMV Authoring Deck"`. The didSet calls only switchContentKind; the window
  switches on `store.selectedCategory`.
- **Suggested fix:** Remove the button, or set selectedCategory to .burn, stage the scanned VIDEO_TS
  or BDMV folder, and show the banner only when something was staged.
- **Checked:** Read the button, the didSet, switchContentKind and the window's switch; grepped
  onChange(of: store.selectedTaskID), which only reconciles drive assignments
  (MainWorkspaceView.swift:71). The button shows on both Duplicate and Extract (line 128). Not run.
- **Related:** SET-01

### UX-06: "Folder…" confirms a new output folder that Duplicate and Extract ignore

- **Where:** `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:26`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:53`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:157` (at `758e19f`)
- **Severity:** medium · user experience · confidence high · effort S
- **Status:** confirmed
- **How it happens:** In Copy a Disc or Copy Videos, click Folder… and pick an external drive folder
  that is not a disc. The banner says "Output folder set to /Volumes/…" (for /Volumes paths it is
  instead treated as a source). Duplicate and shrink still write to ~/Desktop, Extract to
  ~/Movies/Krouton Extracts, possibly filling the startup disk.
- **Evidence:** `copyOutputFolderPath = url.path; copyStatusBanner = "Output folder set to
  \(url.path)"`; the only reader is the audio rip. Elsewhere: `destDir = ... "~/Desktop"`, `outRoot
  = ... "~/Movies/Krouton Extracts"`.
- **Suggested fix:** Give source and destination separate buttons, and use the chosen destination in
  all three tasks, or do not offer to set it where the destination is fixed. Show the destination
  before the run.
- **Checked:** Grepped every use of copyOutputFolderPath and read promptForCopySourceOrFolder and
  startVideoOrDiscExtraction in full. Not run.
- **Related:** BRN-01, FEAT-08, UX-02, UX-03, VID-01, VID-06

### UX-08: Increase Contrast setting promises track lists and Phase Scope but changes only two selection borders

- **Where:** `Sources/KroutonApp/Shell/Settings/SettingsWindow+AuxPanes.swift:185`,
  `Sources/KroutonApp/Shell/Workspace/FormatChooserColumnView.swift:239`,
  `Sources/KroutonApp/Shell/Settings/SettingsWindow.swift:201` (at `758e19f`)
- **Severity:** medium · accessibility · confidence high · effort S
- **Status:** confirmed
- **How it happens:** A low-vision user turns on Settings > Accessibility & Language > Increase
  contrast and opens an audio track list or the Phase Scope. Nothing changes. The flag is read only
  for the selected row in the Format Chooser and in the Settings sidebar, and it is not tied to the
  macOS Increase Contrast setting.
- **Evidence:** Toggle text: "stronger borders in the Format Chooser, track lists and Phase Scope".
  The only readers are two `store.a11yIncreaseContrast && isSelected ? Color.primary : Color.clear`
  strokes.
- **Suggested fix:** Drive the borders from the colorSchemeContrast environment value (or the
  setting) through one shared modifier, apply it to the track rows and Phase Scope, or reword the
  toggle to what it does.
- **Checked:** Grepped Sources for a11yIncreaseContrast, colorSchemeContrast and
  accessibilityContrast; the other hits are the declaration, reset and iCloud preservation. Not run.

### UX-07: Finder layout view: items can only be selected with the pointer, and the tag buttons have no names

- **Where:** `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView.swift:176`,
  `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView.swift:252`,
  `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView+ColumnAndGallery.swift:34`,
  `Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView+CellsAndMenus.swift:157` (at
  `758e19f`)
- **Severity:** low (the analyst said medium) · accessibility · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** With VoiceOver or Full Keyboard Access, open the Finder layout view with
  several items. Cells are not buttons, so selection cannot move, and the tag strip keeps acting on
  the first item. The seven tag buttons are bare colored circles, read as unnamed buttons. In icon
  view an item's tag shows only as a colored dot.
- **Evidence:** `iconCell(entry: entry)...onTapGesture { selectedItemID = entry.id }`; `Button { ...
  } label: { Circle().fill(swiftColor(for: tag)) }...help("Tag \(itemName) as \(tag.rawValue)")`
  with no accessibilityLabel.
- **Suggested fix:** Make each cell a plain Button (or add .isButton/.isSelected traits and an
  accessibility action), give each swatch a label and selected trait, and include the tag name in
  the cell's accessibility value.
- **Checked:** Read the toolbar, tag strip and cells, grepped the whole Finder folder for
  accessibility, focus and tap handlers, and read itemContextMenu (CellsAndMenus.swift:211-218) and
  selectedEntry (FinderDiscStageView.swift:47-52).
- **Correction:** The swatches have .help("Tag &lt;name> as &lt;color>"), which SwiftUI also exposes
  as an accessibility hint, so VoiceOver is not left with no information, though there is still no
  label or selected state. Keyboard users have a workaround: selectedEntry falls back to the first
  filtered item, so typing in Search picks the item the tags apply to. This is an optional,
  off-by-default layout view, so low. Whether VoiceOver can activate the tap gestures needs a Mac.
- **Needs:** a person (VoiceOver check)
- **Ask:** VoiceOver steps: Command-F5, add three files in the Finder layout view, try to select the
  second with VO-Space, then listen to the seven tag buttons.
