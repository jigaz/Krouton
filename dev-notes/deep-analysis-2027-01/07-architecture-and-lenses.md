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
- **Related:** DRV-04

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
- **Related:** BRN-03, LBL-04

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
