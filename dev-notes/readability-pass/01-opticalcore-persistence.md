# OpticalCore and Persistence (Sources/OpticalCore, Sources/Persistence)

Audited 2026-12-04 against main. Read-only. Call-site counts are `grep -rnw` over Sources, Tests and XcodeHost (definition included, so a count of 1 means unused). "Other modules" lists where the callers are.

## Summary
The area is already readable: types are named for what they are, doc comments are plain and mostly true, and the pure logic (DiscPlanner, BurnSet, RunLock, MMC) reads top to bottom. The remaining problems are member names and file boundaries, not structure.
- Three names for one concept recur: format / workflow / recipe (`OpticalWorkflowSpec` is a row of the format catalog), volume label / title / name, and `...SectorsLBA` for what is a sector count.
- `OpticalWorkflowCatalog.swift` (344 lines) holds five unrelated types, `SessionStore.swift` still describes four pieces of which two moved out, and `MMCCommands.swift` holds a command, five parsers, a transport and a report.
- A handful of names mislead: `DiscJobState.isFinished` (true only for `.done`), `MediaProbe.probeFile` (probes nothing, reads only the extension), `WidgetSnapshot.Task` (shadows Swift's `Task`), `ParseError` (also thrown for burn-plan refusals), `isConvertibleBinOrIso` (also matches .cue), `RipTrackItem.defaultRedBookTOC` (an empty array).
- Stale words from before the renames remain: "drive bank" (2), "Despite the name ... El Torito", "recipes" in CLAUDE.md, and the logger category "MasteringEngine".

## Top 10 (most help to a reader first)
1. **Name the format catalog for what it is.** `OpticalWorkflowSpec` / `OpticalWorkflowCatalog` / `defaultFormats` / `exactShortDisplayName` are one concept (a disc format) under four words. Propose `FormatInfo` (or `FormatSpec`), `FormatCatalog.all`, `shortName`. 73 uses of the spec type (OpticalCore 32, KroutonApp 39, Tests 2), 12 of the catalog. Case names of `FormatID` are not saved (every case has an explicit raw value), so cases can be renamed too: `dataAppleAPFS` (the doc in FormatBurnSupport.swift:59 says "there is no APFS on optical media"; the sidebar says "Apple HFS+") -> `dataAppleHFSPlus`; `mdiscVault` ("Vault" is a banned word, rule 4) -> `mdiscArchival`; `bdUHD` (display name "BDXL") -> `bdXL`. 7, 11 and 12 uses.
2. **Split `OpticalWorkflowCatalog.swift`** (OpticalWorkflowCatalog.swift:1-344). It is under the MARK "Format and Task Identifiers" but holds `FormatID`, `CopyTaskID`, `MasteringWorkspaceKind`, `WorkflowFilterGroup`, the spec and its accepted-files extension, and the 29-row table. Details under File and folder placement.
3. **`...SectorsLBA` names a count, not an LBA.** `StagedFileEntry.sectorsLBA`, `OpticalDriveInfo.freeSectorsLBA`/`usedSectorsLBA`, `KrutCoreSpec.totalSectorsLBA`, `DrivePhaseScopeTelemetry.totalSectorsLBA`, `BurnSessionReport.sectorsWrittenLBA` are all sector counts; only `currentSectorLBA` is an address. A reader hunting for "where does this LBA start" gets a size. Rename to `sectorCount`, `freeSectorCount`, `usedSectorCount`, `totalSectorCount`, `writtenSectorCount`. About 115 uses across six modules; see table.
4. **One word for the disc's name.** The same concept is `volumeLabel` (101 uses; PoolBurnTicket, FrozenDisc, DiscVolumeMetadata, SpanManifest), `volumeTitle` (64; KrutCoreSpec:21), `volumeName` (70; MountedDiscVolume:10, BurnSessionReport:241) and, in the app, `discLabel` (5). Propose `volumeLabel` everywhere it is what is burned into the disc; `MountedDiscVolume.volumeName` (what Finder shows) can stay. `KrutCoreSpec.volumeTitle` is saved in `.krut` (key `volume_title`), see rule 8.
5. **`MediaProbe.probeFile` probes nothing** (MediaProbe.swift:67): its own doc says "Nothing is opened". Rename to `MediaProbe.describe(_:)` / `containerInfo(for:)`, and the result's `accelerationTier` (type `DecoderPath`) to `decoderPath`, `shortHardwareBadge` to `badge`. Six, six and eight uses; the media-probe result type has no caller outside OpticalCore.
6. **Fix the stale `SessionStore.swift` header** (SessionStore.swift:4-19) and move `FileReference`/`FileReferenceCache` to their own file; move `restoreDecision(...)` from a lowercase free function in RunLock.swift:131 to `RestoreDecision.init(verdict:hasSnapshot:rememberSession:)` in `RestoreDecision.swift`. 4 uses.
7. **`WidgetSnapshot.Task` shadows Swift's `Task`** (WidgetSnapshot.swift:10). Inside that type, `[Task]` is not concurrency. Rename `WidgetSnapshot.Row`. 3 uses (WidgetBridge.swift:16,42 and the type itself); Codable, saved in the app-group file, but the widget is built from the same source.
8. **`DiscJobState.isFinished` is true only for `.done`** (BurnSet.swift:110); a failed disc is not "finished" by it. `BurnSetProgress.isComplete` relies on that. Rename `isDone`. 2 uses, both in OpticalCore.
9. **`DiscJugglerImage.ParseError`** (DiscJugglerImage.swift:61) is also thrown by `audioDataPlan()` (lines 137-150) for "this layout can't be burned". Rename `DiscJugglerImage.ImageError` (10 uses, all in the file).
10. **Date and time formatters named by their format.** `RedBookTrack.formattedDurationMMSSFF` (RedBookTrack.swift:90) is the `formatFramesToMMSSFF` pattern from rule 7 -> `timecode` (2 uses). `OpticalDriveInfo.redBookTimecodeCapacity` -> `capacityTimecode` (2 uses). `SectorInspector.computeSHA256Hex` -> `sha256Hex(of:)` (8 uses); `ColorMath.extractSRGB` -> `srgbComponents(of:)` (20 uses, 19 in KroutonApp).

## Member renames
| File | Current | Proposed | Why | Call sites (count; other modules) | Saved/Codable? |
|---|---|---|---|---|---|
| Models/OpticalWorkflowCatalog.swift:131 | `OpticalWorkflowSpec` | `FormatInfo` | one concept (format) under workflow/format/recipe; doc says "One row of the format catalog" | 73; KroutonApp 39, Tests 2, KroutonVerify 0 | no |
| :308,:309 | `OpticalWorkflowCatalog.defaultFormats` | `FormatCatalog.all` | "default" is not one of several; it is the list | 12; KroutonApp 5, Tests 5, Verify 1 | no |
| :64, :300 | `exactShortDisplayName` | `shortName` | "exact" says nothing; undocumented on the spec (:300) | 10; KroutonApp 6, Verify 1 | no |
| :135 | `showInTaskChooser` | `isInTaskChooser` | Bool reads as assertion | 52; KroutonApp 12, Tests 7 | no |
| :207 | `visibilitySortKey` | delete, or `taskChooserRank` | an Int 1/0 named for a sort; only 2 app uses | 3; KroutonApp 2 | no |
| :139 | `colloquialName` | `plainName` | next to `technicalName`; "colloquial" is jargon | 43; KroutonApp 10, Tests 1 | no |
| :23,:24,:26 | `FormatID.dataAppleAPFS` / `mdiscVault` / `bdUHD` | `dataAppleHFSPlus` / `mdiscArchival` / `bdXL` | name says APFS, vault, UHD; the disc is HFS+, archival, BDXL | 7 / 11 / 12; KroutonApp 0 / 2 / 2, Tests 1+2+3, Verify 1/0/0 | raw values explicit and unchanged ("data-apple-apfs" etc.), so case rename is safe |
| Models/SpanningDiscMedium.swift:7 | `SpanningDiscMedium` | `DiscSize` | the picker for a disc's size, used for every format, not only spanning | 40; KroutonApp 28, Tests 6, AudioKit 1, NetworkSpool 1 | raw values are display names, saved; type name is not |
| :33 | `maxDataSectors2048` | `dataSectorCapacity` | digits in a name; says "max" for a fixed size | check with `sectorsLBA` change | no |
| :54,:62,:78 | `...(forFormatID: String)` | take `FormatID` | they `FormatID(rawValue:)` a String each call; callers hold typed ids except the catalog's `id: String` | about 10 | no |
| Models/StagedFileEntry.swift:66 | `sectorsLBA` | `sectorCount` | a count, not an address | 18; KroutonApp 9, Tests 4, DriveKit 2, Verify 1 | no |
| :97 | `isConvertibleBinOrIso` | `isDiscImageFile` | also matches `.cue` | 3; KroutonApp 1, Verify 1 | no |
| :22,:24,:26 | `showOnMac`, `showOnPC` | `isOnMacSide`, `isOnPCSide` (or `showsOnMac`) | not an assertion; they mean "visible on the HFS+ / ISO side" | 32 (showOnMac); KroutonApp 19, ImageKit 2, DriveKit 2+4 tests | no |
| Models/OpticalDriveInfo.swift:99,:103 | `freeSectorsLBA`, `usedSectorsLBA` | `freeSectorCount`, `usedSectorCount` | counts | 12 and 6; DriveKit 4, KroutonApp 6 | no |
| :212 | `redBookTimecodeCapacity` | `capacityTimecode` | says what it is | 2; KroutonApp 1 | no |
| :188 | `statusBadgeText` | `statusLine` | "badge" vs `badgeTitle`/`shortHardwareBadge`/`shortQueueBadge`: four meanings of badge | not counted | no |
| Models/KrutProject.swift:23,:21 | `totalSectorsLBA`, `volumeTitle` | `totalSectorCount`, `volumeLabel` | as above | 34 (all `totalSectorsLBA`: OpticalCore 7, DriveKit 7, VideoKit 7, KroutonApp 8, ImageKit 2, Verify 2, NetworkSpool 1), 64 (`volumeTitle`; DriveKit 21, KroutonApp 18, BurnKit 9, VideoKit 6) | `.krut` JSON: keys `total_sectors_lba`, `volume_title` are fixed by `CodingKeys`, so the Swift names can change without touching the file |
| :92 | `normalizeCrossFilesystemPath` | `normalizedPath(_:)` | noun for a pure result (rule 7) | 4; KroutonApp 2, Verify 1 | no |
| :99,:110 | `sealKrutPayload`, `openKrutPayload` | `seal(_:passphrase:salt:)`, `open(_:passphrase:salt:)` | type already says Krut; both derive the key with the same copied block (lines 100-105 = 111-116): extract `key(passphrase:salt:)` | 3 and 3; Verify 3 | no |
| Models/KroutonDomainIdentity.swift:61,:70 | `sessionVaultDirectory`, `ephemeralBurnCacheDirectory` | `sessionsDirectory`, `stagingCacheDirectory` | "vault" (theme word); "ephemeral" repeated in the doc as "cache" | 4 and 4; KroutonApp 2+3, Tests 1 | no |
| Models/DiagnosticLog.swift:7 | `masteringLogger`, category `"MasteringEngine"` | `opticalLogger`, category `"Optical"` | "Engine" is a banned suffix and no type has it any more; the subsystem is `app.krouton.optical` | 3; KroutonApp 2 | log category only |
| Models/RedBookTrack.swift:35 | `transitionStyle: TrackPregapStyle` | `pregapStyle` | type says pregap, property says transition | 8; Verify 3, AudioKit 1 | Codable key, saved in projects |
| :25 | `songWriter` | `songwriter` | one word in CD-Text; `RedBookTrack.preGapSeconds` vs `TrackPregapStyle` vs DiscJuggler `pregapFrames`: pick `pregap` | 6; Verify 3 | Codable key |
| :10 | `TrackPregapStyle.jamCrossfade` | `crossfade` | "jam" is theme; sits next to `crossfadeSeconds` | 4; AudioKit 1 | raw value "Equal-Power Crossfade" saved, case name not |
| :90 | `formattedDurationMMSSFF` | `timecode` | rule 7 example | 2; Verify 1 | no |
| Models/RipAndExtractItems.swift:22,:24,:46 | `defaultRedBookTOC`, `musicBrainzMatchedTOC`, `defaultVideoTitles` | delete, or `empty` | each is an empty array under a name that promises content | 3, 2, 2; Verify 1 each | no |
| :5-:11 | `RipTrackItem.num`, `arStatus` | `number`, `accurateRipStatus` | abbreviations | not counted | Codable |
| Models/BurnTelemetry.swift:242 | `sectorsWrittenLBA` | `writtenSectorCount` | count | 28; DriveKit 11, KroutonApp 9, tests 4, BurnKit 1 | no |
| :104 | `totalSectorsLBA` | `totalSectorCount` | count | included above | no |
| :46 | `hasDetectedDiscEject` | `didEjectDisc` | doc: "True once the burned disc was ejected" | 5; DriveKit 4 | no |
| :169 | `appendMonotonicSample(rawFraction:speedX:rpm:kbs:)` | `appendSample(progress:speedX:rpm:kbs:)` | both append methods keep the series bounded or monotonic; the first one's name leaks how | 3; DriveKit 2 | no |
| :240 | `mediaFormattedName` | `mediaName` | | not counted | no |
| Burning/BurnSet.swift:110 | `DiscJobState.isFinished` | `isDone` | true only for `.done`, not `.failed` | 2 | no |
| Burning/BurnPoolTickets.swift:125,:270 | `waitingTasks`, `sortWaitingTasksBySequence` | `waitingTickets` | the type is `PoolBurnTicket` and the doc says ticket; "task" is a third word | 21; Verify 6 | `DrivePoolState` is Codable: key changes if saved |
| :186 | `populateAndAssignInitialSlots` | `assignInitialTickets` | says what it does; "populate" is the setup of its own state | 4; Verify 3 | no |
| :208 | `completeActiveAndAdvance` | keep; `approvePendingTicket(forDriveID:)` -> `approvePending(on:)` | consistency with `manuallyPromoteWaitingTicket(_:toDriveID:)` | not counted | no |
| :14,:22,:75,:88 | `sfSymbol`, `summaryText`, `badgeTitle`, `shortQueueBadge` | `symbolName`, `summary`, `title`, `compactTitle` | `summaryText` and `shortQueueBadge` have no caller (count 1: delete) | `sfSymbol` 128 (not worth it); others 1, 1, 5 | no |
| :277 | `OpticalDriveInfo.parsedMaxWriteSpeedX` | `maxWriteSpeedX` | "parsed" is how, not what; also lives in the wrong file (see placement) | 3; KroutonApp 2 | no |
| :307,:308 | `Slot.awaitingOperator`, `BurnClaimLedger.awaitingOperator` | `isAwaitingOperator` (Slot); keep the Set | Bool vs Set under one name | not counted | no |
| :31 | `PoolDispatchMode.askOperator` | keep; raw "Ask / Manual" is saved | | | raw saved |
| Console/DiscJugglerImage.swift:61 | `ParseError` | `ImageError` | also thrown from `audioDataPlan()` | 10, all in file | no |
| :69 | `read(_ url:)` | `read(from:)` | grammatical call | 1 outside file (DriveKit) | no |
| Console/ConsoleDiscIdentifier.swift:109-170 | `nintendo`, `match`, `find`, `text`, `disc` | `identifyNintendo`, `bytes(_:areAt:)` / `matches(_:at:)`, `offset(of:in:)`, `asciiField(_:at:length:)`, `makeDisc` | `disc(...)` and `text(...)` are the least searchable names in the file | internal, file only | no |
| DriveCommands/MMCCommands.swift:200 | `MMCDiscInformation.erasable` | `isErasable` | Bool; three spellings of the idea: `erasable`, `isMediaErasable` (OpticalDriveInfo:85), `isRewritable` (BurnJournalRecord:29) | 5; DriveKit 1, Verify 2 | no |
| DriveCommands/SectorSource.swift:78,:91 | `MMCSectorSource.classify`, `describe` | `readError(for:)`, `description(of:)` | | internal | no |
| InspectorsAndPrep/MediaProbe.swift:67,:83 | `probeFile`, `containerByExtension` | `describe`, `container(forExtension:)` | see Top 10 #5 | 6, 2; Verify 2, KroutonApp 1, Tests 1 | no |
| :29,:31 | `accelerationTier`, `shortHardwareBadge` | `decoderPath`, `badge` | property named for the old type name (HeatTier) | 6, 8 | no |
| InspectorsAndPrep/SectorInspector.swift:25,:42,:57 | `readSectorHexDump`, `sectorDumpUnavailableReason`, `computeSHA256Hex` | `hexDump(url:lba:)`, `hexDumpProblem(url:lba:)`, `sha256Hex(of:)` | rule 7 | 9, 3, 8; KroutonApp 1+3, Verify 3+2, Tests 3+2 | no |
| InspectorsAndPrep/ColorMath.swift:10,:21 | `extractSRGB`, `rgbToHSB` | `srgbComponents(of:)`, `hsb(r:g:b:)` | rule 7 | 20 and 4; KroutonApp 19 and 3 | no |
| Models/LabelDesign.swift:212 | `EmbeddedLabelSpec` | `LabelDesign` | file is LabelDesign.swift; "Embedded ... Spec" says neither what nor where | 8; Verify 5, KroutonApp 2 | JSON keys come from the property names (no CodingKeys): saved in `.krut`; type name is not |
| :252 | `bgAdjustments` | `backgroundAdjustments` | abbreviation; sits beside `backgroundStyle` | 21; LabelKit 7, KroutonApp 12 | Codable key (see rule 8) |
| :123 | `LabelPoint.nx`, `ny` | `x`, `y` (doc says they are disc-radius units) | | not counted | Codable |
| Models/WidgetSnapshot.swift:10,:31 | `Task`, `lastFinished` | `Row`, `lastFinishedSummary` | shadows `Task`; `lastFinished` is a display string | 3 | Codable in app-group file |
| Models/WindowLayout.swift:69,:107 | `WindowLayout.forWidths`, `MainWindowColumns.splitter` | `WindowLayout.make(sidebarWidth:queueWidth:previous:)` or an `init`, `splitterWidth` | factory (rule 7); a width named like a view | 10 for `forWidths`; KroutonApp 2, Verify 4, Tests 3 | no |
| Persistence/BurnJournal.swift:113 | `acknowledge(_:)` | `recordAsFailed(_:)` | the body appends a `.failed` record per job; "acknowledge" hides that | 4; KroutonApp 1, Tests 1 | no |
| :17 | `BurnJournalRecord.at` | `date` | one letter + preposition | not counted | JSONL file: key `at` |
| :49 | `BurnJournal` (actor) | `BurnPhaseJournal` | BurnKit has `BurnEventJournal` and OpticalCore has `BurnEvent`; two "burn journal"s | `BurnJournal` ~8, `BurnEventJournal` 6 | file only |
| :106 | `bytesOnDisk()` | `fileSize()` | | 1-2 | no |
| Persistence/RunLock.swift:131 | free `restoreDecision(verdict:hasSnapshot:rememberSession:)` | `RestoreDecision.init(...)` | a lowercase free function is invisible to Xcode autocomplete on its own type | 4; KroutonApp 1, Verify 2 | no |
| Bytes/ByteOrder.swift:9-16,:20-28 | `be16`, `be32`, `le32` (return `[UInt8]`) vs `readBE16`, `appendBE`, `readBE` | low priority: `bytesBE16`... | `be32` reads like a value; low value because 109 call sites (ImageKit 71, KroutonVerify 16) | 28+62+19 | no |
| Bytes/ByteOrder+Writer.swift:22-32 | `Writer.u8/u16/u32`, `put`, `zeros`, `ascii`, `bits` | `appendU8...`, `append(_:)`, `appendZeros`, `appendASCII`, `appendBits` | imperative verbs for side effects (rule 7); `put` is the only one that names no content | `ByteOrder.Writer` 16 uses; `.put(` 31 | no |

## File order
| File | Problem | Proposed section order |
|---|---|---|
| Burning/BurnPoolTickets.swift | `OpticalDriveInfo.parsedMaxWriteSpeedX` sits between the two halves (line 275); the ledger's `isDrained` and `snapshot` follow a private helper (:407-434); the MARK "Burn Claim Ledger (late binding)" (:296) covers `BurnPoolSnapshot` as well; `DrivePoolState` puts `rankDrivesFastestFirst` before its callers | split first (see placement). In `DrivePoolState`: `buildTickets`, `populate...`, `complete...`, `approve...`, `manuallyPromote...`, `rankDrivesFastestFirst`, private. In the ledger: `offer` x2, `commit`, `release`, `withdraw`, `isDrained`, `snapshot`, private `setAwaiting` |
| Burning/BurnSet.swift | file banner is a `//` block, then 5 MARK-less types; closing comment (:~223) says what unit tests "could" cover, none exist in Tests/OpticalCoreTests | MARKs: Identifiers, Frozen Set, Events, Disc State Machine, Replay; turn the closing comment into the file comment or delete it |
| Console/DiscJugglerImage.swift | `ParseError` (:61) is declared after the static constants and stored properties; `Cursor` is last under "Bytes", fine | nested types (`Mode`, `Track`, `ParseError`), statics, stored properties, `read`, `parse`, `audioDataPlan`, `Cursor` |
| Console/ConsoleDiscIdentifier.swift | `firstBinary(inCue:)` (public) sits between the two `identify` overloads | `identify(url:)`, `identify(header:...)`, `firstBinary(inCue:)`, then "Header Helpers" renamed "Reading Header Fields", then `Advice` |
| DriveCommands/MMCCommands.swift | 295 lines, five subjects in one file | see placement |
| Models/BurnTelemetry.swift | `maxBoundedSamples` static sits mid-struct (:206); `DriveTelemetryStore` protocol sits under "Burn reports" (:305); `BurnSessionReport`'s stored properties have no docs except two | split (see placement); in `DrivePhaseScopeTelemetry`: statics, properties, init, computed, then the two append methods |
| Models/StagedFileEntry.swift | static `sectors(forFileSizes:)` sits between two instance members (:76) | properties, init, `sectorsLBA`/`sectorCount`, size/name limits, `isDiscImageFile`, then the static |
| Models/WidgetSnapshot.swift | statics `appGroup`, `fileName`, `widgetKind` (:44-49) come after the init | nested `Row`, statics, stored properties, init, `fileURL`, `read()`, `write()` |
| Models/KrutProject.swift | MARKs "Web Addresses", ".krut Project Mastering Spec", "Project Path Checks and Payload Sealing" are right, but "Web Addresses" is not a `.krut` subject | move `WebEndpoints` out (see placement) |
| Models/SpanningDiscMedium.swift | MARK (:3) says "Selectable Physical Media Capacities & Per-Disc Volume Metadata" for one enum plus an unrelated struct | split `DiscVolumeMetadata` out |
| Models/LabelDesign.swift | `EmbeddedLabelSpec` has 30 stored properties, 15 of them settable only after init; the memberwise `init` lists the other 11 | order is fine; add MARKs (Text, Tray and Size, Background, Kaleidoscope, Planet and Artwork, Layers) so the 70-line property list can be scanned |
| Spanning/SpanManifest.swift | the MARK "SpanManifest" (:26) heads two model structs; helpers (`payloadManifest`, `bagInfo`, `encodePath`, `hex`) come before the public `volumeLabel` and `rootChecksumFiles` | MARKs: Payload and Index, Bag Files (`tagFiles`, `rootChecksumFiles`), Volume Labels, then private helpers. `tagFiles` and `rootChecksumFiles` repeat the same 5-line encoder and disc lookup: extract |
| Persistence/SessionStore.swift | header block and MARKs describe four pieces, three live here (FileReference, FileReferenceCache, SessionStore); `SessionVersionProbe` is declared above the actor, `OnceGate` after it | after the split: SessionStore with `scheduleSave`, `flush`, `load`, `discard`, `resolve`, private `resolveOne`, `OnceGate` last |
| Persistence/RunLock.swift | `AskReason` is nested at the end of `RestoreDecision`; `restoreDecision` is a free function at file end | after the split, `RestoreDecision` first with nested `AskReason`, then its init |
| Persistence/BurnJournal.swift | public order is append, interruptedJobs, clear, bytesOnDisk, acknowledge; a reader meets them as append, interruptedJobs, acknowledge, then the two Settings actions | append, interruptedJobs, acknowledge, clear, bytesOnDisk |
| InspectorsAndPrep/ColorMath.swift | trailing blank line before `}` | fix with the formatter |
| Models/OpticalWorkflowCatalog.swift | the public extension at :300 (`exactShortDisplayName`) is undocumented and sits in "Accepted Files" | after the split, in the spec file next to `workspaceKind` |

## File and folder placement
| What | From | To | Why |
|---|---|---|---|
| `FormatID`, `CopyTaskID` | Models/OpticalWorkflowCatalog.swift:7,:100 | `Models/Formats/FormatID.swift` | file named for its main type (rule 5); `FormatID` is the most-used identifier in the module |
| `MasteringWorkspaceKind`, `WorkflowFilterGroup`, `OpticalWorkflowSpec` (+ "Accepted Files" extension) | same | `Models/Formats/FormatInfo.swift` (the renamed spec) | one subject: what a format row says and where it opens |
| the 29-row table | same | `Models/Formats/FormatCatalog.swift` | data apart from types; the allowed-extension lists duplicated at :248/:263 (video) and :250/:266 (image) become two named constants |
| `extension FormatID` | ContentKind.swift:42, FormatBurnSupport.swift:33 | `FormatID+ContentKind.swift`, `FormatID+BurnSupport.swift`; `ContentKind` stays alone; `BurnSupport` enum in `BurnSupport.swift` | rule 5: `Type+Role.swift`; the file is called FormatBurnSupport but the type is `BurnSupport` |
| `SpanningDiscMedium` (renamed `DiscSize`) | Models/SpanningDiscMedium.swift | `Spanning/DiscSize.swift` | it is next to DiscPlanner and `DiscPlanner+DataDiscs` uses it; it is not "spanning" only |
| `DiscVolumeMetadata` | Models/SpanningDiscMedium.swift:125 | `Spanning/DiscVolumeMetadata.swift` | a different subject from the disc size |
| `BurnClaimLedger`, `BurnPoolSnapshot` | Burning/BurnPoolTickets.swift:296-435 | `Burning/BurnClaimLedger.swift` | the file name says tickets; its second half is the ledger (140 of 435 lines); naming doc also lists `BurnPoolTickets` as the file for "tickets, dispatch mode, drive state and the claim ledger", which no longer fits |
| `OpticalDriveInfo.parsedMaxWriteSpeedX` | Burning/BurnPoolTickets.swift:275 | `OpticalDriveInfo.swift` | an extension of a Models type, living in a burning file; used only by KroutonApp |
| `BurnSessionReport`, `SavedImageFile` | Models/BurnTelemetry.swift:229-303 | `Models/BurnSessionReport.swift` | a result summary, not telemetry; telemetry file is 329 lines |
| `BatchBurnState`, `DriveTelemetryStore` | Models/BurnTelemetry.swift:33,:305 | `BatchBurnState` with the DriveKit callers' state or `BurnTelemetry.swift`; `DriveTelemetryStore` stays with `DrivePhaseScopeTelemetry` | `BatchBurnState` is copies-per-drive, not telemetry |
| `WebEndpoints` | Models/KrutProject.swift:7 | `Models/KroutonDomainIdentity.swift` under its existing "Web Endpoints" MARK | same subject; `homeURLString` duplicates the `krouton.app` domain already defined there |
| `KrutSecurity` (and `KrutCoreSpec`) | Models/KrutProject.swift | `KrutSecurity.swift` | path checks plus a seal are not a project spec; Naming doc already lists this split for `KrutProject.swift` |
| `ConsoleMasteringConfig` | Models/ConsoleMasteringConfig.swift | `Console/ConsoleMasteringConfig.swift` | sits beside the other console files; it is in PENDING_INTEGRATION.md (decide by 2027-01-31) with no production caller |
| `RipTrackItem`, `VideoExtractTitleItem` | Models/RipAndExtractItems.swift | keep, but rename the file `CopyTaskItems.swift` | "Extract" in the name does not cover the Rip item |
| `PlanetSettings`, `LabelPrintSettings` | Models/PlanetAndPrintSettings.swift | `Models/Label/PlanetSettings.swift`, `LabelPrintSettings.swift` (with `LabelDesign.swift` in the same folder) | two subjects; both are parts of the saved label |
| `MMCCommand` | DriveCommands/MMCCommands.swift:9-69 | keep in `MMCCommand.swift` | file named for its type |
| `MMCInquiry`, `MMCProfile`, `MMCConfiguration`, `MMCDiscInformation`, `MMCSense` | same, :71-258 | `DriveCommands/MMCResponses.swift` | the parsers; the file is about requests |
| `MMCTransport`, `MMCTransportError`, `MMCDriveReport` | same, :260-295 | `DriveCommands/MMCTransport.swift` | the report is the only thing built on top of the transport |
| `ColorMath` | InspectorsAndPrep/ColorMath.swift | `KroutonApp/Shell/DesignSystem/` (20 uses, 19 in KroutonApp, none in other libraries) | OpticalCore is "pure domain models"; this imports SwiftUI and its own doc says "for the theme and label code". A module move: only do it with the naming-doc "Portable core" suite in mind (Suite 31 allows SwiftUI, so this is a judgement call, not a fault) |
| `MainWindowColumns`, `WindowLayout`, `ColumnSize`, `ColumnBreakpoint` | Models/WindowLayout.swift | `KroutonApp/Shell/` (users: KroutonApp 3 files, KroutonVerify 1) | UI layout in the domain module. Same judgement call; Tests/OpticalCoreTests/WindowLayoutTests.swift (121 lines) would move with it. Lower priority than the renames |
| `InspectorsAndPrep/` | folder | rename `Inspection/` with `MediaProbe.swift` and `SectorInspector.swift` | "Prep" is nothing in either file; after `ColorMath` leaves, two files |
| `Models/` (18 files) | folder | subfolders `Formats/` (FormatID, FormatInfo, FormatCatalog, ContentKind, FormatID+..., CDExtraLayout), `Label/` (LabelDesign, PlanetSettings, LabelPrintSettings), `Drives/` (OpticalDriveInfo, BurnTelemetry, BurnSessionReport), `Tracks/` (RedBookTrack, CopyTaskItems, StagedFileEntry), `Project/` (KrutProject, KrutSecurity, KroutonDomainIdentity, DiagnosticLog, WidgetSnapshot, WindowLayout) | 18 flat files across six subjects; it is the module's catch-all |
| `SessionStore.swift` -> keep; `FileReference`, `FileReferenceCache` | Persistence/SessionStore.swift:21-84 | `Persistence/FileReference.swift` | file named for its type; the header block already says it is "independent" |
| `RestoreDecision` + init | Persistence/RunLock.swift:112-143 | `Persistence/RestoreDecision.swift` | decision from a verdict, separate from the lock; naming doc already lists the `RunLock.swift` split |
| tests | Tests/OpticalCoreTests/OpticalCoreTests.swift | split by subject: `CDExtraLayoutTests`, `SpanManifestTests`, `DomainIdentityTests`, `StagedFileEntryTests`, `FormatTextTests` | a 102-line grab bag named for the module (it also carries the XCTest shim: keep that in one `TestSupport.swift`) |

## Stale doc comments
| File:line | Says | Actually |
|---|---|---|
| InspectorsAndPrep/SectorInspector.swift:7 | "Despite the name, it doesn't parse El Torito boot records." | the type used to be `KroutonElToritoBootInspector`; it is `SectorInspector` now, so there is no "name" to be despite. Delete the sentence |
| InspectorsAndPrep/ColorMath.swift:6-7 | "sRGB components, HSB conversion, Display P3 colors and the theme's secondary accents" | the file has two functions: `extractSRGB` and `rgbToHSB` |
| Models/OpticalDriveInfo.swift:51 | "as the drive bank last saw them" | `DriveController` (the doc four lines later says so) |
| Models/BurnTelemetry.swift:305 | "(the drive bank)" | `DriveController` |
| Models/BurnTelemetry.swift:14-15 | `// periphery:ignore` comment above the doc comment, so the `///` is detached from `throughputKBs` by a line comment | put the ignore comment after the doc line, as elsewhere in the module |
| Persistence/SessionStore.swift:4-19 | "Four pieces, each independent: RunLock, SessionStore, FileReference, BurnJournal" | `RunLock` is in RunLock.swift, `BurnJournal` in BurnJournal.swift. Keep two lines per file or delete the block |
| Persistence/SessionStore.swift:158 | "Surface this in your log." | there is no log call; the failed save only keeps `pending` for the next flush |
| Persistence/BurnJournal.swift:72 | "as in BurnKit's BurnEventJournal" | correct, but it makes two similar names; see rename |
| Models/FormatBurnSupport.swift:14-15 | hard-wrapped mid-sentence ("There is no Mode 2 Form 2 writer, so the formats that / need one") | reflow |
| Models/OpticalWorkflowCatalog.swift:3 | MARK "Format and Task Identifiers" | covers the spec struct too (see split) |
| Models/KrutProject.swift:79 | `KrutSecurity` doc: "Path checks ... and passphrase sealing" | fine, but `sealKrutPayload` doc says "Only krouton-verify calls it today": still true (3 uses, one in Verify); mark for review when a caller appears |
| Models/DiagnosticLog.swift:7 | category "MasteringEngine" | banned suffix; see rename |
| CLAUDE.md section 2, module 1 | "29 optical format recipes" | the code calls them catalog rows (`OpticalWorkflowSpec`); "recipe" is a banned word (rule 1) |
| Models/RipAndExtractItems.swift:21,:23 | "Empty: the list starts empty until a disc is read." | accurate, but the constant is named `defaultRedBookTOC`; delete the constant and use `[]` |

## Estimate
- Member renames, everything in the table: about 45 files in OpticalCore and Persistence, plus roughly 60 in KroutonApp, 15 in DriveKit, 10 in KroutonVerify, 8 in tests. The two biggest are `OpticalWorkflowSpec` (73 uses) and the `...SectorsLBA` family (about 115).
- File moves and splits: 14 new files, 7 existing files shrink. No behaviour changes.
- Doc fixes alone: 7 files in OpticalCore and Persistence plus one line in CLAUDE.md. This is the cheapest part and has no conflicts.
- Conflicts with other areas: `sectorsLBA`/`totalSectorsLBA`/`sectorsWrittenLBA` and `volumeTitle` touch DriveKit, VideoKit, ImageKit, NetworkSpool, BurnKit and KroutonApp, so they must land in one commit with `Scripts/apply-renames.py` or be left alone. `SpanningDiscMedium` has AudioKit and NetworkSpool callers. `PoolBurnTicket` (and `waitingTasks`) is shared with BurnKit's `BurnPool` and its tests. PR #92 (`CarAudioDiscPreparer`, `StateStore+BurnInput`, `StateStore+PhysicalBurn`) is not touched by anything above, except that `FormatBurnSupport.swift:51` mentions `CarAudioDiscPreparer` in a comment: after #92.
- Anything saved (rule 8): `volumeTitle`, `totalSectorsLBA` on `KrutCoreSpec` are fixed by `CodingKeys`, so Swift names can change freely. `EmbeddedLabelSpec`, `RedBookTrack`, `PoolBurnTicket`, `DrivePoolState`, `BurnJournalRecord` and `WidgetSnapshot` encode their property names, so renaming a property is a format change (free until the first release). Renaming a type is always safe.
