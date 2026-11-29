# Changelog

All notable changes to Krouton and Krouton Server. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and Krouton will use [Semantic Versioning](https://semver.org/) from its first published release. Dates are when the work landed on the development branch. Each line starts with the area it touches.

## [Unreleased]

### Added
- App: **Match Loudness** in the Track Montage Editor measures the end of the outgoing track and the start of the incoming one (ITU-R BS.1770 integrated loudness, over the crossfade plus 5 s) and raises or lowers the incoming track in the crossfade to match, showing the figure ("Incoming +2.4 dB to match"); Preview and the burn use the same gain. It can be measured again or turned off, with undo. A crossfade whose sum would clip shows "Overlap clips by +x.x dB" with a one-click trim of both sides. (#9) After the crossfade the match eases back over three seconds, and a boost stops at the incoming track's headroom.
- App: **Move Up** and **Move Down** (⌥⌘↑ / ⌥⌘↓) in the Audio CD selection bar move the ticked tracks together, as one undo step.
- App: each sound Krouton plays also taps a Force Touch trackpad (Settings › Notifications › **Tap the trackpad with each sound**).
- App: between Auto-Load copies, the burner's card shows "Copy 3 of 5", a bar of the copies done and **Waiting for a blank**. The Phase Scope shows the speed the burn asked for ("Target 24x") where it said "RPM n/a".
- App: the manual window's list of guided tours says what each one covers.
- App: **Auto Label** now lays out the whole label in one undoable step: the title on the top arc, the first artwork it finds (a staged picture, a track's embedded art, or a cover.jpg/folder.jpg beside the files) as a new **Cover Artwork** background framed so its subject clears the hole, the label colors taken from that artwork, a numbered track list, and the album and artist round the rim. It says only what it set; the artwork is saved in the project.
- App: a **Disc Image File** card under Duplicate Disc or Rescue a Damaged Disc copies the disc in the drive sector by sector into the card's .iso, as Duplicate Disc does, instead of refusing. Abort stops it after the current read; running it again resumes. (#8)
- App: **Read Track List from Photo…** in the Audio CD editor reads the album, artist and track titles from a photo of the case or back cover with Vision text recognition, on the Mac. Numbered and unnumbered lists, lengths, several columns and "Artist – Title" lines; titles are matched by order and by length (±2 s) and shown for review, editable, before anything changes; typed titles are replaced only when ticked; one undo step. With Apple Intelligence on, the on-device model corrects misread letters (answers that change more are ignored).
- App: **Settings › Storage & Reset** shows what Krouton keeps between launches and clears each kind behind a confirmation: caches, the saved session, burn history, settings, destination queues, paired servers, this Mac's server identity, or all of them. Projects, rips and saved images stay. (#13)
- App: notification sounds come from the Krouton synth, with a voice per event, a popover to shape each sound (pitch, reverse, lo-fi, metallic), and an option to give each drive its own pitch. (#14)
- App: live progress in the menu bar while a burn, rescue, AVCHD build or Depot download runs. Settings › Notifications chooses While Krouton is working, Always or Never. (#15)
- App: **Keep these settings in iCloud** (Settings › General, off by default) syncs appearance, units, notifications, the label template and the menu bar choice between Macs. It needs a build signed for iCloud. (#15)
- App: open and save projects in Krouton's iCloud Drive folder, in builds signed for iCloud. (#18)
- App: Auto-Label tidies raw volume and file names into a title and subtitle with Apple's on-device model on macOS 26 and later. Nothing leaves the Mac; Settings › Labels & Printers turns it off. (#17)
- Xcode project: `XcodeHost/project.yml` (XcodeGen) builds Krouton.app with a desktop widget and App Intents for Shortcuts, Siri and Spotlight (*Get Krouton's Status*, *Eject the Disc*, *Show Krouton*). Release builds from `bundle-app.sh` don't include them yet. (#17)
- Discs: **Leave Disc Open for More Sessions** (Disc menu), for multisession live CDs.
- Discs: **Rescue a Damaged Disc**: ddrescue-style copy, trim, scrape and retry over direct drive reads, with a GNU ddrescue mapfile so a rescue can resume or be finished by ddrescue.
- Video: **Video Disc Extractor** saves DVD titles as MKV (ffmpeg remux, all audio and subtitles) or joined MPEG files.
- Consoles: Krouton identifies Wii, GameCube, PlayStation, Dreamcast, Saturn and Xbox images and says what each console needs to play a burned disc.
- Formats: published JSON Schemas for the set index, `.krut` and the Depot feed at krouton.app/schema (Suite 33).
- App: burn on a Krouton Server. Pair from **Settings › Burners & Network** and add a **Network Server Burner** destination.
- App: direct drive access prototype: an MMC command layer (INQUIRY, GET CONFIGURATION, READ DISC INFORMATION) in OpticalCore and an IOKit SCSITaskLib transport in DriveKit, read-only for now, as a path to burning without DiscRecording.
- App: the portable modules (OpticalCore, AudioKit, LabelKit, RescueKit, Persistence, NetworkSpool) build for iPadOS, checked in CI, in preparation for an iPad app.
- Krouton Server (new): a Rust server that burns discs for Krouton on another computer: Raspberry Pi (ARMv6 to ARM64), x86 and x86-64 Linux, Proxmox, NAS boxes, Windows 10 and 11 (x64, x86, ARM64) and macOS 12 or later. It burns with `xorriso` on Linux, `hdiutil` on macOS and IMAPI2 on Windows, or simulates.
- Krouton Server: KRSP v1, 64-byte framed messages over pinned mutual TLS 1.3, with Ed25519 session proofs, commit-then-reveal pairing confirmed with a six-digit code, and resumable uploads checked against a Merkle manifest.
- Krouton Server: folder jobs. The app can send a folder as a bundle and the server builds the disc itself.
- Krouton Server: its own disc writer, with no outside tool: ISO 9660 + Joliet + UDF 2.01 for data, ISO 9660 + UDF 1.02 with the video files in player order for a `VIDEO_TS` folder, and UDF 2.50 with a mirrored metadata partition for a `BDMV` folder. Linux uses it for every folder (Linux itself can't write UDF 2.50, and xorriso writes no UDF); macOS and Windows use it for DVD-Video and Blu-ray folders and their own tools otherwise. CI mounts its images with the Linux, macOS and Windows drivers and compares every file.
- Krouton Server: installers and services for Linux (systemd), macOS (LaunchAgent) and Windows (a startup task running as SYSTEM); `krouton-server check` diagnoses drives, tools, space and keys.
- Websites: krouton.app (the project site, Krouton Server guide, drive reports, privacy page, security.txt and the manual) and archive.krouton.app (an open catalogue of optical-disc standards, drivers, tools and longevity research, with mirrored copies of what may be redistributed).
- Verification: Suite 27 (client wire format and folder bundles), Suite 29 (KRSP golden vectors shared with Rust), Suite 30 (burn-set scheduler with scripted drives), Suite 31 (portable core), Suite 32 (MMC command layer against a scripted drive).
- Tests: `DriveKitTests` and `KroutonAppTests`: sector image conversion, burn media policy, staging, drive identifiers, Storage & Reset, notification sounds, the menu bar label, label tidying, iCloud settings and saved destination kinds, all without a drive or a window.
- Verification: `Scripts/build-manual.py --check` in CI keeps the website's manual in step with the app's and fails if a menu shortcut is missing from the shortcuts chapter.

### Changed
- Krouton Server: CI packages each build as `krouton-server-<system>.tar.gz` inside the workflow artifact, so the binary keeps its executable bit (the artifact's zip dropped it). CI unpacks the tarball, checks `SHA256SUMS` and the executable bits, and runs the installer's dry run. The README, krouton.app/server and the manual say how to unpack it. (#23)
- Audio CD: where a fade or gain other than unity is applied, the render adds TPDF dither before rounding to 16 bits (deterministic, so a project renders to the same bytes each time); audio at unity gain is still written bit for bit. (#9)
- App: a finished burn's notification adds what the drive measured, such as "24.0x average · 04:12". Banners no longer carry a progress value they couldn't update. Preparing a disc of a set says which one ("Disc 2 of 3").
- App: rip and label destination cards have **Choose…** to pick the folder they save into; destination card kinds and action buttons are in the String Catalog. (#8)
- App: more disk reads moved off the main thread: files opened from Finder, the Depot feed and its cache checks, images staged from the Depot or AVCHD, the burn's own preparation (renamed .gcm images, the Finder layout, VIDEO_TS and Blu-ray folder checks, DTS track checks, the built images), the queue's audio CD scan, and the Shortcuts disc-span plan. (#24)
- App: more of the interface can be translated. Finder view options, the planet projection and seam, the print target, the kaleidoscope rig, the disc size pickers in the burn workspace and the disc set sheet, notification rows, Format Chooser statuses, deck headers, empty-workspace prompts, label tool buttons and many readouts now come from the String Catalog. Measurements in the label inspector and percentages in the capacity bar and burn progress follow the Mac's number format. Saved projects and settings are unchanged.
- CI: `extract-strings.py --check` fails on a `Text` that shows a `String` the catalog never sees; data uses `Text(verbatim:)`. A new `bundle-app` job builds the release app with `Scripts/bundle-app.sh` and checks its `.lproj` folders.
- Packaging: `bundle-app.sh` builds with the toolchain's default build system instead of `--build-system native` (`BUILD_SYSTEM=native` still picks the old one), and compiles the String Catalog itself only when the build didn't.
- App: the burn pool deals discs late. A burner card's next disc is only offered until its burn starts with a blank in the drive; a burner that finishes first takes a disc offered to one that is still empty, and the pool header counts the discs burning, offered, waiting and done.
- Video: AVCHD uses the Mac's hardware H.264 encoder only for 720p. 1080p (every frame rate) and 1080i are converted with x264, which writes the four slices and HRD parameters Blu-ray asks for at 1080 lines, until a hardware-encoded 1080p disc has been checked in a Blu-ray player.
- App: during a burn Krouton keeps the Mac from idle sleep but lets the display sleep; before, the screen stayed on for the whole burn. Normal sleep returns when the queue or multi-disc set ends, however it ends.
- Krouton Server: pairing binds the TLS session and both identities. The pairing transcript covers the connection's TLS exporter and both sides sign it with their Ed25519 identity, so a computer can no longer pair in another Mac's name or relay a pairing between two connections. Pairing a new identity never removes another Mac's record. New shared vectors: `Vectors/krsp-pairing-v1.txt`.
- App: the list of paired Krouton Servers (each one's TLS pin and identity) is kept in the keychain instead of UserDefaults. A list that couldn't be read (a locked keychain) is never overwritten.
- Code: type and file names say what things are. The baking theme is gone (`DestinationCard`, `DriveController`, `LabelTemplate`, `AppearanceMode`, `IconStyle`, `SidebarGroup`, …), types inside a module drop the `Krouton` prefix, and crowded files are split into files named for what they hold. Saved settings and project files are unaffected. See `dev-notes/naming-and-structure.md`. (#31, #34–#39)
- Code: multi-disc spanning has one helper per job. `ManualDiscBreaks` is gone: the data workspace plans with `DiscPlanner(dataMedium:)`, manual breaks are `canToggleManualDiscBreak(before:)` and `toggleManualDiscBreak(before:)` on the item list, and the workspace's disc labels come from `DiscVolumeMetadata.resolvedVolumeLabel`. `ARCHITECTURE.md` has a glossary of the spanning types; the two stagers stay, with doc comments saying which to use.
- CI: the macOS jobs build and check with Xcode 27.2 and Swift 6.4 on the `xcode-27` runner image (`Scripts/ci-select-xcode.sh`), with warnings as errors. (#16)
- Package: `KroutonApp` is now a library. `swift run Krouton` starts it through the new `KroutonMain` target, and the Xcode project's app target through `XcodeHost/App`. (#17)
- Packaging: `bundle-app.sh` embeds `Packaging/Krouton.provisionprofile` and signs with the iCloud entitlements only when that file exists; other builds keep the old entitlements, and the app says it isn't signed for iCloud. (#15)
- Depot: lists real, downloadable discs from the feed at depot.krouton.app (checked monthly, SHA-256 verified, unpacked from .zip/.7z on download).
- Video: **DVD-9 shrink** writes real DVD navigation packs (ffmpeg's dvd muxer). It is no longer labelled Experimental: Krouton is in alpha, so nothing is; the Duplicate Disc deck and the manual keep its limits (a player may pause briefly between chapters; multi-angle titles can't be shrunk).
- Video: **AVCHD / Blu-ray on DVD**: video files are converted with ffmpeg to Blu-ray H.264 + AC-3, each stream is analyzed for its real times and key frames, and Krouton writes `index.bdmv`, `MovieObject.bdmv`, the playlist (chapters at each clip and every five minutes) and clip files with EP maps, then a UDF 2.50 image (Swift port of Krouton Server's writer, byte-identical via `Vectors/udf-bd-v1.sha256`). CI opens the result with libbluray and seeks through it.
- Manual: rewritten from scratch: eleven chapters covering data discs, audio CDs, burners, Krouton Server, labels, the command line, keyboard shortcuts and troubleshooting, with a clear list of what works today. The app reads it from Markdown in its bundle, and the same files are published at krouton.app/manual.
- App: the Help menu links to the online manual, **Report a Drive** and **Report a Problem**.
- App: the bundle identifier is now `app.krouton`, matching the app's folders, log subsystems and file types. Projects are declared as `app.krouton.project` with the `.krut` extension the app actually saves.
- Packaging: `Scripts/bundle-app.sh` builds, signs and zips Krouton.app per architecture and includes the resource bundle (manual, localization, assets), which earlier scripts left out.
- Packaging: one Homebrew cask (`Packaging/Homebrew/Casks/krouton.rb`), per architecture, pointing at this repository; the formula and man page are corrected.

### Fixed
- App: in a multi-disc set, the "Insert the Next Blank" notification between Auto-Load copies names the disc just burned ("Album (Disc 2)"), not the whole set.
- Krouton Server: a second connection of the same Mac that resumes an upload another connection still holds (the app reconnected before the server noticed the drop) takes it over: the old connection's files are closed once the extent it is writing is durable, everything it sends afterwards is refused ("This upload continued on a newer connection"), and the new one resumes from the verified extents. Before, both could write the staging files at once, and a different manifest from the new one discarded them under the old one. Another Mac still can't touch the job. (#23)
- App: a Krouton Server card refuses a deck that needs several discs before it builds or sends anything ("This set needs 3 discs. Krouton Server cards burn one disc each; …"). Before, it sent the whole deck as one disc. (#31)
- App: an empty deck shows an accent outline while files are dragged over it; it was told, but never showed it.
- App: destination cards keep typed settings instead of one free-text field: a burner's speed (`BurnSpeed`) and a rip's format. A card that became another kind no longer carries a rip format or a stale speed into a burn; a speed the drive doesn't offer for the disc in it shows as **Max** and burns at the maximum; a Krouton Server card, which shows no speed, burns at the server drive's maximum. `.krut` saves `burnSpeed` and `ripCodec` in place of `speedOrCodec` (one format until the first release). (#8)
- App: in a set of several discs, each burner card burns only its own disc: that disc's files, or for an Audio CD that disc's tracks with its own title, performer and CD-Text, under its volume label. Before, every card burned the whole deck under the set's title, and a split Audio CD project couldn't be burned from the queue at all.
- App: putting a blank in a drive no longer refills the burn pool, which had reset a running pool's progress and dealt its discs again from the start.
- App: **View › Inspect Hybrid ISO/UDF LBA Layout** (⌃⌘L) shows the sector map in a sheet; it used to copy a one-line summary to the clipboard without saying so.
- App: Settings, the sidebar, the guided tours and the waiting pool show names from the String Catalog instead of saved raw values, so they can be translated; the interface text and the manual use US English.
- App: every notification played the failure buzzer, so a finished burn sounded like a failed one, and notification choices were lost at every launch. (#14)
- Labels: disc label sizes were lost at every quit. They now persist and sync with settings in iCloud; Reset Settings restores the built-in four. (#18)
- Discs: **Burn Disc Image** burned the image as a file on a data disc. A single .iso, .cdr, .dmg, .cue or .toc on the deck is now burned sector for sector; .cdi, .gdi, .wbfs, .rvz and .chd are refused with a reason.
- App: the Shortcuts action **Open Krouton Mastering Format** defaults to a format that exists (`data-hybrid`).
- Krouton Server: a job id that differs from another only in letter case is refused (on APFS and NTFS both are one folder, so another Mac could have discarded that job's upload), and so are Windows device names (`CON`, `NUL`, `COM1`…) as ids. Two submissions of one job can no longer open its staging files at once, and a submission refused for lack of space leaves nothing on disk.
- Krouton Server: pairing fails if the system's random number generator does, instead of using a nonce of zeros.
- Krouton Server: `pair --minutes` outside 1 to 60, an option given without a value and unknown arguments are errors instead of being clamped or ignored. The starter `server.conf` lists `spool_dir`, `keep_incomplete_hours` and `max_connections`.
- App: staging files, renaming the disc and editing the destination queue now save the session (debounced), so a crash right after staging keeps the files; the session also keeps each file's Mac/PC visibility and disc breaks. Saving no longer makes a bookmark for every staged file on the main thread.
- App: adding folders, switching Burn tasks, restoring a session and opening a project read the disk off the main thread, so the window keeps responding while a large folder or a slow volume is read. The queue column and capacity bar read the mounted audio CD when a disc is inserted or ejected, not each time they are drawn.
- Projects: a saved `.krut` records each file's path relative to the project, so a moved project folder still finds its files; an empty label title is no longer saved as the volume title.
- Discs: a folder's size on disc rounds each file up to a whole sector, plus a sector per directory, instead of rounding the folder's total, which undercounted folders of small files.
- Burning: a burn from the destination queue that a crash or power loss cut short is shown at the next launch, with the drive, the disc and the volume. Queue burns never wrote the burn journal before, so Settings › Storage & Reset's burn history described nothing. A journal line torn by a crash no longer swallows the next record.
- Burning: with Auto-Load, a copy whose countdown ended while another job had the drives (Run All with copies) was dropped without a word. It now waits for that job and then starts.
- Burning: each Auto-Load copy built its disc image (UDF, HFS, Blu-ray) again. A card's copies now share one image while their files and settings are unchanged.
- Burning: Abort while a disc image was being built or a sector image converted marked the drives free while the work went on. They stay busy until it ends, and a queue card's audio CD rip stops after the track being read.
- Burning: Abort waited for a disc image being built to finish. It now stops `hdiutil` (SIGTERM, then SIGKILL after 3 seconds) and Krouton's UDF and HFS writers part-way, deletes the unfinished image and reports **Burn Aborted**, for local burns and Disc Image File cards. A Disc Image File card's own UDF, HFS and Blu-ray builds now hold the drives while they run.
- Burning: with Run All, a later card on the same drive could burn on the blank an Auto-Load copy was waiting for. It now waits for that card's copies to finish; a card set to any drive uses another drive.

### Removed
- Code: the per-disc cue sheet, the server list's `save`, `FormatBurnSupport`'s unused checks and the never-drawn "show track list on disc" label setting (also gone from `.krut`).
- App: the Sound Lab card (each notification's sound picker already plays and shapes the same sounds), the second language picker in Settings › General, the second Settings scene, and settings-search words for features Krouton doesn't have. **Show the Restore Prompt** is in debug builds only.
- Depot: the made-up catalogue and placeholder images.
- Consoles: the console toggles that did nothing.
- Video: the old AVCHD code, which guessed durations from file sizes and wrote no EP map.
- App: the Help link to a certificate-verification page that never existed.
- Packaging: the old `krouton-spoold` helper and the duplicate `Packaging/build-release-app.sh`.
- Formats: reading data from earlier builds. Krouton has no installs yet, so projects, sessions, settings, the burn journal and KRSP messages have one current shape: the tolerant second read of projects and sessions (`PersistedJSON`), the pre-2026-11-27 destination kinds and card presets, old rip-format labels, session migration, optional fields kept for older files (`startsNewDisc`, `stagedFileFlags`, the label's planet and print settings, the journal's `isRewritable`, notification sound effects), `force_dvdrom_book_type` in `.krut`, and the KRSP defaults for a `submit` without `content` or a `welcome` without `fileSystems`.

The versions below were internal version numbers. Neither was published as a release.

## [1.0.1] - 2026-11-17
- Updated macOS app icon suite (`Color`, `Light`, `Dark`, `Transparent`/`Tinted`/`Clear`) in `Resources/Assets.xcassets` and compiled `Assets.car`.
- Refactored `KroutonAppDelegate.applyDynamicDockIcon` to delegate `"default"` icon appearance directly to macOS `Assets.car` (`NSApplication.shared.applicationIconImage = nil`) for native System Settings switching.
- Fixed monochrome icon tinting (`tintMonochromeIcon`) to use `.sourceAtop` compositing so alpha transparency is preserved on unplated icons.
- Added `CLAUDE.md` with build commands and the verify rules for contributors and coding agents.

## [1.0.0] - 2026-11-16
- Added unified Disc Size header selector (650 MB CD-R to 128 GB BDXL) with live multi-disc spanning.
- Added adaptive macOS Dock icon suite (Default, Dark, Clear Glass, Tinted) with monochrome reliefs.
- Added IOKit sleep/App-Nap prevention during active burns, live Dock progress badge, and quit guard.
- Added Apple Shortcuts (AppIntents) and dual-mode headless CLI (krouton).
- Completed HIG 9pt typography floor, VoiceOver accessibility labels, and 10-language localization.
