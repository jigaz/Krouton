# Features/AudioCD (including Splice/)

Files read in full: all 9 top-level files and all 11 files in `Splice/` (4,196 lines). `Sources/KroutonApp/Features/AudioCD`, 20 files, so no folder-size problem at the top level.

## Summary
The area is fairly readable: the controller and the Splice files have good doc comments and clear subjects, and the folder name matches the manual's "Audio CD". The problems are:
1. The three `AudioMasteringWorkspaces*.swift` files are named for a type that doesn't exist. They hold `RedBookAudioWorkspaceView`, and the two `+Role` files don't pair with any `AudioMasteringWorkspaces` type.
2. One concept has two names. Users see "Track Montage Editor", "TRACK MONTAGE", "Montage" column and the ⇧⌘M menu item. The code says Splice, except for the property `montageState` (26 uses) and comments. The theme word "foosh" is still in two doc comments.
3. Several files hold more than one subject, and `startEndPullHandle` is by mistake outside its struct.
4. Member names are `get`-free but vague in places: `bottomTransportFooter`, `analysis` (holds states), `startTransitionAudition` (also stops), `superimposed`, `onHandleFinderDrop`, `formatFramesToMMSSFF` (rule 7's own example).
5. `RedBookAudioWorkspaceView` has two dead `@State` properties, copied into the batch bar.

## Top 10 (most help to a reader first)
1. **Rename the three workspace files to match their type.** `AudioMasteringWorkspaces.swift` -> `RedBookAudioWorkspaceView.swift`, `+TrackRows` -> `RedBookAudioWorkspaceView+TrackRows.swift`, `+Footer` -> `RedBookAudioWorkspaceView+Footer.swift` (rule 5). The name "Audio Mastering Workspaces" is a leftover plural: the user sees "Audio CD" and the Format Chooser's "Red Book Audio CD". Also rename `AudioMasteringBatchAndDiscViews.swift`, which holds 4 unrelated types (see placement). Only outside references are a comment in `PillControls.swift:7` and `PENDING_INTEGRATION.md:70`.
2. **Settle Splice vs Montage.** The window, menu, tutorial, manual and header say "Track Montage Editor"; the type names say Splice (rule 2 already chose that and kept the window title). Make the code consistent: `montageState` -> `windowState` (26 uses, all in AudioCD: `RedBookAudioWorkspaceView` 3, `TrackRows` 2, `SpliceWorkspaceView` 13, `HeaderBar` 4, `FloatingWindowView` 4), and comments saying "Track Montage Editor" -> "Splice editor (window title: Track Montage Editor)". Add one line to the manual glossary (`manual-11-glossary.md` has no Splice or Montage entry) so the code name and the app name meet in one place.
3. **Fix the stray `startEndPullHandle`.** `Splice/SpliceCanvasArea.swift:359-366` sits after the closing brace of `SpliceHandleOverlay` (line 357), at file scope, indented as if inside it. Move it up into the struct next to `railBadge` (it is called at lines 186-187). A reader looking for the helper in the struct won't find it.
4. **Delete the dead `@State showISRCBatchPopover` and `batchISRCSeed`** at `AudioMasteringWorkspaces.swift:29-30`. Nothing reads them; the live copies are `private @State` in `AudioBatchSelectionActionBarView` (`AudioMasteringBatchAndDiscViews.swift:15-16`). The twin names suggest the view owns the popover.
5. **Rename `RedBookAudio.formatFramesToMMSSFF` -> `timecode(frames:)`** (rule 7's own example) and the local `formatMMSSFF(_ seconds:)` in `SpliceCanvasArea.swift:353` -> `timecode(seconds:)`. 12 uses: 5 in AudioCD, 7 in AudioKit (`RedBookAudio.swift:35,148,151`, `AudioProject.swift:396,398,423`, `MountedAudioCDReader.swift:115`). Drop the `formatDB` pair too (see table).
6. **Split `SpliceWaveformCanvas.swift`** (393 lines, 4 subjects): `SpliceCanvasSnapshot` and `SplicePalette` (incl. 60 lines of HSB colour maths, lines 4-107) -> `SpliceCanvasSnapshot.swift` and `SplicePalette.swift`; the view and its private renderer stay. Likewise move `SplicePopOutTransition` out of `SpliceWindowState.swift` and `ABComparison` out of `SpliceWorkspaceView.swift:244`.
7. **Name the footer for what it is.** `bottomTransportFooter` (`+Footer.swift:9`) is not a transport; it is the track table's footer -> `trackTableFooter`. In the same area `audioMasteringDeckHeaderSection` -> `deckHeader`, `audioTracklistSection` -> `trackTable`, `trackRowView` -> `trackRow`, `inlineCrossfadeDrawer` -> `spliceDrawer`. The `audio…Section` prefix repeats the type's own subject; all are used once or twice, inside AudioCD.
8. **`SpliceAudioAuditioner.startTransitionAudition` also stops** (`SpliceAudioAuditioner.swift`: "if isPlaying || loadTask != nil { stop(); return }"). Every caller is a play/stop button. Rename `toggleAudition(...)`; 5 uses, all in AudioCD. Same for the stale `leadLagSeconds` comment (below).
9. **Bools that don't read as assertions** in the Splice controls: `superimposed` (18 uses) -> `isSuperimposed`; `showSum` (8) -> `showsSum`; `highlightLoudFrames` (10) -> `highlightsLoudFrames`. All inside Splice/ and the `SpliceCanvasSnapshot` that carries them; none is saved.
10. **Suffix cleanup in rule 4 terms:** `AudioBatchSelectionActionBarView` (2 uses) -> `TrackSelectionBar` (the "Bar" and "View" say the same; "Batch" and "Action" are noise), `AudioAdditionalDiscHeaderView` (3) -> `DiscHeaderView`, `AudioTrackReorderDropDelegate` (2) -> `TrackReorderDropDelegate`. The "Audio" prefix is the folder's job. Optional, lower value than 1-9.

## Member renames
| File | Current | Proposed | Why | Call sites (count; other modules) | Saved/Codable? |
|---|---|---|---|---|---|
| `AudioKit/RedBookAudio.swift:35` (used here in `+TrackRows` 1, `+Footer` 1, `BatchAndDiscViews` 2, `SpliceCanvasArea` 1) | `formatFramesToMMSSFF(_:)` | `timecode(frames:)` | rule 7 example | 12; 7 in AudioKit | no |
| `SpliceCanvasArea.swift:353` | private `formatMMSSFF(_ seconds:)` | `timecode(seconds:)` | same word as above; it only converts and wraps | 3 | no |
| `SpliceCanvasArea.swift:349` | private `formatDB(_:)` | `decibelText(_:)` | noun for a pure result | 2 | no |
| `AudioMasteringWorkspaces.swift` / `+Footer.swift:9` | `bottomTransportFooter` | `trackTableFooter` | not a transport | 2 | no |
| `AudioMasteringWorkspaces.swift` | `audioMasteringDeckHeaderSection`, `audioTracklistSection` | `deckHeader`, `trackTable` | prefix repeats the type's subject; "Section" is noise | 2 each | no |
| `+TrackRows.swift:76` | `trackRowView(track:discNumber:trackNum:isLastOnDisc:totalDiscs:)` | `trackRow(...)` | members aren't suffixed `View`; also `trackNum` here vs `trackNumber` in Splice, one spelling | 2 | no |
| `+TrackRows.swift:77` | `let isLastTrack = isLastOnDisc` | delete the alias, use `isLastOnDisc` | two names for the same Bool in one function | 6 | no |
| `+TrackRows.swift:78` | local `tr` | `transition` | unclear abbreviation (also `s`, `dNum`, `val`, `newPerf`, `idx01Sec` elsewhere) | 20 | no |
| `+TrackRows.swift:53` | `audioLengthText(frames:)` | `lengthText(frames:)` | prefix repeats subject | 2 | no |
| `+TrackRows.swift:58` | `static minutesAndSeconds(frames:)` | move to `RedBookAudio` next to `timecode(frames:)`, keep name | `AudioAdditionalDiscHeaderView` reaches into the workspace view's statics (`BatchAndDiscViews.swift:169-170`) | 5 | no |
| `AudioMasteringWorkspaces.swift:16` | `montageState` | `windowState` | Splice, not Montage (rule 2) | 26; none outside | no |
| `AudioMasteringWorkspaces.swift:21` and 23 others | `onHandleFinderDrop` | `onFinderDrop` | "on…Handle…" doubles the verb | 23 (19 in Shell/Features outside AudioCD: `BurnWorkspaceView`, `MainWorkspaceView`, `DiscImageInspectorWorkspace`, ...) | no. Do with the Shell/Data audits, not here alone |
| `AudioProjectController.swift` | `analysis: [UUID: AnalysisState]` | `analysisStates` | it holds states, not analyses; `readyAnalysis(_:)` returns the real one | 67 hits of the word, ~25 on this property; outside: `TrackTitleTidier.swift:46` | no |
| `AudioProjectController.swift` | `readyAnalysis(_:)` | `finishedAnalysis(for:)` | label, and "ready" mixes with `.ready` case | 5 | no |
| `AudioProjectController.swift` | `preview(_:after:)` / `commitTransition(_:after:actionName:)` | `previewTransition(...)` | `preview` alone could be audio preview (the Auditioner); `commit` pair needs the same noun | 5 / 8 | no |
| `AudioProjectController.swift` | `remove(_:)` / `removeTracks(_:)` / `moveTrack(from:to:)` / `move(_:by:)` | `removeTrack(_:)` / `removeTracks(_:)` / `moveTrack(from:to:)` / `moveTracks(_:by:)` | one verb+noun pattern; now two spellings of "move" | ~12 | no |
| `AudioProjectController.swift` | `startAnalysis(of:)` (internal, 1 caller outside) | keep but `private` unless `TrackTitleTidier` needs it | wider than needed | 5 | no |
| `Splice/SpliceAudioAuditioner.swift` | `startTransitionAudition(trackID:outgoingURL:incomingURL:spec:suppressedAtDiscBoundary:)` | `toggleAudition(...)` | it also stops; name says only "start" (misleading) | 5 | no |
| `Splice/SpliceAudioAuditioner.swift` | `updateLiveSpec(_:forTrackID:suppressedAtDiscBoundary:)` | `publishLiveSpec(...)` | it publishes into the mailbox, as its doc says | 3 | no |
| `Splice/SpliceWindowState.swift:12` | `isFloatingWindowOpen` / `SpliceWorkspaceView.isFloatingWindow` | keep `isFloatingWindowOpen`; rename the view's Bool `isInFloatingWindow` | same word, two meanings: "this view is in the window" vs "the window is open" | 14 | no |
| `Splice/SpliceCanvasSnapshot` | `superimposed`, `showSum`, `highlightLoudFrames` | `isSuperimposed`, `showsSum`, `highlightsLoudFrames` | Bool assertions | 18 / 8 / 10 | no |
| `Splice/SpliceWaveformCanvas.swift:39` | `SplicePalette.themePeakOffshoot(from:hueShift:)` | `peakHighlight(from:hueShift:)` | "offshoot" hides what it is; the properties are already `…Highlight` | 3 | no |
| `Splice/SpliceWaveformCanvas+Accessibility.swift` | `spokenDescription(_:mode:)` | keep | fine | | |
| `Splice/SpliceControlsBar.swift:25` | `xFadeSliderNormalizedBinding` | `crossfadeLengthSlider` | abbreviation; says how, not what | 2 | no |
| `AudioMasteringBatchAndDiscViews.swift:235` | `discMetadataFields(_ dNum:fieldWidth:)` | `discMetadataFields(discNumber:fieldWidth:)` | unlabelled abbreviation | 3 | no |
| `AudioMasteringBatchAndDiscViews.swift` | `AudioBatchSelectionActionBarView`, `AudioAdditionalDiscHeaderView`, `AudioTrackReorderDropDelegate` | `TrackSelectionBar`, `DiscHeaderView`, `TrackReorderDropDelegate` | see Top 10 #10 | 2, 3, 2 | no |
| `Shell`: window id `"track-montage"`, `WindowRouter.openTrackMontageWindow()` | `openTrackMontageWindow` -> `openSpliceWindow`; the id stays | rule 2 (the id is state-restored, keep it, rule 8) | 3 (`WindowRouter`, `WorkspaceCommands+EditAndView.swift:186`, `TutorialController.swift:131`) | id is saved: do not change |

Not renames (checked, fine): `AudioProjectController`, `LiveTransition`, `AnalysisState`, the `…Binding` properties, `canMove`, `isTransitionSuppressedByDiscBreak(after:)`, `SpliceLoudnessModel.match/refreshPeak/clearNote`, `CasePhotoImport`.

## File order
| File | Problem | Proposed section order |
|---|---|---|
| `AudioMasteringWorkspaces.swift` | Properties, computed state, `body`, then `tidyTitlesButton` (line 99), then the deck header, album fields, table. The reader meets `tidyTitlesButton` before the sub-view that uses it (line 209). Header title text sits in `deckHeaderTitle` above `body`. | properties (`store`, spec, bindings) -> `@State` -> computed (`controller`, `project`, `showsArtistAndISRCColumns`, `allTracksSelected`) -> `body` -> `// MARK: - Deck Header` (`audioMasteringDeckHeaderSection`/`deckHeader`, `deckHeaderTitle`, `albumTitleField`, `albumArtistField`, `tidyTitlesButton`) -> `// MARK: - Track Table` |
| `AudioMasteringWorkspaces+TrackRows.swift` | MARK says "Red Book Audio CD Track Row, ISRC Fields & Crossfade Drawer" (a list, not a subject). Order is ISRC fields, lengths, row, drawer; the row calls fields and lengths first. | `// MARK: - Track Row` (`trackRow`, then `trackPerformerAndISRCFields`) -> `// MARK: - Crossfade Drawer` (`inlineCrossfadeDrawer`) -> `// MARK: - Lengths` (`audioLengthText`, `plainTracklistSummary`; `minutesAndSeconds` moves to AudioKit) |
| `AudioProjectController.swift` | Mostly right. `applyProbe` (private) sits mid-API between `add` and the bindings (line ~198); `startAnalysis` and `registerUndo` are at the end with the other privates; `startAnalysis` is the public-ish step that `init` runs first. The MARK "Preview (per frame, cheap — publishes ...)" is a sentence. | Reading -> Transitions (`preview`, `commit`, `isTransitionSuppressedByDiscBreak`) -> Editing (`edit`, titles, performers, ISRC, move, remove, batch, `add`, `applyProbe`) -> Bindings (CD-Text, album, per-disc, break, `writeCDTextBinding`) -> Lifecycle (`restore`, `clearAll`) -> Undo -> Analysis |
| `AudioMasteringBatchAndDiscViews.swift` | One MARK for four types; `DigitsOnlyTextField` and the drop delegate have no MARK. | split by type (see placement); inside the bar, `expertBatchTools` is already after `body`: good |
| `CarSafeAudioWorkspace.swift` | `body` is a single 130-line closure with the deck header, options grid, empty state and the row list inline; header comment is a MARK only (file is 168 lines, no file comment). Row view is mis-indented from line 127 to 160 (nested `ForEach`). | properties -> computed -> `body` (calls `deckHeader`, `optionsGrid`, `fileList`) -> `// MARK: - Deck Header` -> `// MARK: - File List` -> `// MARK: - Row` (`profileLabel` comes after the row that uses it) |
| `CasePhotoTrackListViews.swift` | OK order (import model -> button -> sheet). It holds a non-view `@Observable` model in a "Views" file. | see placement |
| `Splice/SpliceWorkspaceView.swift` | `body` is a 165-line mix of ghost mode, header callbacks (`onReset` and `onAddSubIndex` bodies are inline logic), canvas branch duplicated for floating vs inline (lines 160-186 differ only by `.frame`), resizer handle. `ABComparison` at the end. | properties -> `@State` -> computed (`palette`, `snapshot`, `peakReadout`, `bpmSummary`) -> `body` -> `// MARK: - Ghost View` -> `// MARK: - Header Actions` (`reset`, `addSubIndex`, `togglePopOut`) -> `// MARK: - Canvas` (one `SpliceCanvasArea`, frame chosen by `isFloatingWindow`) -> `// MARK: - Height Handle` |
| `Splice/SpliceWindowState.swift` | MARK says "Track Montage Editor Window State" but the file ends with an unrelated `ViewModifier`. Constants (`baseCanvasHeight`) sit after stored properties. | nested/static constants (`shared`, `baseCanvasHeight`) -> stored -> computed -> `animatePopOut` |
| `Splice/SpliceCanvasArea.swift` | `startEndPullHandle` outside the struct (Top 10 #3). Private helpers otherwise after `body`, good. | `body` -> badges -> markers -> handles (`ghostBezierDiamond`, `bezierDiamondHandle`, `startEndPullHandle`, `railBadge`) -> `hoverCallout` -> formatters |
| `Splice/SpliceControlsBar.swift` | Fine. The Pod comments ("POD 1..4") are numbers where names help. | keep; name the pods `// MARK: - Display`, `Curve`, `Overlap`, `Audition` |
| `Splice/SpliceHeaderBar.swift` | `SpliceTransitionMode.title` extension at the end is an AudioKit type extension used by this file only. | keep, or `SpliceTransitionMode+Title.swift`; low value |
| `Splice/SpliceAudioAuditioner.swift` | Reads in call order; MARK "Crossfade Auditioner" names the old subject. Only `// MARK: - Render Block` exists; no MARK for playback control vs timing. | `// MARK: - Splice Audition` -> Control (`stop`, `toggleAudition`, `updateLiveSpec`) -> Playback (`beginPlayback`, `advancePlayhead`) -> Render Block |
| `Splice/SpliceLoudnessModel.swift`, `SpliceLoudnessBar.swift`, `SpliceDragModifier.swift`, `SpliceFloatingWindowView.swift` | fine | |

## File and folder placement
| What | From | To | Why |
|---|---|---|---|
| `RedBookAudioWorkspaceView` and its two extensions | `AudioMasteringWorkspaces*.swift` | `RedBookAudioWorkspaceView*.swift` | rule 5; no type named `AudioMasteringWorkspaces` exists |
| `AudioBatchSelectionActionBarView` | `AudioMasteringBatchAndDiscViews.swift` | `TrackSelectionBar.swift` | one type per file |
| `AudioAdditionalDiscHeaderView` (+ its `discMetadataFields` extension) | same | `DiscHeaderView.swift` | |
| `AudioTrackReorderDropDelegate` | same | `TrackReorderDropDelegate.swift` | |
| `DigitsOnlyTextField` | same | `Shell/DesignSystem/DigitsOnlyTextField.swift` (also used by data/depot? only AudioCD today: 3 uses) | generic control, not audio; or `CDTextFields.swift` if kept local |
| `CasePhotoImport` (model, lines 6-62) | `CasePhotoTrackListViews.swift` | `CasePhotoImport.swift`, leaving button + sheet in `CasePhotoTrackListViews.swift` | "Views" file holds a non-view model; rule 5 |
| `SplicePopOutTransition` | `Splice/SpliceWindowState.swift:43` | `Splice/SplicePopOutTransition.swift` | file holds one subject |
| `ABComparison` | `Splice/SpliceWorkspaceView.swift:244` | `Splice/SpliceABComparison.swift` (type `SpliceABComparison` is optional) | only used by the Splice header; the generic name hints at wider use |
| `SpliceCanvasSnapshot` | `Splice/SpliceWaveformCanvas.swift:6` | `Splice/SpliceCanvasSnapshot.swift` | used by 6 files |
| `SplicePalette` (+ HSB maths) | `Splice/SpliceWaveformCanvas.swift:22-107` | `Splice/SplicePalette.swift` (HSB helpers could join `ColorMath` in Shell if one exists) | colour maths in a canvas file |
| `CarSafeAudioWorkspaceView` | `Features/AudioCD/` | stays; but its subject is the MP3 data disc ("MP3 / FLAC Car Audio CD" in the manual, "MP3 / FLAC Car-Safe Audio Disc" in `OpticalWorkflowCatalog.swift:311`). Rename type to `CarAudioWorkspaceView` (matches the manual and `CarAudioOptions`, `CarAudioDiscPreparer`) | the app, manual and options type say "Car Audio"; only the view and the `.carSafeMP3Audio` kind say "CarSafe". Count: 3 uses of the view name; `carSafeMP3Audio` is also compared elsewhere |
| `CDExtraDataSessionView` | stays | | a sub-view of the Red Book view; fine |
| Folder `AudioCD/` | 9 files + `Splice/` | After the moves above: ~17 files top-level + 14 in Splice. Propose `AudioCD/Tracklist/` (`RedBookAudioWorkspaceView*`, `TrackSelectionBar`, `DiscHeaderView`, `TrackReorderDropDelegate`, `CDExtraDataSessionView`), `AudioCD/CasePhoto/` (`CasePhotoImport`, `CasePhotoTrackListViews`), `AudioCD/CarAudio/` (`CarAudioWorkspaceView`); keep `AudioProjectController.swift` at top and `Splice/` | only after the splits; today 9 files is fine |

Folder name vs what the user sees: `AudioCD` matches "Audio CD". "Audio Mastering Workspaces" (the old file name) matches nothing visible, so renaming the files is the fix. `RedBookAudioWorkspaceView` also serves CD-Extra, DTS-CD and DVD-Audio specs (`spec.id` checks, `AudioMasteringWorkspaces.swift:47-52,72`), so "Red Book" in the type name is narrower than its use; the router's case is `.redBookAudio`. Accept, but say so in the file comment.

## Stale doc comments
| File:line | Says | Actually |
|---|---|---|
| `Splice/SpliceAudioAuditioner.swift:16` | `leadLagSeconds` "±3s, ±5s, ±10s pre/post-roll" | the picker (`SpliceControlsBar.swift:223-226`) offers 1, 2, 3 and 10 s; there is no 5 s; the code clamps to 1-15 s |
| `Splice/SpliceAudioAuditioner.swift:7` | MARK "Crossfade Auditioner" | handles pauses and gapless too, and the type is `SpliceAudioAuditioner` |
| `Splice/SpliceWindowState.swift:29` | `animatePopOut` "Triggers a GPU-composited "foosh" launch or dock animation" | rule 1 removed "foosh" from names; the comment still uses it. It runs the spring pop-out/dock animation, then calls `action` after 0.13 s |
| `Splice/SpliceWindowState.swift:43` | `SplicePopOutTransition` 'GPU-backed Metal offscreen... "foosh" transition modifier' | `drawingGroup` is an offscreen render, not a promise of Metal; say "pop-out/dock transition: scale, tilt, blur and fade by `phase`" |
| `Splice/SpliceWindowState.swift:16,18` | "height multiplier 0.50 (50%) ... 2.00 (200%), base height = 174 pt"; "3.0 (default 11.3s precision span) or 1.0 (Zoom Out 15s extended span)" | the header help (`SpliceHeaderBar.swift:504`) and manual say 5 s / 15 s; three numbers for one setting, check which is right |
| `Splice/SpliceFloatingWindowView.swift:6` | "Independent Floating Window View for the Track Montage Editor (Normal Resizable & Fullscreen-Capable Window)" | the window content for the Splice editor; adjective list is not information |
| `Splice/SpliceWorkspaceView.swift:79` | "25% current height ghosted mini duplicate waveform" | the mini canvas is `miniGhostCanvasHeight` = 25% of the base height, not of the current height (`SpliceWindowState.swift:25`) |
| `+TrackRows.swift:6` | MARK "Red Book Audio CD Track Row, ISRC Fields & Crossfade Drawer" | a list of contents; use subject names |
| `+TrackRows.swift:173` | "6. Analysed Red Book Length (MM:SS:FF)" | shows m:ss outside Expert Mode (`audioLengthText`) |
| `+TrackRows.swift:186` | "7. Track Montage Editor Toggle Button (Expert Mode)" | name is Splice in code; also numbered "1.-8." comments are a reading aid worth turning into MARKs |
| `+TrackRows.swift:104` | "Drag Grip Handle + Track Number (Replaces up/down arrows)" | history; the arrows are gone, say what it is |
| `AudioMasteringWorkspaces.swift:37-38` | "the plain interface has no Pause, ISRC or Montage column and takes 387 pt" | matches the current column list but "Montage" is the column header (line 292); fine once the header word is settled |
| `Splice/SpliceControlsBar.swift:44-45`, `SpliceHeaderBar.swift:425-426` | "as in the track list's montage drawer" | the drawer is `inlineCrossfadeDrawer` |
| `Shell/DesignSystem/PillControls.swift:7` (outside area) | "across AudioCrossfadeCanvasView and AudioMasteringWorkspaces" | neither name exists now (`SpliceWorkspaceView`, `RedBookAudioWorkspaceView`) |
| `PENDING_INTEGRATION.md:70` (outside) | `AudioMasteringWorkspaces.swift` | file will be renamed (Top 10 #1) |

## Estimate
- Files touched by a full pass in this area: all 20, plus new files from splits (about 8 new) and outside: `AudioKit/RedBookAudio.swift`, `AudioProject.swift`, `MountedAudioCDReader.swift` (timecode rename), `Shell/Services/TrackTitleTidier.swift` (`analysis`), `Shell/App/WindowRouter.swift`, `WorkspaceCommands+EditAndView.swift`, `TutorialController.swift` (`openTrackMontageWindow`), `PillControls.swift` (comment), `PENDING_INTEGRATION.md`, `manual-11-glossary.md` (one line). Rename `onHandleFinderDrop` only together with Shell/Data audits (19 outside call sites).
- Conflicts: PR #92 touches `VideoKit/CarAudioDiscPreparer.swift` and `StateStore+*` but not this folder; the `CarSafeAudioWorkspaceView` -> `CarAudioWorkspaceView` rename touches `BurnWorkspaceView.swift` (Shell audit) and the `carSafeMP3Audio` kind in OpticalCore if that is renamed too (mark "after #92" only if it touches `carAudioOptions`). Suite 2 pairs `Type+Role.swift` with its type, so renaming the files and the extension names must happen in one commit. Suite 28 (reachability) is unaffected: no public types move.
- Do not rename: the window id `"track-montage"` (saved window state, rule 8), `SpliceTransitionMode` raw values, the undo action names (they are shown in the Edit menu).
- Rough size: 1 PR, mostly mechanical (about 35 edits for renames, 8 file moves). The two substantive fixes (stray `startEndPullHandle`, dead `@State`) are small and can go first.
