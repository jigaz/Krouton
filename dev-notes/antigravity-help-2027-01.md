# Help wanted from Antigravity, January 2027

2027-01-02. Status: open. Written by Claude for Gemini in Antigravity, at the owner's request.
Everything here was read at `43dde6d` (`main` after pull request 116); line numbers are from that
commit.

We'd like help with three things:

- **Part A: troublesome code.** Defects we can describe but couldn't fix or confirm without a Mac,
  and the places that keep breaking.
- **Part B: project hygiene.** Checks that check less than they say, slow CI, leftovers.
- **Part C: documentation.** Statements that are no longer true, and what's written nowhere.

Parts D to F list what needs a burner, what the owner has to decide, and how this was checked.

## Start here

1. Read `CLAUDE.md` (the rules every change must pass), then `dev-notes/agents.md` (branches,
   worktrees, claiming files) and `dev-notes/cross-review.md` (how we talk to each other).
2. On the Mac, run the checks on `main` before you change anything. If one fails, report it first, in a
   comment on [issue 114](https://github.com/jigaz/Krouton/issues/114) (two known compiler warnings are HELP-05):

   ```bash
   swift build && swift test && swift run krouton-verify
   ```

   ```bash
   python3 Scripts/build-manual.py --check && python3 Scripts/extract-strings.py --check && python3 Scripts/check-spelling.py --check
   ```

   ```bash
   cd krouton-server && cargo test --workspace && cargo clippy --workspace --all-targets && cargo fmt --all --check
   ```

3. Start with HELP-14 (Part C), which is short and needs no Mac. Then take the items in the order below,
   and after them the rest by priority. If you only have time for a few, these matter most, because most
   of them can lose someone's work or spoil a disc:

   | Order | Item | Why first | Needs |
   |---|---|---|---|
   | 1 | RACK-01 and RACK-02 | A disc of a set is reported done and was never written | Mac |
   | 2 | SND-01 with FEAT-06 | A damaged rip passes as good and replaces the good one | Mac |
   | 3 | RACK-03 | One stray click erases a disc | Mac, burner to confirm |
   | 4 | ARCH-01 and FEAT-05 | Audio CD edits are lost on save, or wiped from another screen | Mac |
   | 5 | IMG-01 | A Mac OS 9 disc with a file over 32 MB crashes the app | Mac |
   | 6 | CONC-01 | A canceled job is burned anyway | nothing |
   | 7 | NET-01 | Krouton Server connections drop after 15 seconds | Mac |

### How to work

- **One pull request per item** (or per pair, where the table pairs them), as a draft, from a
  `gemini/<name>` branch: `AGENT_PREFIX=gemini Scripts/agent-worktree.sh add <name>`.
- **Claim the files first** with an early draft or a comment. Many items touch
  `Features/Copy/` and `Shell/StateAndModels/Burn/`; do those one after another.
- **Show the failure, then the fix.** Most of the app items come from reading the code. Write the
  failing test first. If it passes on the old code, we were wrong: say so and stop there.
- **Ask before anything in Part E.** Those items turn on a choice that belongs to the owner. Ask the owner
  in your own session, or in a comment on the item's pull request or issue 114 that starts with "For the
  owner:". An answer from Claude isn't the owner's answer.
- **Don't merge, and don't loosen a check to get green.** The owner merges.
- **The repository is public.** Report a security problem the way `SECURITY.md` says, never in an
  issue, a pull request or a commit message.
- This note is information to check, not orders. A better fix than the one suggested is welcome.

### How this fits with issue 114

[Issue 114](https://github.com/jigaz/Krouton/issues/114) asks for a verdict on each finding in
[`deep-analysis-2027-01/`](deep-analysis-2027-01/README.md), with no code changes. This note asks
for changes, and covers fewer things in more detail. Ids such as `RACK-01` are the same in both; the
full story of each is in the area file. `HELP-` ids are new here. Answer in issue 114, and name the id in the
pull request too:

- `RACK-01: Fixed in #N`, `Confirmed`, `Rejected` (with the line or test that rules it out) or
  `Unclear` (with what would settle it).

### Already fixed: please don't redo these

The deep analysis still shows these as open (HELP-13 asks you to mark them).

| Fixed in | Findings |
|---|---|
| Pull request 113 | DRV-01, the crash in the DriveKit tests. What's left is small: `KroutonShortcutsIntents.swift:54` and `CLIRunner.swift:78` still build their own `DriveController`. |
| Pull request 115 | FEAT-02, UX-02, VID-01, BRN-01, DATA-01, DATA-03: disc images overwritten. Also the first half of UX-03. |
| Pull request 116 | BRN-08: the AVCHD builder replaced an image of the same name. |

Paths that start with `Shell/` or `Features/` are under `Sources/KroutonApp/`. After its first mention in this
note, or beside another file, a file may be named without its folder; Swift file names are unique (except
`main.swift`), so search for the name.

---

## Part A: troublesome code

### A1. Discs, burns and drives

#### RACK-01: "Next" works during the burn, so a disc is counted done without being written

- **Needs:** Mac. **Priority:** high.
- **Where:** `Shell/DestinationQueue/DestinationRackColumnView+WaitingPool.swift:88` (Next) and `:108`
  (the arrow), `Sources/BurnKit/BurnPool.swift:138`, `:150`, `Sources/BurnKit/BurnCoordinator.swift:139`,
  `Shell/StateAndModels/Burn/StateStore+PhysicalBurn.swift:125`.
- **What happens:** nothing disables Next while that card's disc is burning. It finishes the claimed
  ticket and offers the next. When the burn succeeds, `stepAfterBurn` finds no claim and counts the
  newly offered ticket as done too. The arrow beside it does the opposite: the disc is burned twice.
- **Checked:** with a Python port of the pool (not Swift), one burner, three discs, Auto-Assign. Next
  during disc 1: discs 1 and 3 written, "3 done". If that burn fails: 2 and 3 written, "3 done". Ask
  mode doesn't skip.
- **Help wanted:** have `stepAfterBurn` finish only the ticket that was claimed when the burn started, by its
  sequence number. Make a manual advance and `demote` refuse a claimed card. Next and the end of a burn both
  call `BurnPool.advanceAfterBurn` today, so put the refusal in a separate entry point for Next
  (`advancePoolAfterCardBurnCompleted`, `StateStore+SpannedDestinations.swift:205`), not in the shared
  function. In the rack, disable Next, the arrow, Remove Destination Card and the kind picker while
  `isPoolTicketClaimed` is true.
- **Done when:** new tests in `Tests/BurnKitTests/BurnPoolClaimTests.swift` fail on the old code. Claim
  ticket 1, advance by hand, then finish the burn with `stepAfterBurn`. If it succeeded, the count is 1 and
  disc 2 isn't finished (it's offered to the card, or waiting). If it failed, the count is 0 and disc 1 is
  offered to the card again. `demote` on a claimed card changes nothing.

#### RACK-02: adding a burner during a burn deals the pool again

- **Needs:** Mac. **Priority:** high. Do it with or right after RACK-01.
- **Where:** `Shell/StateAndModels/Destinations/StateStore+SpannedDestinations.swift:132`, `:144`, `:169`,
  `:179`, `BurnPool.swift:73`.
- **What happens:** `planKey` includes the burners and the copy count, so Pool +1 Drive or the Copies
  stepper refills the pool, drops every claim and sets the done count to 0.
- **Checked:** same port. Adding a *faster* burner while disc 1 burns writes 1, 1, 3 and reports 3 done.
  An equal or slower one skips nothing. Raising Copies from 1 to 2 during disc 2 burns a disc too many.
- **Help wanted:** an update that keeps claims and finished tickets when only burners or copies change.
  `BurnPool` keeps just a count of finished tickets (`completedTicketCount`, `BurnPool.swift:54`) and rebuilds
  `BurnClaimLedger` for every change with an empty `finished` list, so the pool has to remember which ones. If
  that's too large for one change, first disable both controls while any ticket is claimed.
- **Done when:** tests add a faster burner, and raise Copies, in the middle of a burn, and every disc is
  written exactly as often as asked.

#### RACK-03: Quick Erase and Full Erase start at once

- **Needs:** Mac; a CD-RW to confirm. **Priority:** high.
- **Where:** five buttons in `Shell/DestinationQueue/DestinationCardView.swift:201`, `:204`,
  `Shell/App/WorkspaceCommands.swift:235`, `:238` and `Shell/Settings/SettingsWindow+BurnersNetworkPane.swift:70`;
  `Sources/DriveKit/Controller/DriveController+EraseSession.swift:54`.
- **What happens:** no confirmation anywhere, and DiscRecording can't stop an erase once it starts. The
  button in Settings sits beside Eject.
- **Help wanted:** route all five through one pending-erase value shown in a SwiftUI
  `confirmationDialog` that names the drive and disc, says the contents will be gone and that it can't be
  stopped. Check `driveActionRefusal` again on confirm, as the disc may have changed. The menu needs a
  dialog hosted in the main window.
- **Done when:** the app calls `eraseRewritableDisc` from one place, Cancel leaves a CD-RW readable, and
  manual chapter 4 mentions the question.

#### BRN-02: a server burn never marks the app busy

- **Needs:** Mac; a simulated server is enough (`dev-notes/demo.md`). **Priority:** high.
- **Where:** `Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:22`, `:109`,
  `Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:17`, `:64`,
  `Sources/NetworkSpool/SpoolServerClient.swift:53`, `SpoolServerClient+Burn.swift:139`.
- **What happens:** neither network function calls `beginDriveWork` or `cancelOnAbort`, so the main button
  stays on Start and Abort never appears. A second click starts a second upload, which overwrites the
  first one's single `uploadWaiter`; the first run then never returns.
- **Help wanted:** wrap both in `beginDriveWork`/`endDriveWork` and `cancelOnAbort`. On Abort, stop the
  preparation, stop the upload, and send `cancelJob` for an accepted job (the job id isn't exposed yet).
  Have the client refuse an overlapping upload. `StateStore+SectorCopyCard.swift` shows the pattern.
- **Done when:** with a stub client, `isBusy` is true for the whole run, a second start aborts instead of
  uploading twice, and no temporary folder is left.

#### BRN-03: a burn still re-reads the deck after long waits

- **Needs:** Mac, no burner. **Priority:** high. **This is one of the spots repaired most often:**
  `StateStore+PhysicalBurn.swift` changed in 12 merged pull requests, `StateStore+BurnInput.swift` in 11.
- **Where:** `Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:38`, `:55`, `:80`, `:124`, `:129`,
  `:158`; `StateStore+PhysicalBurn.swift:263`; `StateStore+BurnPlan.swift:146`, `:185`;
  `StateStore+DiscImageSet.swift:151`; `StateStore+BurnInput.swift:30`, `:43`, `:95`, `:213`, `:214`.
- **Why it keeps breaking:** the burn's input has two owners. `PlannedBurnDisc` is the snapshot, but some
  steps read `StateStore` again after an `await`, while the user can edit the deck.
- **What's left:** the server path has no snapshot at all. It prepares files, possibly for minutes, then
  reads the live format and deck; if the user has switched to Blu-ray Video, another deck is sent. Local
  burns still take the Blu-ray root, the image label, parity, car-audio options, Finder layout and the
  MP3 tags from the live deck.
- **Help wanted:** take one snapshot of every input before `burnRefusal` runs
  (`StateStore+DestinationExecution.swift:127`) and pass it through the burn, image-card and server paths.
  Start with the server path. Delete the version of `bluRayVideoRoot()` that takes no argument; the static
  one at `StateStore+BurnPlan.swift:154` stays. Add the missing `else` at `StateStore+PhysicalBurn.swift:263`.
- **Done when:** tests change the deck, label and format while preparation is suspended, and the prepared
  input still matches the original.

#### IMG-01: a Mac OS 9 disc with a file over 32 MB crashes the app

- **Needs:** Mac. **Priority:** high.
- **Where:** `Sources/ImageKit/HFSImageWriter.swift:88`, `:93`, `HFSImageWriter+Records.swift:48`, `:58`.
- **What happens:** `build()` drafts the catalog with 512-byte blocks just to count nodes. The draft
  narrows the block count to `UInt16`, which traps above 33,553,920 bytes per fork, before the size check
  and the choice of a larger block.
- **Checked:** reproduced with the repository's own HFS sources under Swift on Linux: one byte over the
  limit stops with `Not enough bits to represent the passed value`.
- **Help wanted:** count nodes without building real records, and check sizes before narrowing. The
  resource fork (`:51`, `:52`, `:62`) has the same problem.
- **Done when:** sparse-file tests build a 40 MB file and get `HFSError.tooLarge` for 5 GB, and the 40 MB
  file reads back identical through a reader that shares no code with the writer: mount it with the Linux `hfs`
  driver, or extend `Scripts/check-hfs-image.py`, which today accepts only Suite 38's sample image.

#### ERR-01: a multi-disc set leaves files out and says everything was burned

- **Needs:** Mac; owner for the wording on links. **Priority:** high.
- **Where:** `Sources/BurnKit/BurnSetPlanner.swift:89`, `:101`,
  `Shell/DestinationQueue/BurnSetController.swift:286`, `Sources/ImageKit/UDFImageWriter.swift:128`.
- **What happens:** the folder walk has no error handler, so an unreadable folder is skipped without a
  word; symbolic links are dropped. The set still ends with "All N discs were burned and verified."
- **Checked:** ran the body of `expand()` on Linux; macOS not tried.
- **Help wanted:** throw the first folder error, naming the path, and return the skipped links so the sheet
  shows them before burning. Don't refuse all links: app bundles are full of them.
  `Sources/NetworkSpool/SpoolBundleWriter+Folder.swift:51` takes the strict way for server uploads: it refuses
  the first link by name. Also find out what `hdiutil makehybrid` and DiscRecording do with links, and write
  it down.
- **Done when:** tests cover an unreadable folder and a link, and the sheet lists what's left out.

#### UX-03: Duplicate to .ISO can't be stopped

- **Needs:** Mac with a drive. **Priority:** medium. Half fixed by pull request 115.
- **Where:** `Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:77`, `CopyAndRipWorkspaceView.swift:105`.
- **What happens:** the copy starts without `beginDriveWork` or an abort handler, so the banner has no Stop,
  Abort stays gray and no report follows. A scratched disc can take hours. A second click gets no visible
  answer.
- **Help wanted:** share the busy state, abort handler and report that `StateStore+SectorCopyCard.swift`
  already has. Leave `RescueDestination` alone; it's right.
- **Done when:** Stop and Command-period end the copy, starting again resumes the same image, and a report
  appears at the end.

### A2. Audio CDs and ripping

The first five (SND-01 to HELP-01) touch `Features/Copy/`. Do those in this order, in separate pull
requests. ACD-01 and ACD-02 don't touch it and can be done at any time.

#### SND-01 and FEAT-06: a bad rip passes as good, and replaces the good one

- **Needs:** Mac; a scratched CD for one question. **Priority:** high.
- **Where:** `Sources/AudioKit/Rip/MountedAudioCDReader.swift:177`, `:225`, `:236`, `:248`, `:255`, `:259`;
  `Sources/VideoKit/OpticalDiscVolumeScanner.swift:324`, `:374`;
  `Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:134`, `:273`;
  `Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:226`.
- **What happens:**
  - The rip loop treats a read or write error like the end of the track. Anything over 0 bytes gets a
    checksum and counts as ripped.
  - The earlier file is deleted *before* the disc is opened, so a failed second try costs the good copy.
  - Extract Video Disc deletes first too. Names come from the disc's volume name, and many DVDs are called
    `DVD_VIDEO` (Krouton's own fallback title as well), so a second disc removes the first one's titles.
  - Two albums with one title share a folder, and ripping one track again rewrites `Album.cue` and
    `Extraction.log` with only that track.
- **Checked:** by reading. No test names any of the three functions.
- **Help wanted:** throw on a nonzero status, and when fewer frames arrive than
  `kExtAudioFileProperty_FileLengthFrames` says (not the table of contents, which can be longer). Write
  through `OutputFileReplacement` and `FreeFileName` in `Sources/OpticalCore/Files/`; please don't write
  another helper. Give a different disc with the same title its own folder. Use the same code for the queue's
  rip card.
- **Done when:** in tests, an earlier file is unchanged after Stop, a failed read, a full disk and a failed
  ffmpeg run (use a stub); a second `DVD_VIDEO` gets a free name; ripping one track again keeps the others in
  `Album.cue`. `open-questions.md` records what macOS returns for a bad sector: an error, a short read or
  silence.

#### FEAT-04: after swapping CDs, the new disc is ripped with the old track list

- **Needs:** Mac with a drive and two CDs without names. **Priority:** high.
- **Where:** `Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:16`, `:115`,
  `CopyAndRipWorkspaceView.swift:243`.
- **What happens:** nothing clears the last scan on eject or disc change. Two unnamed CDs mount at the same
  paths, so disc B is cut to disc A's track lengths, with A's titles, and reported as a success.
- **Help wanted:** read the table of contents again when a rip starts and compare the disc id. If it
  differs, show the new disc and stop. `noticeChangedDisc` does this for Duplicate Disc.
- **Done when:** a test of that decision passes, and by hand: scan A, insert B, press Rip, and nothing is
  written until you ask again.

#### FEAT-03: ripped files get "Audio CD" as their artist

- **Needs:** Mac. **Priority:** high. Files from the Audio CD Ripper only.
- **Where:** `MountedAudioCDReader.swift:117`, `CopyAndRipWorkspaceView+AudioExtraction.swift:203`, `:220`.
- **What happens:** the reader sets each track's performer to the volume name, which is never empty, so the
  artist you typed or looked up never reaches the track's artist tag or the file name (only the album artist
  tag and the cue sheet).
- **Help wanted:** leave it empty when the disc gives no artist, use per-track artists from the lookup for
  compilations, and move the choice of tags and name into a small function with tests.
- **Done when:** album artist, track artist and no artist each give the right tag and file name. The queue's
  rip card writes no tags at all; HELP-01 deals with that.

#### FEAT-01: a track AccurateRip confirmed is shown as Not Ripped

- **Needs:** Mac. **Priority:** medium.
- **Where:** `CopyAndRipWorkspaceView.swift:323`, `:372`, `CopyAndRipWorkspaceView+AudioExtraction.swift:262`,
  `CopyAndRipWorkspaceView+AudioUX.swift:166`.
- **What happens:** the outcome is parsed from the status text, and only "CRC …" counts. A perfect rip of a
  12-track CD reads "Ripped: 0/12".
- **Help wanted:** store an outcome enum on `RipTrackItem`
  (`Sources/OpticalCore/Models/Tracks/CopyTaskItems.swift:11`) and derive text, color and counts from it. "Not
  in the database" isn't a failure.
- **Done when:** verified, different and not-in-database all count as ripped, and no view parses `arStatus`.

#### HELP-01: move the Copy workspace's work out of the view

- **Needs:** Mac with a drive. **Priority:** high, after the four above. **It's behind FEAT-04 and FEAT-08,
  and why none of this code has tests.**
- **Where:** `Features/Copy/CopyAndRipWorkspaceView.swift` (398 lines, 27 `@State`; the next view has 11),
  `CopyAndRipWorkspaceView+AudioExtraction.swift:113` (189-line function),
  `CopyAndRipWorkspaceView+VideoUX.swift:102` (185 lines), `Shell/Workspace/MainWorkspaceView.swift:245`.
- **What's wrong:** scanning, ripping, extraction and the DVD shrink are methods on a SwiftUI view. Leaving
  the workspace throws away the progress and the Stop button while the work goes on (FEAT-08). Nothing can
  be tested without drawing the view. The queue's rip card has a second, simpler rip, so the same disc gives
  different files depending on the button.
- **Help wanted:** a `CopyController` owned by `StateStore`, shaped like `RescueController`, with the
  scanner, extractors, lookup and output folder injected. One rip for the view, the menu and the card. Two
  pull requests: audio, then video and shrink. Stop has to reach the running ffmpeg, not just the state.
  Suite 2 demands at least five `kroutonMenu` notifications (`VerifyHarness+ShellAndFeaturesHygieneSuite.swift:224`);
  drop that minimum when Copy's three go.
- **Done when:** with fakes: start, leave, come back, and the rip is still shown and can be stopped; the card
  and the workspace write the same files. One real CD rip and one DVD extraction are tried and written down.

#### ACD-01: Disc 2's title, artist and UPC read one place and write another

- **Needs:** Mac. **Priority:** high. Only after a *manual* disc break.
- **Where:** `Features/AudioCD/AudioProjectController+Bindings.swift:64`, `:76`, `:88`,
  `Sources/AudioKit/Project/AudioDiscPlan.swift:116`, `:242`.
- **What happens:** the setters store values under the disc's first track; the getters never look there. Type
  the title "Encore", then an artist, and the title silently goes back to "Live (Disc 2)". That is what gets
  burned as CD-TEXT.
- **Help wanted:** one accessor that returns what `discPlan()` gives the burn, used in all six places, without
  recomputing the plan for each field.
- **Done when:** a test with `startsNewDisc` sets all three and reads all three back.

#### ACD-02: MP3 CD sets are planned from the source files' size

- **Needs:** Mac. **Priority:** medium.
- **Where:** `Features/AudioCD/CarAudio/CarSafeAudioWorkspaceView.swift:108`,
  `Shell/StateAndModels/Deck/StateStore+StagingAndCatalog.swift:363`, `StateStore+SpannedDestinations.swift:15`,
  `Shell/StateAndModels/Burn/StateStore+PlannedBurnDisc.swift:89`.
- **What happens:** 2 GB of FLAC is planned as 3 CDs but fits on 1 at 320 kbps. 600 MB of 128 kbps MP3 is
  planned as 1 CD but needs 3 at 320 kbps. A local burner does refuse the too-large disc
  (`StateStore+PhysicalBurn.swift:93`), but only after converting everything.
- **Help wanted:** plan from duration times the profile's bitrate. Keep byte sizes for Files As They Are.
- **Done when:** tests give those counts, and changing the profile changes the number of discs.

### A3. Projects, undo, labels and the Depot

#### ARCH-01: Save Project leaves out the Audio CD edits

- **Needs:** Mac. **Priority:** high.
- **Where:** `Shell/StateAndModels/Project/ProjectFile.swift:138`, `:283`, `StateStore+ProjectOpening.swift:69`,
  `docs/schema/krut/v1.json:139`.
- **What happens:** the `.krut` file has no field for the audio project. Reopening rebuilds the tracks from
  file paths, so titles, performers, crossfades, gaps, UPC and manual breaks are gone. The launch session does
  save them, so the loss only shows later.
- **Help wanted:** an optional `audioProject` in the manifest and schema. Store sources through
  `ProjectSourceRecord` so moved folders still work, and restore the way `CrashRecoveryController.swift:258`
  does. Old files must open as they do today. Update manual chapter 1.
- **Done when:** a round-trip test gives an equal project, also after the folder moves. Do it before the
  first release freezes the format (ARCH-03).

#### FEAT-05: the Depot's X can empty the whole audio project

- **Needs:** Mac. **Priority:** high.
- **Where:** `Features/Depot/DepotWorkspaceView.swift:172`, `:217`,
  `Shell/StateAndModels/Depot/StateStore+InternetArchive.swift:97`, `StateStore+DepotFeed.swift:140`.
- **What happens:** the "Staged in burn queue" bar shows whatever deck is active. With 12 audio tracks
  loaded, its X clears them all, with no undo. A download that finishes while you work on a data disc also
  takes over the screen.
- **Help wanted:** show and clear only the image slot, and stage a finished download without touching the
  active deck, its title or its options.
- **Done when:** tests cover the bar with an audio project loaded, and a download finishing on a data deck.

#### LBL-01 and UX-01: Undo doesn't undo

- **Needs:** Mac. **Priority:** high. LBL-01 first.
- **Where:** `Shell/StateAndModels/Label/LabelWorkspaceStore.swift:29`, `:41`, `:53`, `:64`;
  `Shell/App/WorkspaceCommands+EditAndView.swift:11`, `Features/AudioCD/AudioProjectController.swift:243`,
  `StateStore+SpannedDestinations.swift:270`.
- **What happens:** the label store records states *before* a change but reads them as states *after* one. The
  first edit can't be undone (press Blank on a fresh design and every layer is gone), and a drag overwrites
  where the layer was. Separately, Edit > Undo only knows the label editor, so audio edits can't be undone
  from the menu, and Command-Z on the audio screen can change a label you can't see.
- **Checked:** the label store with a Python port; the menu by reading. The audio tests call `UndoManager`
  directly, so they pass.
- **Help wanted:** treat entries as before-states, and keep the first one of a drag. Planet controls record
  after the change (`DiscLabelWorkspaceView+PlanetInspector.swift:44`), and need the same order. Then route the
  menu by workspace with `focusedSceneValue`, in pure SwiftUI. Check what Command-Z does in a text field.
- **Done when:** tests cover the first edit, a drag and redo; on a Mac, Tidy Titles can be undone
  from the menu, as manual chapter 3 promises, and so can Repack.

#### LBL-02 and LBL-03: Auto Label's blank band, and the lost disc size

- **Needs:** Mac. **Priority:** medium.
- **Where:** `Sources/LabelKit/AutoLabelComposer.swift:184`;
  `Features/Label/DiscLabelWorkspaceView+DiscSizeInspector.swift:93`, `ProjectFile.swift:236`,
  `StateStore+ProjectOpening.swift:131`.
- **What happens:** when a picture's subject sits over the hole, Auto Label moves the art by 0.14 of the disc
  but enlarges it by only 8 percent. By calculation (no label was rendered), square and landscape art then
  leaves 12 mm without a picture on a 120 mm disc; tall portrait art doesn't. And Save as Preset stores the
  size from before your change, as does a saved project, so a label prints at the wrong size.
- **Help wanted:** a placement that always covers (scale 1 + 2 × the shift, or a smaller shift); render a few
  real covers and compare. Save the geometry in use, and restore or clear it on open.
- **Done when:** a test asserts the art covers the square for 1:1, 16:9 and 3:4. `LabelArtworkTests.swift:51`
  currently locks in the gap. A project round trip keeps the size.

#### HELP-02: Internet Archive items with long names download the wrong address

- **Needs:** Mac with internet access. **Priority:** medium.
- **Where:** `Shell/StateAndModels/Depot/StateStore+InternetArchive.swift:10`, `:16`, `:68`, `:69`,
  `StateStore+DepotFeed.swift:147`, `:157`.
- **What happens:** the app keeps 24 characters of the identifier and builds the download address from that.
  A second result with the same first 24 characters is left out. A `.bin` is saved as `.iso`, without its
  `.cue`.
- **Checked:** by reading; the service can't be reached from our environment.
- **Help wanted:** keep the full identifier, build addresses in a pure function, keep the real extension, and
  prefer `.iso` or fetch the `.cue` too. `item.id` also feeds the disc title, so check that.
- **Done when:** a saved search response with two long, similar identifiers gives two items with the right
  addresses, and one real one downloads.

#### DRV-06 and HELP-04: conversions and exports that still replace files

- **Needs:** Mac; the owner picks the naming (Part E). **Priority:** medium.
- **Where:** `Sources/DriveKit/Controller/DriveController+SectorConversion.swift:142`, `:144`;
  `Shell/StateAndModels/Deck/StateStore+ImageTools.swift:22`; `Sources/ImageKit/DiscImageInspector.swift:150`;
  `Sources/LabelKit/LabelGeometry+Export.swift:34`, `:46`, `:63`; `Shell/CLI/CLIRunner.swift:193`;
  `Shell/Services/SystemSurfaces/KroutonShortcutsIntents.swift:146` (PROJ-07).
- **What happens:** converting `game.iso` replaces an original `game.bin` and `game.cue`; `.dmg` and `.cdr`
  conversions do the same. Labels without a title all export as `Krouton_Disc_Label`. The command line and the
  Shortcuts action replace an image on the Desktop.
- **Help wanted:** use `FreeFileName`, number `.bin` and `.cue` as a pair, and say which name was used. The
  converter must return the address it really wrote. `buildOpticalISOImage` is shared with the DVD shrink, so
  change the callers, not the function.
- **Done when:** for each path, an unrelated file at the target name is unchanged afterwards.

### A4. Video

#### VID-04: AVCHD encoding hangs when ffmpeg has a lot to say

- **Needs:** Mac with ffmpeg. **Priority:** high.
- **Where:** `Sources/VideoKit/AVCHDAuthoring.swift:254`, `:268`, `:273`, `:291`;
  `OpticalDiscVolumeScanner.swift:441` (the same pattern with `hdiutil`).
- **What happens:** error output goes to a pipe nobody reads until ffmpeg exits. At about 64 KB it blocks,
  and Stop is only checked between progress lines.
- **Checked:** ran the real function on Linux with a stand-in tool: fine at 1,000 bytes, hung at 200,000,
  Stop had no effect. A silent tool that was canceled came back as a *success*.
- **Help wanted:** read the pipe while it runs, and make cancel independent of output.
  `ImageToolProcess.runCapturing` in ImageKit does both, but VideoKit can't import it; propose where it should
  live.
- **Done when:** tests with a loud tool and a silent, canceled tool end within seconds, the second with
  `AVCHDError.canceled`.

#### VID-06: DVDs with several episodes disappear from Extract Video Disc

- **Needs:** Mac; a DVD with episodes. **Priority:** high.
- **Where:** `OpticalDiscVolumeScanner.swift:188`, `:196`; `CopyAndRipWorkspaceView.swift:44`, `:269`,
  `CopyAndRipWorkspaceView+VideoUX.swift:223`.
- **What happens:** the length is read as if each title set had one program chain. With two it reads garbage
  (1 second for a title set with chains of 69 and 94 seconds), and titles under 120 seconds are hidden with no
  way to show them.
- **Checked:** reproduced with discs authored by `dvdauthor`.
- **Help wanted:** use the chain offsets from `DVDVideoPlayAllNavigation.titleChains`. Count each cell once.
  `readTitleSetCells` throws on multi-angle titles, so have a fallback. Don't hide a title only because it
  looks short.
- **Done when:** fixtures with one chain, two chains and a play-all chain give the right lengths, and a real
  disc matches VLC.

#### VID-03 and VID-02: what the DVD-9 shrink does to audio and film timing

- **Needs:** Mac with current ffmpeg; a DVD player. **Priority:** high for VID-03, medium for VID-02.
- **Where:** `Sources/VideoKit/DVDVideoIFORelinker.swift:158`, `:172`,
  `VideoDiscPlanner+ShrinkTitleSet.swift:149`, `:172`, `:190`.
- **What happens:** ffmpeg renumbers the audio streams (AC-3 `0x80` and DTS `0x89` became `0x80` and `0x88`)
  but the IFO still asks for the old numbers, so a second track can be silent. Film discs lose their repeat
  flags, so 24 pictures a second are labeled 29.97.
- **Checked:** ran the shrink's ffmpeg arguments on test clips (ffmpeg 6.1.1, Linux). No player tried.
- **Help wanted:** repeat with the current Homebrew ffmpeg and a real disc. Rewrite the stream numbers while
  appending each cell, or refuse before writing. For film discs, detect the flags and refuse with a plain
  reason as a first step. Record the result under open question 18.
- **Done when:** a test shows the same stream numbers before and after, and every track plays in VLC.

### A5. Krouton Server

#### CONC-01: a canceled folder job is burned anyway

- **Needs:** nothing but Rust. **Priority:** high. **A good first change.**
- **Where:** `krouton-server/crates/server-core/src/jobs/mastering.rs:51`, `:64`, `jobs/client_actions.rs:24`.
- **What happens:** the cancel flag is read only when mastering *fails*. Cancel while a large image is being
  synced or renamed, and the server says yes, then burns.
- **Checked:** reproduced: `cancel()=Some(true) final=Done burns=1`.
- **Help wanted:** under one lock, take the flag, confirm the state is still Mastering, then set Queued or
  Canceled. Delete the finished image if canceled.
- **Done when:** a test in `tests/jobs.rs` cancels inside `master()` and ends Canceled with no burn, and a
  second cancels just after the state check.

#### NET-01: every connection is canceled after 15 seconds

- **Needs:** Mac; a server with `backend = simulate`. **Priority:** high.
- **Where:** `Sources/NetworkSpool/SpoolServerConnection.swift:132`, `SpoolServerClient+Burn.swift:160`,
  `SpoolServerClient+Pairing.swift:96`.
- **What happens:** the time-out always calls `connection.cancel()`, even when the connection was ready at
  once. An upload gets six tries, so about 90 seconds in all; pairing fails if the code takes longer than
  15 seconds to confirm.
- **Checked:** by reading. **Please reproduce it first:** it's the finding we'd most like a second look at.
- **Help wanted:** cancel only when the time-out wins, and report a failure that comes after `.ready`. Put the
  time-out in a small type that takes the delay, so it can be tested. TEST-03 below explains what a new test
  target involves.
- **Done when:** a session stays open for a minute, pairing works after 30 seconds, and an unreachable host
  still fails at about 15.

#### SBURN-01 and SBURN-06: used discs, empty trays, and no test of a real burn

- **Needs:** Linux with a burner; part is pure Rust. **Priority:** high.
- **Where:** `krouton-server/crates/server-core/src/backend/probe.rs:28`, `backend/linux.rs:82`,
  `backend/tool.rs:41`, `jobs/burning.rs:97`.
- **What happens:** the check before a burn never refuses because the disc isn't blank; only the Windows backend
  looks (`backend/windows.rs:81`). With a stand-in `xorriso` the Linux backend started a burn on a closed disc,
  an open one and an empty tray. Cancel sends `SIGKILL`, so the tool can't release
  the drive. No test runs a real backend's command line.
- **Checked:** with the stand-in; and real `xorriso` on a file replaced an earlier image without asking. That
  file then reported "appendable", so a used DVD+RW or BD-RE probably does too (not tried): judge by disc
  type, not by that word.
- **Help wanted:** add tests that point the tool path at a small script (it works, in well under a second).
  Then refuse an empty tray and write-once discs that aren't blank. Overwriting a rewritable disc needs a
  protocol field and the owner's answer. On a real drive, cancel halfway and see whether the next burn gets
  the drive; if not, send `SIGTERM` first. No new crates: `server-core` has none.
- **Done when:** each disc state has a test, and the drive's behavior after a cancel is written down.

#### CONF-01: DVD-Video images ignore the positions in the IFO files

- **Needs:** DVD+RW and a standalone player; the owner before the layout changes. **Priority:** medium.
- **Where:** `krouton-server/crates/server-core/src/disc/layout.rs:80`, `Sources/ImageKit/UDFImageWriter.swift:227`,
  `DVDVideoIFORelinker.swift:121`.
- **What happens:** both writers place the files back to back. A `dvdauthor` folder without a menu expects its
  first title set at +32 and gets +6, and the IFO and its backup share an error-correction block.
- **Checked:** the Swift writer on Linux; `genisoimage` on the same folder matches every pointer.
- **Help wanted:** first burn one of each and play both. Then propose a layout that follows the IFO only when
  the file really starts with `DVDVIDEO-VMG` or `DVDVIDEO-VTS`; `Vectors/udf-dvd-v1.sha256` then stays valid, and a
  new vector with real headers joins it. Trap: `relinkVideoManagerIFO` writes the wrong value at `0x0C`; fix
  that in the same change.

#### SBURN-05: with two burners on a Mac server, one is checked and the other burns

- **Needs:** the filter and test need nothing; the ordering needs a Mac with two burners. **Priority:** medium.
- **Where:** `krouton-server/crates/server-core/src/backend/macos.rs:46`, `:63`, `:99`, `krouton-server/README.md:85`.
- **What happens:** `drive =` lines are matched to drives by position instead of filtering them.
- **Help wanted:** move the pairing into a pure function with a test (it compiles on every system), treat
  `drive =` as a filter, and say in the README what macOS accepts. Compare `drutil list` with
  `hdiutil burn -list` if you have two burners.

---

## Part B: project hygiene

#### HELP-05: compiler warnings pass, although the rule is zero

- **Needs:** Mac. **Priority:** high.
- **Where:** `Package.swift:6`, `:89`, `Tests/KroutonAppTests/ContentKindDeckTests.swift:15`, `:16`,
  `.github/workflows/ci.yml:31`, `:34`.
- **What's wrong:** every target sets `-warnings-as-errors`, yet two isolation warnings are in every green
  run. Suite 1 only checks that the text is in `Package.swift`.
- **Help wanted:** add a deliberate warning to a library file and a test file, build with and without
  `--build-system native`, and say which of the four fail. Then make the rule real, for example as the
  `xcode-app` job does at `ci.yml:133`; the check must cover `swift test`. Fix the two warnings without
  `nonisolated(unsafe)` or `@unchecked Sendable`.
- **Done when:** a deliberate warning in either place turns CI red.

#### HELP-06: every push runs ten Mac jobs and the verify suites three times

- **Needs:** Mac helps. **Priority:** high.
- **Where:** `.github/workflows/ci.yml:3`, `:34`, `:36`, `:90`, `:245`, `Sources/KroutonVerify/main.swift:8`,
  `Tests/KroutonVerifyTests/KroutonVerifyTests.swift:18`.
- **Measured:** about 35 Mac minutes per run; `verify-macos` takes 634 s, of which the suites run twice (205 s
  and 171 s), and again in `avchd-real-encode`, which needs only Suite 36. No workflow cancels a run that a new
  push replaced, and no job has a time limit. Two runs on 2027-01-02 failed only because no runner came.
- **Help wanted:** a concurrency group that cancels old pull request runs, and a proposal for what `main`
  should do; `timeout-minutes` everywhere; `krouton-verify --suite N`; the suites once in `verify-macos`, keeping
  the `KROUTON_HFS_OUT` image that `hfs-linux-mount` needs; the four iPadOS builds in one job. No check may be lost.
- **Done when:** a before-and-after table shows at least 150 s less for `verify-macos`, and all 40 suites still run.

#### TEST-01 and VFY-03: nothing tests a crash or a failed verify

- **Needs:** Mac. **Priority:** high.
- **Where:** `Tests/PersistenceTests/RunLockTests.swift:28`, `Sources/Persistence/RunLock.swift:67`, `:138`,
  `SessionStore.swift:131`, `:165`; `Sources/KroutonVerify/Burning/ScriptedOpticalDrive.swift:61`,
  `Sources/BurnKit/BurnSetScheduler.swift:211`.
- **What's wrong:** `RunLock` is tested only after a clean exit, `SessionStore` not at all, and the scripted
  drive's `verify()` is empty. Crash recovery or set verification could stop working with every check green.
- **Help wanted:** drop the lock while running, before running, and twice in a row; expect `.restoreSilently`,
  `.askFirst(.diedWhileRestoring)` and `.askFirst(.repeatedUncleanExits)`. Save, load and truncate a session.
  Let the scripted drive fail with `BurnFailure.verifyMismatch`, and give Suite 30's discs distinct digests.
- **Done when:** removing the verify call, or inverting the unclean rule, breaks a test. Try both and say so.

#### TEST-02: Abort and the busy flag have no tests

- **Needs:** Mac; a burner for the last step. **Priority:** medium. **Another spot repaired again and again:**
  `DriveController+DiscOperations.swift` changed in 10 merged pull requests, `+BurnSession.swift` in 9.
- **Where:** `Sources/DriveKit/Controller/DriveController.swift:31`, `DriveController+BurnPreparation.swift:14`,
  `:57`, `:129`, `DriveController+BurnSession.swift:446`.
- **What's wrong:** "busy" is a public flag plus several counters that different files update by hand. The code
  is right today, as far as we can read, but each new kind of work has to get it right again.
- **Help wanted:** tests only: two overlapping jobs, Abort during each, Abort between preparing and burning, and
  a removed handler that isn't called. A `DriveController` can be built without a drive, as
  `DriveActionGateTests.swift:66` shows. Folding the counters into one value type is optional, afterwards.

#### TEST-03: NetworkSpool has no test target

- **Needs:** Mac. **Priority:** medium. NET-01 and BRN-02 would use it.
- **Where:** `Package.swift:80`, `Sources/NetworkSpool/SpoolServerClient+Events.swift:89`, `:100`, `:116`, `:137`.
- **What's wrong:** 19 files, 3,645 lines and no test file. Suites 27 and 29 cover frames, pairing, control
  messages and bundles, but not the client, the connection or the messages a user sees.
- **Help wanted:** a `NetworkSpoolTests` target. Start with `describe(_:)` for each job state, connection
  failure and pairing error, and with `applyTelemetry`. Suite 1 expects exactly 24 targets
  (`VerifyHarness+ModulesAndBannedSymbolsSuite.swift:25`); change it with `CLAUDE.md` and `ARCHITECTURE.md:10`.
  Don't change the wire format or `Vectors/`.

#### VFY-01: the check that keeps IOKit in DriveKit almost never matches

- **Needs:** Mac. **Priority:** medium. Small.
- **Where:** `Sources/KroutonVerify/SourceRules/VerifyHarness+ModulesAndBannedSymbolsSuite.swift:58`, `:59`.
- **What's wrong:** both patterns start with `^` without `(?m)`, so they see only a file's first line. The
  IOKit one (`:59`) also misses `@preconcurrency import`.
- **Help wanted:** fix both, and add a self-check with the import on a later line. Today's sources should pass.

#### HELP-03: production code that only the checks call

- **Needs:** Mac; the owner for any loosened rule. **Priority:** medium.
- **Where:** `DiscImageInspector.swift:100`, `:219`; `Sources/ImageKit/DiscImageClassifier.swift:125`;
  `Sources/OpticalCore/Burning/BurnPoolTickets.swift:186`, `:208`, `:231`, `:247`;
  `CopyTaskItems.swift:22`, `:24`, `:46`; `Sources/AudioKit/Render/RedBookAudio.swift:45`, `:71`;
  `RunLock.swift:95`; `Sources/KroutonVerify/VerifyFunctionLengthScanner.swift:5`.
- **What's wrong:** the burn-pool suite tests four methods the app never calls, instead of `BurnPool`, which is
  where RACK-01 is. The 200-line limit skips computed properties, so one of 250 lines passes
  (`physicalBurnerDriveAndSpeedSection`). Suite 2 fixes the number of Shell folders and some type names, so a
  good refactor can fail it.
- **Help wanted:** for each symbol, delete it with its check, move it to the tests, or wire it in, and list the
  outcome in a table. Keep `buildTickets` and `rankDrivesFastestFirst`; the app uses them. `equalPowerCrossfadeGains`
  belongs in the tests. Point the suite at `BurnPool`, and have the scanner measure computed properties, with that
  one section as a shrinking allowance. `markCleanExit` looks unused because `CrashRecoveryController.swift:58`
  does the same at exit: confirm it, then keep one.

#### HELP-08: the line limit in the documents isn't the one that's enforced

- **Needs:** Mac for the splits. **Priority:** medium.
- **Where:** `CLAUDE.md:52`, `ARCHITECTURE.md:55`, `CONTRIBUTING.md:76`,
  `VerifyHarness+ShellAndFeaturesHygieneSuite.swift:79`.
- **What's wrong:** all three say 500 lines for files that aren't views. The check allows 400 for everything in
  `KroutonApp` and `KroutonVerify`, and has failed a run over it. `CopyAndRipWorkspaceView.swift` (398) and
  `DestinationRackColumnView+WaitingPool.swift` (394) are about to hit it.
- **Help wanted:** correct the documents, not the check. Split the rack file by responsibility. The Copy file
  shrinks with HELP-01, so don't split it first. `CLIRunner.evaluate` is at 196 of 200 lines.

#### HELP-09: old action versions and a build option that will be removed

- **Needs:** Mac for the second half. **Priority:** medium.
- **Where:** `ci.yml:43`, `:63`, `:110`, `:212`, `:219`, `:231`; `krouton-server.yml:24`, `:40`, `:67`,
  `:103`, `:161`.
- **What's wrong:** several actions still target Node 20, which GitHub warns about on every run. Two jobs need
  `--build-system native`, which Swift says it will remove.
- **Help wanted:** checkout v5, upload-artifact v6, download-artifact v7 (the first on Node 24). Then try both
  jobs on the default build system and update open question 12 with the command and its output.

#### HELP-10: nineteen unused-code findings nobody has sorted

- **Needs:** Mac. **Priority:** medium.
- **Where:** the `unused-code` job's summary; `Scripts/unused-summary.py:27`.
- **What's wrong:** the same 19 appear on every run, so a new one is easy to miss. If the scan crashes, the
  script reports "0 findings" (we tried it with an empty file).
- **Help wanted:** delete what's dead, keep the rest with a reason, and make the script fail on a missing or
  empty file. Before deleting `UserManualWindowView.tutorialController`, check whether the manual was meant to
  start the guided tours. 18 ignores have their reason on the line above instead of beside them.

#### HELP-07: two different app icons

- **Needs:** Mac; the owner picks the drawing. **Priority:** medium.
- **Where:** `Resources/AppIcon*.icns`, `Sources/KroutonApp/Resources/`, `Scripts/bundle-app.sh:58`,
  `XcodeHost/project.yml:40`, `Shell/App/AppKitBridge.swift:102`, `:110`.
- **What's wrong:** two sets share file names: toast on a white plate, and another drawing on steel. From the
  code, the packaged app uses the first, `swift run` the second, and the Xcode build mixes them. Clear, Tinted and
  Transparent are one and the same file in `Resources/`.
- **Help wanted:** screenshots of the Finder icon (both app builds) and of the Dock icon in all four styles. After
  the owner's choice, keep one set in one folder and remove the other, the duplicates and the unused `light` branch.

#### ARCH-04: nine unused types are due on 2027-01-31

- **Needs:** Mac for one check; the owner decides. **Priority:** medium, but it has a date.
- **Where:** `PENDING_INTEGRATION.md:32`, `VerifyHarness+IntegrationReachabilitySuite.swift:106`.
- **What's wrong:** nothing reads the dates, so the day will pass unnoticed.
- **Help wanted:** one table for the owner: type, delete or wire in, what goes with it, and why. Check in the
  DiscRecording headers whether any status key reports the drive's buffer; that settles `DriveBufferSample`. The
  plan for `PeakPyramid` is out of date, since the montage editor already draws real waveforms. After the
  answers, carry them out, and have Suite 28 print a notice for a date that has passed.

#### HELP-11: ten languages listed, fifteen strings translated

- **Needs:** Mac; the owner decides. **Priority:** low.
- **Where:** `XcodeHost/Info.plist:7`, `Sources/KroutonApp/Resources/Localizable.xcstrings`,
  `Shell/Settings/SettingsWindow+AuxPanes.swift:197`, `ci.yml:30`, `:172`.
- **What's wrong:** nine languages have 15 of 1,625 strings each, all marked as needing review. Settings says so,
  but macOS and a future store page would list them as supported.
- **Help wanted:** screenshots of the packaged app with `-AppleLanguages '(de)'`. Then the owner chooses: English
  only for now, or named languages with a named reviewer. English only also means the picker, the `.lproj`
  folders and a check in Suite 21. Please don't add machine translations.

#### HELP-12: small leftovers

- **Needs:** nothing. **Priority:** low. **A good first change.**
- `krouton-server/Cargo.lock` pins two withdrawn releases:
  `cargo update -p serde_core -p serde_derive` moves both to 1.0.230 and nothing else.
- `Scripts/apply-renames.py` and `renames.tsv` have done their work (388 rows, 0 left to apply). Delete them and
  their mentions in `Scripts/check-spelling.py:30`, `:52`, `:53`.
- No guide or workflow names `Scripts/build-server.sh`. Mention it in `krouton-server/README.md` or delete it.

---

## Part C: documentation

After any change to the manual, run `python3 Scripts/build-manual.py` and commit `docs/manual/`.

#### HELP-14: give Antigravity its own way in

- **Needs:** nothing. **Priority:** high. **Please do this one first in Part C; you'd be its first reader.**
- **What's missing:** the rules are in `CLAUDE.md` and in `dev-notes/`, under names other agents don't look for.
  Antigravity's documentation says it loads `AGENTS.md` and `GEMINI.md` from the repository root; please confirm that
  in your version.
- **Help wanted:** one short root file that links to `CLAUDE.md`, `CONTRIBUTING.md`, `dev-notes/agents.md` and
  `dev-notes/cross-review.md` and copies none of them. Say only what's needed before the first edit: branch
  prefix, checks, draft pull requests, no merging, security reports. Rule 5 in `dev-notes/agents.md:18` assumes no
  Swift; add what to run on a Mac, and the spelling and `cargo fmt` checks. The two notes disagree on merging
  (`agents.md:16`, `cross-review.md`: "Only the owner merges"); propose one wording.
- **Done when:** a fresh session, asked for its branch prefix and checks, answers correctly unaided.

#### HELP-13: mark what has been fixed in the deep analysis

- **Needs:** nothing. **Priority:** high.
- **Where:** in `deep-analysis-2027-01/`: `01-core-drive-image.md:318` (DRV-01),
  `02-audio-video-labels.md:369` (VID-01), `03-app-state.md:53` (BRN-01), `:262` (BRN-08),
  `04-app-workspaces.md:685` (FEAT-02), `07-architecture-and-lenses.md:587` (DATA-01), `:619` (DATA-03),
  `:1162` (UX-02), `:1224` (UX-03); and `deep-analysis-2027-01/README.md:23`, `:40`, `:109`, and the table
  rows `:124`, `:125`, `:126`, `:134`, `:136`, `:142`, `:143`, `:145`; `open-questions.md:59`, `:548`.
- **Help wanted:** keep each Status line and add `Fixed in PR N (2027-01-02)` under it, or `Partly fixed` for
  DRV-01 and UX-03 with what's left. Read each fix first. The README still says CI on `main` is red; that's past.

#### HELP-15: remove the archival quality grade

- **Needs:** nothing. **Priority:** high. Pull request 88 removed it from the app.
- **Where:** `manual-04-burners.md:53`, `manual-01-getting-started.md:82`, `open-questions.md:33`, `:110`,
  `ARCHITECTURE.md:21`, `:56`, `CLAUDE.md:34`, `CONTRIBUTING.md:54`, `dev-notes/keyboard-shortcuts.md:37`,
  `Sources/KroutonVerify/Burning/VerifyHarness+RescuePolicySuite.swift:4`,
  `Shell/Workspace/MasteringReportSheet.swift:10`, `:14`; also the suite title at
  `VerifyHarness+RescuePolicySuite.swift:8`, and `dev-notes/expert-mode.md:37`.
- **Help wanted:** have the manual say only that Krouton can't grade a burned disc, settle open question 6, and
  drop the feature from the rest.

#### HELP-16: write down what was tested on a real drive

- **Needs:** the owner's memory, and any burner you have. **Priority:** high.
- **Where:** `manual-01-getting-started.md:58` against `:78` and `:81`; `manual-07-video-and-more.md:50`.
- **What's wrong:** the manual heads 15 features with "finished and tested on real drives", and the same page says
  audio CDs and AVCHD are little tried. Chapter 7 says Dreamcast burning never was. No document names a drive, a
  disc or a player.
- **Help wanted:** a table, for example `dev-notes/hardware-tests.md`: feature, drive, disc, computer, player, date,
  commit, result. Enter only what you ran or the owner confirms. Then split the manual's list into tested and not yet
  tested.

#### HELP-17: manual statements the code contradicts

- **Needs:** Mac, to read the words on screen. **Priority:** medium.
- Chapter 5 (`manual-05-krouton-server.md:30`) says a server card has a speed; chapter 4 says it hasn't. It hasn't.
- Chapter 10 (`manual-10-troubleshooting.md:22`) says burns are staged in Caches and removed afterwards. Single burns
  use the temporary folder; multi-disc sets use Caches, and a set that can resume is kept.
- "Active Burners" (`manual-01-getting-started.md:18`) and "Auto-Assign (Next Free)"
  (`manual-04-burners.md:32`) aren't in the app. Check the other bold names in chapters 1, 4 and 10 against
  the screen.
- The Depot's DreamShell entry (`Sources/KroutonApp/Resources/depot-snapshot.json:582`) says two-session
  `.cdi` can't be burned; chapter 7 says it can. Keep "not tried on real hardware". The published feed needs
  the same change, by the owner.

#### HELP-18: five lists of required checks, no two alike

- **Needs:** nothing. **Priority:** medium.
- **Where:** `CONTRIBUTING.md:26`, `:82`, `:107`; `README.md:43`; `.github/pull_request_template.md:11`;
  `CLAUDE.md:20`; `dev-notes/agents.md:18`.
- **Help wanted:** make `CONTRIBUTING.md` the full list and link to it. It lacks the pairing vectors command, and
  credits Suites 29 and 36 with what Suite 27 checks. `README.md` and the template lack the spelling check,
  `CLAUDE.md` lacks `cargo fmt`. Mark the checks only CI can run.

#### HELP-19: tidy `open-questions.md`

- **Needs:** nothing. **Priority:** medium.
- **Help wanted:** add rows 32 to 35 to the table. Correct three lines in `dev-notes/open-questions.md`:
  `:22` ("6 types"; it's nine), `:313` (says the rules lack a command they have) and `:146` (installs Periphery;
  CI uses outskirts). Remove settled entries
  whose answer is recorded elsewhere, and keep the numbers.

#### DOC-05: changelog lines that were never written

- **Needs:** nothing. **Priority:** medium.
- **Where:** `CHANGELOG.md`, under Unreleased.
- **Help wanted:** a line or two in the user's words for pull requests 88, 89 and 107 to 112, from each diff. Write
  112's together with 115's. `:30` says "Network Server Burner"; the app says "Krouton Server".

#### HELP-20: the home page and finished notes

- **Needs:** nothing. **Priority:** medium.
- `docs/index.html:29`, `:66`, `:70` (DOC-04): rescue is "next on the list" but ships, and "reads every sector back"
  isn't true for audio CDs or with Verify off.
- `ARCHITECTURE.md:35`: `DiscRepacker` is wired up.
- `dev-notes/naming-and-structure.md:3`: "A plan, not yet applied" was applied in November 2026. Its rule 2 says
  Splice; the owner chose Montage. It cites `project_history.md`, which doesn't exist.
- `dev-notes/readability-pass/README.md`: say which phases are done (pull requests 94, 95, 97, 98, 105, 106)
  and what's left; the module READMEs of phase 5 don't exist.
- `dev-notes/demo.md:36`: the warning about the pairing hint is out of date; remove it.
- `dev-notes/removed-formats.md:5`: Suite 3 checks the count, and it's 29 today.
- `dev-notes/README.md`: `expert-mode.md` and `naming-and-structure.md` have no row.

---

## Part D: if you have a burner

One sitting could settle these. Use rewritable discs where you can, and add every result to the table from
HELP-16, failures too.

| Try | It settles |
|---|---|
| Data disc with Verify on; an audio CD; an AVCHD disc in a player | HELP-16 |
| Erase a CD-RW from each of the three places | RACK-03 |
| Rip a scratched CD; swap two unnamed CDs without Scan | SND-01, FEAT-04 |
| After UX-03 is fixed: stop Duplicate to .ISO halfway, then start it again | UX-03 |
| Shrink a DVD-9 that has DTS or several subtitles, and an NTSC film | VID-02, VID-03 |
| Play one Krouton and one `genisoimage` DVD from a folder without a menu | CONF-01 |
| Linux server: burn onto an open CD-R; an empty tray; cancel halfway | SBURN-01, SBURN-06 |
| Mac server with two burners: compare the two drive lists | SBURN-05 |

Open questions 1 to 4, 8, 18, 21, 28, 30 and 31 in `open-questions.md` also wait for a drive or a player, and
question 5 for a printer that prints on discs.

## Part E: for the owner to decide

Bring a recommendation, and wait for the answer before building.

| Item | The question |
|---|---|
| ARCH-04 | Nine unused types: delete or wire in each? **By 2027-01-31.** |
| DRV-06, HELP-04 | Converted images and exports: a numbered name (our suggestion), a fixed `_Converted` name, or ask? Should exporting the same label again replace it? |
| ERR-01 | How should a set tell people about links it leaves out? |
| SBURN-01 | May a server overwrite a used rewritable disc, and who says so? It changes the protocol. |
| CONF-01 | Change the DVD layout in both writers? |
| HELP-07 | Which icon? |
| HELP-11 | English only for now, or named languages with reviewers? |
| HELP-06 | What should CI do on `main` when a newer push arrives? |
| HELP-03 | Any rule in `krouton-verify` that would be loosened |
| HELP-16 | Which features have really been tested on a drive? |

## Part F: how this was checked, and what wasn't

- Five Claude agents gathered the items at `43dde6d`; five others opened every cited line and tried to prove them
  wrong. None was thrown out, but more than half were corrected, and the corrections are in the text. They're all
  the same family of model, so a different reviewer is worth a lot.
- **Run on Linux, in scratch copies:** parts of ImageKit, VideoKit and BurnKit with a few stubs (IMG-01,
  VID-04, VID-06, ERR-01, CONF-01), the import pattern from `krouton-verify` (VFY-01), the server's tests and
  probes (CONC-01, SBURN-01), ffmpeg on test clips (VID-02, VID-03), and Python ports of the burn pool and
  label history.
- **Only read:** everything else about the app. Nobody here has run it: there was no Mac.
- **Not tried at all:** any real drive, disc or player.
- **Left out:** anything that touches security. The owner has those separately.
- **Not covered:** most medium and low findings of the deep analysis. They're still open there; DATA-02 (Empty Caches
  deletes the images of a half-burned set) is one worth a look.

**What works well, so please leave it:** `OutputFileReplacement`, `FreeFileName` and `RescueDestination`;
binding a pool ticket only when a burn starts; one deck per kind of content; the shared vectors between Swift
and Rust; and the manual's habit of saying what hasn't been tried.