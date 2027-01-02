# Krouton architecture

Krouton is one Swift package (`Package.swift`, tools version 6.0, Swift 6 language mode, warnings as errors, macOS 14 and later), an Xcode project for what SwiftPM can't build, and Krouton Server in Rust. This page says what each part does and which rules hold them together. [CONTRIBUTING.md](CONTRIBUTING.md) says how to check a change against them.

The package has 24 targets:

- 10 library modules (1 to 10 below) and the app, `KroutonApp`, also a library: the 11 modules of `KroutonDomainIdentity.Module`.
- `KroutonMain`, the executable `swift run Krouton` starts. It only starts `KroutonApp`.
- `KroutonVerify`, the verification harness (`swift run krouton-verify`).
- 11 test targets: one each for `OpticalCore`, `DriveKit`, `BurnKit`, `AudioKit`, `ImageKit`, `RescueKit`, `LabelKit`, `VideoKit`, `Persistence` and `KroutonApp`, plus `KroutonVerifyTests`. `NetworkSpool` has none of its own; `krouton-verify` checks it.

CI builds and checks everything with Xcode 27.2 and Swift 6.4 on the `xcode-27` runner image (`Scripts/ci-select-xcode.sh`).

## 1. Modules
1. **`OpticalCore`** — Domain models, the format catalog (`FormatCatalog`, 29 formats), `BurnClaimLedger`, `SpanManifest` (BagIt files for every disc of a set), `KroutonDomainIdentity` (bundle identifier, folders, URLs), and the MMC command codec (`MMCCommand`, `MMCTransport`, `MMCDriveReport`). Zero external dependencies.
2. **`DriveKit`** — Optical hardware discovery, DiscRecording / IOKit arbitration, and media preflight; data, image and audio CD burns (`PCMTrackProducer` feeds rendered PCM to DiscRecording, session-at-once, with CD-Text and ISRCs). Also the read-only direct drive prototype (`MMCDirectAccess`, `MMCDeviceSession`): MMC commands sent through IOKit's SCSITaskLib, a possible fallback if DiscRecording is ever withdrawn.
3. **`BurnKit`** — `BurnSetScheduler` (multi-drive, with `BurnPowerAndBandwidthArbiter` staggering spin-ups), `BurnSetPlanner` and `BurnSetStager` (multi-disc sets: planning, then APFS `fclonefileat` CoW staging with SHA-256), `BusArbitrationState`.
4. **`ImageKit`** — Hybrid ISO-9660 / Joliet / UDF / El Torito LBA planner (PVD LBA 16, El Torito LBA 17, UDF LBA 256), `.cue/.bin` parser, SHA-256 sector inspector, `hdiutil makehybrid` image builder, and `UDFImageWriter` (UDF 2.50 with a metadata partition for Blu-ray, AVCHD and large-file data; ISO 9660 + UDF 1.02 in player order for DVD-Video; byte-identical to Krouton Server's writer), and `HFSImageWriter` (classic HFS in an Apple Partition Map, resource forks and Finder info kept, for Mac OS 9 and earlier).
5. **`AudioKit`** — Red Book CD-DA 75 fps (2,352 B/frame) mastering, lock-free `CrossfadeParameterMailbox`, CD-Text CRC-16, CUE sheet compiler, and `AudioDiscRenderer`, which renders a project (pauses, crossfades, trims) to one PCM file per track for the burn, or to a BIN/CUE pair.
6. **`VideoKit`** — DVD-5/DVD-9/BD-25/BD-50 bitrate budgeting, menu-preserving DVD-9 -> DVD-5 shrink, `.IFO` sector relinking, title extraction (MKV remux / MPEG copy), and AVCHD authoring (`M2TSStreamAnalyzer`, `BDMVNavigationWriter`, `AVCHDAuthoring`).
7. **`RescueKit`** — `DiscRescuer` (ddrescue's copy, trim, scrape and retry passes over any `SectorSource`), `RescueMap` (reads and writes GNU ddrescue mapfiles) and archival disc quality grading. The drive side is `MMCSectorSource` in `OpticalCore` (READ CAPACITY, READ(10)) over the `DriveKit` session; a disc without a C1/C2 scan is reported as not measured.
8. **`LabelKit`** — 300-DPI polar disc label geometry and 1:1 vector PDF print sheet generation.
9. **`NetworkSpool`** — Client for Krouton Server: `KRSP` 64-byte wire framing, RFC 6962 Merkle manifests, resumable uploads, commit-then-reveal pairing, pinned mutual TLS 1.3 with Ed25519 session proofs, Bonjour discovery, and folder bundles (`SpoolBundleWriter`) for discs the server builds itself.
10. **`Persistence`** — `SessionStore`, `RunLock` (`flock` crash recovery) and `BurnJournal` (burn history). Interface text is in `KroutonApp`'s String Catalog (`Resources/Localizable.xcstrings`).
11. **`KroutonApp`** — The pure-SwiftUI macOS app, built as a library so that both `KroutonMain` and the Xcode project's app target (`XcodeHost/App`) can start it (`Shell/App/AppKitBridge.swift` is its one AppKit file). `Shell/` holds the app, windows, menus, settings, state stores and services; `Features/` holds the workspaces (Data, AudioCD, Depot, Label, Retro, Rip, Video). `Resources/Manual/` is the user manual in Markdown, shown by `UserManualWindowView` and rendered for the web by `Scripts/build-manual.py`.

### Multi-disc spanning

| Type | Module | What it does |
|---|---|---|
| `DiscPlanner` | OpticalCore | The one splitting algorithm: an ordered list into discs, breaking where the next item doesn't fit, at a track limit, or at a manual break. Knows nothing of formats; callers give it a cost per item and a capacity. |
| `DiscPlanner(dataMedium:)` | OpticalCore | The data workspace's planner: staged entries costed in 2,048-byte sectors on the chosen medium, with manual breaks. |
| `AudioProject.discPlan()` | AudioKit | The Audio CD's planner: tracks costed in CD frames, with pauses, crossfades and the 99-track limit. |
| `DiscBreakableItem` | OpticalCore | An item that can carry a manual break (`StagedFileEntry`, `AudioTrack`); `canToggleManualDiscBreak(before:)` and `toggleManualDiscBreak(before:)` on the list. |
| `DiscRepacker` | OpticalCore | First-fit decreasing as a new order of the list, for data only. Wired into multi-disc data workspaces as **Repack to Use Fewer Discs**. |
| `BurnSetPlanner` | BurnKit | A burn set's plan: expands folders to files, costs each in bytes, keeps room for the manifests, and runs `DiscPlanner`. |
| `BurnSetStager` | BurnKit | Freezes a planned set: clones or copies each file once while hashing it, writes the manifests, and builds one hybrid image per disc. |
| `SpanManifest` | OpticalCore | The files that make each disc of a set describe the whole set (BagIt or `SHA256SUMS`, plus `krouton-set-index.json`), and the ISO 9660 volume label with the disc number (`volumeLabel`). |
| `DiscVolumeMetadata` | OpticalCore | Per-disc titles, catalog number and volume label in a workspace; `resolvedVolumeLabel` is the label the workspace shows. |
| `BurnFolderStager` | DriveKit | Not spanning: copies one ordinary burn's items into a temporary folder, without hashing. |

A burn set (**Burn as Multi-Disc Set…** in the destination column) goes: `BurnSetController` (app) → `BurnSetPlanner.expand` and `.plan` (which calls `DiscPlanner`) → `BurnSetStager.freezeAndStageSet` (hashes, `SpanManifest` files, one image per disc) → the frozen `BurnSet` is journaled (`BurnEventJournal`) → `BurnSetScheduler` burns each disc on a free drive and retries only what failed. A workspace that needs more than one disc (data or Audio CD) shows the plan from `DiscPlanner(dataMedium:)` or `discPlan()` and hands each disc to the destination queue and burn pool as its own burn, without set manifests.

## 2. Dependency rules

- `OpticalCore` depends on nothing. Every other library depends on it; beyond that, `BurnKit` uses `DriveKit` and `ImageKit`, `DriveKit` uses `ImageKit` (`ImageToolProcess`, so `hdiutil` runs in the imaging layer and Abort can stop it), and `LabelKit` uses `AudioKit`. Nothing else crosses between libraries.
- `DriveKit` talks to hardware and never imports UI or networking frameworks.
- The portable six (`OpticalCore`, `AudioKit`, `LabelKit`, `RescueKit`, `Persistence`, `NetworkSpool`) depend only on each other and compile for iPadOS.
- Only `KroutonApp` and `KroutonVerify` see every library module; `KroutonMain` sees only `KroutonApp`.

## 3. Verification suites (`krouton-verify`)

`swift run krouton-verify` runs 40 numbered suites over the source tree and the domain code. It needs no drive. The ones that hold the architecture together, and the larger end-to-end checks:

- **Suites 1 and 2:** 11-module dependency isolation, banned symbols (including `@unchecked Sendable` and `nonisolated(unsafe)`), Pure-SwiftUI Gate (zero `AppKit`/`NSColor`/`NSImage`/`NSView`, and no runtime AppKit lookups, in `Features/` and `Shell/` apart from `AppKitBridge.swift`), 400-LOC view ceiling, 500-LOC non-view ceiling, 200-LOC function ceiling, canonical `// MARK: -` headers, `+Role.swift` naming and sorted, unique imports.
- **Suites 3–26:** Format catalog routing and context menus (3), ISO 9660 / Joliet / UDF limits and the hybrid LBA planner (4–5), `.cue/.bin` parsing and the sector inspector (6–7), container probing (8), Red Book audio, CD-Text, ISRC and CUE sheets (9–11, 19), DVD and Blu-ray bitrate budgets and DVD-9 shrink (12–13), multi-disc spanning (14, 22), domain models (15), rescue and disc grading (16), the burn-set state machine and staging (17, 25), the shell-injection gate and telemetry fuzzing (18), labels (20), persistence and the string catalog (21), the burn claim ledger (23), leaf-granular `@Observable` stores (24) and the crossfade mailbox (26).
- **Suite 27:** Krouton Server client: framing, resumable upload, pairing, the control channel and folder bundles.
- **Suite 28:** Integration Reachability Ratchet (`PENDING_INTEGRATION.md`), ensuring unwired public library types can only shrink over time.
- **Suite 29:** KRSP golden vectors, shared byte for byte with Krouton Server's Rust tests.
- **Suite 30:** `BurnSetScheduler` with scripted drives (retry only what failed, one disc per drive, staggered spin-up).
- **Suite 31:** Portable core. `OpticalCore`, `AudioKit`, `LabelKit`, `RescueKit`, `Persistence` and `NetworkSpool` depend only on each other and use no macOS-only framework or symbol outside `#if os(macOS)`, so an iPad app can share them. CI also compiles them for iPadOS (`ipados-portable-core` in `ci.yml`). `DriveKit`, `BurnKit`, `ImageKit` and `VideoKit` stay macOS-only: they drive burners and run `hdiutil`/`ffmpeg`. On iPad, burning goes through Krouton Server, which can build the disc from a folder (`burnFolder`).
- **Suite 32:** Direct drive access. The MMC codec decodes INQUIRY, GET CONFIGURATION, READ DISC INFORMATION and sense data from a scripted drive, including short and malformed replies.
- **Suite 33:** Published formats. The set index and `.krut` that Krouton writes are encoded and their keys compared with the JSON Schemas in `docs/schema/` (served at krouton.app/schema), so the published schemas can't drift from the code.
- **Suite 34:** Rescue. A scripted scratched disc (dead runs, a lone dead sector, a sector that reads on the third try) is rescued into memory; the suite checks the image, the bad-byte count, a bound on drive reads, the mapfile round trip (including a real ddrescue mapfile), that a resumed rescue re-reads only the bad sectors, and the READ(10)/READ CAPACITY command blocks.
- **Suite 35:** Console discs. `ConsoleDiscIdentifier` on synthetic headers for Wii, GameCube, Xbox, Dreamcast, Saturn and PlayStation (2048- and 2352-byte sectors), and the burnable/unburnable verdicts.
- **Suite 36:** AVCHD on DVD. The M2TS analyzer on a synthetic stream (PIDs, key frames, times, AC-3 channels), `index.bdmv`, `MovieObject.bdmv`, the playlist and clip files read back field by field (the EP map decoded with libbluray's arithmetic), and the Swift UDF 2.50 writer against `Vectors/udf-bd-v1.sha256`, the Rust writer's image of the same folder. In CI (`avchd-real-encode`) it also converts real clips with ffmpeg, and libbluray opens, lists and seeks the result.
- **Suite 37:** Audio CD rendering. Three tones with a 2-second pause and a 1-second crossfade are rendered from an `AudioProject` by `AudioDiscRenderer`: the pause must land in track 2's pregap, the crossfade must overlap with no gap, every PCM file must be whole 2,352-byte frames, and the BIN/CUE export must carry the catalog number, the ISRC and INDEX 00/01 at the right times. DiscRecording's audio burn itself (`DriveController+AudioBurn.swift`) needs a drive and a blank CD-R.
- **Suite 38:** Classic HFS. A folder with a resource fork, Finder types and a System Folder is written by `HFSImageWriter`; the suite checks the partition map, MDB, blessing and boot blocks, CI reads the image with an independent parser (`Scripts/check-hfs-image.py`, which also checks catalog order) and mounts it with Linux's HFS driver.
- **Suite 39:** Window layout. Breakpoints are carried over between layouts, and labels stay on one line.
- **Suite 40:** Burn coordinator. There is one way to the drives, and the queue pool is tested outside the app.

## 4. The Xcode project (`XcodeHost/`)

`XcodeHost/project.yml` is an XcodeGen spec; the generated `Krouton.xcodeproj` isn't committed. It builds Krouton.app from the package's `KroutonApp` library, plus what SwiftPM can't build: the desktop widget extension (`XcodeHost/Widgets/`), App Intents metadata for Shortcuts, Siri and Spotlight, and signing with the shared app group and iCloud entitlements. CI's `xcode-app` job generates and builds it unsigned. Release zips from `Scripts/bundle-app.sh` still come from the SwiftPM build (open question 17 in `dev-notes/open-questions.md`).

## 5. Krouton Server (`krouton-server/`)
A headless Rust server that burns discs for Krouton on another computer (Raspberry Pi, Linux, Proxmox, NAS, Windows 10/11, macOS 12+). Three crates: `krsp` (protocol, no dependencies), `server-core` (sessions, staging, jobs, burn backends, no dependencies) and `krouton-server` (TLS via rustls/ring, CLI). See `krouton-server/README.md`.

Two formats are shared between the app and the server and pinned by vectors in `Vectors/`, which both sides test against:

- **KRSP v1** (`krsp-control-v1.txt`): 64-byte frame headers, JSON control messages (hello, welcome, submit, job events), and extents checked against an RFC 6962 Merkle manifest.
- **Folder bundles v1** (`krsp-bundle-v1.tar`, `krsp-bundle-names-v1.txt`): a strict ustar/pax subset carrying only files and folders, with NFC names, sorted entries and the name rules of the most restrictive target (Windows and ISO 9660 with Joliet). The server turns a bundle into `tree/`, masters it, and burns the result.

## 6. Documentation

| Audience | Where |
|---|---|
| People burning discs | The manual, `Sources/KroutonApp/Resources/Manual/` → in the app (⌘?) and at krouton.app/manual |
| Server operators | `krouton-server/README.md`, krouton.app/server |
| Contributors | `README.md`, this file, `CONTRIBUTING.md`, `PENDING_INTEGRATION.md`, `dev-notes/open-questions.md`, `CLAUDE.md` |
| Security researchers | `SECURITY.md`, krouton.app/.well-known/security.txt |
| History | `CHANGELOG.md`, `dev-notes/` |
