# VideoKit and LabelKit

Audited: all 14 files in `Sources/VideoKit` (3,500 lines) and all 12 in `Sources/LabelKit` (2,300 lines), read against `CLAUDE.md` and `dev-notes/naming-and-structure.md` (rules 1-8 and "Kept on purpose"). Nothing in the repository was changed. `CarAudioDiscPreparer.swift` is touched by PR #92, so findings there are marked "after #92".

## Summary
Both modules are in good shape at file level: sizes are within the ceilings, every file has `// MARK: -` headers, and doc comments are mostly accurate. The type and file renames are applied. The remaining problems are in member names and in what lives where.
- Names that say one thing while the body does another: `VideoDiscPlanner` is called a planner but also re-encodes with ffmpeg and writes files. `requantize…` and `…DCTRatio` describe a full MPEG-2 re-encode. `harvestBestArtwork` returns the first artwork it finds. `extractDominantColorPair` averages two halves of the image. `planetPixels` is also used for cover artwork.
- `compute…`, `execute…OnDisk`, `build…Blueprint` and `formatSecondsToHHMMSS` are the rule 7 offenders. Most have 2-6 call sites, so the renames are cheap.
- Files that hold the wrong subject: `BDMVNavigationWriter.swift` has three types and none of them is named after it. `DVDVideoIFORelinker+NavPacks.swift` and `+Tables.swift` mostly hold top-level types, not extensions. `OpticalDiscVolumeScanner.swift` also extracts, remuxes and builds ISOs. `LabelGeometry+GPUShaders.swift` holds Vision contour tracing and shape maths. `LabelGeometry+RenderCache.swift` holds two unrelated top-level types.
- The ffmpeg lookup sits in `DVDVideoIFORelinker` but is used by AVCHD, the scanner and the shrink. The same concept appears as `locateFFmpeg` and `locateFFmpegExecutable`.

## Top 10 (most help to a reader first)
1. **`VideoDiscPlanner` is not a planner (rule 4).** `VideoDiscPlanner+Shrink.swift` and `+ShrinkTitleSet.swift` copy files, run ffmpeg and rewrite IFOs. The rename table's own rationale says "writes nothing". Split the pure budget and estimate functions (`VideoDiscPlanner.swift`) from the file-writing shrink (new type `DVDShrinker`, files `DVDShrinker.swift` and `DVDShrinker+TitleSet.swift`). The type is used 26 times in 5 places (KroutonApp/Features/Rip, Shell/StateAndModels, Shell/Workspace, KroutonVerify, Tests/VideoKitTests). Only the callers of the moved functions change.
2. **One home for ffmpeg lookup.** `DVDVideoIFORelinker.locateFFmpegExecutable()` is called by `AVCHDAuthoring`, `VideoDiscPlanner+Shrink`, 4 tests and the scanner's `locateFFmpeg()` wrapper, which the app calls 3 times. Make one `FFmpeg.swift` with `FFmpeg.locate() -> URL?` and delete both old names. This also gets `transcodeCell` (a shrink concern) out of the relinker.
3. **Rename the misleading shrink vocabulary.** `requantizeVideoTS` re-encodes, `mainFeatureDCTRatio` duplicates `requantizationRatio` and no DCT is touched, and `VideoShrinkError.requantizationUnavailable` means "ffmpeg is missing". Use `ffmpegMissing`, which matches `AVCHDError` and `CarAudioError`. See the rename table.
4. **`BDMVNavigationWriter.swift` should be named for its types (rule 5).** It holds `BDMVVideoFormat`, `BDMVClip` and `BDMVWriter`. Split into `BDMVVideoFormat.swift` and `BDMVClip.swift`, and rename the rest to `BDMVWriter.swift`. 9 uses of `BDMVWriter`, none by file name.
5. **Stale and misplaced doc in `CarAudioDiscPreparer.swift`** (after #92). The paragraph describing the preparer sits above `CarAudioTrackMetadata` (line ~58-69), and `CarAudioDiscPreparer` itself has no doc comment. Move it.
6. **`LabelGeometry+GPUShaders.swift` mixes three subjects.** Vision contour tracing, RDP simplification and polar replication are shape work and belong in `+VectorShapes`. Only the kaleidoscope seed and render stay. The file has no shaders (it uses Core Image filters) and no "Foreground Cutout" (its MARK promises one). Rename it `LabelGeometry+KaleidoscopeSeed.swift`.
7. **"Optical / Playground / GPU / Chamber" are four names for one thing, the kaleidoscope background (rule 2).** `LabelBackgroundRequest.Kind.optical`, `renderOpticalPlaygroundCGImage`, `OpticalRenderCacheKey`, `opticalPixels`, `renderGPUKaleidoscopeCGImage`, `makePhysicalObjectChamberCIImage`. Standardize on "kaleidoscope" for the function and file names. The persisted cases `gpuKaleidoscope`, `GPUSeedPattern` and `KaleidoscopeMirrorRig` stay (rule 8).
8. **Rename the AutoLabel helpers that misdescribe themselves:** `harvestBestArtwork` to `firstArtwork(in:)`, `extractDominantColorPair` to `averageColorsOfHalves(of:)`, `computeCenterHoleSafePlacement` to `placementClearOfHole(for:)`. The in-code comment says a "19%" radius but the code compares to 0.16.
9. **`OpticalDiscVolumeScanner.swift` (438 lines) has two jobs.** The scan stays. Move `extractTitleSegments`, `remuxTitleToMKV` and `buildOpticalISOImage` to `VideoTitleExtractor.swift` (or `OpticalDiscVolumeScanner+Extraction.swift`). Fix the doc: it also builds an ISO. `volumeTitle` and `volumeName` are the same concept in one file.
10. **`struct` namespaces.** `VideoDiscPlanner` and `LabelGeometry` are `public struct`s with only static members. Rule 4 says caseless `enum`. This changes nothing for the 57 and 26 call sites. Also put `sRGBColorSpace` in `LabelGeometry.swift`, where it belongs, instead of `+OpticalPlayground`.

## Member renames
All are in VideoKit/LabelKit declarations. "Other modules" lists where callers outside the module are.

| File | Current | Proposed | Why | Call sites (count; other modules) | Saved/Codable? |
|---|---|---|---|---|---|
| VideoKit/VideoDiscPlanner.swift:96 | `computeBitrateBudget(durationSeconds:audioKbps:medium:)` | `bitrateBudget(…)` | rule 7 names this exact case | 6 (KroutonApp, KroutonVerify, Tests/VideoKitTests) | no |
| VideoKit/VideoDiscPlanner.swift:131 | `planDVD9ToDVD5Shrink` | `shrinkPlan(mainFeatureBytes:…)` | already returns a `…Plan`; the DVD-9/DVD-5 is in the result type | 9 (KroutonApp, KroutonVerify) | no |
| VideoKit/VideoDiscPlanner.swift:241 | `buildDVD9ToDVD5MenuShrinkBlueprint` | `shrinkEstimate(…)` | its own doc says "An estimate"; "Blueprint" says nothing | 4 (KroutonApp, KroutonVerify) | no |
| VideoKit/VideoDiscPlanner.swift:210 | type `DVD9MenuShrinkBlueprint` | `DVD9ShrinkEstimate` | pairs with the function above | 3 (VideoKit only) | no |
| VideoKit/VideoDiscPlanner+Shrink.swift:74 | `executeDVD9ToDVD5ShrinkOnDisk` | `shrinkToDVD5(…)` (on `DVDShrinker`) | `execute…OnDisk` is noise; verb for a side effect | 5 (KroutonApp, Tests/VideoKitTests) | no |
| VideoKit/VideoDiscPlanner+Shrink.swift:140 | `requantizeVideoTS` | `reencodeVideoTS` | body re-encodes with ffmpeg `mpeg2video`; nothing is requantized | 3 (Tests/VideoKitTests) | no |
| VideoKit/VideoDiscPlanner+Shrink.swift:7 | `VideoShrinkError.requantizationUnavailable` | `.ffmpegMissing` | thrown only when ffmpeg isn't found; matches `AVCHDError.ffmpegMissing` and `CarAudioError.ffmpegMissing` | 4 (Tests/VideoKitTests) | no |
| VideoKit/VideoDiscPlanner.swift:79-81 | `requantizationRatio`, `requiresRequantization` | `sizeRatio`, `needsReencode` | same reason | 9 + 4 (KroutonApp/Features/Rip, Shell/Workspace, KroutonVerify, Tests) | no |
| VideoKit/VideoDiscPlanner.swift:222 | `mainFeatureDCTRatio` | delete; callers use `requantizationRatio` (renamed above) | the same value spelled twice; "DCT" is wrong, no DCT is handled | 2 (VideoKit only) | no |
| VideoKit/VideoDiscPlanner.swift:224,206 | `navPacksAndButtonHighlightsIntact`, `seamlessPlaybackFlagSet` | drop, or document as "assumed" | both are hard-coded `true`; the names read as measured facts | 3 + 4 (KroutonVerify) | no |
| VideoKit/VideoDiscPlanner.swift:75 vs Shrink:79 | `preserveMenusAndExtras` (property) and `preserveMenus` (parameter) | one spelling: `keepsMenus` for the Bool, `preserveMenus` everywhere is also fine | same concept two ways | 20 + 29 (KroutonApp, KroutonVerify, Tests/VideoKitTests) | no (not Codable) |
| VideoKit/OpticalDiscVolumeScanner.swift:35 | `scanMountedVideoOrDataDisc(preferredPath:)` | `scanVolume(preferredPath:)` | too long; "Disc" is in the type name | 3 (KroutonApp) | no |
| VideoKit/OpticalDiscVolumeScanner.swift:175 | `parseIFOPGCDurationSeconds(ifoURL:)` | `playbackSeconds(ofIFO:)` | noun for a pure result | 2 (VideoKit only) | no |
| VideoKit/OpticalDiscVolumeScanner.swift:287 | `formatSecondsToHHMMSS` | `clockString(seconds:)` (rule 7's `timecode` example) | rule 7 | 4 (VideoKit only) | no |
| VideoKit/OpticalDiscVolumeScanner.swift:392 | parameter `volumeName` | `volumeTitle` | same file uses `volumeTitle` | 4 (KroutonApp) | no |
| VideoKit/OpticalDiscVolumeScanner.swift:389 | `buildOpticalISOImage` | `writeHybridISO(from:to:volumeTitle:)` | writes a file, runs hdiutil; "Optical" repeats the type | 4 (KroutonApp) | no |
| VideoKit/OpticalDiscVolumeScanner.swift:14 | `discKind: String` ("DVD-Video (VIDEO_TS)") | an enum, with the label as a computed property | a display string is used as an identity | 7 (KroutonApp/Features/Rip) | no |
| VideoKit/DVDVideoIFORelinker.swift:57-82 | `readUInt16BE(_:at:)`, `readUInt32BE`, `writeUInt16BE`, `writeUInt32BE` | keep names but note the difference, or call `ByteOrder.readBE16/readBE32` | same concept spelled two ways; `ByteOrder` doesn't bounds-check, these return 0 | 22 + 36 + 22 + 62 (KroutonVerify, Tests/VideoKitTests) | no |
| VideoKit/DVDVideoIFORelinker.swift:144 | `locateFFmpegExecutable`; scanner `locateFFmpeg` | `FFmpeg.locate()` (one) | see Top 10 #2 | 8 + 4 (KroutonApp 3, Tests/VideoKitTests 4) | no |
| VideoKit/DVDVideoIFORelinker.swift:158 | `transcodeCell` | `reencodeCell` (and move to the shrink type) | consistent with `reencode…` | 2 (VideoKit only) | no |
| VideoKit/CarAudioDiscPreparer.swift:183 | `prepare(sources:options:into:…)` | `writeDiscFolder(…)` | `prepare` hides that it writes files; **after #92** | 5 (KroutonApp 2, KroutonVerify, Tests) | no |
| VideoKit/CarAudioDiscPreparer.swift:129 | `discName(for:index:options:trackTitle:)` | `fileName(for:…)` | the result is a file name, not a disc name; **after #92** | 4 (KroutonApp, KroutonVerify, Tests) | no |
| VideoKit/CarAudioDiscPreparer.swift:231 | `runFFmpeg` | `runToolWaiting` is overkill; keep, but make it `private` unless Tests need it | only the default argument uses it | 2 | no |
| VideoKit/CarAudioDiscPreparer.swift:22-32 | `stripArtwork`, `generateM3U`, `enforceID3v23`, `forceJointStereo`, `lowPass19kHz`, `zeroPadNumbers` | `stripsArtwork`, `writesPlaylist`, `usesID3v23`, `usesJointStereo`, `appliesLowPass`, `padsTrackNumbers` | Bools read as commands, not assertions; **after #92** | 3-8 each (KroutonApp, KroutonVerify, Tests/VideoKitTests) | **yes: `CarAudioOptions` is Codable, in `StateStore` and `PreparedBurnCache`. Rule 8: renames would break developers' saved sessions; do only with a decision on open question 7, or skip** |
| VideoKit/CarAudioDiscPreparer.swift:83-99 | `trimmedTitle`, `trimmedArtist`, … | fine, but four copies of the same code: one `func trimmed(_:)` helper would make this half as long | readability | 5 | no |
| LabelKit/AutoLabelComposer.swift:113 | `harvestBestArtwork(from:)` | `firstArtwork(in:)` | doc says "The first artwork found" | 2 (LabelKit) | no |
| LabelKit/AutoLabelComposer.swift:174 | `extractDominantColorPair(from:)` | `averageColorsOfHalves(of:)` | the doc says it averages the top and bottom halves; nothing dominant is found | 2 | no |
| LabelKit/AutoLabelComposer.swift:152 | `computeCenterHoleSafePlacement(for:)` | `placementClearOfHole(for:)` | rule 7; has no doc comment | 2 | no |
| LabelKit/LabelGeometry.swift:60 | `computePolarArcGlyphLayout` | `polarArcGlyphLayout(…)` or `glyphLayout(onArc:…)` | rule 7 | 3 (KroutonVerify, Tests/LabelKitTests) | no |
| LabelKit/LabelGeometry+PDFPrintEngine.swift:14 | `encodeCGImageToPNGData` | `pngData(from:dpi:)` | noun for a pure result | 2 (LabelKit) | no |
| LabelKit/LabelGeometry+PDFPrintEngine.swift:35 | `renderCalibratedPrintSheetPDFData` | `printSheetPDF(…)` | `alignmentTestPDF` is the sibling | 2 (LabelKit) | no |
| LabelKit/LabelGeometry+PDFPrintEngine.swift:137 | `writeDiscLabelExportFiles` | keep (rule 7 names `writeLabelFiles` as the model). Parameters `discCGImage`, `discTitle` could shorten to `image`, `title` | consistency only | 2 (KroutonApp) | no |
| LabelKit/LabelGeometry+PhotoAdjustments.swift:14 | `applyApplePhotosAdjustments` | `adjusted(_ image: CIImage, by:)` | "Apple Photos" is a theme; its CGImage sibling is `applyAdjustments(to:_:)` | 3 (LabelKit) | no |
| LabelKit/LabelGeometry+PrintFinishing.swift:92 | `makeImage(_:width:height:)` | `cgImage(rgbaPixels:width:height:)` | collides in meaning with `CGContext.makeImage()` and `LabelArtwork.makeImage()` | 1 (LabelKit) | no |
| LabelKit/LabelGeometry+PrintFinishing.swift:57 | `addBleed(to:outerMM:innerMM:bleedOuterMM:bleedInnerMM:)` | drop one of two sets of "outer/inner" words: `addBleed(to:discOuterMM:hubMM:bleedOuterMM:bleedInnerMM:)` | `outerMM` and `bleedOuterMM` are easy to swap | 4 (KroutonApp, KroutonVerify) | no |
| LabelKit/LabelGeometry+VectorShapes.swift:14 | `recognizeAndVectorizeDrawnStroke(rawPoints:autoSnapGeometry:)` | `shapeLayer(fromStroke:snapsToGeometry:)` | long; Bool as an assertion | 3 + 5 for the Bool (KroutonApp, KroutonVerify) | no |
| LabelKit/LabelGeometry+VectorShapes.swift:100 | `makeParametricVectorShape` | `makeShape(kind:…)` | "Parametric", "Vector" are noise | 4 (KroutonApp, KroutonVerify) | no |
| LabelKit/LabelGeometry+GPUShaders.swift:12,54,94 | `traceImageContoursWithVision`, `simplifyPointsRDP`, `replicateShapeWithPolarSymmetry` | `contourLayers(of:)`, `simplified(_:epsilon:)`, `symmetryCopies(of:count:)` | say what they return; method of the tool (Vision, RDP) moves to the doc | 2 / 5 / 3 (KroutonApp, KroutonVerify) | no |
| LabelKit/LabelGeometry+OpticalPlayground.swift:57 | `renderOpticalPlaygroundCGImage` (param `bgAdjustments`) | `kaleidoscopeBackground(…, adjustments:)` | see Top 10 #7; `bgAdjustments` is the only place the app's `BackgroundAdjustments` gets an abbreviation | 4 (Tests/LabelKitTests) | no (the model property `bgAdjustments` in OpticalCore is saved: leave it) |
| LabelKit/LabelGeometry+OpticalPlayground.swift:148 | `makePhysicalObjectChamberCIImage` | `makeKaleidoscopeSource(…)` | "PhysicalObjectChamber" is a leftover theme | 2 | no |
| LabelKit/LabelGeometry+GPUShaders.swift:121,195 | `makeGPUSeedCIImage`, `renderGPUKaleidoscopeCGImage` | `makeKaleidoscopeSeed`, `kaleidoscopeImage` | "GPU" doesn't say what | 3 (KroutonApp, KroutonVerify) / 2 (KroutonVerify) | no |
| LabelKit/LabelBackgroundRequest.swift:93 | `planetPixels` | `bitmapPixels` | also used for `.artwork` (line ~110), not only planets | 5 (LabelKit) | no |
| LabelKit/LabelBackgroundRequest.swift:11 | `Kind.optical` | `.kaleidoscope` | Top 10 #7. A non-persisted enum (not Codable) | 6 (LabelKit) | no |

## File order

| File | Problem | Proposed section order |
|---|---|---|
| VideoKit/VideoDiscPlanner.swift | The `// MARK: - DVD-9 to DVD-5 Shrink Estimate` types sit between the planner struct and the extension holding the estimate function, so a reader goes planner, estimate types, planner again. | `VideoTargetMedium`, `VideoBitrateBudget`, `bitrateBudget`, `DVD9ShrinkPlan`, `shrinkPlan`, then the estimate section (types and `shrinkEstimate` together; ideally `VideoDiscPlanner+ShrinkEstimate.swift`) |
| VideoKit/VideoDiscPlanner+Shrink.swift | Error enum first, then entry point `copyDVDWithoutMenus`, `executeDVD9ToDVD5…`, then helpers `copyIntact`, `fileSize`, `isMenuVOB`, `isTitleVOB`. The helpers are not part of "Re-encoding". | `VideoShrinkError`, `copyDVDWithoutMenus`, `shrinkToDVD5`, `// MARK: - Re-encoding` (`reencodeVideoTS`), `// MARK: - VOB File Helpers` |
| VideoKit/DVDVideoIFORelinker.swift | A `public enum` whose first third is `DVDVideoRelinkedCellRange` and `DVDVideoVTSLayout` (data types), then big-endian helpers, then `isNavigationPack` (a nav-pack function that lives apart from its siblings in `+NavPacks`), then the VMG relink, then ffmpeg re-encode. | data types (move to own files, see placement), `sectorBytes`, VMG relink (`relinkVideoManagerIFO`), byte helpers last as private-ish support; move `isNavigationPack` to `+NavPacks` "Reading Packs"; ffmpeg code out |
| VideoKit/DVDVideoIFORelinker+NavPacks.swift | 5 top-level types (`DVDVideoVOBU`, `DVDVideoPackKind`, `DVDVideoVOBUScanner`, `DVDVideoNavPackFields`, `DVDVideoCellNavigation`) before the extension. | keep as is once the types are in their own files (see placement) |
| VideoKit/OpticalDiscVolumeScanner.swift | MARKs are accurate, but `// MARK: - Joining Segments and Making Images` is a different subject from the file's. `locateFFmpeg` sits between `extractTitleSegments` and `remuxTitleToMKV`. | scan (stays) / `// MARK: - Title Segments` (extract, remux) / `// MARK: - Hybrid ISO` |
| VideoKit/CarAudioDiscPreparer.swift (after #92) | Options, error, preparer, metadata: the preparer is last but its doc is above the metadata struct. `prepare`'s default argument refers to `runFFmpeg`, which comes last. | `CarAudioOptions`, `CarAudioError`, `CarAudioTrackMetadata`, `CarAudioDiscPreparer` (doc above it), `audioFiles`, `discName`, `ffmpegArguments`, `prepare`, `runFFmpeg` |
| VideoKit/AVCHDAuthoring.swift | `// MARK: - Encoder Choice` (`EncodePlan`, `encodePlan`) comes after `author`, which uses it; `fittingBitrate` sits between `author` and "Encoder Choice". Public `encodeArguments` sits between a `mediaEngineEncodes` helper and its overload. | `author`, `fittingBitrate`, `// MARK: - Encoder Choice` (`EncodePlan`, `encodePlan`, `mediaEngineEncodes`), `// MARK: - ffmpeg Arguments` (both `encodeArguments`), `// MARK: - ffprobe and ffmpeg` (unchanged). This is a small tidy |
| VideoKit/DVDVideoPlayAllNavigation.swift | `VMCommand` struct (a separate type) at the bottom under a MARK; fine. Nothing to change. | n/a |
| LabelKit/LabelGeometry+GPUShaders.swift | Contour tracing and RDP come first, then `sharedMetalCIContext`, then symmetry, then the seed, then the render. The MARK "Kaleidoscope and Foreground Cutout" is under the wrong lines (the context). | after moving shape code out: `sharedMetalCIContext`, `makeKaleidoscopeSeed`, `kaleidoscopeImage` |
| LabelKit/LabelGeometry+OpticalPlayground.swift | Order is right (render, cache key, dispatch, renderers, filter stage) but the shared `sRGBColorSpace` (used by 5 files) is its first member. | move `sRGBColorSpace` to `LabelGeometry.swift`; the rest as is |
| LabelKit/AutoLabelComposer.swift | `encodePNG` (private) is last but called before `computeCenterHoleSafePlacement` and `extractDominantColorPair`. | `compose`, `tracklistLines`, `rimBanner`, `harvestBestArtwork` + `downsampled`, `encodePNG`, placement, colors |
| LabelKit/LabelGeometry+RenderCache.swift | A file named for an extension holds `LabelRenderCache`, `LabelRenderMemory` and the `LabelGeometry.purgeRenderCaches` extension. | see placement |
| LabelKit/PlanetProjection.swift | `PlanetSource` (panorama data) comes first with its own MARK, then `PlanetProjection`. Two subjects, a 249-line file. | `PlanetSource.swift` / `PlanetProjection.swift` |

## File and folder placement

| What | From | To | Why |
|---|---|---|---|
| `DVDVideoIFORelinker.locateFFmpegExecutable` and the scanner's `locateFFmpeg` | DVDVideoIFORelinker.swift:144, OpticalDiscVolumeScanner.swift:351 | new `FFmpeg.swift` (`FFmpeg.locate()`) | 4 unrelated callers use it (AVCHD, shrink, scanner, tests) |
| `transcodeCell` | DVDVideoIFORelinker.swift:158 | `DVDShrinker+TitleSet.swift` (its only caller is `shrinkTitleSet`) | not a relinker job; `VideoShrinkError.transcodeFailed` is the shrink's |
| `isNavigationPack` | DVDVideoIFORelinker.swift:90 | DVDVideoIFORelinker+NavPacks.swift, "Reading Packs" | next to `packKind` and `videoPresentationTimes`, which it pairs with |
| `DVDVideoRelinkedCellRange`, `DVDVideoVTSLayout` | DVDVideoIFORelinker.swift:6, 34 | `DVDVideoRelinkedCellRange.swift`, `DVDVideoVTSLayout.swift` | rule 5; the file name no longer matches its first type |
| `DVDVideoVOBU`, `DVDVideoVOBUScanner`, `DVDVideoPackKind` | DVDVideoIFORelinker+NavPacks.swift | `DVDVideoVOBUScanner.swift` (with the other two) | `Type+Role.swift` holds an extension (Suite 2) |
| `DVDVideoNavPackFields`, `DVDVideoCellNavigation` | +NavPacks.swift | `DVDVideoNavPackFields.swift` | same |
| `DVDVideoCellKey`, `DVDVideoCellAddress`, `DVDVideoTitleSetCells`, `DVDVideoProgramChainCells` | DVDVideoIFORelinker+Tables.swift | `DVDVideoTitleSetCells.swift` | same |
| `DVDVideoVOBSetWriter` | DVDVideoVOBSet.swift:143 | `DVDVideoVOBSetWriter.swift` | rule 5: writer and reader are separate subjects; the file's first type is the reader |
| `BDMVVideoFormat`, `BDMVClip` | BDMVNavigationWriter.swift | `BDMVVideoFormat.swift`, `BDMVClip.swift`; remainder renamed `BDMVWriter.swift` | file named for none of its types |
| `M2TSStreamAnalyzer.swift` | VideoKit | `M2TSAnalyzer.swift` (holds `M2TSAnalysis`, `M2TSError`, `M2TSAnalyzer`; main type is `M2TSAnalyzer`) | rule 5 |
| `extractTitleSegments`, `remuxTitleToMKV`, `buildOpticalISOImage` | OpticalDiscVolumeScanner.swift:298-438 | `VideoTitleExtractor.swift` | the scanner finds titles, this copies them |
| `copyDVDWithoutMenus`, `executeDVD9ToDVD5ShrinkOnDisk`, `requantizeVideoTS`, `readShrinkSource`, `shrinkTitleSet`, `appendEncodedCell`, `VideoShrinkError` | `VideoDiscPlanner+Shrink.swift` and `+ShrinkTitleSet.swift` | `DVDShrinker.swift`, `DVDShrinker+TitleSet.swift` | see Top 10 #1 (`copyDVDWithoutMenus` is a DVD copy, not a shrink: could be `DVDMenuRemover` or stay as a second function on `DVDShrinker`) |
| `DVD9CellDescriptor`, `ShrunkDVD5CellEntry`, `DVD9MenuShrinkBlueprint`, estimate function | VideoDiscPlanner.swift:171-301 | `VideoDiscPlanner+ShrinkEstimate.swift` | frees VideoDiscPlanner.swift to be bitrate and plan only |
| `CarAudioDiscPreparer.swift` (whole file) | VideoKit | leave in VideoKit | it runs `Process`, so it can't sit in the portable `AudioKit`; flag only. After #92 |
| `traceImageContoursWithVision`, `simplifyPointsRDP`, `replicateShapeWithPolarSymmetry` | LabelGeometry+GPUShaders.swift | LabelGeometry+VectorShapes.swift | all work on `VectorShapeLayer` |
| `sRGBColorSpace` | +OpticalPlayground.swift:12 | LabelGeometry.swift | shared by 5 files |
| 3 `CIContext`s (`sharedMetalCIContext`, `opticalGPUContext`, `finishingContext`) | three files | one `LabelGeometry.ciContext` (or document why there are three) | same pattern, each with a comment repeating the Sendable note; the options differ (`highQualityDownsample`, `useSoftwareRenderer: false`) so check before merging |
| `LabelRenderCache`, `LabelRenderMemory` | LabelGeometry+RenderCache.swift | `LabelRenderCache.swift` (both types); `purgeRenderCaches` stays as an extension in `LabelGeometry+RenderCache.swift` or moves into `LabelRenderMemory` | file Role is `RenderCache` but it holds a top-level generic type |
| `PlanetSource` | PlanetProjection.swift:6 | `PlanetSource.swift` | rule 5 |
| `LabelGeometry+PDFPrintEngine.swift` | LabelKit | `LabelGeometry+Export.swift` | "Engine" is a banned suffix; it holds PNG encode, the print-sheet PDF and file writing |
| `LabelGeometry+PrintFinishing.swift` | LabelKit | keep; but `applyAdjustments` (a Core Image bridge) and `makeImage` fit better in `+PhotoAdjustments` | file mixes Adjust, Ink, Bleed and Alignment test |
| Folders | VideoKit (14 files), LabelKit (12 files) | no change needed today; after the splits above VideoKit reaches about 26 files. Then: `DVDVideo/` (relinker, VOB set, play-all, shrinker, 12 files), `BDMV/` (M2TS, BDMV, AVCHD: 5), root (CarAudio, scanner, extractor, FFmpeg, VideoHardware, planner) | SwiftPM is fine with subfolders |

## Stale doc comments

| File:line | Says | Actually |
|---|---|---|
| VideoKit/CarAudioDiscPreparer.swift:58-69 (after #92) | A "Car-Safe MP3 Disc Preparer" paragraph ("Builds the folder that goes on a car MP3 disc…") followed by "Metadata from the shared Audio CD project…" | The first paragraph documents `CarAudioDiscPreparer` (line 104) but is attached to `CarAudioTrackMetadata`; the preparer has no doc |
| LabelKit/LabelGeometry+GPUShaders.swift:85 | `// MARK: - Kaleidoscope and Foreground Cutout (Core Image, Vision)` | No cutout is in the file; the MARK heads the shared `CIContext` and shape code |
| LabelKit/AutoLabelComposer.swift:159 | "…inside the 19% spindle center hole radius…" | the code compares with 0.16 |
| LabelKit/LabelGeometry+PDFPrintEngine.swift:135 | "Writes the PNG and/or the 1:1 PDF of the label to ~/Downloads, or to the temporary folder when there is no Downloads folder." | the `outputDirectory` parameter overrides both (the code comments say so, the doc doesn't) |
| LabelKit/LabelGeometry+VectorShapes.swift (`recenterVectorShape`) | "(toNormalizedX, normalizedY)… within the disc rim" | clamps to ±0.88 while `transformVectorShape` clamps to ±0.98: the two limits differ without an explanation |
| VideoKit/VideoDiscPlanner.swift:89 | "Bitrate budgets and DVD-9 to DVD-5 shrinking for video discs." | the shrink part writes files; the type does not plan it. Resolved by Top 10 #1 |
| VideoKit/OpticalDiscVolumeScanner.swift:25 | "Finds the titles… and copies a title's segments into one file." | also remuxes to MKV and builds a hybrid ISO |
| VideoKit/OpticalDiscVolumeScanner.swift:388 | "Creates a real hybrid UDF/ISO-9660 `.iso`…" | "real" implies a fake one exists; it has none. Delete the word |
| dev-notes/naming-and-structure.md (VideoKit row 3) | `VideoDiscPlanner`: "Plans bitrates and the DVD-9 -> DVD-5 shrink; writes nothing" | the type writes the whole shrunk VIDEO_TS (see Top 10 #1) |

## Estimate
- **Members only (rename table, no moves):** 22 files in VideoKit/LabelKit, plus 14 in KroutonApp (`CopyAndRipWorkspaces+VideoUX`, `DiscLabelWorkspace*`, `StateStore+LabelExport`, `StateStore+BurnInput`, `AVCHDController`, …), 6 in KroutonVerify (`VerifyHarness+AudioAndVideoSuites`, `+MasteringDomainSuites`, `+AVCHDSuite`, `+AudioDiscSuite`, `+PlanetChecks`, `+ArchitectureSuites`) and 8 in Tests. Mechanical with `Scripts/apply-renames.py` rows for members.
- **With moves and splits:** about 35 new or renamed files in the two modules. `VerifyHarness+ArchitectureSuites.swift` and other Suites open some of these files by path or search their text: grep `LabelGeometry+PDFPrintEngine`, `BDMVNavigationWriter`, `M2TSStreamAnalyzer`, `OpticalDiscVolumeScanner` and `VideoDiscPlanner` there first.
- **Conflicts with other areas:**
  - PR #92 touches `CarAudioDiscPreparer.swift`, `StateStore+BurnInput.swift` and `StateStore+PhysicalBurn.swift`: do the CarAudio rows after it merges.
  - `OpticalCore` owns `BackgroundAdjustments`, `VectorShapeLayer`, `GPUSeedPattern` and `LabelDesign` (saved): the `gpu*`, `bgAdjustments` and kaleidoscope-case names stay.
  - `DVDVideoIFORelinker` byte helpers vs `OpticalCore.ByteOrder`: the OpticalCore and ImageKit auditors may propose a rename of `ByteOrder.readBE32`; coordinate so the spelling stays shared.
  - `VideoExtractTitleItem` (OpticalCore) and `discKind` strings are consumed by KroutonApp/Features/Rip: the discKind enum needs that area's owner.
  - The ffmpeg lookup is also relevant to ImageKit (`ImageToolProcess`) and AudioKit/DriveKit if they have their own ffmpeg paths. I grepped only VideoKit, KroutonApp and tests and found no other lookup, but the other auditors should confirm.
- **Unused-code note (not readability):** `LabelGeometry.renderGPUKaleidoscopeCGImage` has no caller outside `KroutonVerify`, and `AutoLabelInputItem.performer` carries a `periphery:ignore`. A reader of the render path will wonder which kaleidoscope renderer is live: `renderOpticalPlaygroundCGImage` is the one the app calls.
