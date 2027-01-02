# Deep analysis, January 2027: smaller notes and rejected candidates

Part of [`README.md`](README.md).

## Smaller observations

One line each, as the analysts wrote them. **Not checked by a second agent**: treat each as a lead.

### OpticalCore and Persistence

- Sources/Persistence/BurnJournal.swift:88: the journal is decoded as one UTF-8 string, so a single
  invalid byte (a write torn inside a multi-byte character of a title) makes interruptedJobs()
  return [] for every job from then on; split the Data on 0x0A and decode line by line (the
  torn-line test at Tests/PersistenceTests/BurnJournalInterruptedBurnTests.swift:59 covers ASCII
  only).
- Sources/Persistence/BurnJournal.swift:81 and Sources/Persistence/RunLock.swift:106: synchronize()
  and fsync() don't flush the drive's cache on macOS (that takes fcntl F_FULLFSYNC), so 'flushed to
  disk before returning' doesn't hold across a power cut on a desktop Mac.
- Sources/Persistence/RunLock.swift:45: every flock failure is reported as .anotherInstanceRunning;
  only EWOULDBLOCK means that (ENOTSUP on a network home folder would silently turn off restore and
  crash detection).
- Sources/Persistence/SessionStore.swift:157: a failed save is swallowed (no log, no retry
  scheduled, flush() returns nothing), although the comment on the next line says 'Surface this in
  your log'.
- Sources/OpticalCore/Burning/BurnPoolTickets.swift:186: DrivePoolState's four mutating methods have
  no production caller (the app uses only buildTickets and rankDrivesFastestFirst,
  StateStore+SpannedDestinations.swift:138 and :163); krouton-verify's
  BurnSetStateMachineSuite:73-131 checks this unused state machine, not BurnKit's BurnPool, and
  approvePendingTicket (:233-240) overwrites a ticket already in assignedByDriveID.
- Sources/OpticalCore/Burning/BurnPoolTickets.swift:377: commit(drive:) has no guard for a drive
  that already holds a committed disc (a second commit drops the first disc from every list) and
  silently takes waiting.first when the offered disc is gone; BurnKit/BurnPool.swift:228-229 ignores
  the Bool from offer(_:to:) before committing.
- Sources/OpticalCore/DriveCommands/SectorSource.swift:84: a CHECK CONDITION with sense key 5
  (5/64/00 on an audio track, 5/21/00 past the end) falls into the 'error without details' case as
  .unreadable, so rescue retries sectors no retry can read and the message loses the sense code it
  has.
- Sources/OpticalCore/Console/ConsoleDiscIdentifier.swift:46: a .cue that isn't UTF-8 (Shift-JIS,
  Windows-1252) isn't parsed, so the .cue's own bytes are identified and the row says Unknown; line
  47 appends the FILE name unchecked, so an absolute or ../ name is opened.
- Sources/OpticalCore/Console/ConsoleDiscIdentifier.swift:100: a PlayStation 2 CD game (a 2,048-byte
  image of 900 MB or less) is reported as PlayStation, with the PS1 advice.
- Sources/OpticalCore/Models/Tracks/StagedFileEntry.swift:88: the Joliet (64) and ISO (31) name
  limits are compared with name.count, which counts grapheme clusters; a name with emoji or
  combining marks passes the check and is still too long in UTF-16 units.
- Sources/OpticalCore/Models/Tracks/RedBookTrack.swift:141 and :147: sanitizeISRC and sanitizeMCN
  filter with isLetter and isNumber, which let non-ASCII letters and digits (an accented capital,
  Arabic-Indic or full-width digits, a fraction sign) through to the subcode fields.
- Sources/OpticalCore/Models/Formats/FormatCatalog.swift:333: the PS2 row says '(+ FreeDVDBoot ESR)'
  while ConsoleDiscIdentifier.swift:177 says Krouton doesn't apply the ESR patch; :332 names a 'GCM
  / RVZ Sector Rebuilder' that doesn't exist (.rvz is refused,
  DriveController+ImageFormats.swift:16).

### DriveKit and BurnKit

- Test gap: no test reaches startPhysicalDataBurn, pollActiveBurn, finishBurnSession,
  eraseRewritableDisc or startBatchAutoLoadMonitor
  (Sources/DriveKit/Controller/DriveController+BurnSession.swift:27); DRDevice and DRBurn have no
  seam like BurnKit's OpticalDrive, so the queue's whole burn lifecycle, where four of the findings
  sit, is untested.
- Sources/DriveKit/Controller/DriveController+BurnSession.swift:63 guards only activeBurnSession,
  and BurnCoordinator.burnOnThisMac does not check isBusy: a burn can start during an erase or other
  drive work and then shares jobStartTime, activeJobPhase and totalTargetSectors with it, against
  the class comment 'one burn, erase, rip or copy at a time'.
- Sources/BurnKit/BurnCoordinator.swift:81 queueBurnsInFlight is a Set keyed by drive: a second
  request for the same drive is refused at once and its defer removes the key while the first burn
  still runs, so isQueueBurning reads false.
- Sources/DriveKit/Images/DiscImageBurner.swift:132 the abort switch is first read after
  writeLayout: an abort that lands between waitForBlank and burn starts the write and then aborts
  it, spoiling a write-once blank that need not have been touched.
- Sources/BurnKit/BurnSetScheduler.swift:226 when the journal append for attemptStarted fails (for
  example a full disk) the claim is released and the same drive takes the same disc again: eject,
  wait for a blank, fail, with no event that names the journal as the cause.
- Sources/BurnKit/BurnSetStager.swift:72 turns a backslash in a name into '/' after
  BurnSetPlanner.swift:91 has checked for duplicates; two paths can then collapse into one,
  stageAndHash (:152-153) removes the first copy without a word, and the manifest lists both.
- Sources/BurnKit/BurnSetStager.swift:270 in .rootSHA256Sums mode (the app uses the BagIt default) a
  payload file named SHA256SUMS or krouton-set-index.json at the disc root is overwritten by the
  manifest of the same name.
- Sources/BurnKit/BurnSetPlanner.swift:89 symbolic links and empty folders are left out of a set
  without any message, so the set index gives no sign that they existed.
- Sources/DriveKit/Controller/DriveController+SectorConversion.swift:77 raw or cooked is decided by
  size % 2352 alone: a 2,048-byte-sector .bin whose size is a multiple of 301,056 bytes is cut up as
  raw sectors and reported as a successful conversion; checking the 12-byte sync at sector 0 would
  settle it.
- Sources/DriveKit/Hardware/DiscUnmounter.swift:26 has no timeout: if DiskArbitration never answers,
  openDriveForRescue never returns and the rescue's hold on the drive stays.
- Sources/DriveKit/Controller/DriveController+BurnSession.swift:308 a simulation with Verify on ends
  with the advice 'Session closed and verified against the source. The disc is ready…' although
  nothing was written.
- Sources/DriveKit/Controller/DriveController+HardwareWatching.swift:65 hardware events during drive
  work are dropped, and releaseDriveWork (DriveController+BurnPreparation.swift:123) does not
  refresh: a drive plugged in during a long conversion appears only at the next poll, up to 30 s
  later when no drive was listed.

### ImageKit

- Sources/ImageKit/StreamingFileIO.swift:120: copyRange reports a failed write with the source
  file's path (`path: url.path`), so a full scratch disk reads as "No space left on device:
  &lt;source file>".
- Sources/ImageKit/StreamingFileIO.swift:228: writeAll never ends if pwrite returns 0 (neither
  branch advances or throws).
- Sources/ImageKit/HFSImageWriter.swift:284: the copied byte count is thrown away, so a file that
  shrank after the scan keeps its old length with a zero tail; the UDF writer throws .changed
  (UDFImageWriter.swift:429).
- Sources/ImageKit/HFSImageWriter.swift:122: the HFS build truncates `output` in place and deletes
  it on failure, where the UDF build stages through OutputFileReplacement (UDFImageWriter.swift:76);
  harmless today because the only caller writes into a new temporary folder.
- Sources/ImageKit/HFSImageWriter.swift:257: a symbolic link is recorded as a file of the link's own
  size, and copyRange then follows it and copies that many bytes of the target (the UDF scan skips
  links, UDFImageWriter.swift:128).
- Sources/ImageKit/HFSImageWriter.swift:263: every resource fork is read into memory during the scan
  and held until the image is written; a CD of classic applications can be mostly resource forks.
- Sources/ImageKit/HFSImageWriter+Records.swift:44: a file's creation date is set to its
  modification date (lines 44-48 of the record, offsets 44 and 48); the real creation date is never
  read.
- Sources/ImageKit/DiscImageClassifier.swift:97: unknown track modes (MODE2/2336, CDG, CDI/2352)
  silently become AUDIO, and line 90 splits only on spaces, so a tab-separated cue sheet yields no
  tracks.
- Sources/ImageKit/UDFDescriptors.swift:345: one file entry holds at most 114 long_ads, so a single
  file above about 114 GiB fails with tooFragmented on a 128 GB BDXL (no allocation extent
  descriptor chain).
- Sources/ImageKit/UDFImageWriter.swift:443: the user-facing error text of UDFError, HFSError
  (HFSImageWriter.swift:15), ParityError and BDMVFolderCheck.problem (BDMVFolderCheck.swift:18) is
  English only; none of it is in Localizable.xcstrings, which has nine translations. Same class as
  the library text recorded under Q13.
- Sources/ImageKit/HybridImageBuilder.swift:177: when hdiutil fails, the partial image and its
  alternates are left in place (they are removed only on cancel).

### AudioKit

- Sources/AudioKit/Project/AudioProject.swift:393 (also :405, :409 and
  Render/RedBookAudio.swift:123): the inspector's cue text does not escape double quotes, and
  CDTextSanitizer turns curly quotes into straight ones
  (Sources/OpticalCore/Models/Tracks/RedBookTrack.swift:127); writeBinCue replaces them
  (Render/AudioDiscRenderer.swift:255).
- Sources/AudioKit/Project/AudioProject.swift:387: compileCueSheet leaves CATALOG out for a 12-digit
  UPC, while the export and the burn pad it to 13 digits (Render/AudioDiscRenderer.swift:194).
- Sources/AudioKit/Project/AudioProject.swift:271 and Render/AudioDiscRenderer.swift:195:
  Character.isNumber accepts full-width and other non-ASCII digits, so a UPC typed with a Japanese
  input method reaches CATALOG and the burn's catalog number as non-ASCII text.
- Sources/AudioKit/Project/AudioProject.swift:304: min(99999, serial) gives every track after serial
  99999 the same ISRC.
- Sources/AudioKit/Rip/MountedAudioCDReader.swift:177: an existing destination file is deleted
  before the rip starts and again on cancel (:228), so a canceled or failed re-rip loses the earlier
  good file; a naming pattern without [Track 01] lets tracks with the same title overwrite each
  other.
- Sources/AudioKit/Rip/AudioTagWriter.swift:101: tagging WAV, AIFF and FLAC holds about four copies
  of the file in memory (Data, [UInt8], the output array, Data): about 3 GB for a 74-minute
  single-track WAV.
- Sources/AudioKit/Rip/AudioTagWriter.swift:159 and :175: UInt32(out.count - 8) and
  replaceSubrange(4..&lt;8) trap on a .wav or .aiff shorter than 8 bytes; the public write() checks
  only the extension.
- Sources/AudioKit/Analysis/AudioAnalysisService.swift:147 against Project/AudioProject.swift:29:
  frameCount is documented as coming from the full decode, but it is the header length
  (AVAudioFile.length), the same source as the probe; TrackFeed (Render/AudioDiscMixing.swift:23)
  then pads or cuts silently if the decode disagrees or the file changed after analysis.
- Sources/AudioKit/Project/AudioProject+Layout.swift:17 and Project/AudioDiscPlan.swift:138: the
  layout arithmetic exists twice (the comment at AudioDiscPlan.swift:137 says layout() can call it);
  a change such as open question 35 has to be made in both.
- CLAUDE.md section 2 item 5 calls CrossfadeParameterMailbox lock-free; it is an unfair lock with a
  try-lock on the audio side (Sources/AudioKit/Crossfade/CrossfadeRenderMailbox.swift:107, :125): it
  never blocks the audio thread and has no data race, but it is not lock-free.
- Sources/AudioKit/Analysis/AudioAnalysisService.swift:235: the ISRC is read from ID3 only, so ISRCs
  in FLAC Vorbis comments, M4A and Broadcast Wave files are not picked up.
- Sources/AudioKit/Rip/MountedAudioCDReader.swift:84 and :101: missing TOC keys fall back to
  invented values (lead-out 333,000, start 150) that feed the MusicBrainz and AccurateRip IDs; :111
  and :117 make "Track 01 (LBA n)" and the volume name the default title and performer, which become
  file names and tags.

### VideoKit and RescueKit

- Sources/VideoKit/DVDVideoIFORelinker.swift:122: VMG_EA (0x0C) is written as the last sector of the
  whole VIDEO_TS; it is the last sector of the VMG set only (dvdauthor writes 31 where the folder
  ends at sector 18,654). Matters only to a player falling back to VIDEO_TS.BUP.
- Sources/VideoKit/OpticalDiscVolumeScanner.swift:368: `concat:` joins segment paths with `|` and
  does not check for `|` in a path (DVDVideoVOBSet.swift:80 does); the remux also cannot be stopped
  once started.
- Sources/VideoKit/OpticalDiscVolumeScanner.swift:433: hdiutil makehybrid's stderr pipe is read only
  after `waitUntilExit`, the pattern dev-notes/open-questions.md:492 records as fixed for the other
  hdiutil calls.
- Sources/RescueKit/DiscRescuer.swift:107: block bounds are divided by 2,048 rounding down, so a
  ddrescue map made with 512-byte sectors leaves sub-sector pieces marked `?` although the phase
  ends `+`.
- Sources/RescueKit/RescueMap.swift:153: ddrescue's current-status letters `F` (filling) and `G`
  (generating) make `parse` return nil, which with the first finding empties the image.
- Sources/RescueKit/DiscRescuer.swift:162: the trim phase calls `progress` once per block, so a stop
  in mid-trim saves a map without the sectors just copied (they are read again on resume; nothing is
  lost).
- Sources/RescueKit/DiscRescuer.swift:207: `copy` marks `count` sectors finished without checking
  `bytes.count == count * 2048`; one guard would keep a short read from ever being recorded as
  copied.
- Sources/VideoKit/VideoDiscPlanner.swift:113: the fill ratio is clamped to 1.0 and the target
  raised to 1,000 kbps, so a program too long for the disc shows 100 % full, not over; 9,800 kbps
  video plus 448 kbps audio (line 109) also exceeds the 9.8 Mbit/s that
  VideoDiscPlanner+ShrinkTitleSet.swift:95 respects.
- Sources/VideoKit/DVDVideoPlayAllNavigation.swift:58: a title set in the folder that TT_SRPT does
  not name, or whose IFO cannot be read, is left out of `layouts` (line 106) while its files stay,
  so later title sets get start sectors that are too small.
- Sources/VideoKit/AVCHDAuthoring.swift:105: the recording rate is video x 1.1 + audio + 640 kbps
  while the encoder's peak is video x 1.25 (line 180), so TS_recording_rate can be below the
  stream's real peak.

### Labels (LabelKit, label views and stores)

- Curved text is drawn one Character at a time in logical order, so Hebrew prints reversed and
  Arabic unjoined, including Auto Label's title
  (Sources/KroutonApp/Features/Label/DiscLabelArtworkCanvas+Elements.swift:111).
- Exports silently overwrite: an empty or non-Latin disc title always gives Krouton_Disc_Label in
  Downloads, and the label's own title is not used (Sources/LabelKit/LabelGeometry+Export.swift:31).
- Arc advances always use Helvetica Neue Bold metrics, although badges default to Monospaced and
  other designs are selectable
  (Sources/KroutonApp/Features/Label/DiscLabelArtworkCanvas+Elements.swift:115).
- Text shadow is a fixed 2 pt radius and 1 pt offset, so at print size (about 1,417 px or more) it
  is far weaker than in the preview
  (Sources/KroutonApp/Features/Label/DiscLabelArtworkCanvas+Elements.swift:39).
- At 600 or 720 dpi the kaleidoscope and adjusted gradients are still rendered at most 1,417 px and
  upscaled (Sources/LabelKit/LabelBackgroundRequest.swift:96).
- Export decodes up to an 8,192 px panorama and renders it synchronously on the main actor, and
  silently falls back to the 2,400 px preview if the file is gone
  (Sources/KroutonApp/Shell/StateAndModels/Label/StateStore+LabelExport.swift:34).
- A queued label card reports success or failure only in the Label workspace banner, which for this
  path is never cleared
  (Sources/KroutonApp/Shell/StateAndModels/Label/StateStore+LabelExport.swift:112).
- Inspector strings passed as String stay English (Rotation, Twist, Ground Curve, Crop Sky), as do
  banners and export status lines
  (Sources/KroutonApp/Features/Label/DiscLabelWorkspaceView+PlanetInspector.swift:190).
- 'Stamp Tracks' runs all of Auto Label, which also replaces the title, background and colors, not
  only the track list
  (Sources/KroutonApp/Features/Label/DiscLabelWorkspaceView+TextInspector.swift:17).
- Auto Label's straight track list has no width limit, so long titles run into the hub hole and past
  the rim (Sources/KroutonApp/Features/Label/AutoLabelStoreAdapter.swift:107).
- For a staged folder, cover art is searched beside the folder (its parent), not inside it
  (Sources/LabelKit/AutoLabelComposer.swift:133).
- The tests cover LabelGeometry.polarArcGlyphLayout, which the app does not use; the real arc layout
  and the undo store have no test in Tests/ (Sources/LabelKit/LabelGeometry.swift:20).

### App state for burning

- Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:135 - burnRemainingDiscs leaves
  phase at .finished until its Task starts; run() has no await before `phase = .running` (line 237),
  so I found no reachable double start, but setting the phase before creating the Task would make
  that certain.
- Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:69 - every image-build
  failure reports "Add files to the disc, then try again.", even when staging or hdiutil failed for
  another reason; the real error is only logged.
- Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:69 - report titles and
  summaries here and in StateStore+DestinationExecution.swift, StateStore+PhysicalBurn.swift and
  StateStore+BurnPlan.swift are English literals (about 50 by a rough grep) while
  StateStore+DiscImageSet.swift uses KroutonL10n.tr; Q13 lists app-composed sentences as done.
- Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+SectorCopyCard.swift:21 - running a queue
  card overwrites the Rescue workspace's output folder and image name, and for Duplicate Disc its
  retry passes (line 24), and does not restore them.
- Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:87 - stop() sets the
  "Stopping after the current read" status even when no rescue is running, and later progress text
  overwrites it while one is.
- Sources/KroutonApp/Shell/DestinationQueue/QueueBurnJournalWriter.swift:15 - `try? await
  journal.append(...)` (also line 28) drops journal write errors, so a burn can be missing from
  history with no sign.
- Sources/KroutonApp/Shell/StateAndModels/StateStore.swift:88 - the `redBookTracks` setter is an
  empty `set { }`; writes are discarded silently.
- Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+DiscImageSet.swift:149 - any .cdr or .dmg
  already lying beside the image path is reported as written by this run.
- Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+PlannedBurnDisc.swift:86 - a multi-disc
  Audio CD disc is planned with `files: []`, so PreparedBurnCache's source check cannot notice audio
  files re-exported in place between copies.
- Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationQueue.swift:256 -
  syncDefaultDestinationForCategory(_:taskID:) uses the live selection, not its parameters, for the
  allowed kinds; harmless today because callers set the selection first.
- Sources/KroutonApp/Shell/Services/Storage/StorageAndReset.swift:53 - isBusy does not count a
  network burn (SpoolServerClient.isSpoolingImage), and leftoverWorkFolders (line 29) treats any
  Krouton* temp folder unchanged for 10 minutes as a leftover.

### Projects, preferences, Depot, services, app shell and command line

- Sources/KroutonApp/Shell/CLI/CLIRunner.swift:166 - `span` silently drops paths that do not exist
  and still exits 0, so a typo yields a plan for fewer files (or zero discs) reported as success.
- Sources/KroutonApp/Shell/CLI/CLIRunner.swift:231 - `parseMediumToken` tests `contains("80")`
  before the 800 rule, so `--medium cd800` maps to the 700 MB CD; unknown tokens silently become
  DVD-5 (:239); version string is hard-coded at :14.
- Sources/KroutonApp/Shell/App/WorkspaceCommands.swift:51 - Open Project and New Blank Project are
  never disabled while a burn runs and ask nothing about unsaved work; `openProjectFile`
  (StateStore+ProjectOpening.swift:16) replaces the queue and every deck.
- Sources/KroutonApp/Shell/App/WorkspaceCommands.swift:233 - Erase Rewritable Disc (Quick/Full) runs
  straight from the menu with no confirmation and discards the result (`{ _ in }`); same at
  Shell/DestinationQueue/DestinationCardView.swift:202 and
  Shell/Settings/SettingsWindow+BurnersNetworkPane.swift:70.
- Sources/KroutonApp/Shell/StateAndModels/Depot/DepotFeed.swift:284 - `fetchImage` has no HTTP
  status check, no cancel, no free-space check and never compares `download.size`;
  StateStore+DepotFeed.swift:42 loads the whole feed response before the 4 MiB limit is applied.
- Sources/KroutonApp/Shell/Services/Storage/StorageAndReset.swift:29 - leftover cleanup deletes
  anything in the shared temporary folder whose name starts with `Krouton` and is older than 10
  minutes; the match is prefix-only and `isBusy` may not cover video shrink or extraction work.
- Sources/KroutonApp/Shell/Services/Storage/CloudDocuments.swift:35 - iCloud Drive availability is
  looked up once (`hasLookedUp`); signing in to iCloud later needs a relaunch because the
  identity-change notification is not observed.
- Sources/KroutonApp/Shell/Services/Storage/CloudSettings.swift:150 - the external-change handler
  ignores the change reason, so a quota violation or account change is treated like a normal server
  change.
- Sources/KroutonApp/Shell/Services/SystemSurfaces/KroutonShortcutsIntents.swift:191 - Open
  Workspace reports success even when `formatID` is unknown and nothing changed.
- Sources/KroutonApp/Shell/Services/Sound/SoundCuePlayer.swift:58 - `try? st.engine.start()` is
  followed by `play()` regardless; if the engine failed to start, AVAudioPlayerNode.play can raise
  an Objective-C exception (not confirmed on a Mac).
- Tests/KroutonAppTests/ContentKindDeckTests.swift:224 - the only test touching ProjectManifest is
  one round trip; no test or verify suite references DepotFeed/DepotDownloader,
  ProjectSourceRecord.resolveURL, CrashRecoveryController, the App Intents or CLIRunner's parsing.

### Destination rack, main workspace, phase scope

- Sources/KroutonApp/Shell/Workspace/MainWorkspaceView.swift:241 the drop-reject shake never moves:
  SwiftUI animates the offset from sin(4 pi) to sin(0), both zero; use keyframeAnimator or an
  Animatable effect.
- Sources/KroutonApp/Shell/PhaseScope/FloatingPhaseScopeView.swift:51 'Reset' (and the card menu's
  'Reset Phase Scope') stays enabled mid-burn and replaces the telemetry, losing the graph history
  and target speed.
- Sources/KroutonApp/Shell/PhaseScope/FloatingPhaseScopeView.swift:31 an idle scope still shows
  'Elapsed 00:00, mm:ss left', estimated from the blank's free sectors.
- Sources/KroutonApp/Shell/PhaseScope/PhaseScopeMiniViews.swift:257 the graph tops out at 24x (also
  the window, line 93), so a 32x to 52x CD burn is a flat line at the top.
- Sources/KroutonApp/Shell/DestinationQueue/DiscMediaPopover.swift:10 an empty slot, or an
  appendable write-once disc, is headed 'MASTERED DISC'.
- Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView+WaitingPool.swift:326 strings
  chosen by a ternary inside interpolation (also DiscMediaPopover.swift:10) are missing from the
  String Catalog, so the CI check does not see them.
- Sources/KroutonApp/Shell/Workspace/FormatChooserColumnView.swift:242 the selected format has no
  .isSelected accessibility trait; selection is color only for VoiceOver.
- Sources/KroutonApp/Shell/Workspace/FormatChooserColumnView.swift:248 a row's 'Add Destination
  Card' menu item acts on the current task, not the right-clicked row.
- Sources/KroutonApp/Shell/DestinationQueue/DestinationRackColumnView.swift:104 the Burn button
  turns into ABORT in place and aborts on one click, while the disc set sheet confirms the same
  action.
- Sources/KroutonApp/Shell/DestinationQueue/BurnSetSheetView.swift:97 'Discard Its Staged Images'
  deletes an unfinished set's images without confirmation.
- Sources/KroutonApp/Shell/DestinationQueue/DestinationCardView.swift:216 the context menu's 'Remove
  Destination Card' skips reconcileUniqueDriveAssignments, which the minus button calls.

### Settings, design system, Help

- Sources/KroutonApp/Shell/Settings/SettingsWindow+BurnServersCard.swift:227 with
  Sources/NetworkSpool/SpoolEndpointPolicy.swift:233: IPv6 literals cannot be paired. A bare fd00::1
  is cut at its first colon and refused; bracketed forms pass the check but reach NWEndpoint.Host
  with brackets or port still attached.
- Sources/KroutonApp/Resources/Manual/manual-05-krouton-server.md:23: says to click Connect for a
  nearby server; the button is Pair… (SettingsWindow+BurnServersCard.swift:204).
- Sources/NetworkSpool/SpoolServerClient+Pairing.swift:66: after the connection opens, waiting for
  the server's messages has no app-side timeout or Cancel.
- Sources/KroutonApp/Shell/Settings/SettingsWindow+AuxPanes.swift:114: notification bell and speaker
  help and VoiceOver labels are plain String literals passed as String, so they are not localized.
- Sources/KroutonApp/Shell/Settings/SettingsWindow.swift:259: the result count builds 'Categor' plus
  'y' or 'ies', which cannot be translated as a whole format string.
- Sources/KroutonApp/Shell/Help/UserManualWindowView.swift:17: a search with no match silently lists
  every chapter, and the detail keeps showing a chapter that may not match.
- Sources/KroutonApp/Shell/Settings/SettingsWindow+AuxPanes.swift:58: preset values are not
  validated; export clamps diameters (Sources/LabelKit/LabelGeometry+Export.swift:118) while the
  list still shows what was typed.
- Sources/KroutonApp/Shell/Help/TutorialOverlayView.swift:94: a step change moves no accessibility
  focus and announces nothing, so a VoiceOver user must find the card again.
- Sources/NetworkSpool/SpoolServerClient.swift:120: the Bonjour browser has no stateUpdateHandler,
  so a denied Local Network permission looks like no servers nearby.
- Sources/KroutonApp/Shell/Help/TutorialController.swift:97: grep found no test in Tests or
  KroutonVerify for TutorialController, ManualDocument.parse or splitHostPort.

### Audio CD workspace

- Undo of an edit made before analysis finished drops tag-derived album title and artist for good,
  since reapplyMeasurements does not refill them:
  Sources/KroutonApp/Features/AudioCD/AudioProjectController.swift:261.
- Row and drawer audition omit suppressedAtDiscBoundary, so the last track of a disc plays a
  crossfade that will not be burned:
  Sources/KroutonApp/Features/AudioCD/RedBook/RedBookAudioWorkspaceView+TrackRows.swift:211.
- Canvas drags allow 0.5 to 30 s of overlap
  (Sources/AudioKit/Crossfade/MontageOverlapMath.swift:338) but the burn trims to half the shorter
  track; the editor shows and auditions the untrimmed value.
- Features/ calls NSApp.activate, against the pure-SwiftUI rule; Suite 2 looks for
  NSApplication.shared only and misses it:
  Sources/KroutonApp/Features/AudioCD/Montage/MontageWorkspaceView.swift:107.
- While one row auditions, pressing play on another only stops it; a second click is needed:
  Sources/KroutonApp/Features/AudioCD/Montage/MontageAudioAuditioner.swift:69.
- CD-Extra room line says "of 80 minutes" even when a 74 or 90 minute disc is selected:
  Sources/KroutonApp/Features/AudioCD/RedBook/CDExtraDataSessionView.swift:20.
- Footer plural is built by interpolating "s", which cannot be localized properly:
  Sources/KroutonApp/Features/AudioCD/RedBook/RedBookAudioWorkspaceView+Footer.swift:36.
- "Sum peak" readouts are unlocalized literals shown in the header status line:
  Sources/KroutonApp/Features/AudioCD/Montage/MontageWorkspaceView.swift:71.
- Photo parser strips trailing and leading periods from titles ("HUMBLE.", "...And Justice for
  All"): Sources/KroutonApp/Features/AudioCD/TrackTitles/CaseTrackListParser.swift:335.
- A song title such as "5:15" with no printed length is read as a length and the track is dropped:
  Sources/KroutonApp/Features/AudioCD/TrackTitles/CaseTrackListParser.swift:111.
- MP3 CD preview does not apply uniqueName, so duplicate titles show identical names that the disc
  will not have: Sources/KroutonApp/Features/AudioCD/CarAudio/CarSafeAudioWorkspaceView.swift:130.
- The floating montage window silently falls back to transition 1 when its track is removed or
  becomes last: Sources/KroutonApp/Features/AudioCD/Montage/MontageFloatingWindowView.swift:19.

### Copy and Rip, Data, Depot, Inspector, Retro and Video workspaces

- Sources/KroutonApp/Features/DiscImageInspector/DiscImageInspectorWorkspaceView.swift:248 an .iso
  or .img gets the button "Convert to .DMG" but StateStore+ImageTools.swift:42 wraps it into
  .bin/.cue (medium, high confidence).
- Sources/KroutonApp/Features/DiscImageInspector/DiscImageInspectorWorkspaceView.swift:120 switching
  images during Verify shows the first image's SHA-256 and summary under the second; the task is
  never canceled or checked.
- Sources/KroutonApp/Features/Retro/RetroConsoleWorkspaceView.swift:93 offers .bin to .iso for
  PS1/Saturn discs; DriveController+SectorConversion.swift:86 keeps 2,048 bytes per sector, losing
  CD audio and Mode 2 Form 2 data, and replaces the staged entry.
- Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView.swift:247 a dragged icon is saved as
  96 plus the drag distance, not where it was dropped; after reopening, the stage ignores saved
  positions.
- Sources/KroutonApp/Features/Data/DataAndArchivalWorkspaceView.swift:38 the Finder tab index is
  @State 0 and set only by onChange, so returning to the view shows the list while Customize Finder
  Layout stays ticked.
- Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView.swift:38 sorting by Date Modified or
  Created sorts by name; Group By and the date column toggles change nothing on the stage.
- Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:100 takes
  MusicBrainz media.first, so disc 2 of a set gets disc 1's titles; match the medium by disc ID.
- Sources/KroutonApp/Features/Video/VideoAuthoringWorkspaceView.swift:100 tells users to click a
  "Mux & Chapters pill" that does not exist, and line 99 invites any video though only authored
  folders burn.
- Sources/KroutonApp/Features/Depot/DepotWorkspaceView.swift:68 says "SHA-256 Verified" over
  Internet Archive results with no checksum; a failed search (StateStore+InternetArchive.swift:92)
  gives only a VoiceOver announcement.
- Sources/KroutonApp/Features/Depot/DepotHeroBannerView.swift:200 multi-gigabyte downloads have no
  Cancel button.
- Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView+ColumnAndGallery.swift:47 lists the
  selected folder synchronously in body on each redraw and silently shows only 80 items.
- Sources/KroutonApp/Features/Data/Finder/FinderDiscStageView+CellsAndMenus.swift:221 tags, comments
  and drag offsets are keyed by file name, so same-named staged items share them.

### NetworkSpool (the app side of Krouton Server)

- Sources/NetworkSpool/SpoolServerClient+Pairing.swift:17: the pre-check uses the default policy
  (SpoolEndpointPolicy.swift:237), which refuses 100.64/10, while the client's own policy allows it
  (SpoolServerClient.swift:60); a server on a tailnet address cannot be paired by address, so the
  allowance is unreachable.
- Sources/NetworkSpool/SpoolServerClient+Events.swift:110: "burned and verified" (also :151) is
  shown even when the card turned verification off or asked for a simulation
  (StateStore+NetworkBurn.swift:77-78 passes both).
- Sources/NetworkSpool/SpoolServerClient+Burn.swift:160: `attempt < 6` counts drops over the whole
  upload and never resets after progress, so a long upload fails on its sixth drop even if every
  resume advanced.
- Sources/NetworkSpool/SpoolServerDirectory.swift:130: a stored list that does not decode reads as
  "no servers" rather than unreadable, so the next save overwrites it.
- Sources/NetworkSpool/SpoolClientIdentity.swift:123: any lookup result other than success (not only
  "not found") creates a second TLS key under the same tag; at :46 a stored identity that does not
  parse ends in errSecDuplicateItem on every call.
- Sources/NetworkSpool/SpoolServerClient+Pairing.swift:98: pairingDecision is one slot; a second
  pair() while a prompt is up overwrites the continuation (never resumed, its connection stays
  open), and a failing pairing (:45) answers "no" on the other pairing's prompt.
- Sources/NetworkSpool/SpoolServerClient+Burn.swift:139: one uploadWaiter and one telemetryTarget
  (:99); a second burnImage before the first ends overwrites both and the first continuation is
  never resumed. The client does not refuse a second burn.
- Sources/NetworkSpool/SpoolServerClient+Burn.swift:67: bundle(folder:to:) is called without
  isCancelled; a folder is copied whole into the temporary directory, then hashed, then uploaded
  (three reads and one write) with no progress or cancel; forImage (SpoolServerConnection.swift:299)
  has neither.
- Sources/NetworkSpool/SpoolServerClient.swift:253: when the event stream fails, the session is
  dropped without closing the connection or canceling the pinger; the old pinger then pings the next
  session (:225), so pingers add up across reconnects.
- Sources/NetworkSpool/SpoolSecureTransport.swift:9: the comment cites "open question #9" for the
  unchecked capabilities; question 9 is the unused-code triage.
- Sources/NetworkSpool/SpoolServerClient+Burn.swift:95: an unknown serverID falls back to the first
  paired server (the card does the same, DestinationRackColumnView.swift:208), so a card whose
  server was forgotten burns on another server instead of failing.

### Swift client against Rust server, line by line

- krouton-server/crates/krsp/src/manifest.rs:254 - Rust ManifestOffer::decode ignores the header
  flags; Swift requires `h.flags == 0` (Sources/NetworkSpool/SpoolTransferManifest.swift:186).
- krouton-server/crates/krsp/src/json.rs:88 - as_u64 takes 9007199254740993 and returns
  9007199254740992 (probe), and json.rs:126 writes u64::MAX as 18446744073709552000; numbers above
  2^53 are rounded, not refused, and no vector covers them.
- Sources/NetworkSpool/SpoolControlMessages.swift:334 - Swift limits text to 256 grapheme clusters
  (`text.count`) on decode only; Rust limits 256 scalars (krsp/src/control.rs:594) in both
  directions.
- Sources/NetworkSpool/SpoolTelemetry.swift:19 - `batchId` is a UUID in Swift; Rust writes any job
  id string (krsp/src/telemetry.rs:64, its own test uses "J"), so a non-UUID job gets no progress
  display and no error.
- krouton-server/crates/server-core/src/backend/probe.rs:28 - the server's fit rule checks size
  against families and free space only; the Swift rule
  (Sources/NetworkSpool/SpoolControlMessages+DriveFit.swift:62) also checks `needs` and the disc
  family in the tray. The harness comment "by the same rule"
  (VerifyHarness+KroutonServerControlChannelChecks.swift:57) overstates, and no vector covers the
  rule.
- Sources/ImageKit/UDFImageWriter.swift:129 - the Swift writer keeps names as the file system
  returns them, while the bundle path forces NFC
  (Sources/NetworkSpool/SpoolBundleWriter+Folder.swift:43); the same folder mastered on the Mac and
  on the server can differ in name bytes and order.
- krouton-server/crates/server-core/src/disc/mod.rs:8 - the general data profile (ISO 9660 + Joliet
  + UDF 2.01) has no hash vector; only the Blu-ray and DVD-Video images are pinned.
- krouton-server/crates/krouton-server/src/serve.rs:145 - the TXT record is built by hand here and
  again in TxtHints::to_pairs (krsp/src/discovery.rs:22); two encoders for one record.
- krouton-server/crates/krouton-server/src/serve.rs:15 - the comment names `SpoolRemoteNodeClient`,
  which is not the client's name now; the 20 s ping and 70 s idle limit themselves agree.
- Sources/KroutonVerify/KroutonServer/VerifyHarness+KRSPGoldenVectorSuite.swift:8 - says an
  independent Python implementation produced the golden file; the file's own header says it is
  hand-maintained with no generator checked in.
- Sources/NetworkSpool/SpoolServerClient+Burn.swift:153 - a failed or short read is zero-filled by
  the connection and ends as "The file changed while it was being uploaded", which hides a read
  error.
- Sources/NetworkSpool/SpoolControlMessages.swift:237 - if JSON encoding fails the client sends
  `{}`; the server answers with a job-less BadRequest, the hang path of finding 3.

### The krsp crate (protocol)

- krouton-server/crates/krsp/src/frame.rs:308 - `FrameDecoder::push` returns only the error when a
  later header in the same read is bad, dropping whole frames already decoded in that call (seen in
  40 fuzz streams); connection.rs:181 then closes, so a final valid message before garbage is never
  handled.
- krouton-server/crates/krsp/src/json.rs:262 - the depth check is `depth > MAX_DEPTH`, so 17 nested
  arrays are accepted although the limit is documented as 16.
- krouton-server/crates/krsp/src/json.rs:333 - `1e400` parses to infinity and is kept as a Number;
  `write_number` (:190) would print it as `null`.
- krouton-server/crates/krsp/src/bundle.rs:381 - one zero block ends the archive and any bytes after
  it are ignored, so trailing data in a bundle is never checked (it is still covered by the manifest
  hash).
- krouton-server/crates/krsp/src/bundle.rs:398 - a type '0' entry named `dir/` with data is returned
  as file `dir` (the trailing slash is trimmed at :408) rather than refused.
- krouton-server/crates/krsp/src/manifest.rs:86 - `image_bytes` multiplies unchecked; it panics in
  debug for `TransferManifest::new(2448, 1, u64::MAX, [])`. Not reachable from the wire today, but
  the constructor is public.
- krouton-server/crates/krsp/src/telemetry.rs:73 - `c2Errors` is always 0 and `etaSeconds` is 0 when
  unknown (session.rs:222 passes None), so a reader cannot tell 'zero' from 'not measured'; the app
  does not show either field yet.
- krouton-server/crates/krsp/src/lease.rs:1 - 154 lines with no caller and no test;
  `TelemetryConflator` (telemetry.rs:81), `TxtHints` (discovery.rs:34) and `evaluate_host`
  (endpoint.rs:166) are also unused by the server.
- krouton-server/crates/krouton-server/src/serve.rs:146 - the Bonjour TXT record is built by hand
  while `krsp::discovery::TxtHints` defines the same keys, giving two definitions that can drift.

### server-core (sessions, jobs, store)

- krouton-server/crates/server-core/src/jobs/client_actions.rs:41: `cancel` reads the state, drops
  the lock, then sets Canceled unconditionally. A queued job the drive worker takes in between
  (burning.rs:27) is reported canceled while it burns, and flips back to Burning at the next
  progress update (burning.rs:61). The window is microseconds.
- krouton-server/crates/server-core/src/jobs/mastering.rs:64: the success branch never looks at the
  cancel flag, so a cancel acknowledged (client_actions.rs:27-30) after the builder's last check
  still queues and burns the disc.
- krouton-server/crates/server-core/src/fsutil.rs:61: `write_atomically` uses one fixed temporary
  name (`job.tmp`), and `save_job` runs outside the state lock (events.rs:130, burning.rs:34). Two
  threads saving one job share that file and can leave the older state, or mixed bytes, in job.json.
- krouton-server/crates/server-core/src/jobs/model.rs:97: a spool directory without a readable
  job.json is skipped at load and never pruned (for example after a crash between submission.rs:90
  and :108, or when `remove_dir_all` fails part-way at jobs.rs:178 and the job is forgotten anyway).
- krouton-server/crates/server-core/src/session.rs:465: a failed extent write drops the upload but
  leaves the job Receiving with the message "Uploading"; it is not marked Failed and stays until
  pruned.
- krouton-server/crates/server-core/src/fsutil.rs:47: `parse_df` takes the fourth
  whitespace-separated column. A device name containing a space (a network share on macOS) shifts
  the columns, giving a wrong figure or None, and None refuses every upload as 0 MB free
  (submission.rs:86).
- krouton-server/crates/server-core/src/jobs/events.rs:133: a job's event is computed under the lock
  but sent after `save_job`. With `resend_queue_positions` (events.rs:137-151) on another thread, an
  older snapshot (Receiving) can reach the app after a newer one (Queued).
- krouton-server/crates/server-core/src/jobs.rs:158: pruning and the pairing window
  (pairing_window.rs:67) use wall-clock time. On a Pi without a clock chip, a forward step after
  time sync closes an open window or prunes a minutes-old interrupted upload.
- krouton-server/crates/server-core/src/jobs/model.rs:113: after a restart, a job queued for a drive
  id that no longer exists stays Queued with no worker, and prune never removes Queued jobs
  (jobs.rs:157-163).

### server-core (burn backends and disc mastering)

- krouton-server/crates/server-core/src/backend/windows.rs:271: the Windows backend never uses
  `o.speed` (the script at windows.rs:23-30 has no speed parameter), so a chosen write speed is
  dropped without a message; Linux and macOS pass it on.
- krouton-server/crates/server-core/src/backend/tool.rs:66: run_captured has no time limit, and the
  probe before every burn (jobs/burning.rs:98) runs it where the cancel flag is not looked at; a
  status tool that hangs holds the drive worker.
- krouton-server/crates/server-core/src/backend/tool.rs:50: once the child has exited, the reader
  threads are joined without a cancel check; a helper process that inherited the pipes would block
  the worker for good.
- krouton-server/crates/server-core/src/disc/iso.rs:135: path-table directory numbers stop at 65,535
  (`unwrap_or(u16::MAX)`) while a bundle may hold 250,000 entries (extract.rs:17); past that, parent
  numbers in the ISO 9660 and Joliet path tables are wrong without an error. UDF is not affected.
- krouton-server/crates/server-core/src/disc/iso.rs:278: a file whose extension has 30 or more
  characters gets a 1-character stem plus 30 extension characters, 31 in all, one over the 30 the
  function's own limit allows.
- krouton-server/crates/server-core/src/disc/tests.rs:450: the 4 GiB test plans a layout and counts
  extents but never builds or reads a multi-extent file. I built one (1 GiB + 6 KiB with markers
  across the extent boundary) and 7z read it back with the same SHA-256, so it works today but is
  unpinned (adds to ARCH-06).
- krouton-server/scripts/check_disc_images.py:49: the ISO 9660 mount check compares only the number
  of entries and the sorted contents, so wrong or swapped ISO names would pass; and line 21 checks
  three fixed small trees only.
- krouton-server/crates/server-core/src/disc/tree.rs:141: VIDEO_TS and BDMV are matched in any
  letter case, but UDF records the folder's own spelling (tree.rs:111), so a folder named video_ts
  becomes a DVD-Video disc whose UDF side has a lower-case folder name.
- krouton-server/crates/server-core/src/jobs/burning.rs:133: a test burn (simulate) that ends Done
  deletes the staged image like a real burn, so the real burn needs a new upload.
- krouton-server/crates/server-core/src/backend/macos.rs:109: the write and verify stages are
  recognized by English words in hdiutil's MESSAGE lines ("Verif", "Writing", "Burning"); if those
  lines are localized, the progress bar runs 0 to 80% twice.
- krouton-server/crates/server-core/src/backend/linux.rs:46: two `drive =` lines that name one drive
  by different paths (/dev/sr0 and /dev/cdrom) give two drive workers for one burner; nothing
  resolves or de-duplicates the paths.
- krouton-server/crates/server-core/src/backend/linux.rs:89: checked and found fine: xorriso's help
  says of -dummy "Refuse if medium cannot simulate", so a test burn on DVD+R or BD does not turn
  into a real one.

### Server binary, installers and operations

- Packaging/Homebrew/Formula/krouton.rb:15: `install_symlink "Krouton" => "krouton"` likely replaces
  the binary with a self-link on case-insensitive APFS; line 14 also omits the SwiftPM resource
  bundle.
- krouton-server/deploy/windows/install.ps1:40: the task runs cmd.exe; if Stop-ScheduledTask leaves
  the child server running, the upgrade copy (line 26) and documented restarts fail. Windows and
  macOS logs never rotate.
- krouton-server/deploy/linux/krouton-server.service:21: DeviceAllow=block-sr is resolved at unit
  start; a USB burner whose sr driver loads later may be blocked (check on a Pi).
- krouton-server/crates/server-core/src/jobs.rs:70: drives are discovered once at startup, so a
  hot-plugged burner needs a restart, while `check` already shows it.
- krouton-server/crates/krouton-server/src/main.rs:114: `init --name '#1'` writes an unloadable
  server.conf, and later `init` keeps it (reproduced).
- krouton-server/crates/krouton-server/src/main.rs:223: the error points to `krouton-server check`
  to see whether the service runs, but `check` never tests that.
- krouton-server/crates/krouton-server/src/serve.rs:30: accept errors `continue` without backoff or
  log, so a persistent EMFILE spins a core.
- krouton-server/crates/krouton-server/src/serve.rs:164: the Bonjour child is never watched;
  "advertising" is logged even if it exits at once, and it is not restarted.
- .github/workflows/krouton-server.yml:81: `build` needs only `lint`, so downloadable binaries are
  produced when tests fail.
- .github/workflows/krouton-server.yml:25: actions pinned by tag or branch, no `permissions:` block,
  no cargo audit, and no job for the declared rust-version 1.88.
- krouton-server/README.md:25: Synology, Unraid and TrueNAS are listed as supported, but install.sh
  needs useradd, systemd and apt or a manual tool install; no service setup is documented for them.

### Experiment: the server's disc images read back with independent tools

- krouton-server/crates/server-core/src/disc/mod.rs:154: the integrity descriptor's directory count
  leaves out the root (udfinfo: numdirs=0 for an empty disc; mkudffs writes 1 for a volume holding
  only the root). repro/minor-notes.sh item 1.
- krouton-server/crates/server-core/src/disc/iso.rs:174: the Joliet volume name is cut at 16 UTF-16
  units even inside a surrogate pair; label 'ABCDEFGHIJKLMNO' + U+1F4BF leaves a lone d8 3d at the
  end of the field. File names replace such characters with '_' (iso.rs:296); the label does not.
- krouton-server/crates/server-core/src/disc/iso.rs:135: with more than 65,535 directories the ISO
  path table's 16-bit parent number saturates without a message: record 70003 'CHILD' points to
  'D65532' instead of 'D69999' (repro/path-table-over-65535-dirs.sh). Directory records stay right,
  so xorriso, 7-Zip and isovfy notice nothing.
- krouton-server/crates/server-core/src/disc/iso.rs:286: ISO 9660 collision names use '~' (CASE~1,
  LONGFI~1.TXT;1), which is not a d-character; isovfy, xorriso and pycdlib accept it.
- krouton-server/crates/server-core/src/disc/layout.rs:63: the ISO 9660 tree is written at any depth
  (deep/ gives paths 13 levels deep; the format allows 8) with no notice; every reader I tried
  accepted it.
- krouton-server/crates/server-core/src/disc/iso.rs:278: an extension of 30 or more characters gives
  a level 2 name of 31 characters ('A.ABCDEFGHIJKLMNOPQRSTUVWXYZ0123;1'); the limit is 30.
- krouton-server/crates/server-core/src/disc/layout.rs:67: on a disc whose files are all empty (or
  that has none), 7-Zip reports 'Headers Error' although extraction is right: the ISO and Joliet
  directories sit between the last UDF structure and the end anchor. Its heuristic, not a format
  error; one non-empty file makes it go away.
- krouton-server/crates/server-core/src/disc/layout.rs:106: image lengths are not whole ECC blocks
  (video-dvd 2865 sectors, bdmv 1326). If a drive pads the last block, the second anchor is no
  longer at the last sector and only the one at 256 is at a standard place. Needs a burner to
  confirm.
- krouton-server/crates/server-core/src/disc/udf.rs:347: in the Blu-ray profile one file over about
  114 GiB is refused ('A file is too large for one disc entry', tried with a sparse 115 GiB stream);
  this is the writer's limit of one block of extents, not the format's, and only matters on 128 GB
  BDXL.
- krouton-server/crates/server-core/src/disc/iso.rs:82: all directory extents of a namespace are
  built in memory before image.rs:104 writes them; 70,000 directories gave a peak of 187 MiB and a
  560 MiB image (8 KiB per directory across UDF, ISO 9660 and Joliet).
- krouton-server/crates/server-core/src/disc/request.rs:75: a label with no ASCII letters or digits
  ('ÄÖÜ', Japanese) becomes the ISO 9660 volume name KROUTON; the UDF and Joliet names keep the
  label.

### krouton-verify

- Sources/KroutonVerify/VerifyFunctionLengthScanner.swift:7 exempts computed bodies although
  CLAUDE.md caps them at 200 lines; DestinationCardView.swift:32 `body` is about 192 lines with no
  gate.
- Sources/KroutonVerify/SourceRules/VerifyHarness+ShellAndFeaturesHygieneSuite.swift:74 counts the
  empty piece after the final newline, so the effective ceilings are 399/499; line 79 also applies
  400 to all app files and 500 to Kit views, unlike CLAUDE.md.
- Sources/KroutonVerify/Formats/VerifyHarness+AVCHDSuite.swift:36 returns silently without the env
  vars and the suite still prints PASS; VerifyHarness+HFSSuite.swift:9 says the image is read back
  by check-hfs-image.py, which only CI runs.
- Sources/KroutonVerify/Domain/VerifyHarness+CueSheetCompilerSuite.swift:28 recomputes the CRC with
  the function that built the pack; MontageOverlapSuite.swift:14 only asserts non-zero; no test
  asserts the 0xCE3C check value documented at CDTextBlockCompiler.swift:158.
- Sources/KroutonVerify/Domain/VerifyHarness+DiscSpanningSuite.swift:17 repeats Suite 14 almost line
  for line, and lines 133-182 repeat Suite 17's stager and replay checks, although
  AudioSpanningSuite.swift:72 says things are checked once.
- .github/workflows/ci.yml:34 and :36 run every suite twice (swift test, then krouton-verify);
  Sources/KroutonVerify/main.swift:8 takes no argument to run a single suite.
- Sources/KroutonVerify/SourceRules/VerifyHarness+PortableCoreSuite.swift:17 does not catch
  `Process.run(`, NSEvent or NSCursor; the iPadOS CI build is the real backstop.
- Sources/KroutonVerify/Domain/VerifyHarness+MasteringDomainModelsSuite.swift:107 uses the fixed
  temp folder KroutonPhaseAVerify and never removes it.
- Sources/KroutonVerify/Formats/VerifyHarness+PublishedFormatsSuite.swift:47 checks only the depot
  feed schema's $id; no feed value is compared with the schema.
- Sources/KroutonVerify/KroutonServer/SpoolReferenceNode.swift:43 never enforces the credit window,
  so a sender ignoring credit would pass; the Rust pipeline receiver
  (krouton-server/crates/krsp/src/pipeline.rs, handle_frame) does not enforce it either, so the
  double is faithful to it.

### Unit tests

- Tests/VideoKitTests/VideoDiscPlannerTests.swift:21 - the target's only planner-budget assertion is
  `XCTAssertFalse(String(describing: result).isEmpty)`, which cannot fail.
- Tests/ImageKitTests/HybridImagePlannerTests.swift:34 - the whole planner test asserts one
  constant, `plan.pvdSectorLBA == 16`; only Suite 5 checks the layout.
- Tests/RescueKitTests/RescuePolicyTests.swift:19 - two assertions for the whole policy;
  DiscRescuer's bad-sector retry and skip path has no XCTest, only Suite 34.
- Tests/ImageKitTests/HFSImageWriterTests.swift:24 - asserts only the file count (600); no file over
  32 MB (the IMG-01 crash) and no look at the image bytes.
- Tests/LabelKitTests/LabelGeometryTests.swift:20 - checks a pixel size and a glyph count, not one
  glyph position or angle; LabelGeometry+VectorShapes.swift (388 lines) has no XCTest reference.
- Tests/PersistenceTests/RunLockTests.swift:3 - 12 test files carry an `#else` XCTest shim built on
  precondition that lacks XCTAssertNil, XCTUnwrap and XCTAssertThrowsError, so that branch could not
  compile the suite; it is dead code.
- Tests/OpticalCoreTests/WorkflowCatalogClaimsTests.swift:18 - the file is named
  WorkflowCatalogClaimsTests but the class is FormatCatalogClaimsTests, and it only checks that
  three phrases are absent.
- Tests/AudioKitTests/SavedProjectRangeTests.swift:108 - accepts an album 'as an older build saved
  it' without newer fields, while Tests/AudioKitTests/AudioProjectPersistenceTests.swift:23 says a
  saved album lacking a field is refused; two policies are pinned.
- Tests/KroutonAppTests/UndoKeepsAnalysisTests.swift:11 - a private writeWAV repeats
  WAVFixtures.writeTone (Tests/KroutonAppTests/WAVFixtures.swift:8) and TestSignal.writeWAV
  (Tests/AudioKitTests/ScalarDSPReference.swift:155).
- Tests/KroutonAppTests/HapticPulseTests.swift:10 - changes `HapticPulse.shared.isEnabled`, a
  process-wide singleton, so the result depends on test order if another test reads it.
- Tests/BurnKitTests/BurnSetStagerTests.swift:37 - pins `%25` in the BagIt manifest (right for RFC
  8493); nothing pins the SHA256SUMS text from Sources/OpticalCore/Spanning/SpanManifest.swift:163,
  where CORE-01 sits.
- Tests/KroutonVerifyTests/KroutonVerifyTests.swift:18 - `swift test` already runs all 40 suites,
  then .github/workflows/ci.yml:36 runs them a second time in the same job.

### Build, CI, scripts, Xcode host

- Scripts/build-manual.py:229 matches shortcuts by substring: 13 of 48 (including ⌘S, ⌘O, ⌘B) would
  still pass if only a longer combination stayed documented; line 218 reads only
  WorkspaceCommands*.swift.
- .github/workflows/ci.yml:215 a failed outskirts scan leaves an empty CSV, and the summary reports
  "0 findings" (reproduced with an empty file).
- .github/workflows/krouton-server.yml:30 clippy runs only on Ubuntu, so cfg(windows) and cfg(macos)
  code is never linted, although CLAUDE.md says Linux, macOS, Windows and ARM.
- .github/workflows/ci.yml:10 neither workflow sets timeout-minutes or a concurrency group, so a
  hung test holds a runner for the default six hours.
- .github/workflows/ci.yml:81 ffmpeg, libbluray and xcodegen (line 125) come unpinned from Homebrew.
- Scripts/bundle-app.sh:137 the smoke test runs only `--version` on the build machine, so it cannot
  detect resources that are unreachable on another Mac.
- Scripts/agent-worktree.sh:35 `branch -D` drops unpushed commits of a clean worktree, and with a
  different AGENT_PREFIX it silently leaves the branch behind.
- XcodeHost/Widgets/KroutonBurnLiveActivity.swift:28 `Date()...end` traps once expectedEnd is in the
  past; not compiled today.

### Documentation and the manual

- Sources/KroutonApp/Resources/Manual/manual-05-krouton-server.md:30 says Speed works as for a local
  burner; manual-04-burners.md:9 and the code say a server card has no speed setting.
- SECURITY.md:33 says bad bundles are refused "before extracting anything";
  krouton-server/crates/server-core/src/extract.rs:67 checks and writes entry by entry in one pass,
  so earlier files are already written when a later name is refused.
- Sources/KroutonApp/Resources/depot-snapshot.json:582 tells users Krouton can't burn a two-session
  .cdi yet; manual-07-video-and-more.md:50 and DriveController+DiscJugglerBurn.swift say it does.
- README.md:43 lists the gates without check-spelling.py, which CI runs; a newcomer following README
  can fail CI.
- CONTRIBUTING.md:108 omits the pairing vector command (KRSP_WRITE_PAIRING_VECTORS) that CLAUDE.md
  and krouton-server/README.md list.
- dev-notes/open-questions.md: the summary table stops at 31 while entries run to 35 (heading at
  line 518 onward).
- dev-notes/naming-and-structure.md:3 still says the plan is not applied and dev-notes/README.md
  does not index it; a dry run of apply-renames.py shows 0 rows left to apply.
- Sources/KroutonApp/Resources/Manual/manual-10-troubleshooting.md:22 says burn staging is in the
  Caches folder; the code uses FileManager.temporaryDirectory (StateStore+BurnInput.swift:79).
- Sources/KroutonApp/Resources/Manual/manual-03-audio-cds.md never mentions the 4-second minimum
  track length that AudioDiscRenderer.swift:222 enforces.
- Sources/KroutonApp/Resources/PrivacyInfo.xcprivacy:11 declares no system boot time reason although
  LabelWorkspaceStore.swift:42 uses systemUptime (Apple does not enforce this for macOS-only apps).
- PENDING_INTEGRATION.md:32: Suite 28 does not check dates, so the 2027-01-31 decide-by date will
  pass silently.
- Sources/KroutonApp/Resources/Manual/manual-05-krouton-server.md:22 says to run `krouton-server
  pair` without saying that on Linux it must run as the service user.

### Architecture and product

- StateStore is 24 files, 4,210 lines, about 139 functions and 100 stored properties; 87 of 186 app
  files name it, its init reads UserDefaults and starts CloudSettings, and 4 of 48 app test files
  construct one (Sources/KroutonApp/Shell/StateAndModels/StateStore.swift:248). First safe step:
  move disc preparation out of runPhysicalBurn behind a protocol
  (Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+PhysicalBurn.swift:202).
- DriveController is 15 files, 3,014 lines and about 104 functions; CLAUDE.md says DriveKit never
  imports UI frameworks, yet three files import SwiftUI and Combine with no use my search could
  find, and Suite 1 does not check it (Sources/DriveKit/Controller/DriveController.swift:11).
- Typed errors (open question 13): library modules hold 18 errorDescription implementations plus
  English payload strings such as .unavailable("The drive is in use...")
  (Sources/DriveKit/Hardware/MMCDirectAccess.swift:123) and refuse("...")
  (Sources/VideoKit/DVDVideoIFORelinker+Tables.swift:92). Sketch: each error exposes a stable key
  and typed arguments defined in OpticalCore; the app maps key to a catalog format string;
  extract-strings.py collects the keys.
- iPad readiness: KroutonApp is one target depending on all ten modules (Package.swift:46), so no
  view and not the network-burn flow
  (Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:35) can be reused.
  First step: a portable UI target for pairing, server jobs and the label designer, added to Suite
  31.
- KroutonShortcutDiscMedium repeats SpanningDiscMedium's ten raw strings and silently falls back to
  DVD-5 if one drifts; no test pins them
  (Sources/KroutonApp/Shell/Services/SystemSurfaces/KroutonShortcutsIntents.swift:38).
- Version facts live in five places: CLI 1.0.0 (Sources/KroutonApp/Shell/CLI/CLIRunner.swift:14),
  Scripts/bundle-app.sh:17, XcodeHost/project.yml:24, five module constants of 0.1.0-alpha.1
  (Sources/ImageKit/HybridImagePlanner.swift:58) and the server's 0.2.0
  (krouton-server/Cargo.toml:16).
- BurnTelemetry's default initializer supplies values that look measured: 359,847 sectors, 98%
  buffer, '780 nm IR' (Sources/OpticalCore/Models/Drives/BurnTelemetry.swift:131). Zero and empty
  defaults would be safer.
- The server's Data profile (ISO 9660 + Joliet + UDF 2.01,
  krouton-server/crates/server-core/src/disc/tree.rs:14) has no Swift twin, so the same folder
  burned locally and on a server gets different file systems; worth a line in the manual.
- Idea, M: a `krouton-server status` subcommand or read-only status page; today the commands are
  init, run, pair, clients, unpair and check (krouton-server/crates/krouton-server/src/main.rs:59).
  Value: see queue and drive state on a headless Pi without the Mac app.
- Idea, L: secure ripping. Rips read the AIFF files macOS mounts
  (Sources/AudioKit/Rip/MountedAudioCDReader.swift:84) and check AccurateRip afterwards; the MMC
  layer (Sources/DriveKit/Hardware/MMCDirectAccess.swift:101) could add READ CD with C2 pointers,
  drive offset correction and re-reads of tracks that mismatch.
- Idea, M: cue sheet import into the Audio CD editor. Export exists
  (Sources/AudioKit/Project/AudioProject.swift:367); I found no import of track order, gaps, ISRC
  and CD-Text from a .cue into AudioProject.
- Idea, M: M-DISC recovery data needs Homebrew's par2
  (Sources/ImageKit/ParityRecoveryWriter.swift:13); a built-in PAR2 writer would make the archival
  format work on a fresh Mac and remove one Process call.

### Concurrency lens

- krouton-server/crates/server-core/src/jobs/events.rs:120-134: `job.json` is written after the lock
  is released, so two threads updating one job could leave the older state on disk; narrow, not
  reproduced.
- krouton-server/crates/server-core/src/backend/tool.rs:48-52: after the tool exits, its reader
  threads are joined with no cancel check, so a grandchild holding the pipe open would block the
  drive's worker.
- krouton-server/crates/server-core/src/jobs/burning.rs:122-131: the final state is published before
  the cancel flag is removed and nothing is notified afterward; a folder job resubmitted in that gap
  may wait for the next wake-up.
- Sources/BurnKit/BurnPowerAndBandwidthArbiter.swift:167: `waiters[drive] = resume` would drop an
  earlier continuation for the same drive without resuming it; the current scheduler never makes two
  requests for one drive.
- Sources/NetworkSpool/SpoolServerClient+Pairing.swift:97-100: the pairing continuation has no
  cancellation handler, and a second `pair()` overwrites the first one unresumed (near SET-05).
- Sources/DriveKit/Burning/BurnFolderStager.swift:33-38: cancellation is checked only between staged
  items, so Abort waits for a whole folder when it must be copied rather than cloned (documented in
  the code).
- Sources/DriveKit/Controller/DriveController+MultiCopyRuns.swift:52-59: the one-second Auto-Load
  tick calls the synchronous `refreshDrives()` on the main actor even while another burn runs, which
  the other polling paths skip.
- Sources/Persistence/SessionStore.swift:157-159: a failed flush keeps the pending session but
  schedules no retry, so it is written only at the next change.
- Sources/KroutonApp/Shell/StateAndModels/Workspaces/AVCHDController.swift:49: every progress
  callback starts its own main-actor task with no throttling.
- Sources/KroutonVerify/SourceRules/VerifyHarness+ModulesAndBannedSymbolsSuite.swift:50: the ban
  covers `@unchecked Sendable` and `nonisolated(unsafe)` but not
  `OSAllocatedUnfairLock(uncheckedState:)`, used in six files, each behind its lock.

### Data-integrity lens

- Sources/OpticalCore/Files/OutputFileReplacement.swift:72 - commit places the .bin before the .cue;
  if the second move fails, the new .bin stays with the old .cue
- Sources/DriveKit/Controller/DriveController+SectorConversion.swift:142 - same .bin then .cue order
  when converting, with the .cue written after the .bin is replaced
- Sources/OpticalCore/Files/OutputFileReplacement.swift:92 - fileExists follows links, so a broken
  symbolic link at the output makes the final move fail after the whole build
- Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+DiscImageSet.swift:149 - the report lists
  any older .cdr or .dmg that sits beside the output as if this run had written it
- Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:155 - a set can be resumed only
  if the images of all its discs exist, even of discs already burned, so losing one finished disc's
  image blocks the rest
- Sources/KroutonApp/Shell/DestinationQueue/BurnSetController.swift:156 - only the newest unfinished
  set is offered; the images of older ones stay until the newer one is finished or discarded
- Sources/ImageKit/DiscImageInspector.swift:110 - extractRawBinToISO removes the output first and
  writes to the final name, so source == output would destroy the source; only krouton-verify calls
  it today
- Sources/DriveKit/Burning/BurnFolderStager.swift:33 - Abort is seen only between top-level items,
  so one large folder or file is copied to the end first
- Sources/KroutonApp/Shell/StateAndModels/Depot/StateStore+InternetArchive.swift:31 - the cached
  image is removed before the new download is moved in, so a failed move leaves neither
- Sources/KroutonApp/Shell/StateAndModels/StateStore+DiskReads.swift:28 - listing a prepared
  folder's children swallows errors, so an unreadable item could drop out of the burn without a
  message
- Sources/OpticalCore/Models/Project/KroutonDomainIdentity.swift:68 - a set's frozen images live in
  Caches, which macOS may delete on its own when space is short, ending a resumable set

### Error-handling lens

- Sources/VideoKit/OpticalDiscVolumeScanner.swift:433 calls waitUntilExit() before reading hdiutil's
  stderr pipe; more output than the pipe holds would hang the image build (same pattern as VID-04).
- Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:182 saves the rescue
  mapfile with try?; a failed save is never shown, although the status tells the person they can
  carry on later.
- Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:274-275 writes
  Album.cue and Extraction.log with try?; the log is the only place a failed tag write is mentioned.
- Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:233
  drops the error of extractSingleTrack, so a full disk or a denied folder looks like an unreadable
  track (near SND-01).
- Sources/KroutonApp/Shell/StateAndModels/Project/ProjectFile.swift:309 returns silently if encoding
  the project throws, so Save Project would appear to do nothing.
- Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:87 starts fresh
  without a notice when the saved session cannot be read (near TEST-01).
- Sources/VideoKit/DVDVideoPlayAllNavigation.swift:60 drops the titles of a title set whose IFO
  cannot be read, and no caller is told.
- Sources/AudioKit/Rip/AudioTagWriter.swift:160 and :175 call replaceSubrange(4..&lt;8) without
  checking that the file has 8 bytes; a truncated output would trap.
- krouton-server/crates/server-core/src/jobs/submission.rs:86 and session.rs:279 turn a failed
  free-space query into 0 bytes free, so the client reads "no space" instead of the real problem.
- krouton-server/crates/server-core/src/disc/iso.rs:135 clamps directory numbers above 65,535 and
  :120 clamps sizes over 4 GiB instead of refusing, so a folder beyond those limits would get wrong
  ISO 9660 tables with no error.

### Performance lens

- Sources/VideoKit/OpticalDiscVolumeScanner.swift:433 `hdiutil makehybrid` is waited on before its
  stderr pipe is read (line 442); more than a pipe buffer of warnings would hang it. Q30 moved
  convert, attach and verify to runCapturing but not this call.
- Sources/NetworkSpool/SpoolServerConnection.swift:299 The pre-upload hashing pass over the whole
  image reports no progress and checks no cancellation, so a 50 GB image sits at 0% before the first
  byte is sent (related to NET-04).
- Sources/NetworkSpool/SpoolServerConnection.swift:288 `forImage` reads without F_NOCACHE, unlike
  StreamingFileIO, so hashing a 50 GB image can push the user's files out of the cache.
- Sources/KroutonApp/Shell/Workspace/CapacityBarView.swift:16 On the Copy tab,
  `attributesOfFileSystem` runs on the main actor inside a property that body evaluates.
- krouton-server/crates/server-core/src/disc/tree.rs:178 `!first.contains(i)` is quadratic when
  VIDEO_TS holds very many files; the Swift writer uses a Set
  (Sources/ImageKit/UDFImageWriter.swift:255).
- krouton-server/crates/server-core/src/jobs/submission.rs:84 Feature idea: folder jobs need three
  times the disc size (documented). Writing the image straight from the bundle, without unpacking a
  tree, would cut that to two and save a full disc's worth of SD-card writes on a Pi.

### User experience, accessibility and localization lens

- Sources/KroutonApp/Resources/Localizable.xcstrings: 139 keys carry integer counts and none has
  plural variations, so English shows "1 Tracks • 3:45 Total"
  (RedBookAudioWorkspaceView+TrackRows.swift:70), "1 items" and "1 Titles".
- Sources/KroutonApp/Features/Video/VideoAuthoringWorkspaceView.swift:100: the Expert empty state
  tells you to click a "Mux & Chapters pill" that line 108 says no row has.
- Sources/KroutonApp/Features/Video/VideoAuthoringWorkspaceView.swift:99: the drop zone invites MKV,
  MP4 or MOV for DVD-Video, but StateStore+BurnInput.swift:53 refuses anything without VIDEO_TS.
- Sources/KroutonApp/Shell/Workspace/CrashRecoveryBannerView.swift:42: Start Empty discards the
  saved session and its backup at once, with no confirmation.
- Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:134: nothing is
  saved while the recovery banner is up, and Restore Session (line 276) then replaces files added
  meanwhile.
- Sources/KroutonApp/Shell/StateAndModels/Project/CrashRecoveryController.swift:110: both crash
  reasons are English plain strings shown with Text(verbatim:).
- Sources/KroutonApp/Shell/DestinationQueue/BurnSetSheetView.swift:97: Discard Its Staged Images
  deletes an unfinished set's images without a confirmation.
- Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:128: Duplicate Disc and Extract
  Video show the audio "TRACK RIP RESULTS" card.
- Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+RescueUX.swift:85: VoiceOver hears only
  "percent copied" for the rescue map; unreadable sectors are conveyed by red slices and the status
  text.
- Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:291: a partly
  canceled rip with no read errors is announced as "Audio CD Extraction Complete".
- Sources/KroutonApp: 495 fixed-size .system(size:) fonts, 106 of them under 10 pt; none of these
  follows a text-size preference.

## Candidates that did not survive checking

Listed so nobody raises them again without new evidence, and so a reviewer can challenge the rejection.

### Unit tests

- **TEST-06: Two tests assert the behavior that wave 1 reports as bugs DRV-06 and DRV-07**
  (`Tests/DriveKitTests/SectorConversionLeavesFoldersAloneTests.swift:34`; already known): DRV-06
  and DRV-07 in dev-notes/deep-analysis-2027-01/01-core-drive-image.md already name both tests.
  DRV-07 says testOpenWriteOnceDiscAppendsWithoutOverwrite pins appending on purpose, that the fix
  must update it by passing the burn kind, and gives the same fix. 'Whoever fixes DRV-07 turns these
  red' is also wrong in substance: appending stays correct for data burns, so that …

### Error-handling lens

- **ERR-06: An unreadable clients.list counts as no paired Macs, and the next pairing overwrites
  it** (`krouton-server/crates/server-core/src/clients.rs:65`; already known): OPS-05 in
  dev-notes/deep-analysis-2027-01/05-krouton-server.md already cites clients.rs:65, says the read
  error is ignored, zero clients load without a warning and the next pairing overwrites the others,
  and proposes the same fix: treat only NotFound as empty, report other errors and refuse to save.
  The code does behave this way.
- **ERR-08: A network burn hides why the disc image could not be built and tells the person to add
  files** (`Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+NetworkBurn.swift:66`; already
  known): dev-notes/deep-analysis-2027-01/09-smaller-notes-and-rejected.md (about line 245) already
  says that at StateStore+NetworkBurn.swift:69 every image-build failure reports 'Add files to the
  disc, then try again.', even when staging or hdiutil failed for another reason, and the real error
  is only logged. The finding adds nothing material beyond a suggested fix. The code does …
