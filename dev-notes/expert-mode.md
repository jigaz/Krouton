# Expert Mode

Written 2026-11-29. Krouton opens in a plain interface; **Settings › General › Expert Mode** (off
by default, synced through iCloud with the other settings) shows everything the app showed
before. This note lists, workspace by workspace, what the plain interface hides or rewords, so
the choices can be reviewed. Expert Mode shows all of it as it was.

## How it works

- The setting is `StateStore.expertMode` (`DefaultsKey.expertMode`, in `CloudSettings.syncedKeys`,
  reset by Storage & Reset). Views read `store.showsExpertDetail`, which is also true while a
  guided tour runs, because the tours point at expert controls (crossfades, the Phase Scope,
  the sector map).
- Hiding never turns anything off. Values set in Expert Mode (ISRCs, UPC/EAN, pauses,
  crossfades, encoder switches, AccurateRip) keep applying. One exception to hiding: a burner
  card set to **Simulate** shows the switch in both modes, so a burn never silently writes
  nothing.
- Menu commands stay in both modes. **View › Inspect Video Bitrate Budget** and **View ›
  Inspect Compiled Red Book CUE Sheet** are disabled outside Expert Mode, because their
  popovers hang off the hidden **Bitrate & Fit** and **.CUE** buttons.

## Window and destination queue

| Element | Plain interface |
|---|---|
| Header status line ("No optical drive connected • …", drive count and hardware log) | Hidden; the burner card says when there is no drive |
| Burn deck title | The format's short name ("Hybrid Data"), not the technical name |
| Format description and "Spec: … • Laser: … • Source: …" line under it | Hidden |
| Pre-burn warnings (rewritable disc for a console, .bin without .cue, file over 4 GiB, long names) | Kept, in plain words without the standards |
| Capacity bar | "Used: 29.9 MB • Free: … • %" without the LBA / frame count; "SPACE ON THIS MAC" for rips |
| Burner card: **Scope** button, inline Phase Scope graph, Phase Scope items in its right-click menu | Hidden (Window › Phase Scope Window stays) |
| Burner card: **Simulate** | Hidden unless it is on |
| Burner card with no drive: "Switch this card to a Disc Image File or a Krouton Server." | Hidden |
| Krouton Server card: **Scope** button | Hidden |
| Line under the main button ("Queue Ready • 1 Items (4.1 MB)") | Hidden for Burn, Copy and Label (the capacity bar has the size); the Depot shows the title; Rip Audio CD shows "12 Tracks" or "Insert an audio CD" |
| Progress detail line under the bar during a job | Hidden; phase, percentage and bar stay |
| Burn result sheet | Drive, Disc, Data Written, Time Taken. Firmware, sectors, transfer rate, archival grade and the two Copy buttons are Expert Mode |
| Multi-disc set sheet | The ISO-9660/Joliet/UDF sentence becomes "Each disc opens on its own…" |

## Audio CD (and CD-Extra, DTS-CD)

| Element | Plain interface |
|---|---|
| Deck title "RED BOOK AUDIO CD & CD-TEXT MASTERING DECK (44.1 kHz / 16-BIT PCM)" | "AUDIO CD" (the format's short name) |
| "ISO-8859-1 • ≤60 chars/field • 10/255 Packs" | Hidden; above 240 packs, "Too many titles for CD-Text: shorten some" |
| **.CUE (n Packs)** button | Hidden; View › Inspect Compiled Red Book CUE Sheet (⌃⌘U) is disabled |
| Album / artist placeholders "(≤60 Latin-1 chars)" | "Album Title", "Album Artist" |
| **UPC/EAN** field (album and each extra disc) | Hidden |
| Columns: **Pause**, **ISRC (ISO 3901)**, **Montage** and their cells | Hidden (gaps and crossfades are still set from the selection bar) |
| Column titles "CD-TEXT Title (≤60 Latin-1)", "CD-TEXT Artist" | "Title", "Artist" |
| Title character counter "52/60" | Shown only at 60 |
| Track lengths and totals in MM:SS:FF (CD frames) | m:ss (h:mm:ss past an hour) |
| Footer "1 Disc • 02:49:56 Total • Drag ≡ to reorder • CD-TEXT: 10/255 Packs" | "12 Tracks • 49:56 Total" ("on 2 Discs" when spanned) |
| Selection bar: **Auto-ISRC…**, **Clear Sub-Indexes** | Hidden; transitions, Use Album Artist, Move, Remove stay |
| Extra-disc header: MM:SS:FF, **PROVISIONAL** badge | m:ss; badge hidden |
| Empty list: format list and "off-main-actor analysis" subtitle | "Drop Audio Tracks or Album Folders" |
| Right-click "Inspect Compiled Red Book CUE Sheet" | Hidden |

Kept in both: Sync to Label, Write CD-TEXT, Tidy Titles, Read Track List from Photo, the Data
Session panel of CD-Extra.

## MP3 CD

| Element | Plain interface |
|---|---|
| "CAR-SAFE ISO9660 + JOLIET AUDIO ENGINE (OEM HEAD-UNIT SAFE)" | "MP3 CD" |
| "No hidden files" badge | Hidden |
| Profiles "320 kbps CBR MP3 (Car Safe)" … | **Best Quality**, **More Music**, **Most Music**, **Keep Files As They Are** |
| "Zero-Pad Prefixes (001 - Title.mp3)", "Write Root .M3U Playlist" | "Number the Files (001 - Title.mp3)", "Add a Playlist" |
| **ID3v2.3 + ID3v1 Tags**, **Joint Stereo**, **19 kHz Low-Pass Filter** | Hidden (Strip Cover Art & Lyrics stays) |
| Row "Source: name • ID3v2.3 • 320k CBR" and "n LBA" | The source file name; LBA hidden |
| Empty-zone subtitle about FAT/ISO order and resource forks | Hidden |

## Data discs (Hybrid, UDF, M-DISC, Mac, retro 8.3, Photo CD, DVD-RAM)

| Element | Plain interface |
|---|---|
| File-system badge ("Every OS: HFS+ • ISO 9660 + Joliet • UDF", "UDF 2.50: …") | Hidden |
| **LBA Sector Map** / **LBA Map** button and popover | Hidden (View › Inspect Hybrid ISO/UDF LBA Layout stays) |
| Columns "ITEM NAME & PATH", "OS VISIBILITY", **SECTORS** | "NAME", "SHOW ON", Sectors hidden |
| Row subtitle "path • Perms: 644 • Single file" | The path |
| Right-click: Inspect LBA Layout; "Hide from macOS (HFS+)"; "Copy File Path & Sector Count" | Inspect hidden; "Hide on Macs" / "Hide on Windows"; "Copy File Path" |
| M-DISC "M-DISC ROCK-LAYER VAULT + PAR2 PARITY: PAR2: 10%" | "RECOVERY DATA: 10% • lets a scratched disc be repaired" |
| Empty zone | "Drop Files or Folders Here"; on a hybrid disc, a line about the Mac / PC switches |
| Finder layout: status ".DS_Store icnv active", empty-zone text, Inspect LBA in its menu | "12 items, 1.2 GB"; plain empty-zone text; Inspect hidden |

## Burn Disc Image

| Element | Plain interface |
|---|---|
| "DISC IMAGE DEPOT • BOOT INSPECTOR, CONVERTER & SECTOR VIEWER", ".ISO • .DMG • …" | "BURN A DISC IMAGE"; status messages still appear |
| "Burned as it is: DiscRecording picks the write mode…" | Hidden |
| "path • n LBA (size)" | "path • size" |
| Badges: file systems, BOOTABLE / boot standard, sector count | Hidden; **Target:** (the disc it needs) stays |
| Cue sheet track table, SHA-256 line, **Sector Hex Inspector** and dump | Hidden |
| Convert, Mount, Verify, Add Image | Kept |

## Video (DVD-Video, Blu-ray, AVCHD, VCD)

| Element | Plain interface |
|---|---|
| "DVD-VIDEO: AN AUTHORED VIDEO_TS FOLDER ON UDF 1.02 + ISO 9660" | The format's short name; VCD: "VIDEO CD (CAN'T BE BURNED YET)" |
| **Bitrate & Fit** button and popover | Hidden |
| Blu-ray hint "…writes it as a UDF 2.50 disc" | "Make the BDMV folder in a Blu-ray authoring app first." |
| Columns "VIDEO STREAM & CHAPTER TOPOLOGY", "MUX / SUBS / CHAPTERS", **SECTORS** | "VIDEO"; the other two hidden |
| Row "VTS_01", codec badge, LBA | "01"; badge and LBA hidden |
| Empty zone with container list and PTS subtitle | "Drop Your Videos or Video Folder" |
| AVCHD caption with 1080p / H.264 / Dolby Digital / Mbit/s | "The videos play one after another, with a chapter at each video and every five minutes." |

## Retro consoles

Only the convert button changes: "Convert .BIN -> .ISO (2,048 B/sec)" becomes "Convert to .ISO"
(and ".BIN/.CUE"). The console identification and advice stay: they are what a user needs.

## Copy, Rip & Rescue

| Element | Plain interface |
|---|---|
| Titles "Audio CD Ripper & AccurateRip Archiver", "Duplicate Disc & Fit-to-Disc Requantizer", "Video Disc Extractor (MKV Remux)" | "Rip an Audio CD", "Copy a Disc", "Copy Videos from a Disc" |
| **Scan TOC** | **Scan Disc** |
| Rip: "Out: path", **Check With AccurateRip**, **Write .CUE + .LOG** | Hidden (AccurateRip is also in Settings › Ripping & Transcoding) |
| Rip row AccurateRip badge | Shown only when a track failed the check |
| CD Info popover: MusicBrainz disc ID | Hidden |
| Shrink: "Fit Dual-Layer DVD-9 (8.5 GB) onto Single-Layer DVD-5 (4.7 GB)" | "Shrink to Fit a 4.7 GB DVD" |
| Shrink: "VideoKit Requantizer Ratio … Requantize: ACTIVE" | "About 4.3 GB once copied" |
| Video extract row "stream info • size" | Size |
| Rescue description (sectors, zeros, GNU ddrescue map) | Two plain sentences |

## Disc Image Depot

| Element | Plain interface |
|---|---|
| Hero "x86-64 • El Torito", sector segment map, **Inspect Hex** | Architecture only; map and button hidden |
| Card boot-standard line; right-click "Stage Image & Open Sector Hex Inspector" | Hidden |
| Staged bar "(n LBA Sectors) — Ready for physical burn or hex sector inspection", **Inspect Sector & Hex Map** | Size only; **Open in Burn Image** |
| Grid caption "… • CLICK ANY CARD TO INSPECT", "n Titles in Sub-Library • SHA-256 Verified" | Channel name; "n Titles" |

## Disc Label

| Element | Plain interface |
|---|---|
| Header "preset • Outer 120mm / Hub 41mm • Offset X:+0.0 Y:+0.0mm" | The preset's name |
| Footer "n Text Layer(s) • Outer … / Hub …" | Hidden (status messages still appear) |
| **Export 1:1 PDF**, **Export 300-DPI PNG** | **Export PDF**, **Export PNG** |

The inspectors (disc size, print setup, background, planet, shapes) are design tools and stay.

## Not changed

- The Format Chooser and its pane in Settings (another change owns them).
- Popovers and sheets reached only from Expert Mode controls or the View menu (sector map,
  cue sheet, bitrate budget, Phase Scope window, Track Montage Editor).
- Tooltips and VoiceOver labels.

## Calls for the owner

1. Per-track **Pause** and **Montage** are Expert Mode; gaps and crossfades stay reachable in
   the plain interface from the selection bar (tick tracks › Gapless / 2s Pause / 2.5s X-Fade).
   Should a plain crossfade editor stay visible instead?
2. **Write CD-TEXT**, the speed menu and **Customize Finder Layout** stay in the plain interface.
3. Decided 2026-11-29: the cue sheet is Expert Mode. The **.CUE** button and the track row's
   right-click item are hidden, and View › Inspect Compiled Red Book CUE Sheet (⌃⌘U) is
   disabled outside Expert Mode (its popover hangs off the button); a guided tour still opens it.
4. Guided tours show the Expert Mode controls while they run. The alternative is tours that
   skip steps about hidden controls.
