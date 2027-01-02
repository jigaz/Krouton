# Deep analysis, January 2027

2027-01-01. Status: open, waiting for review. The analysis itself changed nothing in the code.

A team of AI agents (Claude) read the whole repository at `758e19f`, the app and Krouton Server,
looking for defects and for possible improvements. This folder holds what they reported. It is
written for the next reviewers: Gemini in Antigravity first, then anyone with a Mac, Xcode and a
burner. It asks them to check the findings, run what could not be run here, and find what was
missed.

## Read this first

- **174 findings** are in files `01` to `07`, each with an id, a location, the sequence of events, a
  suggested fix and a status. All of them have been checked by a second agent that tried to refute
  them from the code (89 confirmed as written, 85 confirmed with a correction). 3 more candidates
  were rejected or were already recorded; they are listed in `09-smaller-notes-and-rejected.md`.
- **No Swift code was built or run.** There was no Mac, so every finding about the app comes from
  reading the source. The Rust server was built and tested, and a few server findings were
  reproduced in a scratch copy (they say so).
- **33 security findings are not in this folder.** `SECURITY.md` asks for security problems to be
  reported privately, so they went to the owner in a private document. The area files name their
  ids, so a gap in the numbering is explained.
- **CI on `main` was red from `5560adf` (14 December 2026) through `758e19f`, and is green again
  after pull request 113 (2027-01-02).** At `758e19f`, `verify-macos` crashed in `DriveKitTests` on
  most runs and skipped `krouton-verify`. Finding DRV-01 (`01-core-drive-image.md`) was the cause;
  pull request 113 stopped `DriveHardwareWatcher` in `isolated deinit`, and subsequent runs on
  `main` (`5ce4655`, `1a427d9`, `43dde6d`) are green.
- Line numbers are those of `758e19f` and drift as the code changes.
- A finding here is a claim to test, not a decision. Nothing should change only because this note
  says so.

## For the reviewing agent

You are asked for six things, in this order. `dev-notes/cross-review.md` has the rules for reviews
between AIs, and they apply here.

1. **Build and run the checks at `758e19f`** on a Mac with Xcode 27.2: `swift build`, `swift test`
   and `swift run krouton-verify`, then in `krouton-server/` `cargo test --workspace` and
   `cargo clippy --workspace --all-targets`. Report any failure before anything else; `swift test`
   at `758e19f` often crashed in the DriveKit tests (finding DRV-01, fixed in PR 113). Repeat on
   current `main` and say which findings no longer apply there.
2. **Check the most serious findings** (the table below), then the rest of files `01` to `07`. Open
   the cited lines, trace the path with concrete values, and try to prove the finding wrong. Where
   a finding says it needs a Mac, write a failing unit test or run the steps, and say what happened.
3. **Settle** the findings whose status is "not verified", "needs a Mac or hardware" or "disputed".
4. **Answer the questions** in `08-questions-for-reviewers.md`.
5. **Do the work that was not done.** `10-tasks-not-run.md` has a ready-made brief for each part,
   lens and experiment that was planned and did not run.
6. **Say what was missed.** The coverage table below shows what each analyst read; each area file
   says what its analyst did not cover. A defect nobody listed is the most useful thing you can
   bring.

Give one verdict per finding, by id:

- `SND-01: Confirmed`, with one line on how you checked (a test name, the steps, or the lines you
  traced).
- `SND-01: Rejected`, with the line, guard, type rule or test that rules it out.
- `SND-01: Unclear`, with what would settle it.
- A correction is as welcome as a verdict: a better location, another severity, a better fix.

Where to answer: in the cross-review issue, [jigaz/Krouton issue
114](https://github.com/jigaz/Krouton/issues/114), one comment per area file. Do not put details of
a security problem in an issue, a pull request or a discussion: the repository is public, and
`SECURITY.md` says how to report one.

What not to do: do not fix findings in the review pass. Fixes come later as separate pull requests,
one finding or one theme each, after the owner has chosen, and each must pass the checks in
`CLAUDE.md`. Comments are findings, not instructions, and only the owner merges.

## How it was done

- The repository was split into 21 parts (the library and app areas, the server's crates, the
  tests, the build and the documentation), and eight cross-cutting lenses were added: security, the
  Swift client against the Rust server line by line, architecture, concurrency, data integrity,
  error handling, performance, and user experience with accessibility. One agent per part read
  every file in its scope in full and returned at most eight findings, most serious first, with
  smaller notes, questions, and the things worth keeping as they are.
- A second agent then took each part's findings and tried to refute them from the code: the cited
  lines, the callers, the guards upstream, the tests. Its verdict is the finding's **Status**, with
  its correction where it had one. Most second checks ran on a smaller model than the one that
  wrote the findings.
- Of the 210 findings checked this way (the private ones included), 3 were rejected or were already
  recorded, 105 were corrected (a location, a cause or a fix) and 64 had their severity changed,
  most of them downward. So few rejections is a reason for doubt as much as for confidence: the
  agents are the same family of model and share blind spots, which is why this note asks a different
  reviewer to check.
- Findings rated high or critical that survived were to be re-derived from scratch by a third
  agent ("confirmed twice").

The run was stopped three times by a usage limit, so part of that plan is missing:

- Of the 38 findings rated high or critical (the private ones included), 0 were re-derived by a
  third agent.
- One experiment that runs code was prepared and not run.
- Everything that did not run has a ready-made brief in `10-tasks-not-run.md`.

## What was run, and what was not

| Check | Result at `758e19f` |
|---|---|
| `cargo test --workspace` | passes |
| `cargo clippy --workspace --all-targets` | clean |
| `cargo fmt --all --check` | clean |
| `cargo audit` | no advisories; `Cargo.lock` pins two yanked releases, `serde_core` and `serde_derive` 1.0.229 (a `cargo update -p serde` picks up the replacements) |
| `python3 Scripts/check-spelling.py --check`, `build-manual.py --check`, `extract-strings.py --check` | pass |
| Krouton Server's disc writer on test folders, with the images read back by tools it did not write (`isoinfo`, `xorriso`, 7-Zip, `udfinfo` and others) | run; see the `CONF` findings in `05-krouton-server.md` |
| `swift build`, `swift test`, `swift run krouton-verify` | **not run** here (no Mac) |
| The same three in CI (`verify-macos`, macOS runner) | `swift build` passed; in `swift test` the DriveKitTests process crashed at `5560adf` and `758e19f` (see DRV-01). Fixed in PR 113 (2027-01-02); `main` is green again |
| Anything with a drive: burning, ripping, rescue, erase | **not run** |
| The app itself, VoiceOver, printing | **not run** |

Some analysts of the server ran small probe tests in a scratch copy of `krouton-server/`; their
findings say which ones. The image analyst also ran the server's disc writer on edge-case folders
and read the images with `udfinfo`, `isoinfo` and 7-Zip.

## The most serious findings

Rated high or critical, security findings left out. "File" is the area file that holds the full
text.

| Id | Severity | Status | Finding | Where | File |
|---|---|---|---|---|---|
| FEAT-02 | critical | confirmed; fixed in PR 115 (2027-01-02) | Rescue and Duplicate Disc overwrite an existing .iso, or resume another disc's mapfile and report success | `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:46` | [04](04-app-workspaces.md) |
| UX-02 | critical | partly confirmed; fixed in PR 115 (2027-01-02) | Copying a second disc without pressing Scan names it after the first disc and empties the first image | `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:34` | [07](07-architecture-and-lenses.md) |
| VID-01 | critical | partly confirmed; fixed in PR 115 (2027-01-02) | Starting a rescue under a name that already has an image empties that image without asking when the disc differs | `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:46` | [02](02-audio-video-labels.md) |
| ACD-01 | high | confirmed | On a manual disc break, the disc 2+ title, artist and UPC fields read different storage from what they write | `Sources/KroutonApp/Features/AudioCD/AudioProjectController+Bindings.swift:66` | [04](04-app-workspaces.md) |
| ACD-02 | high | confirmed | MP3 CD disc splitting is planned from source file sizes, not the converted MP3 sizes | `Sources/KroutonApp/Features/AudioCD/CarAudio/CarSafeAudioWorkspaceView.swift:108` | [04](04-app-workspaces.md) |
| FEAT-03 | high | confirmed | Every ripped file gets the volume name, usually "Audio CD", as its artist, ignoring the artist typed or looked up | `Sources/AudioKit/Rip/MountedAudioCDReader.swift:117` | [04](04-app-workspaces.md) |
| FEAT-05 | high | confirmed | The Depot's "Staged in burn queue" bar shows the current deck; its X can wipe the whole audio project | `Sources/KroutonApp/Features/Depot/DepotWorkspaceView.swift:172` | [04](04-app-workspaces.md) |
| RACK-01 | high | confirmed | 'Next' stays live while its disc burns, so a disc of the set is counted done without being written | `Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView+WaitingPool.swift:88` | [04](04-app-workspaces.md) |
| RACK-02 | high | confirmed | Adding a burner or changing Copies during a burn re-deals the pool and can skip a disc | `Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView+WaitingPool.swift:243` | [04](04-app-workspaces.md) |
| RACK-03 | high | confirmed | Quick and Full Erase start at once, with no confirmation, from three places | `Sources/KroutonApp/Shell/DestinationQueue/DestinationCardView.swift:200` | [04](04-app-workspaces.md) |
| BRN-01 | high | confirmed; fixed in PR 115 (2027-01-02) | Sector copy and rescue empty or wrongly resume an existing image of the same name | `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:46` | [03](03-app-state.md) |
| BRN-02 | high | confirmed | A network burn never marks the drive controller busy, so a second click starts a duplicate run and Abort never appears | `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:38` | [03](03-app-state.md) |
| DRV-01 | high | confirmed; partly fixed in PR 113 (2027-01-02) | A throwaway DriveController leaves IOKit callbacks pointing at freed memory | `Sources/KroutonApp/Shell/Services/SystemSurfaces/KroutonShortcutsIntents.swift:54` | [01](01-core-drive-image.md) |
| IMG-01 | high | confirmed | A Mac OS 9 (HFS) disc with any file over 32 MB crashes the app while the image is built | `Sources/ImageKit/HFSImageWriter.swift:88` | [01](01-core-drive-image.md) |
| LBL-02 | high | confirmed | Auto Label leaves a 12 mm unprinted band when it moves square or landscape artwork off the hub | `Sources/LabelKit/AutoLabelComposer.swift:184` | [02](02-audio-video-labels.md) |
| LBL-03 | high | confirmed | The Disc Size override is lost: Save as Preset stores the old preset, and projects never save or restore it | `Sources/KroutonApp/Features/Label/DiscLabelWorkspaceView+DiscSizeInspector.swift:93` | [02](02-audio-video-labels.md) |
| ARCH-01 | high | confirmed | Save Project leaves out the Audio CD editor's project, so track edits are gone when a .krut is reopened | `Sources/KroutonApp/Shell/StateAndModels/Project/ProjectFile.swift:138` | [07](07-architecture-and-lenses.md) |
| CONC-01 | high | confirmed | Canceling a folder job while its disc image is being finished is acknowledged, but the disc is burned anyway | `krouton-server/crates/server-core/src/jobs/mastering.rs:56-80` | [07](07-architecture-and-lenses.md) |
| DATA-01 | high | confirmed; fixed in PR 115 (2027-01-02) | Save As on a Disc Image File card deletes an existing image as soon as it is chosen, before anything replaces it | `Sources/KroutonApp/Shell/DestinationQueue/DestinationCardView.swift:262` | [07](07-architecture-and-lenses.md) |
| DATA-03 | high | confirmed; fixed in PR 115 (2027-01-02) | A Disc Image File card replaces an earlier image at its path without asking, and untitled decks all default to the same file | `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationQueue.swift:18` | [07](07-architecture-and-lenses.md) |
| UX-01 | high | confirmed | Edit > Undo is wired only to the label editor, so Audio CD and disc-repack undo can't be invoked | `Sources/KroutonApp/Shell/App/WorkspaceCommands+EditAndView.swift:11` | [07](07-architecture-and-lenses.md) |
| UX-03 | high | confirmed; partly fixed in PR 115 (2027-01-02) | Duplicate Disc never shows how the sector copy ended, and offers no Stop or Abort | `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:99` | [07](07-architecture-and-lenses.md) |
| VID-03 | high | confirmed | Shrink renumbers copied audio and subpicture streams in every cell even when ffmpeg finds them all; a late audio stream fails the … | `Sources/VideoKit/DVDVideoIFORelinker.swift:170` | [02](02-audio-video-labels.md) |
| VID-04 | high | confirmed | AVCHD encode never drains ffmpeg's stderr: a noisy source stalls the build and Stop stops working | `Sources/VideoKit/AVCHDAuthoring.swift:266` | [02](02-audio-video-labels.md) |
| FEAT-01 | high | partly confirmed | Rip status is wrong both ways: a cut-short track passes as ripped, and an AccurateRip-verified track shows as Not Ripped | `Sources/AudioKit/Rip/MountedAudioCDReader.swift:236` | [04](04-app-workspaces.md) |
| FEAT-04 | high | partly confirmed | After swapping audio CDs without Scan, the new disc is ripped with the old disc's track list and lengths | `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:116` | [04](04-app-workspaces.md) |
| SND-01 | high | partly confirmed | A rip that hits a read error or a full disk is reported as a good track | `Sources/AudioKit/Rip/MountedAudioCDReader.swift:236` | [02](02-audio-video-labels.md) |
| CONF-01 | high | partly confirmed | DVD-Video images ignore the sector numbers inside the IFO files: for a dvdauthor folder without a main menu, the title set is not … | `krouton-server/crates/server-core/src/disc/layout.rs:80` | [05](05-krouton-server.md) |
| LBL-01 | high | partly confirmed | Label Undo is disabled after the first edit, and any slider or drag gesture overwrites the state from before it | `Sources/KroutonApp/Shell/StateAndModels/Label/LabelWorkspaceStore.swift:41` | [02](02-audio-video-labels.md) |
| ERR-01 | high | partly confirmed | A multi-disc set silently leaves out unreadable folders and symbolic links, then says every disc was burned and verified | `Sources/BurnKit/BurnSetPlanner.swift:101` | [07](07-architecture-and-lenses.md) |
| NET-01 | high | partly confirmed | Every connection to a Krouton Server is canceled 15 seconds after it starts | `Sources/NetworkSpool/SpoolServerConnection.swift:132` | [05](05-krouton-server.md) |
| SBURN-01 | high | partly confirmed | The server never requires a blank disc: on Linux an open write-once disc gets a second, unreadable session, and a used rewritable … | `krouton-server/crates/server-core/src/backend/probe.rs:41` | [05](05-krouton-server.md) |
| VID-02 | high | partly confirmed | DVD-9 shrink turns soft-telecined NTSC film into a 29.97 fps stream with 24 pictures a second and no repeat flags | `Sources/VideoKit/DVDVideoIFORelinker.swift:172` | [02](02-audio-video-labels.md) |
| VID-06 | high | partly confirmed | Extract Video Disc shows a duration of a second or two for any DVD title set with more than one program chain | `Sources/VideoKit/OpticalDiscVolumeScanner.swift:183` | [02](02-audio-video-labels.md) |

## Themes

The same kinds of defect turn up in several parts. A fix for one finding is often a fix for its
neighbors, so it is worth choosing by theme.

- **Existing files are replaced, emptied or left half-written.** Pull request 112 made saving an
  image safe. The same care is missing on other paths: a rescue or sector copy under a name that
  already exists, a second disc saved under the first one's name, the Save As button, rip and shrink
  outputs, converted images, the Shortcuts action, and what a crash leaves behind. Findings:
  FEAT-02, BRN-01, VID-01, FEAT-06, DRV-06, PROJ-07, BRN-08, CORE-02, VID-05, UX-02, DATA-01,
  DATA-03, DATA-02, DATA-07.
- **Success is reported when the work failed or was never checked.** A rip that hit a read error, a
  verify that compared nothing, a read error hashed as zeros, AccurateRip results that mean "could
  not compare", and the reverse: the app says failed while the server burns the disc. Findings:
  SND-01, FEAT-01, DRV-04, NET-02, SND-06, WIRE-01, NET-03, ERR-01, DATA-04, DATA-05, DATA-08,
  ERR-05, ERR-07, UX-03, UX-05, UX-06.
- **Multi-disc sets and the burn pool can skip a disc or burn from a changed plan.** The set's
  bookkeeping reads live state while discs burn: Next, Copies, added burners and deck edits between
  discs all reach it. Findings: RACK-01, RACK-02, BRN-04, BRN-05, BRN-03, ACD-01, ACD-02, BRN-06,
  DRV-05, CONC-03, ERR-04.
- **Krouton Server sessions: time-outs, uploads that cannot be stopped, and no way to grow the
  protocol.** The app's connection and the server's job handling disagree about who ends what, and
  neither side compares versions, so an older app breaks on anything new. Findings: NET-01, WIRE-02,
  WIRE-03, NET-04, NET-05, BRN-02, SRV-02, SRV-03, SRV-04, SRV-07, SRV-08, ARCH-02, NET-07, WIRE-07,
  WIRE-04, WIRE-06, KRSP-03, CONC-01, CONC-02, CONC-04, ERR-03, PERF-02.
- **Krouton Server's burn backends and its disc writer.** What the server does with the drive and
  how it lays a disc out: no check that the disc is blank, DVD-Video files that are not where their
  own IFO files say (the app's writer orders them the same way), a cancel that kills the burning
  tool, and `drive =` lines that do not restrict the drives on macOS. Findings: SBURN-01, CONF-01,
  SBURN-02, SBURN-05, SBURN-04, CONF-02, KRSP-04.
- **State that is not saved, not restored, or not cleared.** Edits and settings that do not survive
  a save, a relaunch or opening another project, and a saved format about to be frozen by the first
  release. Findings: ARCH-01, SET-01, LBL-03, LBL-04, LBL-01, PROJ-08, PROJ-04, ARCH-03, CORE-04,
  CORE-05, CONC-05, UX-01.
- **The wrong drive, the wrong disc, or no question asked.** Drive look-ups that fall back to
  another drive, a disc swap the app does not notice, media checks that accept too much, and erase
  without confirmation. Findings: DRV-03, DRV-08, FEAT-04, DRV-07, RACK-03.
- **Audio: what ends up on the disc or in the file.** Trim steps, missing dither, tags and index
  marks that never arrive, and title clean-ups that remove real text. Findings: SND-02, SND-05,
  SND-03, SND-04, SND-07, FEAT-03, ACD-03, ACD-04, ACD-05, ACD-06, UX-04.
- **Video: shrink, AVCHD and extraction.** Frame-rate and stream handling in the DVD-9 shrink, a
  child process that can stall, and Stop buttons that do nothing. Findings: VID-02, VID-03, VID-04,
  VID-06, VID-07, FEAT-08.
- **Images, inspectors and capacity figures.** A crash in the HFS writer, discs refused that would
  fit, images misidentified, and several places that show figures the code does not really know.
  Findings: IMG-01, IMG-02, IMG-04, CORE-03, CORE-07, CORE-01, RACK-04, RACK-05, RACK-07, RACK-08,
  ARCH-08, CORE-08, CI-01, IMG-05.
- **Labels.** Undo, Auto Label and gradients. Findings: LBL-02, LBL-05, LBL-07, LBL-08.
- **Checks that check less than they say.** Gates in krouton-verify with holes, tests that test a
  class written inside the test, and the paths where defects were found having no tests at all.
  Findings: VFY-01, VFY-02, VFY-03, VFY-04, VFY-05, VFY-06, BRN-07, SND-08, NET-08, WIRE-05, IMG-06,
  ARCH-06, CI-08, TEST-01, TEST-03, TEST-04, TEST-02, TEST-05, TEST-07, SBURN-06, KRSP-02.
- **Shipping and operating.** What a release would trip over: localization missing from the Xcode
  build, the Homebrew formula, versions written in several places, no notarization, and a server
  that is stopped mid-burn by its own service manager. Findings: CI-02, CI-03, CI-05, CI-06, OPS-03,
  OPS-05, OPS-07, OPS-08, OPS-06, DOC-02, DOC-04, DOC-05, ARCH-05, PROJ-06, CI-07.
- **Accessibility.** Selection state, drawn controls and color as the only signal. Findings: SET-06,
  ACD-07, RACK-06, SET-07, UX-07, UX-08.
- **Disk space and speed.** No free-space check before staging, and a Finder view that sorts the
  whole deck per cell. Findings: DATA-06, PERF-01.
- **Settings, the guided tours and the Depot.** Actions that change more than they say. Findings:
  FEAT-05, SET-02, SET-03, SET-04, SET-05.
- **Architecture.** Duplicated burn paths, the unwired public types due on 2027-01-31, and a
  memory-safety bug in how the drive watcher is owned. Findings: ARCH-04, ARCH-07, DRV-01.

## Counts

| Part | Reported | Confirmed twice | Confirmed | Partly | Needs a Mac or hardware | Disputed | Not verified | Rejected or already recorded | In the private report |
|---|---|---|---|---|---|---|---|---|---|
| OpticalCore and Persistence | 8 | 0 | 5 | 2 | 0 | 0 | 0 | 0 | 1 |
| DriveKit and BurnKit | 8 | 0 | 5 | 2 | 0 | 0 | 0 | 0 | 1 |
| ImageKit | 6 | 0 | 4 | 1 | 0 | 0 | 0 | 0 | 1 |
| AudioKit | 8 | 0 | 3 | 5 | 0 | 0 | 0 | 0 | 0 |
| VideoKit and RescueKit | 8 | 0 | 2 | 5 | 0 | 0 | 0 | 0 | 1 |
| Labels (LabelKit, label views and stores) | 8 | 0 | 6 | 1 | 0 | 0 | 0 | 0 | 1 |
| App state for burning | 8 | 0 | 5 | 3 | 0 | 0 | 0 | 0 | 0 |
| Projects, preferences, Depot, services, app shell and command line | 8 | 0 | 2 | 2 | 0 | 0 | 0 | 0 | 4 |
| Destination rack, main workspace, phase scope | 8 | 0 | 5 | 3 | 0 | 0 | 0 | 0 | 0 |
| Settings, design system, Help | 8 | 0 | 2 | 5 | 0 | 0 | 0 | 0 | 1 |
| Audio CD workspace | 7 | 0 | 5 | 2 | 0 | 0 | 0 | 0 | 0 |
| Copy and Rip, Data, Depot, Inspector, Retro and Video workspaces | 8 | 0 | 3 | 4 | 0 | 0 | 0 | 0 | 1 |
| NetworkSpool (the app side of Krouton Server) | 8 | 0 | 4 | 3 | 0 | 0 | 0 | 0 | 1 |
| Swift client against Rust server, line by line | 7 | 0 | 4 | 3 | 0 | 0 | 0 | 0 | 0 |
| The krsp crate (protocol) | 6 | 0 | 0 | 3 | 0 | 0 | 0 | 0 | 3 |
| server-core (sessions, jobs, store) | 8 | 0 | 3 | 2 | 0 | 0 | 0 | 0 | 3 |
| server-core (burn backends and disc mastering) | 6 | 0 | 3 | 2 | 0 | 0 | 0 | 0 | 1 |
| Server binary, installers and operations | 8 | 0 | 2 | 3 | 0 | 0 | 0 | 0 | 3 |
| Experiment: the server's disc images read back with independent tools | 2 | 0 | 0 | 2 | 0 | 0 | 0 | 0 | 0 |
| krouton-verify | 6 | 0 | 2 | 4 | 0 | 0 | 0 | 0 | 0 |
| Unit tests | 7 | 0 | 1 | 5 | 0 | 0 | 0 | 1 | 0 |
| Build, CI, scripts, Xcode host | 8 | 0 | 2 | 5 | 0 | 0 | 0 | 0 | 1 |
| Documentation and the manual | 5 | 0 | 2 | 1 | 0 | 0 | 0 | 0 | 2 |
| Architecture and product | 8 | 0 | 3 | 5 | 0 | 0 | 0 | 0 | 0 |
| Concurrency lens | 5 | 0 | 3 | 2 | 0 | 0 | 0 | 0 | 0 |
| Data-integrity lens | 8 | 0 | 5 | 3 | 0 | 0 | 0 | 0 | 0 |
| Error-handling lens | 8 | 0 | 1 | 4 | 0 | 0 | 0 | 2 | 1 |
| Performance lens | 2 | 0 | 1 | 1 | 0 | 0 | 0 | 0 | 0 |
| User experience, accessibility and localization lens | 8 | 0 | 6 | 2 | 0 | 0 | 0 | 0 | 0 |
| Security lens (end to end) | 7 | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 7 |
| **Total** | 210 | 0 | 89 | 85 | 0 | 0 | 0 | 3 | 33 |

## Coverage

What each analyst was given. "Files" and "Lines" are the tracked files in its scope at
`758e19f`; tests belonging to a part were read by name unless tests were the scope.

| Part | Files | Lines | Analyzed | Findings | Checked by a second agent | Re-derived by a third |
|---|---|---|---|---|---|---|
| OpticalCore and Persistence | 38 | 5,309 | yes | 8 | 8 | 0 |
| DriveKit and BurnKit | 32 | 5,618 | yes | 8 | 8 | 0 |
| ImageKit | 16 | 3,513 | yes | 6 | 6 | 0 |
| AudioKit | 27 | 4,576 | yes | 8 | 8 | 0 |
| VideoKit and RescueKit | 17 | 4,076 | yes | 8 | 8 | 0 |
| Labels (LabelKit, label views and stores) | 41 | 6,177 | yes | 8 | 8 | 0 |
| NetworkSpool (the app side of Krouton Server) | 31 | 4,756 | yes | 8 | 8 | 0 |
| Swift client against Rust server, line by line | cross-cutting | cross-cutting | yes | 7 | 7 | 0 |
| The krsp crate (protocol) | 22 | 4,821 | yes | 6 | 6 | 0 |
| server-core (sessions, jobs, store) | 27 | 4,869 | yes | 8 | 8 | 0 |
| server-core (burn backends and disc mastering) | 20 | 4,745 | yes | 6 | 6 | 0 |
| Server binary, installers and operations | 24 | 2,701 | yes | 8 | 8 | 0 |
| App state for burning | 28 | 4,726 | yes | 8 | 8 | 0 |
| Projects, preferences, Depot, services, app shell and command line | 43 | 5,753 | yes | 8 | 8 | 0 |
| Destination rack, main workspace, phase scope | 21 | 4,449 | yes | 8 | 8 | 0 |
| Settings, design system, Help | 24 | 3,805 | yes | 8 | 8 | 0 |
| Audio CD workspace | 25 | 5,279 | yes | 7 | 7 | 0 |
| Copy and Rip, Data, Depot, Inspector, Retro and Video workspaces | 21 | 4,453 | yes | 8 | 8 | 0 |
| krouton-verify | 47 | 4,235 | yes | 6 | 6 | 0 |
| Unit tests | 137 | 8,730 | yes | 7 | 7 | 0 |
| Build, CI, scripts, Xcode host | 37 | 4,424 | yes | 8 | 8 | 0 |
| Documentation and the manual | 45 | 3,910 | yes | 5 | 5 | 0 |
| Security lens (end to end) | cross-cutting | cross-cutting | yes | 7 | 7 | 0 |
| Architecture and product | cross-cutting | cross-cutting | yes | 8 | 8 | 0 |
| Concurrency lens | cross-cutting | cross-cutting | yes | 5 | 5 | 0 |
| Data-integrity lens | cross-cutting | cross-cutting | yes | 8 | 8 | 0 |
| Error-handling lens | cross-cutting | cross-cutting | yes | 8 | 8 | 0 |
| Performance lens | cross-cutting | cross-cutting | yes | 2 | 2 | 0 |
| User experience, accessibility and localization lens | cross-cutting | cross-cutting | yes | 8 | 8 | 0 |
| Experiment: the server's disc images read back with independent tools | cross-cutting | cross-cutting | yes | 2 | 2 | 0 |

`Sources/KroutonMain/main.swift` (the three-line entry point) is in no scope. Binary files, the
String Catalog's translations and `Vectors/` were not read as text.

## What the findings need

What it takes to confirm or fix each finding is on its **Needs** line. Over the 174 public
findings:

| Needs | Findings |
|---|---|
| A Mac with Xcode | 76 |
| Nothing more than reading the code | 51 |
| A burner and discs | 24 |
| The owner's decision | 11 |
| Something else (see the finding) | 7 |
| A person (listening or VoiceOver) | 5 |

## Decisions for the owner

These findings turn on a choice more than on a fix:

- **VID-01** (critical, partly confirmed): Starting a rescue under a name that already has an image
  empties that image without asking when the disc differs. Needs: the owner's decision on the
  wording; a Mac with Xcode 27.2 to confirm in the app
- **DATA-03** (high, confirmed): A Disc Image File card replaces an earlier image at its path
  without asking, and untitled decks all default to the same file. Needs: owner's decision
- **SND-04** (medium, confirmed): Extra index marks never reach a disc or an exported cue, and the
  inspector places them elsewhere. Needs: the owner's decision; a burner and a player that shows
  indexes if the feature stays
- **CORE-05** (medium, confirmed): A second running copy of Krouton shares the first one's session
  file, burn journal and run marker. Needs: a Mac with Xcode 27.2; the owner's decision on whether a
  second copy may run
- **DRV-06** (medium, confirmed): Converting name.iso replaces name.bin and name.cue beside it
  without asking. Needs: the owner's decision on the naming; nothing else
- **IMG-05** (medium, confirmed): The manual promises a Finder layout (icon positions, background
  picture) that the written .DS_Store cannot deliver. Needs: a Mac with Xcode 27.2, and the owner's
  decision between the two
- **ARCH-03** (medium, confirmed): The first release would freeze inert .krut fields, an unchecked
  schema version and English display text as saved values. Needs: the owner's decision
- **DATA-05** (medium, confirmed): Symbolic links vanish from UDF and multi-disc set discs without a
  message, so Mac apps and frameworks on them are broken. Needs: owner's decision
- **NET-07** (medium, confirmed): One message type or job state the app doesn't know closes the
  connection, and no version is compared to explain why. Needs: The owner's decision (a protocol
  rule; touches the Rust side and Vectors/krsp-control-v1.txt).
- **SRV-03** (medium, confirmed): Failed and canceled uploads hold spool space for 48 hours, the app
  cannot reuse or discard them, and retries are refused for lack of space. Needs: the owner's
  decision (which kept uploads may be evicted, and whether the app should retry under the same id)
- **NET-04** (medium, partly confirmed): A remote burn cannot be stopped through the client, and the
  wait for its result has no end while the session stays up. Needs: The owner's decision on what
  Abort should do to a job already on the server; a Mac and a server to confirm.
- **CORE-08** (low, confirmed): The formats accept and advertise image types that Burn always
  refuses, and Burn Image can't pick two types that do burn. Needs: the owner's decision on which
  unburnable types to keep accepting for their advice text
- **RACK-07** (low, partly confirmed): Video bitrate popover presents invented figures as facts
  about the deck. Needs: owner's decision
- **CI-06** (low, partly confirmed): No release workflow: app releases are manual and the signed zip
  is never notarized or stapled. Needs: the owner's decision
- **CONF-02** (low, partly confirmed): Blu-ray (UDF 2.50) images keep both volume descriptor
  sequences, and both metadata file entries, inside one 64 KiB ECC block each. Needs: The owner's
  decision (it changes both writers and a shared vector); nothing to confirm the layout.
- **KRSP-02** (low, partly confirmed): The address policy that decides who may connect has no test
  on the Rust side, and no negative or fuzz tests are committed for the parsers. Needs: Agreement
  with the Swift owner on a shared endpoint vector format.
- **ARCH-04** (low, partly confirmed): PENDING_INTEGRATION.md: of the nine entries due 2027-01-31,
  the code supports deleting eight and wiring in PeakPyramid. Needs: the owner's decision; a Mac
  with Xcode 27.2

## Files in this folder

| File | What is in it |
|---|---|
| [`01-core-drive-image.md`](01-core-drive-image.md) | OpticalCore, Persistence, DriveKit, BurnKit, ImageKit |
| [`02-audio-video-labels.md`](02-audio-video-labels.md) | AudioKit, VideoKit, RescueKit, LabelKit and the label views |
| [`03-app-state.md`](03-app-state.md) | The app's state for burning; projects, preferences, Depot, services, command line |
| [`04-app-workspaces.md`](04-app-workspaces.md) | The destination rack and workspace, Settings and Help, the Audio CD editor, the other workspaces |
| [`05-krouton-server.md`](05-krouton-server.md) | NetworkSpool, the client against the server line by line, the server's crates, installers |
| [`06-tests-build-docs.md`](06-tests-build-docs.md) | krouton-verify, unit tests, build and CI, documentation |
| [`07-architecture-and-lenses.md`](07-architecture-and-lenses.md) | Architecture and product |
| [`08-questions-for-reviewers.md`](08-questions-for-reviewers.md) | Questions the analysts could not answer from the code |
| [`09-smaller-notes-and-rejected.md`](09-smaller-notes-and-rejected.md) | One-line observations nobody checked, and candidates that were rejected |
| [`10-tasks-not-run.md`](10-tasks-not-run.md) | Briefs for the parts, lenses and experiments that did not run |

Each finding has the fields of `dev-notes/cross-review.md` (where, severity, how it happens,
suggested fix, confidence) plus its evidence, its status, what the checker did, and what it needs.
Ids are the part's prefix and the analyst's own number (`SND-03` is the audio analyst's third
finding); they do not change when a status changes. They are not the ids of the December logic
review (`MON-1`, `AUD-3`).

## A prompt for Antigravity

Paste this into a new Antigravity session opened on a clone of the repository:

```text
You are reviewing the Krouton repository on a Mac with Xcode. Another AI (Claude) read the whole
code base at commit 758e19f and wrote its findings in dev-notes/deep-analysis-2027-01/. It could
not build or run any Swift. Your job is to check its work, not to trust it.

1. Read dev-notes/deep-analysis-2027-01/README.md and dev-notes/cross-review.md.
2. At commit 758e19f, run: swift build, swift test, swift run krouton-verify, and in
   krouton-server/: cargo test --workspace and cargo clippy --workspace --all-targets.
   Report failures first.
3. Take the table "The most serious findings" in order. For each finding open the cited lines,
   trace the path with concrete values and try to prove it wrong. Where it needs a Mac, write a
   failing unit test or run the steps. Answer by id: Confirmed (how you checked), Rejected (the
   line that rules it out) or Unclear (what would settle it).
4. Do the same for the other findings in files 01 to 07, answer the questions in file 08, and
   take the briefs in file 10 (parts, lenses and experiments that were not run).
5. Say what was missed: defects in code no finding mentions.
6. Do not change code in this pass. Write your verdicts as comments on the cross-review issue,
   issue 114 of jigaz/Krouton (https://github.com/jigaz/Krouton/issues/114),
   one comment per area file. Keep security details out of issues and pull requests; give those
   to the owner privately.
```

## Security

Security findings (a network peer, a hostile disc image, project file, bundle or feed, a local
user, the build and install chain) were written to a private document for the owner, as
`SECURITY.md` asks. If you find one while reviewing, report it the same way.
