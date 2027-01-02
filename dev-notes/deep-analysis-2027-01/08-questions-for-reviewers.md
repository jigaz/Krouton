# Deep analysis, January 2027: questions for reviewers

Part of [`README.md`](README.md).

Questions the analysts could not answer from the code at `758e19f`. Most need a Mac with Xcode, a
burner, or the owner. Answer by part and number ("AudioKit, question 3"), in the cross-review issue.
Questions that touch security are in the private report.

### OpticalCore and Persistence

1. BurnKit or ImageKit analyst: SpanPayloadFile normalizes its path to NFC (SpanManifest.swift:41).
   Do UDFImageWriter, the DiscRecording folder track and Krouton Server's writer also write NFC
   names to the disc? If a disc carries NFD names, shasum -c on Linux will not find files with
   accented names.
2. Someone with a Mac and a burner: does DiscRecording's free-block count for a blank CD-R already
   leave out the final lead-out? CDExtraLayout.sessionOverheadFrames (CDExtraLayout.swift:22)
   charges the 2,250-frame last lead-out against capacityFrames, while
   DiscJugglerImage.audioDataPlan (DiscJugglerImage.swift:145) places the data without it. If it
   does, CD-Extra refuses projects that would fit by up to 30 seconds.
3. DriveKit analyst: DiscJugglerImage.parse accepts an audio track with sector size code 0 or 1
   (2,048 or 2,336 bytes, DiscJugglerImage.swift:111-112) and audioDataPlan doesn't check that
   several audio tracks are contiguous. Does beginDiscJugglerBurn assume 2,352-byte audio frames and
   contiguous tracks?
4. App analyst: how does the interface show missingStagedFilePaths after a restore
   (CrashRecoveryController.swift:285), and can the user get those rows back without adding the
   files again?
5. BurnKit analyst: can two cards have isPoolTicketClaimed with the same sequenceNumber, or a
   claimed ticket that ticketsBySequence() lacks? In that case commit at BurnPool.swift:229 silently
   binds the card to waiting.first.
6. Someone with a Mac: does FileHandle.readData(ofLength:) under Swift 6.4 on macOS 14 or later
   still raise an NSException on a read error or an allocation failure (DiscJugglerImage.swift:75
   and :82)?
7. App analyst: does anything outside CrashRecoveryController stop a second copy of Krouton from
   running (for example in Shell/App/AppKitBridge.swift)? I found no use of the
   .anotherInstanceRunning verdict in Sources/KroutonApp.
8. App analyst: do the open panel and the drop target really filter by
   FormatSpec.allowedFileExtensions, as its comment at FormatCatalog.swift:240 says?

### DriveKit and BurnKit

1. With a drive: when a burner is unplugged mid-burn or mid-erase, does DRBurn/DRErase status reach
   DRStatusStateFailed? pollActiveErase
   (Sources/DriveKit/Controller/DriveController+EraseSession.swift:151-191) has no timeout and Abort
   cannot stop an erase, so a status that never changes would leave the controller busy until the
   app is force-quit.
2. With a drive: right after a burn with DRBurnCompletionActionMount, is DRDeviceMediaBSDNameKey
   already set (left from the blank) while the drive re-reads the disc? If so DiscImageBurner.verify
   (Sources/DriveKit/Images/DiscImageBurner.swift:184-198) may open /dev/rdiskN too early and report
   a false mismatch at sector 0.
3. With a drive: does /dev/rdiskN for a just-burned hybrid image return the image bytes from offset
   0 on CD-R as well as DVD and BD, including the last sectors, so DiscReadbackVerifier's end-to-end
   compare does not fail on run-out blocks?
4. With a Mac: after the List Optical Drives Shortcut has run in the open app, does inserting a disc
   crash under Zombies or Address Sanitizer (first finding)?
5. For whoever reads KroutonApp's project code: is a .krut source's `name` checked for '/' or '..'
   anywhere before it reaches StagedFileEntry
   (Sources/KroutonApp/Shell/StateAndModels/Project/StateStore+ProjectOpening.swift:100)?
6. With a Mac: when a staged top-level item is a symbolic link, FileManager.copyItem copies the link
   (Sources/DriveKit/Burning/BurnFolderStager.swift:38) while inspectFileOrFolder measured its
   target; what does DRFolder(path:) then put on the disc?
7. Does DRDeviceMediaBlocksFreeKey come back for every blank (DVD+RW, BD-RE, DVD-RAM)? waitForBlank
   (Sources/DriveKit/Images/DiscImageBurner.swift:89-90) has no fallback to
   DRDeviceMediaBlocksOverwritableKey as refreshDrives has, so a missing key gives capacity 0 and
   the scheduler rejects the blank every time.

### ImageKit

1. HFS images are whole 512-byte blocks but usually not a multiple of 2,048 bytes (Suite 38 checks
   only `bytes.count % 512 == 0`, VerifyHarness+HFSSuite.swift:55). Does
   DRBurn.layout(forImageFile:) (DriveController+BurnSession.swift:219) pad, truncate or refuse such
   a .cdr, and does the alternate MDB in the second-to-last block reach the disc?
2. On a Mac: does a hybrid image built with Customize Finder Layout show any of the chosen layout in
   Finder, or does Finder ignore the .DS_Store that serializeDSStore writes?
3. Does Foundation's `.whitespacesAndNewlines` trim exactly the characters Rust's `str::trim` does
   (for example U+180E and U+200B)? UDFImageWriter.volumeName (UDFImageWriter.swift:151) and
   unicode_volume_name (request.rs:81) must agree for the same-bytes claim.
4. With par2 installed: does `par2 create -R -B <folder> <folder>/KROUTON_RECOVERY.par2 <folder>`
   (ParityRecoveryWriter.swift:38) take a folder as its source on current par2cmdline, and what
   happens above 32,768 files (the PAR2 block limit)?
5. With a damaged disc: does `par2 repair` work when the damaged file returns read errors rather
   than wrong bytes, and when the single recovery volume (-n1) is itself hit? The manual
   (manual-02-data-discs.md:10) says files "can be rebuilt from the disc itself".
6. UDFImageWriter writes file contents uncached at (257 + block) x 2048 (UDFImageWriter.swift:422),
   which is not 4 KiB-aligned for half of all files. Does F_NOCACHE fall back to cached writes there
   on APFS, defeating the purpose stated at StreamingFileIO.swift:9?
7. ImageToolProcess.run blocks in waitUntilExit inside Task.detached (ImageToolProcess.swift:118,
   HybridImageBuilder.swift:202). With a burn set that builds several images at once, can these
   blocked threads starve the Swift concurrency pool?

### AudioKit

1. On a Mac with an audio CD mounted: in /Volumes/&lt;CD>/.TOC.plist, is track 1's "Start Block" 0
   or 150? MountedAudioCDReader.swift:101 defaults a missing value to 150 yet :104 adds 150 for
   MusicBrainz, and CopyAndRipWorkspaceView+AudioExtraction.swift:155 passes the raw value to
   AccurateRipDiscID, which expects 0 for track 1. If the plist already holds 150, both disc IDs are
   wrong for every disc.
2. Does ExtAudioFile with a 2-channel client format (AudioSampleDecoder.swift:53-63) downmix a 5.1
   or quad source, or does it drop every channel after the first two? Only mono is handled
   explicitly.
3. Does ExtAudioFileCreateWithURL accept the FLAC and ALAC descriptions at
   MountedAudioCDReader.swift:197-202 (mFormatFlags 0, mBitsPerChannel 16), and are the files
   16-bit? The statuses of both ExtAudioFileSetProperty calls (:195, :210) are ignored.
4. For a VBR MP3 without a Xing header and for AAC, does AVAudioFile.length
   (AudioAnalysisService.swift:147) equal the number of sample frames ExtAudioFile then decodes in
   TrackFeed? A shortfall is padded with silence without any message.
5. Does the pack count of CDTextBlockCompiler (CDTextUsage) match what DiscRecording packs from the
   same strings, for a disc near the 255-pack limit? The counter's warning depends on it.
6. Is the 1 to 3 dB gain step of finding 2 audible on real music, at the overlap's start and end? A
   person with headphones and the montage editor can answer in a few minutes.
7. With a real drive of known read offset (for example +6 or +667 samples), does AccurateRipVerifier
   report that offset and match a disc that another ripper verifies?
8. Does anything outside AudioKit delete the per-track PCM files that AudioDiscRenderer.render
   leaves in its directory when it throws or is canceled (AudioDiscRenderer.swift:123-129)?

### VideoKit and RescueKit

1. ImageKit analyst: UDFImageWriter's .dvdVideo mode places VIDEO_TS files in player order
   (Sources/ImageKit/UDFImageWriter.swift:244-271). When a VIDEO_TS is copied without re-encoding
   (Sources/VideoKit/VideoDiscPlanner+Shrink.swift:107-116, menus kept), its IFOs keep the source
   disc's sector addresses (TT_SRPT start sectors, VTSM_VOBS, VTSTT_VOBS, VTS_EA), which on the
   original may include padding between IFO, VOBs and BUP. Does the writer reproduce those gaps or
   rewrite the addresses? If neither, hardware players would seek to wrong sectors on such copies.
2. Person with a burner and a player: shrink an NTSC film DVD-9 (soft telecine) and play the result
   on a hardware player. Is the speed right and does audio stay in sync?
3. Person with two drives: does READ CAPACITY (OpticalCore's MMCSectorSource.sectorCount,
   SectorSource.swift:44-56) return the same last LBA for one track-at-once CD-R in both? If not,
   the advice at RescueController.swift:75 ("try another drive, then start again with the same
   name") empties the image instead of resuming.
4. Person with a Mac: does Homebrew's current ffmpeg reproduce the three Linux results (substream
   ids renumbered from the codec base, exit 234 for a late audio stream, no repeat_first_field after
   the shrink)?
5. Anyone with the DVD-Video specification: is VMG_EA at 0x0C of VIDEO_TS.IFO the last sector of the
   VMG set (my reading, and what dvdauthor writes), so that DVDVideoIFORelinker.swift:121-122 writes
   the wrong value?
6. App-shell analyst: the Disc Image File card under Rescue a Damaged Disc also starts
   RescueController; does that path name its image so that it cannot collide with an earlier rescue?
7. Anyone with a Blu-ray player or bd_info on a Mac: run AVCHDAuthoring on a short clip and check
   the folder with bd_info; I could only check the BDMV writers by reading.

### Labels (LabelKit, label views and stores)

1. CommandGroup(replacing: .undoRedo) routes Edit > Undo and Cmd-Z only to labelWorkspace
   (WorkspaceCommands+EditAndView.swift:11). On a Mac, does Cmd-Z in a text field still undo typing,
   and does it undo the Audio CD photo titles as manual-03-audio-cds.md:49 says?
2. Do VoiceOver actions on text layers (select, swipe to turn) still work inside .drawingGroup()
   (DiscLabelArtworkCanvas.swift:262)?
3. Does ImageRenderer render the label correctly at 3,402 px (720 dpi), and how long does export
   block the window with a panorama at Finest smoothing?
4. How do Epson Print CD and Canon IJ scale a bled PNG that is wider than the disc (already open in
   dev-notes/open-questions.md)? This needs a disc printer.

### App state for burning

1. NetworkSpool: is SpoolServerClient.burnUpload safe when called twice at once? uploadWaiter and
   telemetryTarget are single slots (SpoolServerClient.swift:53; SpoolServerClient+Burn.swift:99,
   :139); a dropped CheckedContinuation would hang the first run.
2. Where do masterImageForNetworkBurn images and PreparedBurnCache's kept folders live? If under a
   Krouton* temp folder, can Settings > Empty Caches delete them during a long upload or while an
   Auto-Load run waits for the next blank (StorageAndReset.swift:29-35, :53-58)?
   PreparedBurnCache.reusable does not check that the kept folder still exists.
3. BurnKit: does BurnSetScheduler always emit .finished after cancellation?
   BurnSetController.swift:262 awaits `listener.value` and would never leave .running otherwise.
4. Persistence: is BurnEventJournal ever pruned? BurnSetController.discardFoundSet deletes a set's
   images but its journal entries stay.
5. Owner or DriveKit: a card whose drive is away moves to any free drive and never moves back
   (StateStore+DestinationQueue.swift:102-112, asserted by
   BurnerCardKeepsItsDriveTests.swift:45-51). Is that intended, given a hand-started burn may
   overwrite a rewritable disc in that other drive (DriveController+BurnSession.swift:83-99)?
6. DriveKit: can copyRunDriveIDs keep a drive forever when a card is retargeted during an Auto-Load
   wait? The monitor keeps its original driveKey (StateStore+PhysicalBurn.swift:133-150) but
   endCopyRun removes only the key it is given (DriveController+MultiCopyRuns.swift:134-138).
7. UI: can the copies stepper lower the pool total? Its getter is max(item.copiesToBurn,
   store.poolTotalCopies) (DestinationCardView.swift:325-328) and syncBurnPoolTickets only raises
   poolTotalCopies (StateStore+SpannedDestinations.swift:117-121).
8. Do any krouton-verify suites drive executeDestinationQueue, syncBurnPoolTickets or
   RescueController? I checked Tests/ only.

### Projects, preferences, Depot, services, app shell and command line

1. Rescue: while a rescue runs, is `driveController.isBusy` true and is any idle-sleep assertion
   held? Can a rescue interrupted by Quit or sleep resume from a saved map?
2. Burn path: what happens to a running destination queue if `destinationQueue`,
   `savedQueuesByDomain` and `stagedFiles` are replaced mid-burn by Open Project
   (StateStore+ProjectOpening.swift:16-34)?
3. Widgets/OpticalCore: does `WidgetSnapshot.read()` treat an old `writtenAt` as stale?
   XcodeHost/Widgets/KroutonWidgets.swift:29,35 use the snapshot as read, and the app rewrites it
   only on change (WidgetBridge.swift:57), so a task could stay shown after an unguarded quit.
4. DriveKit: is creating a second `DriveController()` and calling `refreshDrives()`
   (KroutonShortcutsIntents.swift:54-55 and the CLI `drives` command) safe while the app's own
   controller is burning?
5. LabelKit: are label numbers taken from a .krut (ProjectFile.swift:135-147, for example the
   kaleidoscope facet count and radii) clamped before rendering or PDF export?
6. NetworkSpool/app burn state: does a Krouton Server upload or remote burn set
   `driveController.isBusy`, so the Quit guard and sleep hold apply to it?

### Destination rack, main workspace, phase scope

1. With simulated burns on a Mac: during a spanned set, is the card's 'Next' button visible and
   clickable while that card burns, and does the pool's 'done' count rise by two for the one burn?
2. During a simulated burn, add a second, faster drive with 'Pool +1 Drive': which disc number does
   the burning card show, and which is counted done when it finishes?
3. Does dropping an unsupported file on the Audio CD deck visibly shake the workspace on macOS 14
   and on the latest release? From the source I expect no movement.
4. With VoiceOver on an over-capacity deck, what does the capacity bar speak?
5. Is there any plan or code path (outside the Swift sources and server I searched) that makes a
   Hybrid Data burn bootable through El Torito?

### Settings, design system, Help

1. On a Mac with Appearance Mode set to Auto, switch macOS between Light and Dark while Krouton is
   open: do the main and Settings windows follow at once? preferredColorScheme gets a value read
   from UserDefaults AppleInterfaceStyle (StateStore+Colors.swift:17, ColorHarmony.swift:95), which
   SwiftUI does not observe.
2. In Settings > Labels & Printers, type a new Outer value and click Save Preset without pressing
   Return: does the saved preset hold the typed value or the previous one?
3. Does NWEndpoint.Host("[fd00::1]") connect, or is the bracketed string treated as a host name?
4. While a burn runs on server A, click Connect for server B: waitForTerminalState
   (SpoolServerClient+Burn.swift:190) appears to take the single session back within 2 s. Is B's
   drive list usable at all during the burn?
5. Start the Burning on Several Burners tour while a burn with Auto-Load copies is running: does the
   change to copiesToBurn alter the run?

### Audio CD workspace

1. On a Mac: do keyboard arrows or VoiceOver increments on the X-Fade, Tension and Pre-Gap sliders
   call onEditingChanged(false)? If not, the value stays a live preview
   (MontageControlsBar.swift:128, :163, :202) and is lost on the next edit without ever being saved.
2. If a DragGesture in MontageDragModifier is canceled (window loses focus, sheet appears), onEnded
   never runs: does the stale @State session then apply the old startSpec to the next drag, possibly
   on another transition in the floating window?
3. With a manual disc break, does setMetadata keep the default volume label (built from the album
   title) instead of one from the new disc title, since the binding passes the old volumeLabel back
   (AudioDiscPlan.swift:249)? This also looks relevant to automatic discs.
4. Each keystroke in a title field registers its own undo step and persists the project
   (AudioProjectController.swift:104). On a Mac, does Command-Z in a focused field undo by character
   through the field editor, the project, or both?
5. With a burner: what does an MP3 CD burn report when the converted folder exceeds the disc, and is
   the blank left untouched?

### Copy and Rip, Data, Depot, Inspector, Retro and Video workspaces

1. With a Mac and a scratched audio CD: what does ExtAudioFileRead return at an unreadable sector on
   the cddafs volume?
2. Extract Video Disc on a CSS-protected DVD: does reading the VOB files fail with an I/O error, or
   return scrambled data that Krouton then reports as "Extracted N titles"?
3. Do two different DVD+RW or DVD-RAM discs in your drive report the same READ CAPACITY sector
   count? That decides how often the wrong-mapfile resume happens.
4. Does the MusicBrainz /ws/2/discid response for disc 2 of a multi-disc release list disc 1's
   medium first, and does it include media[].discs[].id without extra inc parameters?
5. In SwiftUI on macOS 14+, confirm that switching store.selectedCategory from .copy and back resets
   CopyAndRipWorkspaceView's @State (expected from the switch in MainWorkspaceView).

### NetworkSpool (the app side of Krouton Server)

1. With a Mac and a Krouton Server: does the burn server log show 'connection ended' about 15 s
   after every connect, and does pairing fail when you wait 20 s before confirming the code?
   (Confirms finding 1 at run time.)
2. During a Krouton Server burn, is driveController.isBusy true? What does Abort do, and can a
   second press of the card's burn button start a second burnImage on the shared client?
3. On macOS, does SecItemAdd honor kSecAttrLabel for a certificate in the file-based login keychain
   (SpoolClientIdentity.swift:163-168)? If the label becomes the subject name, existingCertificate()
   (:142-152) never finds it and each connect adds another certificate. Check Keychain Access after
   three connects.
4. Do Swift's lowercased() (SpoolBundleWriter.swift:59) and Rust's to_lowercase()
   (krouton-server/crates/krsp/src/bundle.rs:147) agree for a word-final Greek sigma ("ΟΔΟΣ") and
   for "İ"? If not, the app and the server disagree on which names collide; no vector covers
   non-ASCII case folding.
5. When an NWConnection is canceled, does a pending receive always complete with an error, so that
   `events` ends, on macOS 14 through 27? SpoolServerConnection.close() and the time-out path depend
   on it.
6. What does the Rust session do with a control message of an unknown type from a newer app
   (control.rs:580 returns UnknownType): answer badRequest or close? It is the server-side half of
   the forward-compatibility finding.
7. Can finding 3 be reproduced with an .iso on a volume that returns EIO for one range (a FUSE file
   system or an injected disk error): does the burn end as 'burned and verified' with that range
   zeroed?

### Swift client against Rust server, line by line

1. Which UI controls can send eject, cancel or watch to a server while an upload is in flight
   (Sources/NetworkSpool/SpoolServerClient+Events.swift:192,
   Sources/KroutonApp/Shell/Settings/SettingsWindow+BurnServersCard.swift:142)?
2. Does jobs.cancel return false for a finished job
   (krouton-server/crates/server-core/src/jobs/client_actions.rs:24, read only to line 48)? If so,
   canceling an old row during an upload triggers finding 1.
3. Does anything on the server expire a job left in "receiving" when its session is alive but sends
   no extents? I found no time-out in jobs/uploads.rs.
4. Is discVolumeTitle limited in length in its text field or in the project file loader?
5. How strictly does the Swift Bonjour browser check txtvers, pv and unknown caps bits compared with
   the Rust TxtHints::parse (krouton-server/crates/krsp/src/discovery.rs:34)? The transport comment
   mentions an open question about caps.
6. Can someone with macOS confirm that `o[k] as? Bool` accepts an NSNumber 1 from JSONSerialization
   and that `uint64Value` wraps -1 in SpoolControlMessages.swift:277-278?
7. Does Swift SpoolEndpointPolicy agree with krsp endpoint.rs (for example the allow_cgnat setting)?
   Not compared.

### The krsp crate (protocol)

1. Swift/NetworkSpool analyst: do SpoolEndpointPolicy.swift's NEVER / TRANSLATED / built-in ranges
   match endpoint.rs exactly (NAT64 64:ff9b::/96 and 64:ff9b:1::/48, 6to4, Teredo, IPv4-mapped)?
   There is no shared vector.
2. Test/CI analyst: eight keys of Vectors/krsp-golden-v1.txt (for example
   `session.signature_bob_node`, `bitmap.count`, `manifest.sector_size`) are not named in
   krsp/tests/golden.rs; are they checked by the krouton-server crate or only by Swift?
3. Server analyst: on a macOS or Windows server, what does extract_bundle do with `Docs/a.txt` plus
   `docs/b.txt` (merge into one folder, or fail)? Only Linux was run here.

### server-core (sessions, jobs, store)

1. With a burner on Linux: does a running `xorriso -outdev /dev/sr0 -list_profiles out` make a
   simultaneous `xorriso -as cdrecord dev=/dev/sr0` fail with a busy drive? This confirms or refutes
   finding 7.
2. krsp analyst: does `ManifestOffer::decode` bound `total_sectors` so that
   `TransferManifest::image_bytes()` (krouton-server/crates/krsp/src/manifest.rs:85, an unchecked
   multiply) cannot wrap in a release build before `begin_upload` compares it with `max_image_bytes`
   (submission.rs:57-59)?
3. A person with a Mac: does the pairing sheet send anything while it waits for the user or the
   operator? If not, finding 4 applies to the real app after 70 s.
4. A person with a Mac: after a remote burn fails or is canceled, does any code path resubmit with
   the same job id (I found only `UUID().uuidString` at
   Sources/NetworkSpool/SpoolServerClient+Burn.swift:98)? If not, the server's kept-image retry path
   is unused by the app.
5. With a Windows PC: does `(Get-Item -LiteralPath ...).PSDrive.Free` (fsutil.rs:24) return a number
   when `spool_dir` is a UNC path or a volume mounted in a folder? If not, every upload is refused
   as 0 MB free.
6. Backend analyst: the client's label (up to 256 characters) goes to the mastering tool unchanged
   (jobs/mastering.rs:121). Is it validated or truncated for each backend's volume-name rules?
7. Backend analyst: how often does each backend call the progress callback? `run_job` sends one Job
   event per call without throttling (jobs/burning.rs:58-70); only telemetry is limited to four per
   second.

### server-core (burn backends and disc mastering)

1. Linux with a burner: right after `xorriso -as cdrecord` ends without -eject, does reading
   /dev/sr0 see the new disc's size, or does it return end-of-file or an I/O error until the tray is
   reloaded (growisofs reloads the tray for this reason)? verify.rs:24-49 retries only the open, not
   the first read, so a stale size would fail good discs with 'Disc read failed at byte 0'.
2. Mac with an empty burner: does `hdiutil burn image.iso -puppetstrings -noverifyburn` wait for a
   disc indefinitely? The server does not refuse NoDisc (jobs/burning.rs:100) and the burn has no
   time limit, so the job would sit in Burning until someone cancels it.
3. Non-English macOS: are hdiutil's -puppetstrings MESSAGE lines and drutil's 'Writability', 'No
   Media' and 'Type:' labels localized? macos.rs:109-112 and macos.rs:278-287 match English text.
4. Linux with a used DVD+RW or BD-RE: what does xorriso print as free space in 'Media summary'? On a
   pseudo-drive it was the space after the existing session; if the same holds for real media,
   probe.rs:41-52 refuses a rewritable disc that holds a large session as too small, although
   xorriso would overwrite it from block 0.
5. Windows: does IMAPI2's IsCurrentMediaSupported return false for a finalized or pressed disc? If
   so, windows.rs:56 reports such a disc as noDisc instead of complete.
6. Windows: is the volume name accepted by IMAPI2FS when it holds non-ASCII letters
   (imapi_volume_name keeps any `is_alphanumeric` character, windows.rs:183) with ISO 9660 among the
   file systems?
7. ImageKit analyst: does the Swift writer's name loop
   (Sources/ImageKit/UDFImageWriter+ISO9660.swift:98) show the same quadratic time as the Rust one
   for a folder of 20,000 names with a common 30-character prefix, on the main app's image-build
   path?

### Server binary, installers and operations

1. Windows: after `Stop-ScheduledTask 'Krouton Server'`, is krouton-server.exe (child of cmd.exe)
   still running?
2. Mac: does `brew install --HEAD` with Packaging/Homebrew/Formula/krouton.rb leave a working
   `krouton`, both with a subcommand and with no arguments?
3. Raspberry Pi: start the service with no burner attached, plug one in, restart nothing. Does the
   sandbox allow /dev/sr0 and /dev/sg* afterwards?
4. Burner: what does `systemctl restart krouton-server` during a xorriso burn leave on the disc?

### Experiment: the server's disc images read back with independent tools

1. On a Mac: does UDFImageWriter give the same DVD-Video layout as the Rust writer for a dvdauthor
   folder without a main menu? Build the image and run `dvd-layout.py` (printed in
   `10-tasks-not-run.md`) on it.
2. Does DVDVideoIFORelinker (Sources/VideoKit/DVDVideoIFORelinker.swift:103,
   DVDVideoPlayAllNavigation.swift:233) write the set end and title-set start sectors for files laid
   back to back? If so, Krouton's own shrunk discs agree with the writer and only folders authored
   elsewhere are affected.
3. With a burner and a standalone DVD player: does a disc burned from the no-menu dvdauthor folder
   play, and does the same folder mastered with genisoimage -dvd-video play?
4. Does SpoolBundleWriter follow, skip or refuse symbolic links in the user's folder, and is the
   user told? The server's writer skips links silently and relies on bundles never holding them
   (krouton-server/crates/server-core/src/disc/tree.rs:68).
5. After burning an image of 2865 sectors to DVD-R or 1326 sectors to BD-R, what capacity does the
   drive report? Is the image's last sector still the volume's last sector?
6. Does any path send a DVD-Audio folder (AUDIO_TS files, empty or no VIDEO_TS) to this writer?
   Tree::profile (tree.rs:145) knows only VIDEO_TS and BDMV, so AUDIO_TS files would be laid out in
   name order (BUP before IFO), and with no VIDEO_TS folder as a plain data disc.
7. UDF 2.50 section 2.2.6.4: does Number of Directories include the root directory? mkudffs 2.3
   writes 1 for a volume with only the root; Krouton writes 0.

### krouton-verify

1. On a Mac: does `swift run krouton-verify` still pass with `import DiscRecording` added below
   `import Foundation` in a BurnKit file?
2. Is the NSApp.activate call at MontageWorkspaceView.swift:107 needed after openWindow(id:) on
   current macOS, or can it be deleted?
3. With a drive double whose verify() throws .verifyMismatch, does BurnSetScheduler journal
   attemptFailed, keep the disc retryable and show it as failed in the UI?
4. Owner: is the exemption of SwiftUI `body` from the 200-line ceiling intended? If so CLAUDE.md
   should say so.

### Unit tests

1. Drive/image analyst: Tests/DriveKitTests/SectorImageConversionTests.swift:50 pins Mode 1
   2352-byte sectors whose EDC and ECC bytes are left as zeros. Does a .bin written this way burn
   and read back correctly in other tools, or is the pinned output itself wrong?
2. Drive analyst: Tests/DriveKitTests/DriveActionGateTests.swift:67 builds a DriveController() and
   lets it go. Given DRV-01, does init register IOKit or DiscRecording callbacks, so that this test
   can crash a later test in the same process?
3. Build/CI analyst: does the xcode-27 runner image already have ffmpeg on a path that
   DVDVideoIFORelinker.locateFFmpegExecutable searches, and does it have a hardware H.264 encoder?
   That decides whether five VideoKit tests ever run in CI.
4. App-state analyst: can CloudSettings.pull(into:) run inside a test process and end in
   hydratePreferencesFromUserDefaults, whose defer sets isHydratingPreferences back to false, so
   that the four StateStore() tests start writing to UserDefaults?
5. NetworkSpool analyst: NET-08 says the transport seam cannot be used. Would an initializer on
   SpoolServerConnection that takes `any SpoolTransportChannel`
   (Sources/NetworkSpool/SpoolSecureTransport.swift:133) be enough for an in-memory loopback test of
   SpoolServerClient?
6. Audio analyst: which rule is intended for an older saved album, SavedProjectRangeTests.swift:108
   (read it) or AudioProjectPersistenceTests.swift:23 (refuse it)?
7. Video analyst: in the verify-macos job Suite 36 runs without KROUTON_AVCHD_INPUTS. Does it then
   skip the M2TS, MPLS and CLPI checks without saying so?
8. Drive analyst: ActiveBurnSession holds a DRBurn directly
   (Sources/DriveKit/Burning/ActiveBurnSession.swift:64) and ScriptedOpticalDrive lives only in
   KroutonVerify. Is there any way today to script a failed or aborted burn through DriveController
   without a burner?

### Build, CI, scripts, Xcode host

1. With a Mac: does the Xcode-built Krouton.app have any .lproj folder in Contents/Resources, and
   does a translated SwiftUI literal appear when launched with -AppleLanguages '(zh-Hans)'?
2. With a Mac: after `brew install --HEAD` from Packaging/Homebrew/Formula/krouton.rb, does
   `krouton` with no arguments open the app or trap in Bundle.module?
3. With a Mac: build with BUILD_SYSTEM=native ./Scripts/bundle-app.sh, move .build away and launch
   the app. Does SwiftPM's native resource accessor find the bundle in Contents/Resources, or does
   it look only at the .app root and the build path?
4. For the owner: what is the repository's default GITHUB_TOKEN permission setting and artifact
   retention period?

### Documentation and the manual

1. On a Mac: does a bundled Krouton.app fail to download the two http:// Depot entries with an App
   Transport Security error?
2. Owner: manual-01-getting-started.md:58 says the listed parts are "finished and tested on real
   drives"; have Krouton Server burns, DVD-9 shrink output and AVCHD discs all been burned on real
   drives?
3. On a Mac: do the manual's names Active Burners, Auto-Assign (Next Free) and Copy Archival Quality
   Certificate match what is on screen? A text search of the sources did not find them spelled that
   way.

### Architecture and product

1. On a Mac: after saving an Audio CD project with edited titles and a crossfade and reopening the
   .krut, what exactly comes back? (First finding.)
2. Are cdExtraDataFiles, targetDiscMediumByTask, carAudioOptions, finderLayoutBlueprint and
   dataDiscVolumeOverrides (Sources/KroutonApp/Shell/StateAndModels/StateStore.swift:78-108) saved
   anywhere? Neither ProjectManifest nor PersistedSessionSnapshot has a field for them, so a
   CD-Extra data session or a chosen disc size may not survive a relaunch.
3. In krouton-server/crates/server-core/src/session.rs around line 265: after replying badRequest to
   an unreadable control message, does the session stay open in every phase, including before
   authentication?
4. Does DiscRecording report drive buffer fill through any status key? This decides whether
   DriveBufferSample can ever be fed.
5. In the Xcode-built app, are the five intents in KroutonShortcutsIntents.swift visible in
   Shortcuts? The package declares KroutonShortcutsProvider (line 205) and
   XcodeHost/App/KroutonAppMain.swift:22 declares a second AppShortcutsProvider.
6. Do the three DriveKit files still compile with `import SwiftUI` and `import Combine` removed?
7. With two burners on one USB hub, does a multi-disc set at maximum speed show under-runs or failed
   verifies? That would settle both the set speed setting and the arbiter's starvation path.
8. Are the Merkle root and endpoint-policy rules covered by cases in krsp-golden-v1.txt beyond the
   happy path (odd leaf counts, a single extent, IPv4-mapped IPv6 addresses)? I located both twins
   but did not compare them.

### Concurrency lens

1. Network analyst: is using two Krouton Servers at once a supported case? The one shared session
   slot in SpoolServerClient rules it out today.
2. Server analyst: SRV-07 rates the probe and eject overlap low. During the queued-cancel race the
   drive does not count as busy although it is burning; does that change your rating?
3. Drive analyst: on real hardware, does DiscRecording leave a blank usable when `abort()` arrives
   about 0.4 seconds after `writeLayout`? That decides whether Abort Now spoils the waiting drives'
   discs.
4. App analyst: on a cold launch from Finder, does `application(_:open:)` arrive before or after the
   main window's `onAppear`? Either order can lose the file, but the order sets how often.

### Data-integrity lens

1. With a Mac: does SwiftUI's fileExporter overwrite the chosen file in place, and is the old file
   recoverable from the Trash?
2. With a Mac: does FileManager.replaceItemAt on a symbolic link replace the link or the file it
   points to, and does it work on SMB, exFAT and iCloud placeholder destinations?
3. With a burner: what does DiscRecording's own verify (DRBurnVerifyDiscKey) compare for a
   folder-based burn: every file, or a sample?
4. With a burner: does a folder burned through DiscRecording keep symbolic links on the HFS+ and ISO
   sides, and what does a link to an absolute path become?
5. Does every server burn backend (xorriso, macOS, Windows) read back the full image when verify is
   on, and does it fail the job on a read error?
6. Do the Shortcuts actions that save an image go through OutputFileReplacement and the same
   overwrite rule?
7. Is it intended that a Disc Image File card replaces an existing file without asking? I found no
   confirmation in the app.

### Error-handling lens

1. Do hdiutil makehybrid and the DiscRecording folder burn drop, follow or keep symbolic links and
   unreadable files, and do they report it? This decides whether the first finding reaches ordinary
   single-disc burns too.
2. Does layout.rs or tree.rs refuse a file of 4 GiB or more, or more than 65,535 folders, before
   disc/iso.rs:120 and :135 clamp the values?
3. Should the server stop accepting jobs when it cannot write job.json, or only refuse to start
   burns?
4. Can hdiutil makehybrid print more than about 64 KB to stderr in practice, for example one warning
   per file name? If so, OpticalDiscVolumeScanner.swift:433 is a real hang.
5. Would the owner accept turning on clippy's indexing_slicing and arithmetic_side_effects lints for
   the krsp crate only, where all network parsing lives?
6. Is the system journal on a Raspberry Pi the only place an operator would see a spool write
   failure, or should the app show it on the server card?

### Performance lens

1. On a Mac with Instruments (SwiftUI template) and eight real or simulated drives reporting
   telemetry: does every DestinationCardView body re-run whenever any one drive's `driveTelemetry`
   entry changes (Sources/KroutonApp/Shell/DestinationQueue/DestinationCardView.swift:52 reads the
   shared dictionary), and what does a pass cost with a deck of 2,000 entries, given that Disc Image
   cards also re-plan the deck? This extends the over-tracking audit left open in open question 25.
2. With a Server card on a Mac, stage two same-named files from different folders and burn: does the
   report read 'Add files to the disc, then try again'?

### User experience, accessibility and localization lens

1. With a Mac: after Tidy Titles in Audio CD, is Edit > Undo disabled, and does Command-Z work
   inside any text field of the main window?
2. With a DVD drive: copy disc A with Duplicate to .ISO, swap to disc B without Scan Disc, and click
   again. What file name is used and what happens to A's image?
3. For a multi-CD release, does GET
   https://musicbrainz.org/ws/2/discid/&lt;id>?inc=recordings+artists return every medium in
   `media`, each with its `discs` list?
4. With VoiceOver on, can the selection in the Finder layout icon view be moved at all, and what are
   the tag buttons called?
5. With a Mac in German: which SwiftUI literals with interpolated counts actually resolve against
   the catalog, and do any show raw format keys?
