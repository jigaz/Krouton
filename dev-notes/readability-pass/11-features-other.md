# Features: Label, Data, Depot, Retro, Rip, Video (Sources/KroutonApp/Features)

## Summary
Folder sizes are fine (largest is Label, 13 files) and the `Type+Role.swift` pairings are mostly sound.
The biggest readability problem is the mismatch between what the user sees and what the files are called:
the sidebar groups are BURN / DISC IMAGE DEPOT / COPY / LABEL (`SidebarGroup`), but the folders are
`Data`, `Retro`, `Video`, `Rip`, `Depot`, `Label`. Only `Depot` and `Label` match; `Rip` is the COPY group;
`Data`, `Retro` and `Video` are three of the six Burn sub-workspaces, and `Data` also holds the Disc Image
Inspector, which isn't a data-disc workspace. Four files are named with a plural "...Workspaces" while the
type inside is singular `...WorkspaceView`. Member names carry theme or product words
(`photoshopLeftToolRail`, "Stage 1" comments) and long sentence-style names. Order problems are small:
a misplaced doc comment and a dispatcher living in the wrong file.

## Top 10 (most help to a reader first)
1. Rename the files whose names don't match their type or the app: `DataAndArchivalWorkspaces*.swift` ->
   `DataAndArchivalWorkspaceView*.swift`, `CopyAndRipWorkspaces*.swift` -> `CopyAndRipWorkspaceView*.swift`
   (CopyWorkspaceView would be better, see 2), `RetroConsoleWorkspaces.swift` -> `RetroConsoleWorkspaceView.swift`,
   `VideoAuthoringWorkspaces.swift` -> `VideoAuthoringWorkspaceView.swift`, `DiscImageInspectorWorkspace.swift` ->
   `DiscImageInspectorWorkspaceView.swift`, `DiscLabelWorkspace*.swift` -> `DiscLabelWorkspaceView*.swift`.
   Rule 5 (file = main type) already says this; today a reader greps `struct DataAndArchivalWorkspaceView` and finds
   no such file. Note: Suite 2 pairing check and any krouton-verify suite that opens these by path (grep
   `"DataAndArchivalWorkspaces"` in Sources/KroutonVerify) must move with them.
2. Rename the `Rip/` folder to `Copy/` and its type `CopyAndRipWorkspaceView` -> `CopyWorkspaceView`. The sidebar group
   is COPY (`SidebarGroup.copy`, routed at Shell/Workspace/MainWorkspaceView.swift:245); the folder name "Rip" names
   only one of its four tasks (Duplicate, Rip Audio CD, Extract Video Disc, Rescue; see doc comment at
   Rip/CopyAndRipWorkspaces.swift:31). Same for the extension files: `+AudioUX`, `+VideoUX`, `+RescueUX` ->
   `+AudioRip`, `+VideoExtraction`, `+Rescue` (they hold actions as well as UX; the "UX" suffix says nothing).
3. Move the Disc Image Inspector out of `Data/` (it is `workspaceKind .discImageInspector`, a separate Burn-group
   workspace routed at Shell/NavigationAndRack/BurnWorkspaceView.swift:79, not a data/archival disc) into a new
   `Features/Inspect/` folder, or at least next to its sibling: `Data/DiscImageInspectorWorkspace.swift` ->
   `Inspector/DiscImageInspectorWorkspaceView.swift`.
4. Group `Burn` sub-workspaces under one parent folder so the folders say what the user sees. Proposed layout:
   `Features/Burn/{Data, Video, Retro, Inspector}`, `Features/Depot`, `Features/Copy`, `Features/Label`
   (AudioCD is another area's). Today `Data`, `Video`, `Retro` look like peers of `Depot` and `Label` but are
   sub-workspaces of BURN, as `BurnWorkspaceView`'s switch shows. If that is too much churn, skip the parent and do 1-3.
5. `photoshopLeftToolRail()` (Label/DiscLabelWorkspace+BarsAndRails.swift:117, caller DiscLabelWorkspace.swift:127) names
   a competitor's product, and the call-site comment says "Photoshop-Style Left-Hand Vertical Icon Rail". Rename
   `toolRail()`; fix the comment. Same file: `topHeaderBar` -> `headerBar`, `bottomCanvasStatusBar` -> `canvasBar`
   (the MARK already says "Canvas Bar").
6. `contextualInspectorPanel()` (the tool-to-inspector dispatcher) sits in `+BackgroundInspector.swift:11` under a file
   header "Disc Label Inspector and Background Tool". It is the one function that switches over every `LabelTool`; move
   it to DiscLabelWorkspace.swift next to `body` (it is called from there) and name it `toolInspector()`.
7. `DiscLabelWorkspace+LayerAndGeometryInspectors.swift` is four subjects: Disc Size tool, Select tool + layer list,
   contour tracing, tracklist stamping + a generic binding helper. Rename to match the tools
   (`+SelectInspector`, `+DiscSizeInspector`) and put the actions in `+LayerActions`; see File order.
8. Doc comment orphaned in Depot/DepotWorkspaceView.swift:47-48 (see Stale doc comments); plus MARK order.
9. `Data/DataAndArchivalWorkspaces.swift` holds `stagedFileTableRow` and `emptyStageSubtitle` after a 120-line `body`; the
   empty/table pieces belong beside the other stage views (`FinderDiscStageView`, or a `+StagedFileTable` extension).
10. Small misleading names: `depotBadge` in the Disc Image Inspector (a badge, nothing to do with the Depot; 5 uses
    in one file) -> `infoBadge`; `labelWorkspaceSubStore` (property on StateStore, type already `LabelWorkspaceStore`) ->
    `labelWorkspace`/`labelWorkspaceStore` (68 uses, 11 files incl. Shell/App/WorkspaceCommands*.swift, StateStore.swift).

## Member renames
| File | Current | Proposed | Why | Call sites (count; other modules) | Saved/Codable? |
|---|---|---|---|---|---|
| Label/DiscLabelWorkspace+BarsAndRails.swift:117 | `photoshopLeftToolRail()` | `toolRail()` | competitor name; side is incidental | 2 (1 call); none | no |
| same:12 | `topHeaderBar(preset:)` | `headerBar(preset:)` | "top" is redundant | 2; none | no |
| same:232 | `bottomCanvasStatusBar(preset:)` | `canvasBar(preset:)` | matches MARK "Canvas Bar" | 2; none | no |
| Label/...+BackgroundInspector.swift:11 | `contextualInspectorPanel()` | `toolInspector()` | says which tool drives it | 2; none | no |
| Label/...+LayerAndGeometryInspectors.swift:235 | `traceActiveGPUPatternContoursWithVision()` | `traceContours()` | 8 words; the framework and "GPU" are how, not what | 2; none | no |
| same:260 | `stampProjectTracklistOrManifestOnDisc()` | `stampTrackOrFileList()` | the label shows a list of tracks or files | 4; also used in Shell/StateAndModels/StateStore+BackendBridges.swift and Features/AudioCD/AudioMasteringWorkspaces.swift (check whether those are the same-named StateStore method; only rename the view method) | no |
| same:123, 128 | `addDefaultCurvedTextLayer()`, `deleteSelectedLabelTextLayer()` | `addCurvedText()`, `deleteSelectedText()` | "Default", "Layer", "Label" add nothing | 2 each; none | no |
| same:137 | `backgroundStyleTitle(_:)` | `VectorBackgroundStyle.title` (extension, like the other `...Names` extensions) | every other display name is a `title` extension | 2; none | no |
| same:267 | `safeTextElementBinding(...)` | `textBinding(for:)` | "safe" hides that it guards a missing index | 11; none | no |
| Label/...+TextInspector.swift:317 | `workspaceSwatchButton(_:c1:c2:)` | `colorPairSwatch(_:primary:secondary:)`, move to `+BackgroundInspector` (only caller) | "workspace" is meaningless; c1/c2 unclear | 5; none | no |
| Label/DiscLabelArtworkCanvas+Elements.swift:103 | `computeProportionalArcGlyphs(...)` | `arcGlyphPlacements(...)` | rule 7: noun for pure result | 2; none | no |
| same:219, 228 | `resolveFontDesign(_:)`, `blendColors(_:_:fraction:)` | `fontDesign(from:)`, `blend(_:_:fraction:)` | rule 7 | 2 and 3; none | no |
| same:10, 259 | `renderTextElementView`, `renderVectorShapeView` | `textElementView`, `vectorShapeView` | they return views; "render" suggests drawing to bitmap, which LabelKit does | 2 and 3; none | no |
| same:176 | `postScriptFontName(fontDesignRaw:isBold:)` | keep | fine | | |
| Label/AutoLabelStoreAdapter.swift:29 | `generateAndApply(to:)` | `applyAutoLabel(to:)` | the type is already "auto label"; says the effect | 4; Shell/StateAndModels/StateStore+BackendBridges.swift | no |
| Rip/CopyAndRipWorkspaces+AudioExtraction.swift:11 | `rescanOpticalDiscForCopyTask(isAudioRipTask:fetchMetadata:)` | `rescanDisc(forAudioRip:fetchMetadata:)` | | 8; none | no |
| same:68 | `lookupMusicBrainzMetadata(for:)` | `fetchMusicBrainzMetadata(for:)` | network call, not a lookup in memory | 4; none | no |
| same:114 | `startHardwareAudioCDExtraction(onlyTrackNumber:)` | `ripAudioCD(onlyTrack:)` | "Hardware" is noise; verb the user knows is "rip" | 5; none | no |
| Rip/CopyAndRipWorkspaces+VideoUX.swift:9, 32 | `promptForCopySourceOrFolder`, `startVideoOrDiscExtraction` | `chooseCopySource(forAudioRip:)`, `extractVideoDisc(isShrink:)` | "prompt" is ambiguous (asks vs shows a panel) | 2 and 3; none | no |
| Rip/CopyAndRipWorkspaces.swift:322 | `unifiedOpticalRescueMapCard` | `rescueMapCard` | "unified optical" adds nothing; pairs with `rescueMapBar`, `rescueWorkspaceDeck` | 2; none | no |
| Rip/...+RescueUX.swift:9 | `rescueWorkspaceDeck` | `rescueCard` | "Deck" is the old hardware theme and the card type is `MasteringDeckCard` (rename of that type is another area's) | 2; none | no |
| Data/DataAndArchivalWorkspaces+DeckControls.swift:15, 170 | `dataDeckTopControlsSection`, `dataDeckBottomOptionsSection` | `formatOptionsSection`, `discOptionsSection` (read the body: top = per-format switches, bottom = volume options) | name by content, not position | 3 and 2; none | no |
| Data/DataAndArchivalWorkspaces.swift:145 | `emptyStageSubtitle(isUniversalHybrid:)` | keep, but see placement | | | |
| Data/DiscImageInspectorWorkspace.swift:251 | `depotBadge(_:color:)` | `infoBadge(_:color:)` | not the Depot | 5; none | no |
| Video/VideoAuthoringWorkspaces.swift:83 | `videoStagingDropZoneSection()` | `dropZoneSection` (the MARK says "Drop Zone") | | 2; none | no |
| Shell StateStore.swift:26 | `labelWorkspaceSubStore` | `labelWorkspace` | type is `LabelWorkspaceStore` since rule 4 | 68; 11 files in Shell + Features/Label | no (not Codable) |

## File order
| File | Problem | Proposed section order |
|---|---|---|
| Depot/DepotWorkspaceView.swift:47-52 | A doc comment for `depotChannelHeadline` sits above `// MARK: - Expert Mode Wording`; the headline var then appears 30 lines later. Wording helpers precede `body`; subviews MARK (267) is generic. | properties, body, `// MARK: - Channel Header` (depotChannelHeadline, depotHeroSelectedItem), `// MARK: - Search Bar and Grid` (private subviews), `// MARK: - Expert Mode Wording` last |
| Label/DiscLabelWorkspace.swift | `LabelTool` enum (54 lines) then view; `// MARK: - Subviews` at 240 holds only `showTransientBanner` (an action) | properties, body, `// MARK: - Banner` (showTransientBanner); put `toolInspector()` after body (item 6); move LabelTool to `LabelTool.swift` (reused by the five inspector files) |
| Label/DiscLabelWorkspace+TextInspector.swift:310-317 | `exportLabel` (Print tool/header action) and `workspaceSwatchButton` (Background tool) live in the Text inspector; `@MainActor` precedes a doc comment (line 311-312) | `exportLabel` -> `+PrintInspector.swift` under `// MARK: - Export`; swatch button -> `+BackgroundInspector.swift` |
| Label/DiscLabelWorkspace+BackgroundInspector.swift | File mixes dispatcher, background tool, and `KaleidoscopeMirrorRig.title` extension; the extension is fine at the end under its own MARK | dispatcher out (item 6); then Background Tool, Swatches, Mirror Rig Names |
| Label/DiscLabelWorkspace+LayerAndGeometryInspectors.swift | Four subjects, with an actions block (123-132) wedged between Disc Size tool and Select tool | `// MARK: - Select Tool and Layer List`, `// MARK: - Disc Size Tool` (move to own file), `// MARK: - Layer Actions` (add/delete text, trace contours, stamp list, textBinding) |
| Label/DiscLabelArtworkCanvas.swift:16 | Comment "Stage 1 explicit reactive inputs (with defaults for backward compatibility)": build-phase leftover; there is no older caller | delete the phrase; properties then body then sub-views |
| Data/DataAndArchivalWorkspaces.swift | 120-line `body`, then `emptyStageSubtitle`, `stagedFileTableRow` | properties, body, `// MARK: - Empty Stage`, `// MARK: - Staged File Table` |
| Data/DataAndArchivalWorkspaces+DeckControls.swift | MARK "Data & Archival Deck Header (Wide and Narrow Bars)" describes neither section (they are top controls and bottom options); `parityReadout` first | `// MARK: - Format Options` (top), `// MARK: - Disc Options` (bottom), `// MARK: - Recovery Data Readout` (parityReadout) |
| Data/DiscImageInspectorWorkspace.swift | Fine; MARK header lacks a file doc comment (file > 60 lines) | add one-paragraph doc |
| Retro/RetroConsoleWorkspaces.swift:118 | `static func summary(of:)` is an internal API placed after the private row builder | properties, body, `// MARK: - Staged Image Row`, `// MARK: - Console Summary` (summary), conversionTitle last |
| Rip/CopyAndRipWorkspaces.swift | `RipCancelToken` and `RipTrackOutcome` are two unrelated helper types in the view file (RipTrackOutcome is at the bottom, 372) | move both to `RipCancelToken.swift` and `RipTrackOutcome.swift` (Rule 5); view file then holds only the view |
| Rip/+AudioUX / +VideoUX / +RescueUX | MARKs repeat the file name ("CopyAndRipWorkspaces — AudioUX"), saying nothing about the subject | `// MARK: - Audio CD Rip`, `// MARK: - Video Disc Extraction`, `// MARK: - Rescue` |
| Depot/DepotHeroBannerView.swift | private modifier + extension precede the view with MARK "Banner Text Outline"; fine, but unused imports (Combine, UniformTypeIdentifiers) are a reader trap | trim imports |
| Depot/WorkflowBlueprintView.swift | No file doc comment, no MARK, 114 lines; reads `StateStore.shared` inside `body` (line 10) though it receives `item`/`accent` | add doc and MARK; pass what it needs |
| Video/VideoAuthoringWorkspaces.swift | Comment about "what isn't authored" (lines 14-17) sits among stored properties; no file doc comment | move it into a type doc comment |

## File and folder placement
| What | From | To | Why |
|---|---|---|---|
| Folder `Rip` | Features/Rip | Features/Copy | sidebar group COPY |
| `CopyAndRipWorkspaces*.swift` (5) | Rip/ | Copy/`CopyWorkspaceView*.swift` | type = file |
| `RipCancelToken`, `RipTrackOutcome` | CopyAndRipWorkspaces.swift | own files in Copy/ | rule 5 |
| `DiscImageInspectorWorkspace.swift` | Data/ | Inspector/ (or Burn/Inspector) | not a data-disc workspace |
| `DataDiscHeaderBannerView.swift` holds `extension SpanningDiscMedium { var title }` | Data/ | `SpanningDiscMedium+Title.swift` next to the other `...Names` extensions, or into `FinderViewOptionsPopover`-style "Option Names" file | a model's display names live with the view that happens to be first to use them |
| `FinderViewOptionsPopover.swift` holds four display-name extensions (`FinderSortKey`, `FinderGroupKey`, `FinderLabelPosition`, `FinderTagColor`, lines 247-297) | Data/ | `FinderOptionNames.swift` | one subject per file, 50 lines |
| `PlanetSettings.Projection/Seam` and `LabelPrintSettings.Target` display-name extensions | Label/+PlanetInspector, +PrintInspector | `Label/LabelOptionNames.swift` (together with `KaleidoscopeMirrorRig.title` from +BackgroundInspector and `VectorBackgroundStyle.title`) | the same pattern as Data's; one place to find a title |
| `LabelTool` | DiscLabelWorkspace.swift | `LabelTool.swift` | rule 5; used by five extension files |
| Data stage view family: `FinderDiscStageView*.swift` (3), `FinderViewOptionsPopover` (and new `FinderOptionNames`) | Data/ | Data/Finder/ | Data has 8 files in three subjects (Data/Archival workspace, Finder stage, inspector); a subfolder makes the workspace file easy to find |
| Label (13 files) | Label/ | optional: `Label/Inspectors/` (Shapes, Background, Adjust, Print, Planet, Text, Select/DiscSize), `Label/Canvas/` (ArtworkCanvas, +Elements, BackgroundLayer) | tool inspectors are 8 of 13 files |
| `AutoLabelStoreAdapter` | Label/ | keep; but "Adapter" is not a rule-4 suffix. Consider `AutoLabelApplier` (4 uses; Shell/StateAndModels/StateStore+BackendBridges.swift) | says what it does |
| `AVCHDPanelView` | Video/ | keep, or `Video/AVCHDPanelView` is fine; the type is a Panel, not a Workspace: rule 4 lists `View`; fine |

## Stale doc comments
| File:line | Says | Actually |
|---|---|---|
| Depot/DepotWorkspaceView.swift:47-48 | "The hero banner's badge, title and subtitle, already localized..." (above MARK Expert Mode Wording) | belongs to `depotChannelHeadline` (line ~72), not to the following `stagedEntryDetail` |
| Depot/DepotItemCardView.swift:7-9 | file comment "one per disc image, in a grid"; MARK "Depot Banner and Catalogue Cards" | file has only `DepotItemCardView`; the banner is `DepotHeroBannerView`; "Catalogue" is British (rule 6 / `DepotCatalog`) |
| Label/DiscLabelArtworkCanvas.swift:16 | "Stage 1 explicit reactive inputs (with defaults for backward compatibility)" | `LabelTool` rename note already calls "Stage 1" a leftover build phase; no backward-compat callers remain |
| Label/DiscLabelWorkspace.swift:126 | "Photoshop-Style Left-Hand Vertical Icon Rail" | the tool rail |
| Label/DiscLabelWorkspace+TextInspector.swift:310-312 | `@MainActor` then `///` doc | attribute should follow the doc comment; the function belongs to Print |
| Label/DiscLabelWorkspace+BackgroundInspector.swift:5 | header "Disc Label Inspector and Background Tool" | also holds the mirror-rig names; dispatcher moves out |
| Data/DataAndArchivalWorkspaces+DeckControls.swift:4 | "Data & Archival Deck Header (Wide and Narrow Bars)" | file holds a parity readout, the format options and disc options; no header |
| Data/DataDiscHeaderBannerView.swift:3-4 | "mirroring Audio CD's `AudioDiscHeaderBannerView`" | verify the name exists (grep before editing); if it was renamed, update |
| Rip/CopyAndRipWorkspaces.swift:9 | MARK "CopyAndRipWorkspaces" above `RipCancelToken` | the MARK is for the file; the first type is the cancel token, not the workspace |
| Video/VideoAuthoringWorkspaces.swift:14-17 | comment on `isVCDFormat` neighbours says these formats "burn a folder that is already authored" | it sits above `isVCDFormat`, and reads as describing it; make it a type doc |

## Estimate
- Top 1-3 (file/folder renames and the Copy rename): about 20 files in these six folders. The user-visible type renames
  (`CopyAndRipWorkspaceView` -> `CopyWorkspaceView`) also touch Shell/Workspace/MainWorkspaceView.swift:245, and any krouton-verify
  suite string-matching on type or path names (grep Sources/KroutonVerify for `CopyAndRip`, `DataAndArchival`,
  `DiscLabelWorkspace`, `RetroConsoleWorkspace`, `VideoAuthoringWorkspace`).
- Label member renames: 13 files, all inside Label except `labelWorkspaceSubStore` (11 files incl. Shell/App/WorkspaceCommands*.swift,
  Shell/StateAndModels/StateStore.swift, StateStore+LabelExport.swift) and `generateAndApply`/`stampProjectTracklist...`
  (StateStore+BackendBridges.swift, Features/AudioCD/AudioMasteringWorkspaces.swift). Conflicts with the AudioCD area on
  the second and with the Shell area on `labelWorkspaceSubStore` and on the `MasteringDeckCard`/"Deck" naming.
- Full pass: about 33 files (all 33 in the six folders: 13 Label, 8 Data, 4 Depot, 1 Retro, 5 Rip, 2 Video) plus 6 outside.
- Nothing here touches saved formats: no raw value, Codable key or window id is renamed.
