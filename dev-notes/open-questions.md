# Open questions

Investigations, measurements and decisions that are waiting for an answer. Each one is a piece
of work someone can pick up. Gathered 2026-11-26; status checked against `main` on 2026-11-28
(up to PR #18).

## How to pick one up

1. Choose an entry from the table. The **Needs** column says whether you need a burner, a
   particular Mac, or nothing special.
2. Read the entry. **Known** is what has been found so far, **Answer by** is how to settle it.
3. Do the investigation and write what you found under the entry, in a pull request.
4. Look at **Who decides**:
   - **Owner** means the project owner chooses. Investigate and propose, but don't change
     behaviour until the owner agrees in the issue or PR.
   - **Contributor** means a PR that settles it with evidence can go straight to review.
5. When an entry is settled, mark it **Settled** with the PR number. Delete it once the answer is
   recorded somewhere permanent (the code, the manual, `CHANGELOG.md`). Keep the numbers: other
   files refer to entries by number.

Related notes: `pure-swiftui-shell.md` (the one AppKit file), `removed-formats.md`, and
`../PENDING_INTEGRATION.md` (6 unwired library types, decide by 2027-01-31).

## At a glance

| # | Question | Status | Needs | Who decides |
|---|---|---|---|---|
| 1 | Does DiscRecording write CD-ROM XA (Mode 2) sectors? | Open | CD burner, CD-RW | Owner |
| 2 | Does a Dreamcast .cdi land at the right sector? | Open | CD burner; a Dreamcast helps | Contributor |
| 3 | Does CD-Extra burn as one two-session job? | Open | CD burner, CD-RW | Contributor |
| 4 | Does a Krouton HFS disc boot a classic Mac? | Open | SheepShaver, or an old Mac and a burner | Contributor |
| 5 | How do printer tools scale a label image? | Open | Epson or Canon disc printer | Contributor |
| 6 | The archival quality grade can never be shown | Open | Research; drives for the scanning option | Owner |
| 7 | Do projects saved by earlier versions still open? | **Withdrawn**: one format until the first release (PR #53) | — | Owner, at the first release |
| 8 | Destination cards that say one thing and do another | Mostly settled (PR #5, agent/cards-state); item 1 left (audio CD .bin/.cue) | CD drive for item 1 | Contributor |
| 9 | Unused-code report triage | **Settled** (PR #75): the 34 findings on `main` deleted or marked; 3 left, a Periphery quirk on the App Intents; half-built features decided by the owner 2026-11-29 (1–5 finished, 6–9 deleted) | Mac with Xcode 27.2 | Contributor |
| 10 | Periphery is archived: what should CI run? | **Settled** (PR #85): outskirts 3.31.0, pinned | No hardware | Owner |
| 11 | A burn coordinator outside the UI store | Partly settled (PR #8) | Mac with Xcode 27.2; burner for the later steps | Owner |
| 12 | Can we drop `--build-system native`? | **Settled** for `bundle-app.sh` (PR #16, #68); two CI jobs stay on native | CI | Contributor |
| 13 | Text the String Catalog can't see yet | **Settled** for `Text`, `Label`, `Button`, `Picker` and the app's composed sentences (PR #6, agent/ui-tidy, #68, agent/text-unused); library-module text left | No hardware | Contributor; Owner for languages |
| 14 | The shared workspace parameters | **Settled** (PR #7) | — | — |
| 15 | VoiceOver and performance checks | Open | A Mac and a person | Contributor |
| 16 | Live updates: Mac Live Activities, iPhone, Apple Watch | Partly settled (PR #17) | macOS 27.3 SDK; developer account | Owner |
| 17 | Ship Krouton.app from the Xcode project | Open | Developer ID certificate | Owner |
| 18 | DVD-9 → DVD-5 shrink: chapters, memory, fit check | Partly settled (PR #51; label removed in PR #54); player checks left | A DVD-9 with chapters; a player | Owner |
| 19 | Pairing doesn't prove the identity key | Implemented in PR #50 | No hardware | Owner |
| 20 | Paired-server pins in UserDefaults | Implemented in PR #50 | No hardware | Contributor |
| 21 | Queue burns write no crash journal | Partly settled (PR #49, PR #54, agent/abort-mainthread: Abort stops every tool); check on a drive | A drive to test | Contributor |
| 22 | DriveKit and KroutonApp had no unit tests | **Settled** (PR #44, agent/tests-unused) | — | — |
| 23 | Krouton Server robustness: job ids, submit race, RNG | **Settled** (PR #46; follow-ups on agent/server-fixes: upload takeover, `.tar.gz` packages) | — | — |
| 24 | App state: session saves and main-thread disk reads | Mostly settled (PR #47, agent/cards-state, agent/abort-mainthread); bookmarks and sector count left | Mac with Xcode 27.2 | Contributor |
| 25 | Resource use: the app, rescue, persistence and the server client | Partly settled (agent/res-app) | Mac with Instruments | Contributor |
| 26 | On-device intelligence: what else to hand to Apple's models | Partly settled (agent/res-intelligence); one switch kept (decided 2026-11-28); case photo built (agent/case-photo) | Mac with Xcode 27.2; Apple Intelligence on | Owner for new features |
| 27 | Krouton Server resource use | Mostly settled (agent/res-server); preallocation: measure on a Pi first (decided 2026-11-28) | A Pi with an SD card | Contributor to measure; Owner for a new dependency |
| 28 | Resource pass: video encode and label rendering | Implemented; hardware encode limited to 720p (decided 2026-11-28, agent/decisions-small); player checks left | A Mac with Apple silicon; a Blu-ray player | Contributor; Owner to allow 1080p after a player check |
| 29 | Audio resources: streaming decode, Accelerate | Implemented (agent/res-audio); Core Audio resampling kept (decided 2026-11-28); listening check left | A Mac and a person | Contributor |
| 30 | Resource pass: drive watching, staging and image I/O | Partly settled (agent/res-drive-io); display may sleep during burns (decided 2026-11-28, agent/decisions-small); hardware checks left | A drive; Mac with Xcode 27.2 | Contributor; Owner for idle pausing |
| 31 | Burner cards burn the whole deck for every disc of a span | Implemented (agent/per-disc-burns; owner chose per-disc builds 2026-11-28); server cards refuse split decks (agent/server-fixes); burner check left; server cards in the pool later | A burner | Contributor; Owner for server cards in the pool |

"Mac with Xcode 27.2" means the change is Swift and needs `swift build`, `swift test` and
`swift run krouton-verify` to check it. CI runs them on every pull request, so a contributor
without that Mac can still open a PR and let CI check it.

---

## Hardware: what only a real drive can answer

### 1. Does DiscRecording write CD-ROM XA (Mode 2) sectors from our own tracks?
- **Status:** open.
- **Needs:** a CD burner and CD-RW discs; a way to read raw sector headers (`cdrdao` or an MMC READ CD).
- **Known:** The Dreamcast burn (`DriveKit/DriveController+DiscJugglerBurn.swift`) asks for Mode 2 raw (2,336-byte) and Mode 2 Form 1 blocks through producer tracks. The SDK accepts the settings, but nothing has been burned. Video CD and Photo CD need Mode 2 Form 2 (2,324 bytes), and CD-Extra's data session should be Mode 2 too; today it's Mode 1.
- **Answer by:** Burn a small Mode 2 Form 1 and a Form 2 track to CD-RW, then read the sector headers back, for example with `cdrdao read-cd` or an MMC READ CD.
- **Unblocks:** Video CD, Photo CD (Base resolution) and a Blue Book-correct CD-Extra.
- **Who decides:** Owner, on whether to build the CD-ROM XA writer.

### 2. Does a Dreamcast .cdi land at the sector it was mastered for?
- **Status:** open.
- **Needs:** a CD burner, a CD-R or CD-RW, an audio/data .cdi image; a Dreamcast to test booting.
- **Known:** `DiscJugglerImage.audioDataPlan` refuses an image unless its data starts at last audio frame + 6,750 + 4,500 + pregap (11,702 for the usual 302-frame audio track). That assumes the drive writes standard lead-out and lead-in lengths, and that track-at-once writing adds no run-out blocks.
- **Answer by:** Burn one audio/data .cdi, read the TOC back (READ TOC format 2), and compare the data track's start with the image's. Then try booting it on a Dreamcast.
- **If it's off:** Pin the write strategy (session-at-once) or adjust the arithmetic in `audioDataPlan`.
- **Who decides:** Contributor. A fix backed by a TOC read-back can go straight to review.

### 3. Does CD-Extra's two-session layout burn as one job?
- **Status:** open.
- **Needs:** a CD burner and a CD-RW.
- **Known:** `beginAudioBurn` hands DiscRecording `[audioTracks, [dataTrack]]` with the session-at-once strategy required. Whether DiscRecording accepts both together is untested.
- **Answer by:** Burn to CD-RW. Check that a CD player plays the audio and that macOS mounts the second session's files.
- **Who decides:** Contributor.

### 4. Does a Krouton HFS disc boot a classic Mac?
- **Status:** open.
- **Needs:** SheepShaver (no burner needed: it can boot the image), or a New World Mac and a burner.
- **Known:** The HFS writer blesses the System Folder and copies the boot blocks. CI checks the image with its own parser and mounts it on Linux. Old Macs also need CD driver partitions in the partition map, which Krouton doesn't write.
- **Answer by:** Boot SheepShaver or a New World Mac (Mac OS 8.5–9.2) from a burned disc or the image. Record which Macs boot and which don't.
- **Who decides:** Contributor.

### 5. How do printer tools scale a printable-disc image?
- **Status:** open.
- **Needs:** an Epson or Canon printer that prints on discs, and printable discs.
- **Known:** The PNG export is the disc diameter plus bleed, at the chosen dpi. It's not yet known how Epson Print CD and Canon IJ Label Print scale an image that's 122 mm, not 120 mm.
- **Answer by:** Print the alignment test and a planet label on a printable disc in each tool. Note the scaling and offsets in the manual's Printing section.
- **Who decides:** Contributor.

---

## Correctness and honesty

### 6. The archival quality grade can never be shown
- **Status:** open (checked 2026-11-28: unchanged).
- **Needs:** research first; drives that report C1/C2 errors if the answer is to implement scanning.
- **Known:** `RescueKit/RescuePolicy.swift` `evaluateArchivalDiscGrade` grades C1/C2/jitter and prints an "ISO/IEC 10149 & ECMA-267 Compliant" certificate. But every caller (`MasteringReportSheet.swift`, `WorkspaceCommands.swift`, through a pass-through in `LabelKit/LabelGeometry.swift`) passes no measurements, so the result is always "NOT MEASURED". The grading branch is unreachable, and the standards claim was never checked.
- **Done 2026-11-28 (PR #32):** the certificate no longer claims "ISO/IEC 10149 & ECMA-267 Compliant" (a test keeps it out), and Copy Archival Certificate is disabled while the grade is NOT MEASURED.
- **Answer by:** Find out whether any drive Krouton supports can report C1/C2 errors (vendor commands, as used by QPxTool or Opti Drive Control).
- **Also (done, agent/tests-unused):** LabelKit's RescueKit pass-throughs and its copy of `evaluateSectorRescue` are gone; the app calls `RescuePolicy.evaluateArchivalDiscGrade` directly, and LabelKit no longer depends on RescueKit. The fixed sample rescue map (`buildOpticalRescueMap`) had no caller and was deleted.
- **Who decides:** Owner: implement real scanning for the drives that support it, or remove the grade, its menu item and the certificate text.

### 7. Do projects saved by earlier versions still open?
- **Status:** **settled, then withdrawn** (PR #53, 2026-11-28). PR #10 added a tolerant second read (`PersistedJSON`) so projects and sessions from other versions opened with what they lacked filled in. Krouton and Krouton Server have no installs in the wild yet, so the owner chose one current format instead.
- **What was done:** the tolerant reader, every format shim for earlier builds and their tests are gone (list in the PR). Projects and sessions are read with `JSONDecoder`; a file in another shape is refused (a project says it couldn't be opened; a session isn't restored, and a session with another `schemaVersion` is skipped). The `.krut` schema lists every field the reader requires.
- **Left:** once a release ships, saved formats need a policy again: never rename what is saved (`naming-and-structure.md` rule 8), and decide then between versioned migrations and a tolerant read. **Owner** decides when that starts.

### 8. Destination cards that say one thing and do another
- **Status:** mostly settled by PR #5 (`fix/honest-destination-cards`); items 2, 3, 4 and 5 settled since (item 4 in commit 33ce27f, the others on `agent/cards-state`). Item 1 is left.
- **Needs:** a CD drive for item 1; a Mac with Xcode 27.2 and a drive to check items 2 and 5 by hand.
- **Fixed in PR #5:**
  - Rip cards use a typed `RipCodec` (FLAC, ALAC, WAV, AIFF), shown and chosen on the card. The "MP3" card that wrote AIFF is gone, and so is the AIFF-into-"Apple Lossless" switch.
  - Rip Audio CD and Extract Video Disc no longer offer a disc-image card: it imaged the burn deck, not the disc, while claiming ".BIN + .CUE" and "Decrypted". A saved one refuses and points to Duplicate Disc. There's no HEVC extract card any more.
  - Label cards save into their own folder (Downloads for new cards); Vector PDF Label writes only the PDF.
  - An unknown kind in a saved project is dropped instead of becoming a disc burner. (Cards saved before this were repaired on restore by `repairingLegacyPresets`, removed since with the other format shims, see #7.)
  - "localhost:7420" is gone; an empty server means the first paired server. The card's picker already showed that server, so card and burn agreed; only the placeholder text was wrong.
- **Settled since:** item 4, renaming `DestinationKind`'s raw values. Commit 33ce27f stores short identifiers ("video-extract", "label-print-sheet"). The old values are no longer read (#7); Suite 21 checks the raw values stay short identifiers, not titles.
- **Settled on `agent/cards-state`:**
  2. A Disc Image File card under Duplicate Disc or Rescue runs the sector copy (`StateStore.copyDiscSectors`, `StateStore+SectorCopyCard.swift`): `RescueController` with the card's folder and name, one pass under Duplicate Disc and the Rescue workspace's passes under Rescue. `RescueController.start` now returns its task so the queue waits for the copy; the bank shows it busy and Abort calls `rescue.stop()` through `addAbortHandler`. The report is the rescue's own status line. Untested on a drive.
  3. Rip and label cards show their folder with **Choose…** (`DestinationFolderRowView`, the main window's `.fileImporter` through `StageImporterBridge`); the folder is stored in `hardwareOrPath`. A rip folder the person chose no longer follows the format.
  5. `speedOrCodec` is gone. `DestinationCard` has `burnSpeed: BurnSpeed` (`.maxSafe` or `.fixed(multiplier:kilobytesPerSecond:)`, parsed from and written back to DriveKit's labels) and `ripCodec: RipCodec`, each read only by the kind that shows it. What free text got wrong: a rip card switched to a burner sent "flac" as the speed; a burner card switched to a Krouton Server card sent its old speed to the server with no speed shown; a speed the drive no longer offered showed as Max but was requested anyway. Now the card and the burn both use `burnSpeed.offered(byDriveLabels:)` (the chosen speed if the drive offers it for the disc, else the maximum), and a Krouton Server card burns at the server drive's maximum (speed 0). The disc image's description and the video extract's "Lossless MKV Remux" were never read and are dropped. `.krut` saves `burnSpeed` (physical burners) and `ripCodec` (rips) instead of `speedOrCodec`; `docs/schema/krut/v1.json` says so. Unit tests: `Tests/KroutonAppTests/DestinationCardTests.swift`.
  - From #13: `DestinationKind.title` and `cardActionTitle(for:)` are built from literal `KroutonL10n.tr` keys, and the card shows them without a second `tr`.
- **Still open:**
  1. Saving an audio CD in the drive as .bin/.cue (raw 2,352-byte reads). Krouton can't yet, so no card offers it.
  - A Krouton Server card could offer the server drive's speeds; the server would have to report them first.
- **Who decides:** Contributor for each item; ask the owner first if an item changes what a card offers.

### 9. Unused-code report triage
- **Status:** settled (agent/text-unused, 2026-11-29): the 34 findings on `main` at 7bf7705 are deleted or marked, below. Earlier: mostly settled (agent/tests-unused). The report on `main` at 08c5bce had 301 findings: 84 unused, 135 assigned but never read, 80 needlessly public, 2 redundant protocols or conformances. On this branch (608f2d5) it had 212: 77 unused, 116 assigned but never read, 17 needlessly public (10 of them the App Intents), 2 redundant. Re-run the `unused-code` job for current numbers.
- **Needs:** a Mac with Xcode 27.2 (or let CI check the PR); `brew install periphery && periphery scan` to see the report locally.
- **Settled since:**
  - `preserveMenus`: the Settings toggle now works. A DVD copy without menus plays every title in order (PR #11, commit d13cd22).
  - Capability bits: the client now checks what a server's drive writes, the disc in the tray and its free space before uploading (PR #9, commit de28227, `SpoolControlMessages+DriveFit.swift`).
  - The notification service now uses `driveName` to give each drive its own sound (PR #14).
  - `KroutonViewportTier` was replaced by `WindowLayout` (PR #7, see #14).
  - Head and tail loudness: `AudioAnalysisService` no longer measures `headLUFS`/`tailLUFS`. Nothing read them; the only would-be reader is crossfade gain matching, which is a proposal (`TrackTransitionSpec.gainMatchLUFS` is a flag nothing reads; see the note in `LoudnessMeter.swift`). `LoudnessMeter` stays, tested and now internal, for when gain matching is built.
  - Port 7420: `SpoolRemoteNodeClient+Pairing.swift`, `SpoolServerDirectory.swift` and `SettingsWindow+BurnServersCard.swift` use `KroutonDomainIdentity.spoolDefaultPort`. The server's `krsp::identity::DEFAULT_PORT` is 7420 too; the wire is unchanged.
  - Duplicates: `DiscImageClassifier` has one cue sheet parser. The second, `parseCueSheet(cueText:)`, had no caller and went with its `DiscImageParsedCueSheet`/`DiscImageParsedTrack`. LabelKit's RescueKit wrappers are gone (#6).
  - Write-only properties: the render cache key (`LabelGeometry+OpticalPlayground.swift`, 11) and the source file stamp (`BurnSetStager`, 6) are marked `// periphery:ignore`, since they are compared whole.
  - **Auto-Label: decided by the owner 2026-11-29: wired in** (agent/tests-unused). `AutoLabelStoreAdapter` applies everything `AutoLabelComposer` makes, as one undo step: the title on the top arc (still tidied on this Mac, PR #17), the harvested artwork (a staged picture, embedded art, or cover/folder art beside the files) as the new `.coverArtwork` background (`LabelArtwork` in LabelKit, `LabelArtworkPlacement` in the project's `EmbeddedLabelSpec`), framed with the Vision placement, the palette as the label's two colors, the track list as a text layer, and the rim line, which is now the album and artist only. The summary names only what was set ("Set the title, artwork, colors, track list and rim."). Decoding, Vision and scaling run off the main actor; the canvas shows the disc's color until the render arrives. Auto-Label's three text layers have fixed ids, so running it again replaces them.
  - Needlessly public: made internal in AudioKit (`AudioAnalysisError`, `AudioTagError`, `CDTextError`, `CDTextBlockCompiler`, `CDTextInput`, `CRC32`, `LoudnessMeter`), DriveKit (`BurnMediaPolicy`/`BurnMediaDecision`, `DiscImageArguments`/`DiscImageError`, `DiscReadbackVerifier`, `DiscUnmounter`, `DriveIdentity`, `MMCDirectAccess`), ImageKit (`HFSError`, `HybridImageError`, `ParityError`, two `errorDescription`s), NetworkSpool (`SpoolBonjour`, `SpoolTLS`, `SpoolHex`, `SpoolTransportChannel`, `SpoolTransportError`, `NWSpoolChannel`), VideoKit (`DVDVideoPlayAllNavigation`, `DVDVideoVTSLayout`, two `errorDescription`s), Persistence (`OnceGate.claim`) and KroutonApp (`burnJournal`). Their `PENDING_INTEGRATION.md` entries went with them.
- **2026-11-29, agent/unused-pass** (from the report at 204 findings: 78 unused, 111 assigned but never read, 13 needlessly public, 2 redundant):
  - Notifications: banners no longer take `progress` or `speedLabel`. A banner is posted once and can't update; live progress is in the drive's card, the menu bar and the Dock badge. A finished burn's banner adds `BurnSessionReport.resultLine` ("24.0x average · 04:12"), from what the drive measured.
  - Deleted: `mergeMetadata`, CD-Text `packBytes`, four `SoundCue` effect modifiers (the same effects are set through `DSPConfig`), six design tokens, the three `ColorMath` colour helpers the app has its own copies of, `OSDesktopBridge.didChangeWindowOcclusionNotification`, `totalRedBookFramesLBA`, `KroutonDomainIdentity.UTI`, the `OpticalDriveControlling` protocol with `OpticalMediaKind` and `DriveController.mediaKind` (no fake drive used it; its default was a made-up "DVD-R"), four unused imports, and dead view state (`workingGeometryOverride`, the appearance store's `resolvedColorScheme`, `ColorHarmony`'s unread caches, `SplicePalette.highlight`, two unused `spec`s and a `driveController`). The file left with only `DiagnosticLog` is renamed `DiagnosticLog.swift`.
  - Parameters nobody read, removed: `openSettingsWindow(driveController:)`, `promoteWaitingTicket(driveController:)`, `buildBuffer(format:)`, `rescanOpticalDiscForCopyTask(isShrinkTask:)`, `videoStagingDropZoneSection(isBluRay:)`, `symbolForeground(isLight:)`, `copiesStepperView(cardID:)`. None was a bug.
  - Fixed: the empty deck (`EmptyDropZoneView`) was told when files were dragged over it but never showed it; it now shows an accent outline. Preparing a disc of a set says "Disc 2 of 3".
  - `MetadataSource`, `Sourced`, `TrackMetadata` and `FilenameTitleGuess` are internal now that `mergeMetadata` is gone (their `PENDING_INTEGRATION.md` entries went with them).
  - Marked `// periphery:ignore` with the reason: the App Intents' `description`s (the system reads them), `appDelegate`, `selectedFormatIDs` (a table selection binding), the IOKit and DiskArbitration callback parameters, `ByteOrder.readBE`'s `type`, the server capability bits that mirror krsp's, `PowerAndBurnAssertion.isHeld` (read by tests), and 95 write-only fields: cache keys compared whole, values read from discs, drives and files and kept with their records, and result fields.
- **Still open:**
  - **Half-built features: decided by the owner 2026-11-29.** Keep and finish 1–5; 6–9 were deleted (agent/half-built).
    - Done in agent/half-built: 1 (**Move Up**/**Move Down** in the selection bar, ⌥⌘↑/⌥⌘↓, one undo step for all ticked tracks, `AudioProjectController.move(_:by:)`/`canMove`); 2 (`HapticPulse`: each sound taps a Force Touch trackpad through `.sensoryFeedback` on the main window; Settings › Notifications › **Tap the trackpad with each sound**); 3 (the manual window's tour list shows each tour's subtitle; the label tour's text now matches Auto-Label); 4 (the card's Auto-Load banner leads with "Copy 3 of 5", a bar of copies done and **Waiting for a blank**; `targetSpeedX` is filled from the burn's requested speed and shown as "Target 24x"/"Target Max" where the phase scope said "RPM n/a"; `bitsetDVDROMActive`, always false, is gone; `throughputKBs` stays with each graph point). 5 is agent/gain-match.
    - Deleted: 6 `compileCueSheet(forDisc:)`, 7 `SpoolPairedServerStore.save` (callers use `update`), 8 `FormatBurnSupport.isBurnable`/`refusal`, 9 `labelShowTracklistOnDisc` (label spec, `.krut` and its schema).
    - The list as it was:
    1. `AudioProjectController.move(_:by:)`: moving a track up or down from the keyboard; nothing calls it.
    2. `SoundCue.hapticRole`: a trackpad haptic with each sound (SwiftUI's `.sensoryFeedback` could play it); nothing plays it.
    3. `TutorialController`'s tour `subtitle`: translated text the tour list never shows.
    4. `BurnTelemetry`: `currentCopyIndex`/`totalCopies` and `isWaitingForBlankDisc` (could show "Copy 2 of 5 · waiting for a blank" on the drive's card), `targetSpeedX`, `throughputKBs`, `bitsetDVDROMActive`.
    5. ~~`LoudnessMeter` and `predictedOverlapPeak`: crossfade gain matching.~~ **Done** (owner decided 2026-11-29, agent/gain-match): `CrossfadeLoudnessMatch` measures the outgoing tail and incoming head (BS.1770 over overlap + 5 s) into `TrackTransitionSpec.gainMatchOffsetDB`, added to the incoming trim in the render and the audition; Splice shows Match Loudness and the clip warning with a trim of both sides; faded frames are TPDF-dithered. Needs a listening check: the match, like the trim, applies only during the overlap.
    6. `AudioProject.compileCueSheet(forDisc:)`: a cue sheet per disc of a split project; krouton-verify checks it, the app never saves one.
    7. `SpoolServerDirectory.save(_:vault:)`: saving the server list; only krouton-verify calls it.
    8. `FormatBurnSupport.isBurnable` / `refusal`: krouton-verify checks them; the burn path refuses through `burnRefusal(for:)`.
    9. `labelShowTracklistOnDisc`: saved, never drawn or set (Auto-Label's track list is a text layer).
  - Used only by tests or krouton-verify, otherwise fine: `CRC32.checksum(of:)`/`initialValue`, `PeakPyramid.columns(for:columns:)`, `BurnPowerAndBandwidthArbiter.record`, `BurnSetScheduler`'s `displayName`, `DriveHardwareWatcher.stop()`, `DVDVideoVOBSet.init(files:)`, `CaseTrackListParser`'s line initializer, `LabelRenderCache`'s `usage`. Marked in agent/text-unused (`MMCDirectAccess.describe` has no caller at all; kept and marked, see above).
  - The App Intents stay public (the Xcode target needs them), marked. `CDTextField` is internal.
  - `DriveKit`'s `OpticalDriveControlling` redundancy findings are gone with the protocol.
- **2026-11-29, agent/text-unused** (from the report on `main` at 7bf7705: 34 findings, 17 of them in KroutonApp):
  - `CDTextField` is internal.
  - Deleted: AudioKit's `ISRC` (nothing made one; `AudioTrack.setISRC` checks the shape) with `TrackMetadata.isrc`, which nothing set; `TrackAutoIdentifier.identifyTrack`'s unused `byteSize:`; `Defaults.object(for:)`; `SpoolExportedArtifact.data`; the unread `isShrinkTask:` of `promptForCopySourceOrFolder`; `UserManualWindowView`'s `import DriveKit`; and OpticalCore's `conversionTargetLabel`, replaced by a translated title in the console workspace (#13).
  - Marked `// periphery:ignore - <reason>`: the test-only helpers listed below (`CRC32.checksum(of:)`/`initialValue`, `PeakPyramid.columns(for:columns:)`, `DriveHardwareWatcher.stop()`, `DVDVideoVOBSet.init(files:)`, `RecognizedTextLine`'s line initializer, `LabelRenderCache.usage`); `BurnPowerAndBandwidthArbiter.record(_:)` (nothing feeds buffer readings yet; krouton-verify drives `BusArbitrationState` directly); `OpticalDrive.displayName` (part of the protocol); `SpoolBonjour.TXTKey.version`; the Splice clip check's `PeakInputs` key, compared whole; the App Intents' `title`, `perform()` and `openAppWhenRun`, public for the Xcode app target (their `init()`s need no mark); and `MMCDirectAccess.describe(_:)`, which nothing calls but which Suite 28 counts as the production caller of OpticalCore's `MMCInquiry`, `MMCProfile`, `MMCConfiguration`, `MMCDiscInformation` and `MMCDriveReport`. Deleting it fails Suite 28; showing its lines (in Help › Report a Drive or a burn log) is the open part.
  - After (CI on PR #75): 3 findings, all the App Intents' `public init()` as needlessly public. Periphery 3.8.0 contradicts itself here: with a `// periphery:ignore` above them it reports the ignore as superfluous, without one it reports the `init()`s. They stay public (the `AppIntent` requirement and the Xcode target need them); a fix belongs with the tool choice in #10.
- **Who decides:** Owner for the half-built features (Auto-Label was decided 2026-11-29: wired in). Contributor for the rest.

### 10. Periphery is archived: what should CI run?
- **Status:** **Settled** (owner, 2026-12-01: replace Periphery). The `unused-code` job runs **outskirts** 3.31.0.
- **Needs:** no hardware; a CI change.
- **Known:** The author archived `peripheryapp/periphery` on 2026-08-12 and moved to a closed-source commercial successor, Periphery Pro (prebuilt `periphery-cli`). Homebrew deprecated the formula and disables it on 2027-08-12; until then CI keeps getting 3.8.0 under the MIT licence. A community fork (`tiny-earth-moon`) has since been renamed **outskirts**. It builds with Xcode 27.1 / Swift 6.4, has fixed false positives, and installs with `brew install tiny-earth-moon/tap/outskirts`. It is run by one account and has no release binaries outside its Apple-silicon bottle.
- **Options:**
  1. Do nothing until 2027-08-12.
  2. Build 3.8.0 from its tag in CI and cache the binary. Stable, but frozen, and it may stop understanding newer index stores.
  3. Switch to outskirts. Same config and CSV format; pin a version and keep the summary script.
  4. Buy Periphery Pro.
  5. Drop the job and rely on Suite 28 plus review.
- **Chosen:** 3, outskirts, pinned in `ci.yml` (`OUTSKIRTS_VERSION`). Still a report: findings go to the job summary (`Scripts/unused-summary.py`) and the `unused-code-report` artifact (`unused.csv`).
  - Why: the only maintained tool that reads the compiler's index store like Periphery, so results stay comparable. It is MIT, ships a release almost every day (3.31.0 on 2026-12-01), is tested against Xcode 27 and 26, and keeps `.periphery.yml`, the CSV format and `// periphery:ignore` working. It retains App Intents without an option (the three retain options in `.outskirts.yml` are unchanged), which should clear the 3 findings Periphery 3.8.0 contradicted itself on. It installs from a release archive with a checksum and a GitHub build attestation, or from source at the tag on a non-arm64 runner.
  - Rejected: SwiftLint's `unused_declaration` / `unused_import` analyzer rules (maintained, but it needs an `xcodebuild` compiler log, skips public declarations by default and has no `@objc`-from-framework, Codable or preview retain rules, so it would flag far more and need a new `.swiftlint.yml` and build step); an in-house IndexStoreDB tool (a second code base to keep right for what outskirts already does); Periphery Pro (closed source, paid); building Periphery 3.8.0 (frozen); doing nothing (Homebrew disables the formula on 2027-08-12); dropping the job (Suite 28 only covers public library types).
  - Risk: one maintainer account. If it stalls, build 3.8.0 from its tag (option 2) or reconsider; the job can't break a build.
  - First run (PR #85): 984 raw findings, 972 of them unused String Catalog keys (a new outskirts check; `Scripts/unused-summary.py` counts them apart and doesn't list them), leaving 12: 7 assign-only properties (a new kind), 3 `public init()`s of the App Intents (still reported, as redundant public), 1 superfluous ignore comment and 1 unused import. Periphery 3.8.0 had 3.
  - Not changed: the 49 files with `// periphery:ignore` keep it (read as `// outskirts:ignore`). `--retain-equatable-properties` / `--retain-hashable-properties` could replace the "compared whole" marks; not adopted, since they'd hide real findings.
- **Who decides:** Owner (licence, and trust in a one-account fork).

---

## Architecture and tooling

### 11. A burn coordinator outside the UI store
- **Status:** partly settled by PR #8 (commit 2f9580b, "One burn coordinator for the queue and multi-disc sets").
- **Needs:** a Mac with Xcode 27.2; a burner to test each step after the first.
- **What was done:** `BurnCoordinator` (`BurnKit/BurnCoordinator.swift`) now starts every burn on this Mac. Queue burns and multi-disc sets can no longer take the drives from each other. What follows a burn is one decision (`stepAfterBurn`). The queue's burn pool moved out of `StateStore` into `BurnPool`, with unit tests. Suite 40 keeps every burn going through the coordinator. The hardware calls are unchanged.
- **Still open:** the coordinator chooses between two burn paths; it doesn't merge them.
  - Multi-disc sets go `BurnSetScheduler` → `DiscRecordingOpticalDrive`. The scheduler's `OpticalDrive` protocol only has `write(image:)`, so audio tracks, CD-Extra's two sessions, `.cdi` sector layouts and folder burns can't use it yet.
  - Queue burns go through the drive bank (`DriveController.beginBurn…`, DriveKit). Since agent/burn-pool-ledger the queue's pool hands out tickets through OpticalCore's `BurnClaimLedger`: a ticket is offered until its card's burn starts with a blank in the drive, then claimed (see #31).
  - `DriveController+BurnSession.swift` is down to 447 lines since its report builders moved to `+BurnReports.swift` (PR #36).
- **Proposal for the rest:**
  1. Generalize the payload: `enum BurnPayload { image(URL), dataFolder(…), audio(AudioBurnDisc), sectors(SectorLayout) }`, and `OpticalDrive.write(_ payload:)`. The drive bank's sessions become one `OpticalDrive` implementation; `DiscRecordingOpticalDrive` merges into it.
  2. ~~Run the pool on top of `BurnClaimLedger`~~ (done, agent/burn-pool-ledger). Run the queue on it too, and publish progress as an `AsyncStream` that a small `@Observable` adaptor in the app mirrors.
  3. The app keeps only what needs AudioKit, VideoKit or NetworkSpool, behind two protocols: preparing a payload (render audio, master an image), and a remote burner (implemented over `SpoolRemoteNodeClient`).
  4. Order: after the first hardware test burns (#1–#3), so a regression can be told apart from a format problem. Move one destination kind at a time: disc image first, then physical, network, audio and CD-Extra.
- **Who decides:** Owner.

### 12. Can we drop `--build-system native`?
- **Status:** **settled for the release build** by PR #68 (2026-11-29). PR #16 (commit 0d030a8) moved the main CI jobs to the `xcode-27` runner with Xcode 27.2, Swift 6.4 and the default build system (Swift Build). `Scripts/bundle-app.sh` now builds with the default build system too, and CI's new `bundle-app` job runs it on every push.
- **Needs:** CI (the `bundle-app` job), or a Mac with Xcode 27.2.
- **Done:**
  - `bundle-app.sh` builds with the default build system; `BUILD_SYSTEM=native ./Scripts/bundle-app.sh` still picks SwiftPM's own. A failed build stops with the error and says how to fall back. The old comment's "Unknown error parsing property list" doesn't happen with Xcode 27.2 selected (it was seen with the Command Line Tools).
  - The script runs its `xcstringstool` step only when the resource bundle has no `.lproj` folders; when the build compiled them, it copies them into the app's own Resources as well (SwiftUI looks literals up there). The `bundle-app` job checks for `zh-Hans.lproj/Localizable.strings` in both places and says in its summary which of the two made them.
  - CI result (PR #68, 2026-11-29): the default build system built the release app with no warnings, and **it compiled the String Catalog itself**: the resource bundle had `de`, `es`, `fr`, `it`, `ja`, `ko`, `nl`, `pt-BR` and `zh-Hans` `.lproj` folders, so the `xcstringstool` step didn't run. It stays for `BUILD_SYSTEM=native`.
- **Still uses `native`, on purpose:**
  - CI's `string-catalog-format-keys` job: Swift Build doesn't yet write `-emit-localized-strings-path` output.
  - CI's `unused-code` job: Swift Build writes no index store that Periphery finds.
- **Left:** check those two jobs with each new Swift release, and drop `native` from them when Swift Build writes what they need.
- **Who decides:** Contributor.

### 13. Text the String Catalog can't see yet
- **Status:** **settled for `Text`** by PR #6 (commit b290b06), `agent/ui-tidy` and PR #68 (2026-11-29); for `Label`, `Button`, `Picker` and the sentences the app composes by agent/text-unused (2026-11-29). What's left is mostly text built outside the app module, listed under **Left**. Measured 2026-11-26 in `Sources/KroutonApp` (668 keys then, 1,391 on 2026-11-29; 15 keys have translations, the rest are new and untranslated, as the catalog marks them: an empty entry).
- **Needs:** no hardware. `python3 Scripts/extract-strings.py --check` runs anywhere; the Swift changes need a Mac with Xcode 27.2 or CI.
- **Done:**
  1. Interpolated SwiftUI literals such as `Text("STEP \(n) OF \(count)")` are collected under the format key SwiftUI looks up (`STEP %lld OF %lld`); CI's `string-catalog-format-keys` job compares it with what the compiler looks up.
  2. `Text(someString)`: every one of them now either shows data with `Text(verbatim:)` (drive, file, server and volume names, paths, sizes, user text, cue sheet keywords, Depot feed text, the format catalog's names) or text that is already localized (`KroutonL10n.tr` at the source, also behind helpers such as `EmptyDropZoneView`, `adjustmentSliderRow`, `specTile`, `PillPicker`, `infoLine`). `extract-strings.py --check` now fails on a new `Text(x)` where `x` is a `String` the catalog never sees, including a ternary that mixes a literal with a `String`. It accepts literals, `KroutonL10n.tr`/`String(localized:)`/`String(format: KroutonL10n.tr(…))`, `Text(value, format:)`, names declared only as `LocalizedStringKey`, `LocalizedStringResource` or `AttributedString`, and lines ending in the escape hatch `// extract-strings: localized` (used twice, in `SettingsWindow+AuxPanes.swift`, where `title` is a `LocalizedStringKey` the script can't tell from a `String` of the same name). The rule is at the top of the script. Model text moved to literal `tr` keys rather than `LocalizedStringResource`, because a `LocalizedStringResource` looks in the main bundle by default while the catalog is in the package's resource bundle.
  3. Enum raw values: none are shown any more. Finder sort, group, label position and tag colour, planet projection and seam, print target, kaleidoscope rig, `SpliceTransitionMode` and `SpanningDiscMedium` (burn workspace, disc set sheet, capacity bar) have a `title` built from literal `tr` keys; saved raw values are unchanged. Disc image track modes (`MODE1/2352`, `AUDIO`) are cue sheet keywords and stay as they are, on purpose. The `tr(variable)` calls are gone except destination card kinds (`kind.title`, `cardActionTitle`, being reworked on another branch); notification rows are named by `id`, Format Chooser statuses by word (`Current`, `2008 (Legacy)`), Depot hero text and `EmptyDropZoneView` take text already localized.
  4. `tr()` with interpolation: `--check` fails on `KroutonL10n.tr("…\(x)…")`.
  5. Numbers: the capacity bar's and the burn progress percentages use `.percent`, the label inspector's millimetres `Measurement` (as given, not converted to inches), the drive speed digits `.number`.
- **Left:**
  - Text built in library modules is English and shown verbatim: drive status, job phase and detail (`DriveKit`), the server banner and job messages (`NetworkSpool`), drive badges and burn telemetry (`OpticalCore`), console advice, rescue and AVCHD status. Those modules can't use the app's catalog; they'd need to return values the app names.
  - ~~Sentences composed in the app~~ **done** (agent/text-unused): the burn servers card's server, drive and job lines, the phase scope tiles, the mastering report rows, the console disc summary and conversion button, the pre-burn warnings, the queue summary and primary action title (`StateStore+DestinationQueue.swift`), the Audio CD pop-over's issues, the capacity bar's header, the disc image inspector's buttons, and the notifications' titles and subtitles (test notification, Depot download, audio rip, next blank, mastering started/finished) are whole `String(format: KroutonL10n.tr("… %@ …"), …)` sentences (`%lld` for counts); percentages use `.formatted(.percent)`. What they carry from library modules stays English: drive model, media and speed texts (DriveKit), the write strategy and laser texts (OpticalCore), a drive's capability summary and job messages (NetworkSpool), the archival grade line (RescueKit), the image planner's warnings (ImageKit). Left: the disc set sheet's active and failed lines only join BurnKit's text with punctuation; the notification log joins already-localized text with punctuation; the label canvas's accessibility text still uses the background's raw value; the copy workspace's status lines (`copyStatusBanner`, "Spinning up…") outside the rip result are still composed.
  - `String(format:)` readouts kept as they are: timecodes, frame counts, `%02d` track numbers, LBA lines, `%+d%%` curve tension, `KB/s` (Foundation has no unit for it) and `×` factors. Those with words now go through `tr`, but their decimals still use `.` in every language; moving each to `.formatted()` is the next step.
  - The manual's chapter titles come from the English Markdown manual and are shown as they are, until the manual itself is translated.
  - ~~`--check` looks at `Text` only~~ **done** (agent/text-unused): `Label`, `Button` and `Picker` with a `String` variable fail too, with the same rules and escape hatch; a labelled first argument (`Button(action:)`, `Picker(selection:)`) passes. Data goes through the app's `Label(verbatim:systemImage:)` and `Button(verbatim:role:action:)` (`Shell/Services/KroutonL10n.swift`). It flagged 25; four were English never looked up (the Background button showed `VectorBackgroundStyle`'s raw value, the planet presets, the burn server capsule's Refresh/Connect/Eject, the LBA jump buttons) and are translated now. `Toggle` isn't checked yet.
  - Burn-format names from `OpticalWorkflowCatalog` are shown untranslated on purpose for now.
- **Who decides:** Contributor for the code. Owner for which languages to commission, and who reviews them.

### 14. The shared workspace parameters
- **Status:** **settled** by PR #7 (commit d3d9668, "One window layout from the SwiftUI environment").
- **What was done:** the five layout flags, the `isCenterWorkspaceNarrow` parameter passed through eight initializers, and the unused `KroutonViewportTier` became one `WindowLayout` (OpticalCore), published as `\.kroutonLayout`. Breakpoints and hysteresis carried over exactly; Suite 39 replays the old logic and fails if a view takes a layout flag through its initializer again. Tests: `Tests/OpticalCoreTests/WindowLayoutTests.swift`.
- **Left:** nothing. Delete this entry once a release ships with it.

### 15. Checks that need a person: VoiceOver and performance
- **Status:** open.
- **Needs:** a Mac running Krouton and a person; Apple silicon for the performance part.
- **Known:** The VoiceOver descriptions added on 2026-11-26 (label canvas layers, splice waveform, burn graph) have only been checked by CI. The Panorama Planet renders on the main thread whenever a setting changes.
- **Answer by:** Turn VoiceOver on (⌘F5) and go through the label workspace and audio editor, noting anything confusing. Measure planet rendering at the largest canvas zoom on Apple silicon. If it stutters, render off the main actor and show the last image meanwhile.
- **Who decides:** Contributor.

### 16. Live updates beyond the menu bar: Mac Live Activities, iPhone and Apple Watch
- **Status:** partly settled. The menu bar item, the Dock badge and the notification sounds ship. PR #17 added the Xcode project (`XcodeHost/`, generated with XcodeGen) with a widget extension, so the extension is no longer blocked by SwiftPM. A first Live Activity (`XcodeHost/Widgets/KroutonBurnLiveActivity.swift`) is written but compiled only with `KROUTON_LIVE_ACTIVITIES`, once the macOS 27.3 SDK ships.
- **Needs:** the macOS 27.3 SDK (in an Xcode 27.3 beta) for plan A; the paid developer account and an iPhone for plan B.
- **Plan and costs:** `live-updates-iphone-watch-mac.md` (shared model, plan A for the Mac, routes B1–B3 for iPhone and Watch).
- **Who decides:** Owner: start plan A when the macOS 27.3 SDK ships; iCloud (B1) or a relay (B2) for the phone.

### 17. Ship Krouton.app from the Xcode project
- **Status:** open.
- **Needs:** a Developer ID certificate and the developer account, to sign and notarize.
- **Known:** `XcodeHost/project.yml` (XcodeGen) builds Krouton.app with the desktop widget extension and App Intents (Get Krouton's Status, Eject the Disc, Show Krouton) for Shortcuts, Siri and Spotlight; CI's `xcode-app` job builds it. Release zips still come from `Scripts/bundle-app.sh` (SwiftPM), which has neither, so the manual doesn't describe them yet.
- **To do:** sign and notarize the Xcode build in `bundle-app.sh` (`xcodebuild archive`, then `-exportArchive` with Developer ID), confirm the app-group container works for a Developer ID build on macOS 26/27, then document the widget and Shortcuts in the manual.
- **Also:** Swift 6.4's default build system still doesn't write `-emit-localized-strings-path` output or an index store Periphery finds, so those CI jobs use `--build-system native` (see #12).
- **Who decides:** Owner: convert the generated project to Xcode 27.2's JSON format (`.xcproj`) in Xcode and commit it, retiring XcodeGen, or keep generating it.

---

## Found by the 2026-11-28 reviews

### 18. DVD-9 → DVD-5 shrink: chapters, memory, and no fit check
- **Status:** partly settled (PR #51, 2026-11-28). The code is rebuilt and unit-tested on synthetic IFO/VOB data, and CI's `avchd-real-encode` job shrinks a real two-chapter title made with ffmpeg; nobody has played a shrunk commercial DVD-9 yet. The owner decided (2026-11-28, PR #54) that nothing is labelled Experimental while Krouton is in alpha with beta testers: the Duplicate Disc deck and the manual now state the limits as plain help text (a player may pause briefly between chapters, multi-angle titles can't be shrunk, play the image before burning a stack).
- **Found (2026-11-28):**
  - The whole re-encoded title was read with `Data(contentsOf:)` and copied twice (about 12 GB at peak).
  - ffmpeg's `-f dvd` writes empty NV_PCKs, so every VOBU read as VOB 1 / cell 1; the one cell made from that left the other cells' playback entries at DVD-9 sector addresses past the end of the new VOB, `VTS_C_ADT` and the cell tables disagreed, and `VTS_TMAPTI` wasn't touched. Chapters were lost.
  - The bitrate came from a duration guessed from the file size, and nothing checked the result fit.
- **Done:**
  - Memory: each cell is re-encoded to a temporary file, then read twice in 1 MiB pieces (`DVDVideoVOBSet.forEachChunk`): once to find its VOBUs and their video PTS, once to fill in each NV_PCK while it is appended to the title VOBs (`DVDVideoVOBSetWriter` starts `VTS_xx_2.VOB` at 1 GiB − 32 KiB). Nothing larger than a chunk is held.
  - Chapters: every `VTS_C_ADT` cell is re-encoded on its own (ffmpeg reads exactly its sectors through `subfile`/`concat`, `-fps_mode passthrough` keeps its frame count), so cells keep their VOB and cell numbers and the chapter table, program maps and cell position tables stay valid. Each NV_PCK gets `nv_pck_lbn`, `vobu_ea`, VOB and cell IDs, `vobu_s_ptm`/`e_ptm`, cell elapsed time and in-cell `VOBU_SRI` (the earlier slot order fix is kept). `VTS_C_ADT`, `VTS_VOBU_ADMAP`, each PGC's cell playback entries (first VOBU, last VOBU, end) and `VTS_TMAPTI` (same time unit, entry count and discontinuity bits) are rebuilt (`DVDVideoIFORelinker+Tables.swift`).
  - Refused before anything is written: multi-angle or interleaved cells, a cell in several pieces, overlapping cells, IFO tables after `VTS_C_ADT` other than `VTS_VOBU_ADMAP`, a cell table past the end of the VOBs.
  - Fit: the bitrate comes from the cells' play times and the audio and subpicture packs counted in the source (`shrinkVideoRates`), with room for IFOs, kept menus, NV_PCKs and the file systems. A VIDEO_TS (or, in the app, an ISO) over 4,700,372,992 bytes is deleted and the user is offered **Shrink Again at N kbps**.
- **Left:**
  - **Seamless chapters.** Each cell now starts a new clock, so its playback entry has the STC discontinuity bit set and seamless play cleared (the bit positions from the earlier fix are unchanged); a hardware player may pause briefly at each chapter. Making them seamless means one encode with forced keyframes at the cell boundaries, VOBUs assigned to cells by PTS, and `SML_PBI` filled in.
  - **Fields still as ffmpeg leaves them:** the reference-frame end addresses (only clamped inside the VOBU), `SYNCI` audio and subpicture offsets, `vobu_se_e_ptm`, and the PGC and cell play times (the source's are kept).
  - **Multi-angle titles** are refused rather than shrunk.
  - **Streams:** an audio or subpicture stream that ffmpeg doesn't find in a cell's first 30 seconds is renumbered or dropped in that cell, out of step with the IFO's stream attributes. Interlaced sources are encoded as progressive frames (no `+ildct+ilme`). ffmpeg older than 5.1 has no `-fps_mode` and fails.
  - **Time:** reading the source once more to count audio packs adds a full pass over the disc before the encode; there's no progress or cancel inside the shrink.
- **Answer by:** shrink a DVD-9 with chapters and check memory in Instruments, then chapter skipping, time search and audio/subtitle tracks in VLC and a hardware player.
- **Who decides:** Owner: whether the brief pause between chapters is acceptable for the release, or seamless cells are needed first. (There is no Experimental label to remove any more.)

### 19. Pairing doesn't prove the identity key or bind the TLS session
- **Status:** implemented in PR #50 (2026-11-28), waiting for the owner's review. What was done:
  - The transcript hash is `SHA256("krouton-spool-pairing-v1" ‖ TLS exporter ‖ app hello ‖ server hello)`, with the exporter the session proof already uses (label `EXPORTER-krouton-spool-session`, no context, 32 bytes: rustls `export_keying_material` and `sec_protocol_metadata_create_secret`). Each side signs `"krouton-spool-pairing-v1|" ‖ role ‖ "|" ‖ hash` with its Ed25519 identity: the server in its `pairHello` reveal (the app verifies before showing the code), the app in `pairConfirm` (the server verifies before storing anything, and tells the operator if it fails).
  - One pairing protocol, no version field: there are no installs to stay compatible with (owner, 2026-11-28). A build without the signatures fails the identity check and is refused at that step.
  - `ClientStore::upsert` replaces only a record of the same identity (proven by the signature) and refuses a TLS key already paired to another identity; it never drops another Mac's record.
  - Vectors: `krsp-control-v1.txt` regenerated; new `Vectors/krsp-pairing-v1.txt` (`KRSP_WRITE_PAIRING_VECTORS=1 cargo test -p krouton-server pairing_vectors`), cross-checked with pyca/cryptography, checked by `krsp/tests/golden.rs` and Suite 29; the old `pairing.salt/code/key` lines left `krsp-golden-v1.txt`. Spec: `control.rs`, `pairing.rs`, `krouton-server/README.md`.
- **Left:** CLAUDE.md's vector list doesn't name the new regeneration command (README does). Not covered by a test: a pairing over the real rustls/Network.framework TLS pair (the end-to-end tests stand in for TLS).
- **Known:** `krouton-server/crates/krsp/src/pairing.rs` `transcript_salt` hashes the two hellos (identity public key, ephemeral key, nonce), and Swift's `SpoolPairing.complete` derives the code from the same transcript. Nothing signs the transcript with the identity private key, and the TLS exporter isn't part of it. So during an open pairing window, a client can present another Mac's identity public key; once the operator confirms the code, `ClientStore::upsert` (`server-core/src/clients.rs`) replaces the real Mac's record, which unpairs it (jobs are keyed by identity, so it also takes over that Mac's job ownership, though it can't sign later sessions as that Mac). A relay between two TLS sessions is likewise not ruled out by the transcript itself.
- **Who decides:** Owner (settled: no compatibility with the earlier pairing).

### 20. Paired-server pins live in UserDefaults
- **Status:** implemented in PR #50 (2026-11-28). `SpoolPairedServerStore` keeps the list as one generic-password item (service `app.krouton.spool`, account `paired-servers`, `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`, like `SpoolClientIdentity`'s identity); the keychain is the only store, with no migration from UserDefaults (no installs to migrate, owner 2026-11-28). If the keychain can't be read at launch, the next save (`update`) reads the stored list first and merges into it, and if it still can't be read it writes nothing and the app's banner says so. Forget All Servers deletes the item (`removeAll`). Suite 27 checks this with an in-memory vault.
- **Left:** while the keychain stays unreadable, the list shows empty for that run.
- **Known:** `NetworkSpool/SpoolServerDirectory.swift` (about line 42) saves the paired servers, including the TLS pin and identity each burn trusts, as JSON in `UserDefaults` (`app.krouton.pairedBurnServers`). Any process running as the user can rewrite that plist and point Krouton at a server of its choosing. The client's own private keys are a separate question (`SpoolClientIdentity`).

### 21. Queue burns write no crash journal, and nothing shows interrupted burns
- **Status:** partly settled (PR #49, 2026-11-28; PR #54; agent/abort-mainthread, 2026-11-29: Abort now stops every tool the bank runs). Needs a check with a real drive and on a Mac.
- **Done:**
  - `BurnCoordinator.burnOnThisMac` records a `started` record (drive, disc type, rewritable or not, volume, time) before the drive is touched and `succeeded`, `failed` (with the report's summary) or `cancelled` after, through `QueueBurnJournaling` (BurnKit). The app's `QueueBurnJournalWriter` writes Persistence's `BurnJournal`, and is attached only after the last run's interrupted burns are read. Simulated burns aren't recorded.
  - `BurnJournal.append` starts a new line after a torn last line (as `BurnEventJournal` does) and creates its folder. PersistenceTests cover interrupted/ended/acknowledged burns, a torn line, and records written before `isRewritable` existed.
  - `CrashRecoveryBannerView` shows each interrupted burn ("The disc in <drive> may be incomplete", with advice for write-once and rewritable discs); Dismiss acknowledges that one entry and shows the next. Settings › Storage & Reset's text now describes this.
  - Also in the PR: Auto-Load copies wait for a busy bank instead of being dropped (`DriveController+MultiCopyRuns.swift`), a card's copies reuse its prepared image (`PreparedBurnCache`), and Abort no longer marks the bank idle while bank work (image build, hdiutil, sector conversion, a queue rip) runs (`beginBankWork`/`endBankWork`).
- **Left:**
  - Check on a drive: kill Krouton mid-burn (and pull the power on a USB drive), relaunch, and see the banner; check that an aborted and a failed burn don't show.
  - Multi-disc sets still journal only in `BurnEventJournal`; the banner doesn't show a set disc cut short. Showing both from one place belongs with the single burn path (question 11).
  - A prepared image kept between Auto-Load copies stays in the temporary folder if Krouton quits during the wait (macOS clears it later).
  - ~~Abort still waits for: a sector image conversion, `par2`, ffmpeg building an MP3 CD's folder, `hdiutil convert` and `attach`, and a multi-disc set's staging~~ Done on agent/abort-mainthread (below).
  - A stopped `hdiutil attach` may already have attached the image; check on a Mac whether SIGTERM leaves it mounted (then Eject it in Finder). `copyfile` clones in the sector converter's "already 2,048-byte" path and the .gcm → .iso copy can't stop part-way (a clone is instant on APFS; a copy to another volume isn't).
  - Check on a Mac: Abort during an MP3 CD build (ffmpeg goes, the folder is deleted, "Burn Aborted"), during M-DISC recovery files, during a .bin → .iso and a .dmg → .iso conversion in the file list (the partial file goes, the drives go idle), and **Stop** while a multi-disc set builds its images (the set folder under the burn cache goes, nothing is journalled).
  - Check on a Mac: Abort during a long `makehybrid`/`create` and a UDF/HFS build (image deleted, "Burn Aborted"); Run All with two cards on one drive and Auto-Load copies (the second waits), and with the second card set to any drive and two burners (it takes the other).
- **Done in PR #54 (2026-11-28):**
  - Abort stops `hdiutil` and Krouton's image writers part-way. ImageKit's `ImageToolProcess` runs a tool with an explicit executable and argument array; `ImageBuildCancellation` sends SIGTERM, then SIGKILL after 3 s. DriveKit (now depending on ImageKit for this) keeps Abort handlers (`addAbortHandler`, `cancelOnAbort`) that `abortActiveBurn` calls first. The Disc Image File card's `hdiutil` deletes its partial output and reports "Burn Aborted"; a local burn's preparation and the Disc Image File card's own UDF/HFS/Blu-ray builds (which now hold the bank) run in a task Abort cancels, and `UDFImageWriter`/`HFSImageWriter` check `Task.isCancelled` per file and megabyte by default. ImageKitTests cover termination, SIGKILL after the grace period and both writers.
  - Run All no longer takes a drive with an Auto-Load copy run (`DriveController.copyRunDriveIDs`, `isInCopyRun`, `endCopyRun`): the card waits for the run to end, or, set to any drive, takes another drive with no copy run (a blank one first). It also waits while another job has the bank.
- **Done on agent/abort-mainthread (2026-11-29):** Abort stops the rest of the bank's tools part-way, with ImageKit's `ImageToolProcess`/`ImageBuildCancellation` (SIGTERM, then SIGKILL after 3 s) and DriveKit's Abort handlers:
  - `ImageToolProcess.runCapturing` takes an optional `ImageBuildCancellation`. `DiscImageInspector.convertDiskImageWithHdiutil` (deletes the output and hdiutil's `.cdr`) and `mountDiskImageInFinder` take one.
  - `DriveController.runStoppableBankWork(_:_:)` runs blocking tool work off the main actor as bank work: the bank shows the phase and offers Abort, which cancels the token; the bank goes idle when it ends. The file list's .dmg ⇄ .iso conversion (`StateStore.convertStagedBinOrIso`) and the Disc Image Inspector's **Mount** (`StateStore.mountImageInFinder`, which used to run `hdiutil attach` on the main actor) use it; a stopped conversion says "Stopped converting …".
  - The sector converter (`convertBinAndIsoSectorImage`) registers an Abort handler and passes `isCancelled` to `StreamingFileIO.transformSectors`: it stops between 4 MiB chunks, deletes its hidden temporary file and reports **Conversion Stopped**.
  - `ParityRecoveryWriter.addRecovery` and `CarAudioDiscPreparer.prepare` (new `runTool` and `isCancelled` parameters; VideoKit still doesn't depend on ImageKit) are stopped through `StateStore.cancellableDetached(stopping:)`, which cancels the token when Abort cancels the burn's preparation task. par2's recovery files and ffmpeg's half-written file are deleted, no further file starts, the temporary folder is removed and the report says **Burn Aborted**.
  - Multi-disc sets: `BurnSetStager.freezeAndStageSet` takes a cancellation token, checked between files and 4 MiB chunks (`stageAndHash`, `copyAndHashSinglePass`, the hash of a clone) and passed to `hdiutil makehybrid`; it throws `CancellationError`. `BurnSetController` cancels it from `workTask` (`withTaskCancellationHandler`), and the window has **Stop** while it builds the images (`stopPreparing`), which deletes the set's folder and says nothing was burned.
  - Tests: `ImageToolAbortTests` (a captured run stopped part-way and before it starts, the conversion's partial output, par2's files), `SectorImageConversionTests.testStoppedConversionLeavesOnlyTheSource`, `CarAudioCancelTests`, `BurnSetStagingCancelTests`. None needs a drive, hdiutil, par2 or ffmpeg.
- **Who decides:** Contributor, for the drive check.

### 22. DriveKit and KroutonApp had no unit tests
- **Status:** settled (PR #44; agent/tests-unused, 2026-11-29).
- **Done:** `Tests/DriveKitTests` and `Tests/KroutonAppTests` are new test targets (24 targets now; Suite 1 counts them). The DriveKit tests that lived in `BurnKitTests` (`DiscImageArguments`, `DriveIdentity`, `BurnMediaPolicy`, `BurnFolderStager`, `DiscReadbackVerifier`) moved to `DriveKitTests`, joined by .iso ⇄ .bin/.cue conversion (sector layout, BCD addresses, the cue text, Mode 2 Form 1, the 99:59:74 limit), media names, staged-file inspection and `soleDiscImage`. `KroutonAppTests` covers Storage & Reset's leftover folders, newest change and sizes, notification sounds saved by earlier versions and each drive's interval, the menu bar label, `LabelSuggester.needsTidying`, which settings travel to iCloud, and `DestinationKind(storedValue:)`. None needs a drive, a window or iCloud, and none reads or writes `UserDefaults`.
- **Fixed:** `DriveController.formatHumanMediaType` checked "CDR", "DVDR" and "BDR" before the ROM names that contain them, so pressed CDs, DVDs and Blu-rays read as recordable. ROM is now checked first in each family, with tests.
- **Done since (agent/tests-unused):** `Defaults` and `CloudSettings` read and write through `PreferenceStorage`, which holds this Mac's store and iCloud's: `UserDefaults.standard` and `NSUbiquitousKeyValueStore.default` in the app (`PreferenceStorage.standard`), in-memory stores in the tests. Nothing is global, so Suite 1's ban on `nonisolated(unsafe)` holds. `PreferenceStorageTests.swift` covers the saved-notification merge (defaults, round trip, titles from the code, retired and new events, duplicates, unreadable JSON) and iCloud mirroring: `didChange` (sync off, synced keys, this Mac's own keys), `pushAll` (defaults as missing keys), `pullValues` (the stamp rule, changed keys only) and `resetCloudCopy`. `LiveStatus.items` takes `LiveStatus.Inputs`, plain values built from `StateStore` and `DriveController` by the old entry point, and its tests check each task, the order, clamping and the Depot titles.

### 23. Krouton Server robustness: job ids, the submit race, the RNG
- **Status:** settled (PR #46, 2026-11-28); both follow-ups done on agent/server-fixes (2026-11-29).
- **Found:** job directories are `spool_dir.join(job_id)`, so on APFS and NTFS `ABC` and `abc` were one directory while the job table held two jobs: another paired Mac that knew an id could make `StagedImage::open` discard that job's staged files. `is_safe_identifier` let Windows device names through (`NUL.iso` opens the null device there). `begin_upload` checked the job's state, released the lock and then opened staging, so two submissions of one id could run `StagedImage::open` at the same time, and the free-space check came after a first `open` had already created and sized `image.part`. `RingCrypto::random16` returned zeros when the OS RNG failed. `pair --minutes` clamped silently and options without values were ignored.
- **Done:**
  - `krsp::control::is_safe_identifier` refuses `CON`, `PRN`, `AUX`, `NUL`, `COM0`–`COM9`, `LPT0`–`LPT9` in any case and with any extension, and a trailing dot. The wire format is unchanged; the Swift app sends UUIDs, which pass.
  - `JobManager::begin_upload` refuses an id that matches another job case-insensitively (`UnknownJob` for another Mac's, `AlreadySubmitted` for the same Mac's), and reserves the job directory (`State::busy_dirs`) under the lock from its checks until the job is registered; `prune` reserves what it deletes. Directory names keep their case, so spools from earlier versions still load.
  - The free-space check reads what is already staged with `store::committed_extents`, which creates nothing.
  - `NodeCrypto::random16` returns `Option`; the session closes a pairing attempt when it is `None`.
  - CLI: `--minutes` must be 1 to 60, an option without a value and stray arguments are errors; tests for option parsing and `default_home` with `KROUTON_SERVER_HOME`.
  - Config: tests for `#` inside a value and for the starter file's commented lines (now including `spool_dir`, `keep_incomplete_hours`, `max_connections`); doc comments in `config.rs` and `backend/master.rs`.
  - CI: each release package is tarred, unpacked, checked against `SHA256SUMS`, and its installer run with a dry run (`KROUTON_INSTALL_DRY_RUN=1`, `-DryRun` on Windows) that finds the binary and stops; `version` runs where the runner can run the binary.
  - Upload takeover (agent/server-fixes): the newest connection wins. `begin_upload` returns an `UploadHandle` (`jobs/uploads.rs`) whose staged files sit in a slot (`Mutex<Option<StagedImage>>`) the manager also remembers weakly per job directory. A submission of a job another connection of the same Mac holds takes the old slot out under the directory reservation, then empties it: an extent being written finishes first (it is durable and verified, so the new upload resumes with it), the old handle's files close, and every later commit, bitmap query or `finish_upload` through it is refused (`UploadError::TakenOver`; the session sends `badRequest` "This upload continued on a newer connection"). Only then are the files opened again, so a different manifest discards files nobody holds open. `finish_upload` seals and moves the job on while holding the slot, so a takeover that comes after it sees the job has moved on and is answered as settled (`holds_upload`). Lock order: slot, then state. Another Mac still gets `unknownJob`. The wire is unchanged, so no vectors or Swift client change. Tests: `server-core/tests/jobs.rs` (takeover mid-upload, old writes and finish refused, another Mac refused, a different manifest restarting cleanly, a takeover racing the old connection's writes from another thread, an upload finished just before) and `end_to_end.rs` (`a_newer_connection_takes_over_a_half_finished_upload`, over sockets).
  - Packages (agent/server-fixes): CI tars each build into `krouton-server-<name>.tar.gz` (binary and installer scripts `0755`) and uploads that file as the artifact, so the zip GitHub wraps it in no longer matters. The smoke test unpacks that tarball, checks `SHA256SUMS`, checks the binary and installer are executable on Linux and macOS, and runs the installer's dry run directly (`deploy/linux/install.sh ./krouton-server`). `krouton-server/README.md`, `docs/server/index.html`, the root README and manual chapter 5 say to unpack with `tar -xzf`.
- **Left:** a published release (GitHub Releases) is still to come; the packages are workflow artifacts.
- **Who decides:** Contributor; Owner for publishing releases.

### 24. App state: session saves and main-thread disk reads
- **Status:** mostly settled (PR #47, found by the 2026-11-28 app-state review; the other main-actor callers on `agent/cards-state`; the burn path's last ones on `agent/abort-mainthread`). Security-scoped bookmarks and the exact sector count are left.
- **Done:**
  - `stagedFiles`, `discVolumeTitle` and `destinationQueue` schedule a debounced session save (`StateStore.scheduleSessionSave()`: 0.6 s after changes stop, at least every 5 s while they go on). The task switch and the Audio CD project go through it too.
  - `CrashRecoveryController.saveCurrentState` no longer makes a bookmark per staged file on the main actor: `FileReferenceCache` (Persistence) keeps one per file and makes new ones on its own actor; saves are chained so they reach `SessionStore` in order. A restore in progress isn't saved over.
  - The session keeps each staged file's `showOnMac`, `showOnPC` and `startsNewDisc` (`stagedFileFlags`, always saved since the format shims went, #7).
  - Folder walks moved off the main actor: `addStagedURLs` (returns its task; batches land in order), `purgeIncompatibleStagedFilesForCurrentTask` (an audio folder is checked with an early-exit search instead of being expanded), the session restore's `inspectFileOrFolder` (now `nonisolated`), and `applyProjectManifest` (bookmarks and the planet photo's preview decode).
  - The queue column and the capacity bar read `StateStore.mountedAudioCD`, scanned when the drives' mounted volumes change, instead of scanning `/Volumes` on every draw.
  - `.krut` save writes the file again from the exporter's completion with `relativePath` filled in, and an empty label title is saved empty.
  - `StagedFileEntry.sectorsLBA` rounds each file of a folder up (`measuredSectors`, filled by `inspectFileOrFolder`, saved in `.krut`) and counts a sector per directory; a folder known only by its total gets an upper bound (`itemCount` is a folder's visible files, not its subfolders).
- **Done on `agent/cards-state`** (same pattern: `nonisolated` helpers in `StateStore+DiskReads.swift` run in a detached task and return `Sendable` values, applied on the main actor; staging waits for `stagingTask`, so batches land in order):
  - `AppKitBridge.application(_:open:)` calls `StateStore.stageOpenedFiles`, which reads the files off the main actor (same rules as before: no format check, a disc image opens Burn Disc Image).
  - Depot: the cached or bundled feed is read and decoded off the main actor, then refreshed; `DepotFeedRead` checks which images are cached in the same detached pass instead of once per item on the main actor; the fetched feed is decoded and saved off it; `stageImageForBurning` and `stageDepotImage` read the image off it; the Internet Archive cache check too.
  - Burn input (`StateStore+BurnInput.swift`): the .gcm → .iso copy, the Finder layout's `.DS_Store` write, `dvdVideoItems`, the MP3 and PAR2 folders' entries and the built HFS/UDF images are read off the main actor (`dvdVideoItems` is now `async`).
  - Burn path: `bluRayVideoRoot()` is `async` (the BDMV check runs in `bluRayVideoRoot(of:)` off the main actor), so `burnRefusal(for:)` is `async`; the DTS track check reads the WAV headers off it; the Blu-ray image's entry (`+PhysicalBurn`), the queue's audio CD scan and the UDF image's move (`+DestinationExecution`) too. What is burned is unchanged.
  - The Shortcuts disc-span intent walks the folders off the main actor.
- **Done on agent/abort-mainthread** (same pattern, helpers in `StateStore+DiskReads.swift`): temporary folders and images are deleted in a detached task (`StateStore.removeTemporaryItem`: `PreparedPhysicalBurn.removeTemporaryFolder`, the `defer`s and error paths in `+BurnInput`, the `defer`s in `+NetworkBurn`); `ensureScratchSpace`'s free-space query (`ensureScratchSpaceOffMain`); the network burn's image size (`fileSizeOffMain`); `addCDExtraDataFiles` reads the files off the main actor and lands them in order after `stagingTask`; the converted file in the file list is read off it too. What is burned is unchanged.
- **Left:**
  - `DriveController.refreshDrives()` (DiscRecording) stays on the main actor. `masterImageForNetworkBurn`'s removals on its error paths still run on it (small; kept out of the network-burn file's diff).
  - ~~The planet photo's 720-pixel thumbnail is still made on the main actor~~ Done in agent/res-app (question 25): `ThumbnailCache` decodes it off the main actor into a `Sendable` pixel buffer and makes the `CGImage` on the main actor, so no `CGImage` crosses actors.
  - The bookmarks are not security-scoped (`FileReference`'s note): a sandboxed build needs `.withSecurityScope` on both sides.
  - The sector count leaves out path tables and the Joliet, HFS+ and UDF directory copies; the image planners are the exact answer.
- **Answer by:** on a Mac, stage a large folder and switch tasks with Instruments' main-thread hang detector on; force-quit right after staging and check the files come back with their switches.

### 25. Resource use: the app, rescue, persistence and the server client
- **Status:** partly settled (agent/res-app, 2026-11-28; the owner's resource pass). Each change says what it saves; none changes what users see except to make it quicker.
- **Done:**
  - **Upload copies (NetworkSpool).** An extent was copied five times on its way out (read into `Data`, into a zeroed array, header+payload, `flatMap`, `Data`); now `pread` fills the payload array and `send(frames:)` appends it once into a pre-sized buffer. That is three fewer copies: about 84 MB less memory traffic per 28 MB window sent. `feedUpload` hands decoded frames to the sender (`receive(frames:)`) instead of encoding them again for a second parse. `pending` is kept reversed (`popLast`), so a 6,000-extent BD-25 no longer does an O(n) `removeFirst` per extent. Wire unchanged; Suite 27 checks the order and resend-first.
  - **Telemetry.** Krouton Server telemetry appended a graph point per packet for the whole burn (and the write back copied it each time); `appendBoundedSample` merges points within 0.3 % and keeps at most 400.
  - **Rescue map.** `RescueMap.mark` rebuilt and sorted the whole block list on every read; it now binary-searches the touched blocks and replaces them in place (O(log n + k) plus a memmove), checked against a byte model.
  - **File previews.** The Finder stage decoded each staged file at full size in `body` on the main actor at every redraw (a 24 MP photo is ~96 MB decoded). `ThumbnailCache` (`NSCache`, 48 MB cost limit) decodes once per file and size with `CGImageSourceCreateThumbnailAtIndex` off the main actor; `FileThumbnailView` cancels with its cell. The Planet tool's copy uses it too.
  - **Planet photo.** The preview (2,400 wide) and export (8,192) asked ImageIO for up to 16,384 pixels and then shrank; they now ask for the size they keep (`planetDecodeMaxPixel`, which reads the header and EXIF orientation). Peak for a 16k × 8k panorama drops from ~512 MB to ~11 MB for the preview.
  - **Memory pressure.** `MemoryPressureRelief` (one `DispatchSource` memory-pressure source, warning and critical, started by `KroutonApp.init`) empties the previews and the prepared sound cues.
  - **Idle cost.** `SoundCuePlayer`'s `AVAudioEngine` ran from the first cue to quit (an audio render thread and the device held open); it stops 2 s after a cue. The crossfade audition's 60 Hz timer made a `Task` per tick and wrote the playhead each time; it now ticks in place with tolerance and writes only visible steps, and its 45 s track edges decode off the main actor. Tolerance on the Krouton Server keep-alive (20 s ± 5), Run All's wait loop and the session-save debounce.
- **Left (outside this area, reported to the lead):**
  - `LabelKit`: `PlanetProjection.render`'s and `renderOpticalPlaygroundCGImage`'s render caches are small rings (3 images, up to 1,440² each) with no way to empty them on memory pressure; `LabelGeometry.applyAdjustments` runs in the canvas's `body` uncached. A `purgeCaches()` for `MemoryPressureRelief` to call would return up to ~25 MB.
  - `DriveKit`: drive polling and per-sample arrays: see question 30.
- **Left (in this area):** the Finder preview cache keys on path and size, so a file changed while staged keeps its old preview until memory pressure or relaunch; an `@Observable` over-tracking audit of the progress views needs Instruments' SwiftUI template on a Mac; `ProjectFile`, the Depot feed and `SessionStore` still read their (small JSON) files whole, which is fine at their size.
- **Answer by:** Instruments (Allocations, SwiftUI, Energy Log) on a Mac: stage a folder of large photos in the Finder stage and scroll; play a notification sound and check the audio thread goes away after it; upload a BD-25 to a server and compare the allocations per extent.
- **Who decides:** Contributor.

### 26. On-device intelligence: what else to hand to Apple's models
- **Status:** partly settled (agent/res-intelligence, the 2026-11-28 resource pass); reading a case photo built on agent/case-photo (owner-approved).
- **Known (macOS 27 / Xcode 27):** the on-device model is the same `SystemLanguageModel`, now in its third version (26.0–26.3, 26.4, 27.0), with `contextSize` and `tokenCount(for:)` since 26.4 and a 4,096-token window per session in TN3193; image attachments in prompts, Vision-backed `OCRTool` and `BarcodeReaderTool`, Dynamic Profiles and the `LanguageModel` protocol (other and server models) are new in 27. A session keeps everything in its transcript, so independent requests belong in new sessions; `prewarm(promptPrefix:)` is for when a request is expected within about a second or more. Vision adds `GenerateObjectnessBasedSaliencyImageRequest` (bounding boxes of salient objects) and tap-to-segment `GenerateIterativeSegmentationRequest` (its model is downloaded first). New in 27: the Music Understanding framework (`MusicUnderstandingSession`: rhythm, key, BS.1770 loudness, pace, song structure, instrument activity). SoundAnalysis's built-in classifier (`SNClassifySoundRequest(classifierIdentifier: .version1)` with `SNAudioFileAnalyzer`) is unchanged.
- **Done:**
  - `IntelligenceSessionSlot` (Shell/Services) holds the model session per feature: made and prewarmed when the label editor opens with a title Auto Label would tidy, a new session per request (no history, no leaks between discs), dropped when the editor closes and on a memory-pressure warning (through `MemoryPressureRelief`, PR #57). Nothing loads when the setting is off, the model is unavailable, or the title doesn't need it.
  - `LabelSuggester`: the prompt is built by tested functions and kept to 24 items, 80 characters each, 1,400 characters in all (about 400 tokens).
  - **Tidy Titles** in the Audio CD editor (`TrackTitleTidier`): titles that are still file names lose track numbers and underscores, a shared "Artist - " and "Album - " fill the empty album fields; on every Mac. With Apple Intelligence on, all-lowercase titles get capitals, 20 per session; an answer whose words differ from the file name's is dropped. One undo step.
  - **Read Track List from Photo…** (agent/case-photo, owner-approved): next to Tidy Titles in the Audio CD editor; a file importer, or drop a picture on the button. `CasePhotoReader` decodes the photo with ImageIO at most 2,400 pixels on its longer side and runs `VNRecognizeTextRequest` (accurate, language correction, automatic language) in a detached task; the picture and the request go when the task ends. `CaseTrackListParser` turns the observations into album, artist and tracks: numbers ("1.", "01", "1)"; a bare "07 " only when most lines are numbered), lengths anywhere on the line, numbers and lengths Vision read as separate pieces (joined to the nearest line on the same row), columns from the boxes (overlapping spans share a column; wide lines across the top are read first), "Artist – Title" (a shared artist becomes the album's), and small print (copyright, catalogue numbers, bar codes, "Made in…"). `CaseTrackListMatcher` pairs them with the project's tracks: the longest in-order run of lengths within ±2 s is pinned, the rest by position between pins. A review sheet lists every track with its proposed title (editable), a tick (off for titles the person typed), and album and artist with ticks (on when empty); **Use Titles** is one undo step. With Apple Intelligence on, `CasePhotoReader.corrected` asks the model (own `IntelligenceSessionSlot`, 25 titles per session, closed after) to fix misreadings; an answer with a different count is dropped, and a title more than max(2, a quarter) of its characters away is kept as read. `MemoryPressureRelief` drops the waiting session. Tests: `CasePhotoTrackListTests` (parser layouts, matching, corrections).

- **Left (not done; value for effort, highest first):**
  - **Case photo, what's left:** nobody has run it on real photos yet: try back covers (one and two columns, centred, with dot leaders), a phone photo at an angle, and a compilation, and tune the thresholds in `CaseTrackListParser` (column overlap, header size 1.3×, noise phrases). It reads English-style layouts; vinyl-style "A1/B1" numbering, multi-disc lists (numbers repeat, so layout order is kept) and titles wrapped onto a second line aren't handled. Not wired to the label (the label takes album and artist from the project after Sync to Label). On macOS 15+ the Swift `RecognizeTextRequest`, or on 27 the model's `OCRTool` with an image attachment, could replace `VNRecognizeTextRequest`; the parser takes plain lines and boxes, so only `CasePhotoReader` would change. Camera import from an iPhone (Continuity Camera) would need AppKit, so it isn't offered.
  - **Loudness for audio CDs** with Music Understanding's BS.1770 loudness (macOS 27): a "match loudness" option instead of hand-written metering. Would change the audio users hear, so opt-in and owner decides.
  - **Objectness saliency for Auto-Label artwork:** `AutoLabelComposer` (LabelKit) uses `VNGenerateAttentionBasedSaliencyImageRequest`; on 27 the objectness request's boxes could frame artwork around the hole. LabelKit is portable core, and the artwork path is still unwired (#9), so it waits for that decision.
  - **Gaps by content** with SoundAnalysis (speech vs music, applause at track ends for live albums → gapless). Little value for the cost: most discs use the 2 s default and people choose gaps on purpose.
  - **`tokenCount(for:)` budgets (26.4+)** instead of the character budget, once someone can check the overloads on the SDK.
  - Greedy sampling (repeatable suggestions): the macOS 27 SDK deprecates `GenerationOptions(sampling:)` for `init(samplingMode:…)`; use the new one once its availability is checked.
  - ~~Settings has one switch for both Auto-Label and Tidy Titles; split it if people want one without the other.~~ **Decided 2026-11-28 (owner):** keep one switch. Settings › Labels & Printers' Apple Intelligence switch covers both Auto-Label and Tidy Titles' capitalization; no change.
- **Answer by:** on an Apple silicon Mac with Apple Intelligence, open the label editor with a KROUTON_DISC title and run Auto Label with the Foundation Models instrument recording (time to first token with and without the prewarm); add untagged "01 - artist - song_name.flac" files to an Audio CD and press Tidy Titles; check Activity Monitor's memory once the editor closes.

### 27. Krouton Server resource use
- **Status:** mostly settled (agent/res-server, 2026-11-28 resource pass). Wire, bundle and UDF output unchanged (vectors pass).
- **Done:**
  - **Receive path memory.** `krsp::frame::FrameDecoder` copies each read straight into the payload buffer of its frame and hands that buffer out (one copy instead of two, no `drain`). A 4 MiB extent peaked at 12 MiB per connection (an 8 MiB staging buffer that stayed allocated, plus the copy); now 4 MiB, exactly the payload. A header announcing 8 MiB that stalls costs 64 KiB. One spent extent buffer is recycled for the next, so a steady upload allocates none (musl, the Linux release builds, maps and unmaps every large buffer otherwise).
  - **Backpressure.** The reader thread's channel is bounded (16 reads, 1 MiB): when the spool disk is slower than the network, the reader stops and TCP slows the Mac. Read buffers are pooled; the TLS plaintext buffer is reused. After 2 s of quiet a connection frees its spare buffers. Each connection's job-event queue is bounded (1024).
  - **Wake-ups.** `drive_connection` sleeps until bytes or a job event (`JobManager::subscribe` takes a `Notify`) arrive, instead of polling every 50 ms. Linux, measured by the new end-to-end test: 1 wake-up in an idle second, against about 20. Only a pairing waiting for the operator still ticks.
  - **Disk.** Upload progress rewrote `job.json` (two fsyncs and a rename) every 500 ms; now at most once a minute, since the file holds no progress. The per-extent fsyncs (image, then journal) stay: they are what lets the journal never claim an extent that isn't on disk.
  - **CPU.** The binary installs ring's SHA-256 for `krsp::sha256::Sha256::digest` (every extent's leaf digest, the Merkle root, journal checksums): 261 → 1799 MB/s on x86-64 with SHA-NI; ring also uses the ARMv8 SHA2 instructions (Pi 5) and NEON assembly (Pi 4).
  - **Mastering.** The UDF writer copies file contents with `copy_file_range` on Linux (via `io::copy`; reflinks on Btrfs/XFS). Bundle extraction lost a 1 MiB `BufWriter` per file and its `BufReader` went from 1 MiB to 64 KiB.
  - **Build.** rustls' `logging` feature is off (no logger was installed; the `log` crate leaves the tree; binary size unchanged). The release profile was already right (opt-level 3, fat LTO, 1 codegen unit, panic=abort, stripped).
- **Checked, left as is:** the backends don't poll drives (probes run on request, cached 10 s); `run_tool` checks cancel every 200 ms only while a burn runs; the janitor wakes hourly; worker threads wait on a condvar.
- **Left:**
  - **Preallocating `image.part`** (`fallocate` on Linux, `F_PREALLOCATE` on macOS). `set_len` makes a sparse file; extents arrive nearly in order (4 in flight), so ext4 and APFS allocate them contiguously anyway, and Windows' `SetEndOfFile` already reserves clusters. Doing it needs `unsafe` (forbidden in the workspace) or a new dependency such as `rustix` in the binary, behind a hook in `server-core`.
  - **Decided 2026-11-28 (owner):** measure fragmentation on a Pi before adding a dependency. No code change until the numbers say it matters. Steps:
    1. A Pi 4 or 5 with the spool on its SD card (ext4, the usual install), Krouton Server from `main`. Note the card, `df -h` of the spool and `findmnt -no FSTYPE,OPTIONS` for it.
    2. Set `backend = simulate` and `simulate_seconds = 3600` in `server.conf`, so nothing is burned and the staged image stays in `<spool_dir>/<job>/` (`image.part` while it uploads, `image.iso` once sealed) for an hour. From a paired Mac, send a 4 GB image and a 23 GB (BD-25) image to a Network Server Burner card.
    3. `filefrag <spool_dir>/<job>/image.iso` (and `filefrag -v … | tail -3`): record the number of extents. Baseline on the same card: `fallocate -l <same size> /<spool>/prealloc.bin; filefrag prealloc.bin`, then delete it.
    4. Read speed of the staged image, which is what a burn needs: `sync; echo 3 | sudo tee /proc/sys/vm/drop_caches; dd if=<…>/image.iso of=/dev/null bs=4M iflag=direct status=progress`, and the same for a preallocated file of the same size filled with `dd if=/dev/zero of=prealloc.bin bs=4M conv=notrunc,fsync`.
    5. Repeat 2–4 with the card about 90% full (fill it with a large file first) and with two uploads at once, where an unpreallocated file fragments most.
    6. Record the numbers here. Add preallocation only if the uploaded image has many times the extents of the `fallocate` baseline **and** its read speed drops toward what the fastest burn needs (BD-R 12× ≈ 54 MB/s; DVD 16× ≈ 22 MB/s); otherwise mark this settled with no dependency.
  - **A server-wide cap on in-flight bytes.** Each connection is bounded (about 1 MiB of reads, one payload up to 8 MiB, one spare), but 16 connections could hold ~270 MiB in the worst case. Only paired Macs can send extents, so it is left for now.
  - The reader thread still allocates when the pool is empty (first reads of a connection); `verify_readback` uses two 1 MiB buffers.
- **Answer by:** on a Pi 4 or 5, upload a 4 GB image and compare peak RSS (`/proc/<pid>/status` VmHWM) and CPU time with the previous build.


### 28. Resource pass: video encode and label rendering
- **Status:** implemented on `agent/res-video-gpu` (2026-11-28; PR #58); the encoder rule was decided by the owner on 2026-11-28 and done on `agent/decisions-small`. Needs a player check.
- **Decided 2026-11-28 (owner):** VideoToolbox's hardware H.264 only for the 720p formats (720p50 and 720p59.94). 1080p, at every frame rate, stays on x264 with its Blu-ray-compliant four slices and `nal-hrd=vbr` until a hardware-encoded 1080p disc is confirmed in a real Blu-ray player; 1080i stays on x264 as before. Done: `AVCHDAuthoring.encodePlan` asks `mediaEngineEncodes(format)` (720 lines, progressive); `AVCHDEncodeTests` checks the arguments on 720p59.94, that 1080p23.976 and 24 pick x264 (four slices, HRD) with a hardware encoder and room on the disc, encodes the media engine's stream from a 720p59.94 clip on CI's `avchd-real-encode` runner (it was a 1080p24 clip) and authors a 720p clip end to end. Manual chapter 7 says which formats are converted in hardware.
- **Done:**
  - AVCHD: `AVCHDAuthoring.encodePlan` picks `h264_videotoolbox` (`-allow_sw 0`, High profile, `-level:v 41`, `-g` one second, `-maxrate` 18 Mbit/s, AUDs from `-bsf:v h264_metadata=aud=insert`) when VideoToolbox can open a hardware H.264 session (`VideoKit/VideoHardware.swift`), the format is progressive (1080p23.976/24, 720p50/59.94) and the clips fit at the 18 Mbit/s ceiling. The 1-second rate limit then bounds the size by what was planned. Everything else, and any hardware failure, runs the x264 arguments unchanged (a test compares them byte for byte). `-hwaccel videotoolbox` decodes sources when the Mac has a hardware decoder. ffmpeg and ffprobe run at user-initiated QoS; the DVD shrink's MPEG-2 encode (no hardware encoder exists) says `-threads 0`, which is ffmpeg's default.
  - Streaming: M2TS analysis and VOB reads already streamed in 1 MiB pieces; each read now drains an autorelease pool, so a background thread can't keep every chunk until the file ends. Title extraction reads with `F_NOCACHE`.
  - Label: the background is its own `Equatable` view (`DiscLabelBackgroundLayer`), keyed by `LabelBackgroundRequest`, so dragging text or a shape no longer re-evaluates it, and the planet's Core Image adjustments, which ran on every canvas redraw, are cached (`PlanetProjection.render(..., adjustments:)`). On screen a slider drag shows the last image while `LabelBackgroundRenderer` (an actor) renders the next one off the main actor, skipping requests whose task was cancelled; the first draw, a style change and the print render are synchronous, as before. Text and shapes are composited with `drawingGroup()` on screen only; the print render draws them as before.
  - Caches (`LabelRenderCache`): least recently used, with byte budgets (36 MB kaleidoscope, 24 MB planet, 16 MB adjusted planet). A render larger than the budget (a 1,200 dpi print: 128 MB) isn't kept; before, the last three such planet renders stayed in memory. All empty when `MemoryPressureRelief` (#25) gets a memory-pressure notice, through `LabelGeometry.purgeRenderCaches()`, and when the label workspace closes.
- **Left:**
  - CI's `avchd-real-encode` runner has a hardware H.264 encoder, so `AVCHDEncodeTests` runs the media-engine path there on a 720p59.94 clip: it checks profile 100, level 41, AUDs and key frames. Nobody has played a hardware-encoded disc yet: burn a short 720p disc and play it in a Blu-ray player.
  - To allow 1080p in hardware later: author a short 1080p24 disc with `h264_videotoolbox` (today's arguments, `-allow_sw 0`), burn it and play it in at least one hardware Blu-ray player (a strict one if possible: Sony or Panasonic), with chapter skips. If it plays, the owner can widen `mediaEngineEncodes` to 1080p; the media engine still writes one slice per picture and no HRD parameters.
  - 1080i (25 and 29.97 fps sources, phone video included) stays on x264: VideoToolbox can't flag frames "fake interlaced".
  - The Panorama Planet projection is CPU (`concurrentPerform`). A Metal kernel would need a compiled `.metallib` in the package and wouldn't match today's pixels exactly.
  - Outside this area: the store keeps the decoded preview `PlanetSource` (2,400 pixels wide, about 11 MB) while other workspaces are showing; it could be decoded again from `labelPlanetPhotoURL` when the label workspace opens.
- **Who decides:** Owner (settled: 720p only until a 1080p player check); Contributor for the rest.

### 29. Audio resources: streaming decode and Accelerate
- **Status:** implemented on `agent/res-audio` (resource pass, 2026-11-28); a listening check is left.
- **Decided 2026-11-28 (owner):** Core Audio's mastering-quality resampling (ExtAudioFile's converter at mastering complexity and max quality) stays the default for burns. No code change.
- **Done:**
  - `AudioDiscRenderer` streams each track through `RedBookSampleStream` (ExtAudioFile, one reused buffer) only while the render's one-second window touches it, instead of decoding whole tracks into `Data` and then `[Int16]` (up to three tracks, two copies each: roughly 100 MB per 5-minute track). Peak memory is now a few hundred kilobytes per sounding track. Mixing, gain, clipping and the 16-bit rounding are vDSP (`MixBuffers`, `AudioDiscMixing.swift`). A CD-format WAV is still read as its own 16-bit samples with no converter, so it comes out bit for bit.
  - Sample-rate conversion is Core Audio's (ExtAudioFile's converter, mastering complexity and max quality for the burn). The AVAssetReader decoder and `masterRedBookAudioTracksToDisk` (whole disc in memory, unquoted cue text, only krouton-verify used it) are gone; Suite 37 already checks the real render and BIN/CUE path.
  - The Splice audition now converts its windows to 44.1 kHz (`StereoPCM.window`); before, a 48 kHz file played about 8% slow and flat. (The off-main decode and timer tolerance came with PR #57.)
  - `AccurateRipVerifier` streams each ripped track through a ring of the last 2 × range + skip samples (`SlidingCRCAccumulator`) instead of holding the track, the next track and a padded copy (about 150 MB for 5-minute tracks).
  - vDSP: `PeakPyramid` (`vDSP_minv`/`maxv`, `vDSP_vmin`/`vmax`), analysis frame peaks (`vDSP_maxmgv`), `LoudnessMeter` (`vDSP.Biquad` K-weighting in chunks, `vDSP_vmaD`, `vDSP_meanvD`), `predictedOverlapPeak`. `AcceleratedDSPTests` compares each with the scalar code it replaced (kept in `ScalarDSPReference.swift`) on sine, noise, silence and full-scale signals.
  - Checked: the audition's render callback doesn't allocate (the mailbox only tries its lock; the cursor lock is never contended).
- **Left:**
  - Listen to a burn or BIN/CUE rendered from 48 kHz and MP3 sources against one from before; samples differ by the converter, not by more than rounding elsewhere.
  - `SpliceOverlapMath.peakUpperBound` works per CD frame (at most 2,250 values) and its cost is the curve evaluation, so it was left scalar.
  - Crossfade gains are evaluated per sample (`CrossfadeRenderParams.gains`), only inside overlaps; vForce could do the curves if a profile shows it matters.

### 30. Resource pass: drive watching, staging and image I/O
- **Status:** partly settled (agent/res-drive-io, 2026-11-28). Needs a check with a real drive.
- **Done:**
  - Drives: `DriveController` no longer asks DiscRecording every 2 seconds. `DriveHardwareWatcher` (DriveKit) listens to IOKit (drivers of class `IOSCSIPeripheralDeviceType05` matched and terminated, and each driver's general-interest messages, which include media state changes) and to DiskArbitration (disk appeared, disappeared, description changed), all on the main queue and coalesced to one refresh per burst. A one-shot fallback poll stays (`DrivePollSchedule`): 1 s while a tray settles or for 6 s after an event, 5 s with drives idle, 30 s with no drive, each with a fifth of its interval as timer tolerance. Idle wakeups drop from 30 a minute to 12 with a drive and 2 without one.
  - Mounted volumes: each refresh used to list every mounted volume, open a DiskArbitration session and read the disc's top folder. `cachedMountedVolumes` keeps a drive's scan until the disc or a DiskArbitration event changes it.
  - Timers: the burn and erase monitors (0.4 s) and the Auto-Load countdown (1 s) have 0.1 s tolerance; the bandwidth arbiter's 500 ms recheck has 100 ms; `DiscImageBurner.pause` no longer wakes the main queue.
  - Processes: `ImageToolProcess.runCapturing` drains stdout and stderr on their own threads while the tool runs. `hdiutil convert`, `attach` and `verify` read their pipes after `waitUntilExit`, which stalls a tool that prints more than 64 KB; they and the `tar` extraction use it now. Every tool (hdiutil, tar, par2) runs with `qualityOfService = .userInitiated`, set on the process.
  - File I/O (`StreamingFileIO`, ImageKit): one reused, page-aligned 4 MiB buffer instead of a new `Data` per 256 KiB–1 MiB chunk; `F_NOCACHE` on one-pass reads and writes (image hashing, staging copies, the readback verifier's image, the UDF and HFS writers' file data); `F_PREALLOCATE` for outputs of known size (UDF and HFS images, staged copies, sector conversions). Hashing goes through it (`HybridImageBuilder.sha256`, `BurnSetStager`). The .bin ⇄ .iso conversions (`DriveController.convertSectorImage`, `DiscImageInspector.extractRawBinToISO`) work in the buffers directly instead of several allocations per 2,352-byte sector, and a ".bin" that is already 2,048-byte sectors is cloned (`copyfile` with `COPYFILE_CLONE`) instead of copied.
  - Telemetry: `DriveController.speedSamples` gained a point every 0.4 s for the whole burn and was never read; it is gone. The per-drive graph (`appendMonotonicSample`) already merges points within 0.3 %, so it stays under ~340 points a pass.
  - Checked, no change: `BurnFolderStager`'s `FileManager.copyItem` already clones on APFS; `BurnSetStager` clones with `fclonefileat` and hashes the clone once. No code hashes the same bytes twice: the readback verifier hashes the image while comparing it, in the same pass, to prove it hasn't changed since it was frozen.
- **Left:**
  - Check on a drive: plug a drive in and out, insert and eject a data disc and a blank, with Console filtered on Krouton; each should show in the drive panel within about a second. If the driver's media messages arrive for a blank disc, `DrivePollSchedule.idleInterval` can go from 5 s to 30 s.
  - DiscRecording's own `DRNotificationCenter` (device appeared, status changed) would replace the fallback poll entirely. It wasn't used because its Swift names couldn't be checked without a compiler; worth trying on a Mac.
  - ~~Sleep: `PowerAndBurnAssertion` also prevents display sleep for the whole burn, which keeps the screen on for an hour-long Blu-ray. Owner: is the display meant to stay on?~~ **Decided 2026-11-28 (owner):** keep the Mac awake, let the display sleep. Done on `agent/decisions-small`: `PowerAndBurnAssertion` is one `ProcessInfo` activity (`.userInitiated`, `.idleSystemSleepDisabled`, `.suddenTerminationDisabled`, no `.idleDisplaySleepDisabled`) and no longer creates IOKit assertions. It is released when the queue and any multi-disc set go idle (the power guard's observation in `AppKitBridge`, so on success, failure and Abort), at quit and in `deinit`. `BurnSetController`'s activity already left the display alone; BurnKit and DriveKit hold no power assertions. `KroutonAppTests/PowerGuardTests` check the options and that acquire and release balance; manual chapter 4 says what sleeps during a burn. Left: on a Mac, start a long simulated burn with a short display-sleep time and check `pmset -g assertions` shows `PreventUserIdleSystemSleep` for Krouton and no display assertion, and that the display sleeps while the burn goes on.
  - Pausing while idle: the app could stop the fallback poll while it is in the background with no drive busy (IOKit and DiskArbitration cost nothing idle). That needs a call from KroutonApp's scene phase, outside DriveKit. App Nap already slows the timer when Krouton is hidden.
  - Reading and hashing overlap: copy-and-hash still reads, hashes and writes in turn. Double buffering with `DispatchIO` could overlap them; measure on a staged Blu-ray set before adding it.
- **Who decides:** Contributor for the drive check; Owner for idle pausing (display sleep settled 2026-11-28).

### 31. Burner cards burn the whole deck for every disc of a span
- **Status:** implemented on agent/per-disc-burns. The owner chose (2026-11-28) to build each card's disc from the split plan, since Audio CDs matter most and the multi-disc set path only burns images. Krouton Server cards refuse a split deck (agent/server-fixes, 2026-11-29).
- **Done:** `StateStore.plannedBurnDisc(for:)` turns the card's claimed ticket into that disc's files (from `dataDiscPlan`) or, for an Audio CD, its own project (`AudioProject.project(forDisc:)`: the disc's tracks kept whole, its title, performer, UPC and CD-Text choice). The image, the render, the volume label and the Auto-Load cache key all come from that disc. A split CD-Extra is refused (its data session belongs on one disc), as is a split deck with no ticket, a plan still being measured, or one that changed after the pool was dealt. Tests: `AudioKitTests/AudioDiscProjectTests`.
- **Done (agent/server-fixes):** a Krouton Server card refuses a deck whose split plan needs more than one disc, before it builds or uploads anything: `StateStore.networkSplitDeckRefusal()` (in `StateStore+NetworkBurn.swift`) counts `activeSpannedDiscLabels()`, the plan `plannedBurnDisc(for:)` checks, and the report says "This set needs N discs. Krouton Server cards burn one disc each; burn the set from this Mac's burners, or make it fit one disc. Nothing was sent." Single-disc decks and copies of one disc are unchanged. Manual chapter 5 says so.
- **Left:** burn a two-disc Audio CD project and a two-disc data deck on two burners; check each disc's tracks, CD-Text and volume label. Putting Krouton Server cards in the waiting pool, so each builds and sends its own disc of a set, is a later step (it needs the pool to deal tickets to server cards and `runNetworkBurn` to build from `plannedBurnDisc`).
- **Needs:** a Mac with Xcode 27.2; a burner to check the result.
- **Known:**
  - When the deck spans several discs and the queue has burner cards, the pool deals one ticket per disc ("Disc 2 of 3", with that disc's volume label) and the card shows it.
  - `StateStore.runPhysicalBurn` never reads the ticket: it burns every staged file under `discVolumeTitle`. So each "disc" of the span is the whole deck with the base title, and a deck too big for one disc fails the size check on every card. Copies of one disc are unaffected.
  - Multi-disc sets (`BurnSetController`, the burn-set sheet) do split the deck, through `BurnSetStager` and frozen images.
  - Since agent/burn-pool-ledger the ticket is claimed before the image is built, so the claimed ticket is the one to build from.
- **Answer by:** either build each card's disc from the data-disc plan for `ticket.spannedDiscNumber` (the files `dataDiscPlan` puts on that disc, and `ticket.volumeLabel`), or hand a spanned deck with burner cards to the multi-disc set path and show only copies in the pool.
- **Who decides:** settled by the owner (per-disc builds).

### 32. Main window columns: the workspace's narrow layout
- **Status:** open, found on agent/layout (2026-11-29).
- **Known:** `MainWindowColumns` (OpticalCore) now keeps the workspace at 600 pt or more: side columns shrink to their minimums, then one steps aside. `WindowLayout.workspaceBreakpoint` still turns the workspace narrow only below 510 pt, so the narrow labels behind `isCenterWorkspaceNarrow` no longer show in the main window. Views whose regular layout didn't fit 600 pt now measure their own width instead (the Audio CD track table's artist and ISRC columns, the Depot below 640 pt, the Disc Label inspector below 760 pt) or wrap (`FlowRow`, `ViewThatFits`).
- **Answer by:** either raise the workspace breakpoint above 600 pt (Suite 39 pins today's values against the old flags, so it changes too) and review every narrow label, or drop the workspace's narrow size and its short labels.
- **Needs:** the owner's look at a 1000 pt and a 1440 pt window.
- **Who decides:** Owner.

### 33. Disc Image File cards: one image per disc of a set
- **Status:** implemented on agent/multidisc-images (2026-12-01). Needs a check on a Mac.
- **Done:** `StateStore.saveDiscImageSet` (`StateStore+DiscImageSet.swift`) writes one image per disc of `activeSpannedDiscLabels()`, named by `DiscImageSet.jobs` (`<stem>_Disc_N.<ext>`; one disc keeps the card's name), each disc built through `plannedDisc(number:of:volumeLabel:changed:)`, which `plannedBurnDisc(for:)` now shares. `syncSpannedDestinations` no longer spawns one image card per disc; it removes those older cards and clears pool tickets from non-burner cards, and the rack resyncs when the queue's kinds change (why "Disc 2" never appeared: a burner card turned into an image card kept its Disc 1 ticket, and nothing resynced). Image reports carry `BurnSessionReport.savedImageFiles` and `MasteringReportSheet` lists the files instead of drive rows. Tests: `KroutonAppTests/DiscImageSetTests`.
- **Left (check on a Mac):** save a 2-CD Audio CD project as images and burn each `_Disc_N.cue` with Burn Disc Image; check tracks, CD-Text and volume label per disc. Save a two-disc data deck as .iso, and press Abort during disc 2: disc 1's image stays, disc 2's is deleted, and the report lists disc 1. Check what name hdiutil gives a `.iso` from `makehybrid` (the report looks for `.iso`, `.iso.cdr` and `.iso.dmg`).
- **Known:** Blu-ray video and CD-Extra sets are refused (one BDMV folder, one data session). A DVD-Video set works when each disc's items hold their own VIDEO_TS, as with burner cards. A `.krut` saved by an older build with per-disc image cards reopens them as separate cards (the file never stored the disc number), and each would now save the whole set; remove the extra cards. Per-disc paths are shown, not editable, in Expert Mode.
- **Who decides:** Contributor.

