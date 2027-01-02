# Deep analysis, January 2027: AudioKit, VideoKit, RescueKit and labels

Part of [`README.md`](README.md). Read at `758e19f`; line numbers drift as the code changes.
Each finding was written by one AI agent from reading the code. **Status** says how far it has been
checked since: "not verified" means nobody else has looked yet; "confirmed" and "partly confirmed"
mean a second agent tried to refute it from the code and could not; "confirmed twice" means a third
agent re-derived it from scratch. None of this was run on a Mac.
Answer by id: Confirmed, Rejected (with the line that rules it out) or Unclear.

## AudioKit

What was read: I read all 27 files of Sources/AudioKit in full and followed calls into the app and
OpticalCore with grep and short reads (the rip loop's callers, the one-click trim, the cue-sheet
callers, CDTextSanitizer, Info.plist). Tests were checked by name only. Nothing Swift could be run
here; the K-weighting coefficients, the CD-Text CRC check value and the file-name regex were
re-computed in Python, and the AccurateRip sliding sums were checked by hand.

- **Not covered:** Tests/AudioKitTests/ (14 files, 1,219 lines): test names and a few assertions
  read by grep only, as the ground rules asked; Sources/KroutonVerify audio suites: only the lines
  grep returned (tag writer, AccurateRip, cue sheet checks); DiscPlanner (OpticalCore) and the
  DriveKit burn path that consumes RenderedAudioTrack: not read; other analysts' scope
- **Could not be run here:** No Swift toolchain here: swift test, swift run krouton-verify and every
  AudioKit code path were reasoned from source only. With a Mac I would have run: a rip of a
  scratched CD and a rip to a full volume (finding 1); a render with a -3 dB two-sided trim, then
  looked at the samples at the overlap edges (finding 2); an ALAC rip read back with AVURLAsset
  (finding 3); a 24-bit source rendered at unity and compared with its dithered fade (finding 5);
  and printed a real /Volumes/&lt;CD>/.TOC.plist …

Worth keeping as it is:

- LoudnessMeter derives the K-weighting sections for the actual sample rate; at 48 kHz they equal
  the BS.1770 table to 13 decimal places (re-computed in Python), and the 400 ms blocks, 75% overlap
  and both gates follow the standard.
- The AccurateRip sliding sum is algebraically right (checked by hand: the update at
  AccurateRipVerifier+Streaming.swift:120 and the first-track and last-track skips), needs a few
  tens of kilobytes whatever the track length, and a test compares it with the in-memory sum.
- Saved projects are hardened where it matters: TrackTransitionSpec decodes through its clamping
  initializer, track lengths are bounded, ISRCs are re-validated, and SavedProjectRangeTests covers
  a hostile file.
- CD-format WAVs go through an integer path and unity-gain frames are never dithered, so DTS-CD and
  CD rips render bit for bit; the dither generator has a fixed seed, so a project renders to the
  same bytes each time.
- The render streams each track only while the current second touches it, so memory stays at a few
  buffers for any disc length, and CDTextBlockCompiler builds one continuous stream per pack type
  with correct position nibbles, size-info packs and CRC (check value 0xCE3C confirmed).

### SND-01: A rip that hits a read error or a full disk is reported as a good track

- **Where:** `Sources/AudioKit/Rip/MountedAudioCDReader.swift:236`,
  `Sources/AudioKit/Rip/MountedAudioCDReader.swift:248`,
  `Sources/AudioKit/Rip/MountedAudioCDReader.swift:255`,
  `Sources/AudioKit/Rip/MountedAudioCDReader.swift:259`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:217`,
  `Sources/KroutonApp/Shell/StateAndModels/Destinations/StateStore+DestinationExecution.swift:235`
  (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort M
- **Status:** partly confirmed
- **Fixed in PR 120 (2027-01-02).** What macOS reports for a scratched disc still needs a real drive: open question 37.
- **How it happens:** extractSingleTrack treats any ExtAudioFileRead error and any ExtAudioFileWrite
  error like the end of the track: it leaves the loop. After the loop the only check is that at
  least one chunk was copied. So a scratched disc that fails halfway through track 5, or a
  destination volume that fills up, returns a RippedTrackResult for a truncated file. Both callers
  count it as ripped (okCount += 1; okTracks += 1), tag it and log its size and CRC. Nothing
  compares the frames copied with the track's length. Only the optional AccurateRip check could
  reveal it, and only for discs in the database.
- **Evidence:** `if readErr != noErr || numFrames == 0 { break }` (:236); `if writeErr != noErr {
  break }` (:248); then only `guard bytesProcessed > 0 else { ... throw ... }` (:259) before `return
  RippedTrackResult(...)`.
- **Suggested fix:** Throw on a non-zero read or write status (with the OSStatus) and remove the
  partial file. After the loop compare framesReadTotal with the source file's
  kExtAudioFileProperty_FileLengthFrames and throw on a shortfall. Check the status of
  ExtAudioFileDispose on the destination. Write to a temporary name and move it into place on
  success.
- **Checked:** Read MountedAudioCDReader.swift:138-272 and both callers
  (CopyAndRipWorkspaceView+AudioExtraction.swift:199-236,
  StateStore+DestinationExecution.swift:221-270). Grep showed no test references the reader. Not
  run: which OSStatus a real scratched disc returns, or whether cddafs returns an error at all,
  needs a Mac and a drive.
- **Correction:** In StateStore+DestinationExecution.swift:232-236 the queue path only adds
  bytesWritten and increments okTracks. It writes no tags and logs no CRC. Its report still says
  success and 'All N tracks were read' (:254, :259). Also, MountedAudioCDReader.swift:177 deletes an
  existing destination file before ripping, so a failed re-rip replaces an earlier good rip with a
  truncated one. The fix is sound. Compare with the source file's
  kExtAudioFileProperty_FileLengthFrames, not the TOC-derived maxAudioFrames, which can be …
- **Needs:** a Mac with Xcode 27.2; a scratched audio CD to see the real status code
- **Ask:** On a Mac, what does ExtAudioFileRead return for an unreadable sector of a mounted audio
  CD: an error status, or a short read with noErr? The second case needs the length comparison too.
- **Related:** FEAT-01

### SND-03: Apple Lossless rips get no track number, disc number or compilation tag

- **Where:** `Sources/AudioKit/Rip/AudioTagWriter.swift:199`,
  `Sources/AudioKit/Rip/AudioTagWriter.swift:165`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:222` (at
  `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** The ripper sets tags.trackNumber for every track and calls AudioTagWriter. For
  .m4a (the ALAC codec) mp4Items builds seven text items only: title, artist, album, album artist,
  composer, genre, date. trackNumber, trackTotal, discNumber, discTotal and isCompilation are never
  turned into metadata items, so a ripped ALAC album has no track order in its tags and a music
  library sorts it by title. FLAC gets TRACKNUMBER and WAV gets ITRK from the same AudioTags; AIFF
  (NAME, AUTH, ANNO) also drops the number. No check reads an M4A back: krouton-verify covers WAV
  and FLAC only.
- **Evidence:** `return [ item(.iTunesMetadataSongName, tags.title), item(.iTunesMetadataArtist,
  tags.artist), ... item(.iTunesMetadataReleaseDate, tags.year), ].compactMap { $0 }`
  (AudioTagWriter.swift:207-215); compare `if trackNumber > 0 { fields.append(("TRACKNUMBER", ...))
  }` (:44).
- **Suggested fix:** Add iTunes track number and disc number items (the binary trkn/disk values with
  number and total) and the compilation flag to mp4Items, and add a krouton-verify check that writes
  an .m4a and reads the values back with AVURLAsset. For AIFF, write an ID3 chunk or document that
  only title, artist and album are kept.
- **Checked:** Read all of AudioTagWriter.swift and the caller at
  CopyAndRipWorkspaceView+AudioExtraction.swift:141-224. Grep: krouton-verify writes only WAV and
  FLAC tags (VerifyHarness+AudioDiscSuite.swift:131,145) and Tests/ never references AudioTagWriter.
  Not run: no M4A was written or read back, which needs a Mac.
- **Needs:** a Mac with Xcode 27.2
- **Related:** FEAT-03, SND-08

### SND-04: Extra index marks never reach a disc or an exported cue, and the inspector places them elsewhere

- **Where:** `Sources/AudioKit/Project/AudioProject.swift:419`,
  `Sources/AudioKit/Render/AudioDiscRenderer.swift:275`,
  `Sources/AudioKit/Render/AudioDiscRenderer.swift:12`,
  `Sources/KroutonApp/Features/AudioCD/Montage/MontageWorkspaceView.swift:150` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort M
- **Status:** confirmed
- **How it happens:** The montage editor lets the user place INDEX 02+ marks (subIndexRatios,
  fractions of a canvas about 15 s wide). Only compileCueSheet reads them (the Inspect popover and
  clipboard), and it maps a mark to INDEX 01 plus that fraction of the whole track: a mark drawn
  0.75 s before the end of a 5-minute track (ratio 0.45) becomes INDEX 02 at 2:15.
  RenderedAudioTrack has no index list and writeBinCue writes only INDEX 00 and 01, so neither the
  burn nor the exported .cue carries any mark. With two large crossfades a mark can also land after
  the next track's INDEX 01.
- **Evidence:** `let f = entry.index01 + Int64((Double(trackLen) * max(0.05, min(0.95,
  r))).rounded())` (AudioProject.swift:437). writeBinCue: only `INDEX 00 \(msf(position))` and
  `INDEX 01 \(msf(position))` (AudioDiscRenderer.swift:276, :280). grep: no file outside the montage
  views and AudioKit reads subIndexRatios.
- **Suggested fix:** Decide whether index marks are a feature. If yes: store each mark as a frame
  offset from the boundary, carry the marks in RenderedAudioTrack, write them in writeBinCue and
  pass them to the burn. If not yet: hide the mark tool and drop the INDEX 02+ lines from
  compileCueSheet.
- **Checked:** Grepped every use of subIndexRatios, compileCueSheet, RenderedAudioTrack and
  IndexPoints, and read the cue compiler, writeBinCue, the add-mark action
  (MontageWorkspaceView.swift:148-154) and the overlap math. Searched dev-notes and CHANGELOG:
  nothing records it.
- **Needs:** the owner's decision; a burner and a player that shows indexes if the feature stays

### SND-07: A file-name guess is stored as the track title and removes real leading numbers

- **Where:** `Sources/AudioKit/Analysis/AudioAnalysisService.swift:232`,
  `Sources/AudioKit/Analysis/TrackMetadata.swift:70`,
  `Sources/AudioKit/Analysis/TrackMetadata.swift:88`,
  `Sources/AudioKit/Project/AudioProject.swift:68`,
  `Sources/KroutonApp/Features/AudioCD/AudioProjectController.swift:284` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** For a file with no title tag (most WAV and AIFF files) readTags returns
  FilenameTitleGuess's value as `title`, without its `.filenameGuess` label, and applyScanned writes
  it into the track. The guess strips any leading 1 to 3 digits followed by a space, and
  re-capitalizes names in one case. "99 Luftballons.wav" becomes "Luftballons", "7 Rings" becomes
  "Rings", "YMCA.wav" becomes "Ymca", and that is what CD-Text and the cue get. Before the analysis
  finished, the empty title fell back to the full file name, which was right. TrackAnalysis.title is
  documented as "exactly as found; nil when the file has none".
- **Evidence:** `title: embeddedTitle ?? guess.title?.value` (AudioAnalysisService.swift:232);
  `name.replacingOccurrences(of: #"^\s*\d{1,3}\s*[-.)]?\s+"#, with: "", ...)`
  (TrackMetadata.swift:70); `if title == title.lowercased() || title == title.uppercased() { title =
  title.capitalized }` (:88). Regex re-run in Python.
- **Suggested fix:** Return the guess in its own field with its source and let the editor show it as
  a suggestion (or apply it through Tidy Titles). Strip a leading number only when a separator
  follows it or when the dropped files are numbered consecutively; leave all-capital names alone.
- **Checked:** Traced readTags, apply, applyScanned, FilenameTitleGuess and needsTidying. Ran the
  regex in Python on the examples. Grep found no test of FilenameTitleGuess. Swift was not run.
- **Needs:** a Mac with Xcode 27.2

### SND-02: Crossfade trims switch on and off in one sample, and the one-click clip fix uses them

- **Where:** `Sources/AudioKit/Render/AudioDiscRenderer.swift:104`,
  `Sources/AudioKit/Crossfade/CrossfadeRenderMailbox.swift:56`,
  `Sources/AudioKit/Crossfade/CrossfadeLoudnessMatch.swift:158` (at `758e19f`)
- **Severity:** medium (the analyst said high) · wrong result · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** When an overlap would clip, the montage editor offers a trim of both sides
  (trimmingBothSides). In the render the outgoing track has gain 1.0 until the overlap's first
  sample, where gains(at: 0).out is 1 x outgoingTrimLinear: with a 3 dB trim the level drops to
  0.708 in one sample. At the overlap's end the incoming track goes from its trimmed gain to
  easeBackGain, which eases only the loudness match, not the trim: a 3 dB jump up. The audition
  renders the same. The match was given an ease-back so it ends without a step; the trims have none.
- **Evidence:** `if j < n - 1, overlap[j + 1] > 0, s >= start[j + 1] { g *= params[j].gains(...).out
  }` (AudioDiscRenderer.swift:112); `return pow(10.0, matchOffsetDB * 0.5 * (1 + cos(.pi * x)) /
  20.0)` (CrossfadeRenderMailbox.swift:59), where matchOffsetDB excludes incomingTrimDB.
- **Suggested fix:** Make both trims continuous: ramp the outgoing trim in dB from 0 at the
  overlap's start, and ease the whole effectiveIncomingTrimDB (trim plus match) back after the
  overlap instead of the match alone. Apply the same in CrossfadeRenderer and overlapPeak, and add a
  test that the gain is continuous at both overlap edges with non-zero trims.
- **Checked:** Traced gain(), CrossfadeRenderParams.init, easeBackGain, gains(at:),
  CrossfadeRenderer.render and trimmingBothSides (CrossfadeLoudnessMatch.swift:158-163). Read
  CrossfadeLoudnessMatchTests.swift:150-200 and the CrossfadeMailbox suite: no test checks edge
  continuity with trims. Not rendered; audibility needs a person.
- **Correction:** The suggested fix would break the clip trim. Ramping the outgoing trim in from 0
  dB at the overlap's start leaves the first part of the overlap almost untrimmed, so the summed
  signal can clip again and overlapPeak would have to model it. Ramp the outgoing trim down before
  the overlap starts (mirroring the ease-back after it), and ease the whole effective incoming trim
  back after the overlap. The renderer's 'fades' window (AudioDiscRenderer.swift:140-142) must then
  cover the pre-overlap ramp.
- **Needs:** a Mac with Xcode 27.2; a person for a listening check
- **Ask:** Render two loud tracks with a 2.5 s crossfade, click the clip trim, and look at (or
  listen to) the first and last overlap sample: is the step audible on music?
- **Already recorded:** dev-notes/open-questions.md:173 notes that a listening check is needed
  because match and trim apply only during the overlap; new here: the match has since gained an
  ease-back, the trims have not, and the clip fix is the path that sets them

### SND-08: The rip, tag and CD-Text code paths that broke here have no tests

- **Where:** `Sources/AudioKit/Rip/MountedAudioCDReader.swift:138`,
  `Sources/AudioKit/Rip/AudioTagWriter.swift:181`,
  `Sources/AudioKit/CDText/CDTextBlockCompiler.swift:214` (at `758e19f`)
- **Severity:** medium · test gap · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Tests/ has no reference to AudioTagWriter or MountedAudioCDReader, and
  krouton-verify checks WAV and FLAC tags only, so the missing M4A track number and the swallowed
  read and write errors could not be caught. Three source files list invariants and say no test
  checks them: the CD-Text block (pack CRCs, sequence numbers, round trip, size-info counts, a
  golden block from cdrdao), the layout (monotonic starts, sums) and the disc plan.
  CDTextBlockCompiler is referenced only by CDTextUsageTests, which counts packs. The gain
  continuity at overlap edges is tested for the loudness match only.
- **Evidence:** "Invariants worth testing (no test checks them yet)"
  (CDTextBlockCompiler.swift:214); "Invariants worth unit tests (none checks them yet)"
  (AudioProject.swift:324, AudioDiscPlan.swift:179). grep over Tests/: 0 hits for AudioTagWriter,
  MountedAudioCDReader, iTunesMetadataTrackNumber.
- **Suggested fix:** Add XCTest cases for the listed invariants (they are pure functions), an M4A
  tag round trip, and a rip-loop test behind a small reader/writer protocol so a failing read and a
  failing write can be injected. Add one golden CD-Text block captured from cdrdao.
- **Checked:** Grepped Tests/ and Sources/KroutonVerify for AudioTagWriter, MountedAudioCDReader,
  CDText, index00, audioStart, applyScanned and AudioDiscPlan, and read AudioDiscPlanTests.swift and
  CDTextUsageTests.swift:70-121. No tests were run (no Swift toolchain here).
- **Correction:** Drop the claim that the layout and disc-plan invariants are untested; only some of
  the listed ones are missing, and the source comments saying 'none checks them yet' are outdated.
  CDTextBlockCompiler's untested CRC and round trip matter less than implied: its packs never reach
  a disc, since it only feeds the usage counter and the burn builds a DRCDTextBlock from strings
  (DriveController+AudioBurn.swift:172). The M4A round-trip and injectable rip-loop tests are the
  useful part.
- **Needs:** a Mac with Xcode 27.2
- **Related:** FEAT-03, SND-03

### SND-05: 24-bit, float, lossy and resampled sources are rounded to 16 bits without dither

- **Where:** `Sources/AudioKit/Render/AudioDiscMixing.swift:93`,
  `Sources/AudioKit/Render/AudioDiscMixing.swift:104`,
  `Sources/AudioKit/Render/AudioDiscMixing.swift:121`,
  `Sources/AudioKit/Render/AudioSampleDecoder.swift:116` (at `758e19f`)
- **Severity:** low (the analyst said medium) · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** Dither is keyed on gain, not on the source. A track outside a fade is mixed
  with add(), which never sets the dithered flag, and quantized() dithers flagged frames only. For a
  CD-format WAV that is right (bit-exact). But every other source arrives as Float with fractional
  16-bit values: 24-bit and float files, MP3 and AAC decodes, and anything sample-rate converted.
  Those are rounded by vDSP_vfixr16 with no dither, so a 24-bit master gets quantization distortion
  on quiet passages, and the noise floor changes where a crossfade (which is dithered) starts and
  ends.
- **Evidence:** `func add(at offset: Int, sampleFrames count: Int) { ... vDSP_vadd(scratch, 1, dst,
  1, dst, 1, ...) }` sets no flag; `for k in 0..<count where gains[k] != 1 && gains[k] != 0 {
  dithered[offset + k] = 1 }` only in addScaled (:104).
- **Suggested fix:** Let RedBookSampleStream say whether its samples are exact 16-bit values (the
  integer path, or a 16-bit 44.1 kHz PCM file on the float path). TrackFeed passes that on, and
  MixBuffers.add marks the frames of a non-exact source as dithered. CD-format and DTS-CD sources
  stay bit for bit.
- **Checked:** Read AudioSampleDecoder.swift:37-128, AudioDiscMixing.swift and the add/addScaled
  branch at AudioDiscRenderer.swift:140-148, plus the dither tests around
  CrossfadeLoudnessMatchTests.swift:140-157. No spectrum check was run.
- **Correction:** Low rather than medium. The manual (manual-03-audio-cds.md:39) and CHANGELOG
  [Unreleased] (#9) present 'dither only where level changes, the rest written as decoded' as the
  intended behavior, so this is a gap in that design for higher-resolution, lossy and resampled
  sources. The suggested fix works; CD-format WAV and DTS-CD stay bit for bit.
- **Needs:** a Mac with Xcode 27.2; a person for a listening or spectrum check
- **Already recorded:** CHANGELOG [Unreleased] (#9) records dither for fades and non-unity gain
  only; the higher-resolution case is not recorded

### SND-06: AccurateRip says "not accurate" or "no entry" when it could not compare

- **Where:** `Sources/AudioKit/Rip/AccurateRipVerifier.swift:93`,
  `Sources/AudioKit/Rip/AccurateRipVerifier.swift:110`,
  `Sources/AudioKit/Rip/AccurateRipVerifier.swift:141`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:257` (at
  `758e19f`)
- **Severity:** low (the analyst said medium) · reliability · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** fetch returns the body for every status except 404. A 500 or 503 page, or a
  captive portal's HTML, goes to parse, whose first byte is not the track count, so every track has
  no entries and the list shows "AR ✗ / no entry for this track". Separately, only v1 sums are
  computed, but entries hold v1 and v2 sums without a marker and bestConfidence counts both. A
  correct rip of a disc whose submissions are v2, or of another pressing, matches at no offset;
  offset 0 wins the tie and every track reads "NOT accurate (database has confidence N)".
- **Evidence:** `if let http = response as? HTTPURLResponse, http.statusCode == 404 { return nil };
  return data` (:95-96); `guard count == trackCount, at + count * 9 <= bytes.count else { break }`
  (:110); `bestConfidence: entries[t].map(\.confidence).max() ?? 0` (:156).
- **Suggested fix:** Treat only status 200 as an entry and return .failed otherwise. When no track
  matches at any offset, report "could not be verified" instead of a per-track failure. Once v1
  fixes the offset, compute the v2 sum at that one offset and accept a match on either.
- **Checked:** Read all of AccurateRipVerifier.swift and the verdict text at
  CopyAndRipWorkspaceView+AudioExtraction.swift:249-271, and the manual paragraph.
  XcodeHost/Info.plist has an ATS exception for accuraterip.com, so the path is reachable. Not run
  against a server.
- **Correction:** Two parts of the fix do not work. A captive portal usually answers 200 with HTML,
  so checking for status 200 is not enough: require a parsed chunk whose track count and disc IDs
  match the request, else return .failed. 'Once v1 fixes the offset, compute v2' fails in the very
  case described, a v2-only entry, because no v1 sum matches to fix the offset. 'Another pressing'
  is mostly covered by the offset search within 2,940 samples.
- **Needs:** a Mac with Xcode 27.2; a few real discs to see how often entries are v2 only
- **Ask:** How common are discs whose AccurateRip entries contain no v1 sum for the user's pressing?
  That decides whether this is medium or high.
- **Related:** FEAT-06

## VideoKit and RescueKit

What was read: I read all 17 files of Sources/VideoKit and Sources/RescueKit in full, then followed
the calls into the app (RescueController, AVCHDController, the Copy workspace call sites) and
OpticalCore's SectorSource with greps and short reads. Swift could not be built here, so I tested
the parts that depend on ffmpeg and on DVD structures with the installed tools: the shrink's exact
ffmpeg argument list on crafted sources (stream ids, a late stream, soft telecine), the AVCHD
encode's stderr volume on a damaged source, and the IFO duration and VMG_EA readings on a
dvdauthor-made disc. Scripts and outputs are in the scratch directory (ids.py, tc.py, exp/, exp2/).

- **Not covered:** Tests/VideoKitTests and Tests/RescueKitTests: test names only (one grep), not
  read in full, as the rules asked; BDMVNavigationWriter: I re-derived the index.bdmv, MovieObject,
  MPLS and CLPI byte layouts (including the EP map) from memory of the BD-ROM structures and found
  no mismatch, but could not produce files to check with bd_info because that needs the Swift code
  to run; RescuePolicy: read, but it has no production caller (PENDING_INTEGRATION.md, open question
  6), so nothing to trace; How ImageKit's UDFImageWriter places VIDEO_TS files on the disc (the
  relinker's sector arithmetic assumes contiguous files in player order): only a grep of
  UDFImageWriter.swift:244-271; see the question …
- **Could not be run here:** No Swift toolchain here: swift test, swift run krouton-verify,
  AVCHDEncodeTests and DVDShrinkRealEncodeTests were not run, and no finding was reproduced inside
  the app. With a Mac I would have run: AVCHDAuthoring.author on a damaged .ts to see the stall and
  the dead Stop button; executeDVD9ToDVD5ShrinkOnDisk on an NTSC film DVD-9 and on a disc with AC-3
  plus DTS, then lsdvd and a player; a rescue started twice under the default name with two
  different discs; bd_info on an authored AVCHD folder. …
- **Security:** 1 finding from this part (VID-08) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- IFO parsing is defensive throughout: `readUInt16BE`, `readUInt32BE` and the writers bounds-check
  every access (DVDVideoIFORelinker.swift:57-85), table counts are checked against the file length,
  and `readTitleSetCells` refuses multi-angle, interleaved and oddly ordered title sets before
  anything is …
- Tools are started without a shell or PATH lookup: fixed absolute candidates
  (DVDVideoIFORelinker.swift:144-151), explicit argument arrays, absolute file paths and `-nostdin`,
  so a file name beginning with a dash or a planted binary in the working directory cannot change
  what runs.
- The shrink fails safely: the cell table is checked against the real VOB size
  (VideoDiscPlanner+ShrinkTitleSet.swift:61-63), nothing is written until the bitrate is known,
  output goes to a temporary folder, and an oversize result is deleted with a suggested lower
  bitrate …
- RescueMap stays a real GNU ddrescue mapfile (contiguity enforced on read, atomic writes by the
  caller, resume only when the size matches), and `mark` is a binary-search splice covered by a
  byte-model test (RescueMap.swift:80-103).
- Large files are read in bounded chunks with an autorelease pool per read
  (DVDVideoVOBSet.swift:106-136, M2TSAnalyzer.swift:79-97), and every packet field M2TSAnalyzer
  reads is guarded against the 188-byte packet end.

### VID-01: Starting a rescue under a name that already has an image empties that image without asking when the disc differs

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:46`,
  `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:120`,
  `Sources/RescueKit/DiscRescuer.swift:30`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:53`,
  `Sources/KroutonApp/Shell/StateAndModels/Burn/StateStore+SectorCopyCard.swift:20` (at `758e19f`)
- **Severity:** critical (the analyst said high) · data loss · confidence high · effort S
- **Status:** partly confirmed
- **Fix:** Fixed in PR 115 (2027-01-02): `RescueDestination` and `FreeFileName` check a disc fingerprint before resuming and choose a free name instead of truncating an existing image.
- **How it happens:** The image name defaults to "Rescued Disc" on the Desktop
  (RescueController.swift:18-20). Rescue disc A, then put in disc B and press the button (it reads
  Resume Rescue because A's image and map exist, and it calls `start` directly). B's size differs
  from A's map, so `resuming` is false and the sink is opened with `keepingExistingData: false`: A's
  image is truncated to zero and overwritten, with no question. The same happens when the map does
  not parse (for example a ddrescue map saved in its fill state, letter `F`), or when only the image
  exists. A grep of the app's *Rescue*.swift files found no confirmation.
- **Evidence:** `let resuming = previous?.totalBytes == totalBytes` then `ImageFileSink(url:
  imageURL, totalBytes: totalBytes, keepingExistingData: resuming)`; in the sink: `if
  !keepingExistingData { try handle.truncate(atOffset: 0) }`.
- **Suggested fix:** Before an existing, non-empty image is truncated, stop and ask, or choose a
  free name ("Rescued Disc 2"), and say why the map was not used (different disc size, unreadable
  map). Keep the truncation for the confirmed case, since stale bytes must not survive.
- **Checked:** Read RescueController, DiscRescuer, RescueUX, both other callers of rescue.start,
  RescueMap.parse and ImageFileSinkTests (which pins the truncation). Manual chapter 7 gives no
  warning about a different disc under the same name.
- **Correction:** Two more entry points reach the same truncation. Duplicate Disc names the image
  after the volume label on the Desktop and calls rescue.start with no check
  (CopyAndRipWorkspaceView+VideoUX.swift:53-56), so any existing Desktop/&lt;label>.iso, even one
  not made by a rescue, is emptied; generic labels such as DVD_VIDEO collide. The Disc Image File
  card does the same (StateStore+SectorCopyCard.swift:20-27). Separately, if the second disc has
  exactly the same sector count and the old map is complete, nothing is read and …
- **Needs:** the owner's decision on the wording; a Mac with Xcode 27.2 to confirm in the app
- **Ask:** Is there any confirmation outside the *Rescue*.swift files (for example for the Disc
  Image File card under Rescue a Damaged Disc) before RescueController.start runs?
- **Related:** BRN-01, FEAT-02, PROJ-06, UX-02, UX-03, UX-06, VID-05

### VID-03: Shrink renumbers copied audio and subpicture streams in every cell even when ffmpeg finds them all; a late audio stream fails the whole shrink

- **Where:** `Sources/VideoKit/DVDVideoIFORelinker.swift:170`,
  `Sources/VideoKit/DVDVideoIFORelinker.swift:180`,
  `Sources/VideoKit/VideoDiscPlanner+ShrinkTitleSet.swift:190` (at `758e19f`)
- **Severity:** high · wrong result · confidence high · effort M
- **Status:** confirmed
- **How it happens:** Question 18 records renumbering for a stream ffmpeg misses in a cell's first
  30 s. It also happens when every stream is found: ffmpeg's `dvd` muxer numbers substreams upward
  from each codec's base (AC-3 0x80, DTS 0x88, subpictures 0x20) and closes gaps. Tested with the
  exact arguments: AC-3 0x80 + DTS 0x89 (DTS as the second audio stream) became 0x80 + 0x88; AC-3
  0x80 + 0x83 became 0x80 + 0x81. The IFO is unchanged, so the player still asks for 0x89 and that
  track is silent in every cell. A second audio stream first appearing 38 s into a cell made ffmpeg
  exit 234 ("sample rate not set"): the shrink fails.
- **Evidence:** `"-map", "0:a?", "-map", "0:s?"` … `"-c:a", "copy", "-c:s", "copy", "-f", "dvd"`.
  After the encode the only check is `guard scanner.vobus.first?.sector == 0`. Test files: scratch
  exp2/d_patched.vob to d_out.vob, listed by ids.py.
- **Suggested fix:** Record each source cell's substream ids in order of first appearance
  (`countPacks` already reads every pack), compare them with the encoded cell's in
  `appendEncodedCell`'s scan pass, and rewrite the one-byte substream id while appending. Where the
  ids cannot be mapped, refuse the title set before anything is written.
- **Checked:** Patched substream ids in synthetic VOBs, ran the shrink's ffmpeg command, listed
  private-stream-1 substream ids before and after; read DVDVideoIFORelinker.swift:158-192,
  VideoDiscPlanner+ShrinkTitleSet.swift:170-213 and open-questions.md question 18. Not tried with
  ffmpeg 7 or 8.
- **Needs:** nothing for the check; a DVD-9 with DTS or several subtitle tracks and a player to
  confirm the result
- **Ask:** On a real disc with AC-3 and DTS, does lsdvd or ffprobe show the DTS substream as 0x88
  plus its audio stream number (0x89, 0x8A), as I assume?
- **Already recorded:** Open question 18, the Streams bullet (dev-notes/open-questions.md:301). New
  here: the gap-closing with no late stream, the DTS case, the hard failure, and a cheap check.
- **Related:** VID-02

### VID-04: AVCHD encode never drains ffmpeg's stderr: a noisy source stalls the build and Stop stops working

- **Where:** `Sources/VideoKit/AVCHDAuthoring.swift:266`,
  `Sources/VideoKit/AVCHDAuthoring.swift:278`, `Sources/VideoKit/AVCHDAuthoring.swift:291` (at
  `758e19f`)
- **Severity:** high · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** ffmpeg's stderr goes to a Pipe that nobody reads until ffmpeg has exited. When
  ffmpeg logs more than the pipe holds (about 64 KiB), it blocks in write(); its progress lines on
  stdout stop, `reader.availableData` never returns, and the `isCancelled()` check above it is never
  reached, so Stop shows "Stopping…" forever and the build never ends. Volume check with this
  function's arguments (preset ultrafast for speed; ffmpeg 6.1.1, Linux): a 60 s H.264 .ts with
  4,000 corrupted bytes produced 168,942 bytes of stderr at `-loglevel error` and still exited 0.
- **Evidence:** `process.standardError = err` … `let data = reader.availableData` … and only after
  `process.waitUntilExit()`: `err.fileHandleForReading.readDataToEndOfFile()`.
- **Suggested fix:** Drain stderr while ffmpeg runs (a `readabilityHandler` that keeps the last few
  kilobytes, or a temporary file), and make cancellation independent of output: a second thread or
  timer that polls `isCancelled` and calls `process.terminate()`. Add a test with a fake tool that
  writes 200 KB to stderr.
- **Checked:** Read the encode function, its caller and stop(); reproduced the stderr volume with
  ffmpeg 6.1.1 (libx264 ultrafast). The stall itself was not run in Swift.
- **Needs:** a Mac with Xcode 27.2 to confirm the stall; nothing to fix
- **Ask:** On a Mac, run the AVCHD build on a damaged .ts (random bytes overwritten) and confirm it
  stalls and Stop has no effect.

### VID-02: DVD-9 shrink turns soft-telecined NTSC film into a 29.97 fps stream with 24 pictures a second and no repeat flags

- **Where:** `Sources/VideoKit/DVDVideoIFORelinker.swift:172`,
  `Sources/VideoKit/DVDVideoIFORelinker.swift:174`,
  `Sources/VideoKit/VideoDiscPlanner+ShrinkTitleSet.swift:149` (at `758e19f`)
- **Severity:** high · wrong result · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** NTSC film DVDs hold 23.976 progressive pictures a second with
  repeat-first-field flags in a 29.97 stream. `transcodeCell` passes timestamps through to ffmpeg's
  mpeg2video encoder, which writes no repeat flags. Test with the exact argument list (ffmpeg 6.1.1,
  Linux): a 20 s source of 480 pictures, flag set on 240, came out as 480 pictures, frame_rate_code
  4 (29.97), progressive_sequence 1, flag set on 0. By its own frame rate the video lasts 16 s
  against 20 s of timestamps and audio, which is not legal DVD-Video; a player pacing by frame rate
  runs fast between resyncs. Rate control also spends only about 80 % of the planned bitrate.
- **Evidence:** `"-c:v", "mpeg2video", "-threads", "0", "-fps_mode", "passthrough",`.
  `readTitleSetCells` refuses multi-angle and interleaved cells only; nothing reads picture flags.
  Test files: scratch exp2/film_src.vob and film_out.vob, counted by tc.py.
- **Suggested fix:** Detect it before anything is written: scan a cell's picture coding extensions
  for repeat_first_field. Then either refuse the title set with a plain reason, or encode at
  24000/1001 and restore frame_rate_code, progressive_sequence and the TFF/RFF pattern in the packs
  while `appendEncodedCell` copies them.
- **Checked:** Read transcodeCell, shrinkTitleSet and readTitleSetCells; built my own soft-telecined
  VOB in scratch, ran the exact ffmpeg command and counted picture headers. grep of dev-notes finds
  no mention of telecine or pulldown (open question 18 covers only interlaced sources).
- **Correction:** Drop or qualify 'rate control spends only about 80% of the planned bitrate'.
  ffmpeg's rate control follows timestamps: with maxrate 9000k, 4000k gave 3943k and 6000k gave
  5957k. The shortfall appeared only when the target sat at maxrate (8000k/8000k gave 6386k),
  because the VBV cap is applied per 1/29.97 s picture. The app's maxrate is normally above the
  target. Playback behavior on hardware players still needs a disc and a player.
- **Needs:** a soft-telecined NTSC DVD-9, a burner and a hardware player to confirm playback; the
  ffmpeg test needs nothing
- **Ask:** Does Homebrew's current ffmpeg on macOS give the same result (frame_rate_code 4, no
  repeat_first_field) for the argument list in DVDVideoIFORelinker.swift:162-186?
- **Already recorded:** Open question 18 lists interlaced sources encoded as progressive
  (dev-notes/open-questions.md:301); soft telecine is not mentioned anywhere in the repository (grep
  for telecine, pulldown, repeat_first: no file).
- **Related:** VID-03

### VID-06: Extract Video Disc shows a duration of a second or two for any DVD title set with more than one program chain

- **Where:** `Sources/VideoKit/OpticalDiscVolumeScanner.swift:183`,
  `Sources/VideoKit/OpticalDiscVolumeScanner.swift:139`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:269`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+VideoUX.swift:151` (at `758e19f`)
- **Severity:** high (the analyst said medium) · wrong result · confidence high · effort S
- **Status:** partly confirmed
- **How it happens:** `parseIFOPGCDurationSeconds` assumes the first program chain starts 16 bytes
  into VTS_PGCI. That holds only for a title set with one chain (8-byte header plus one 8-byte
  pointer); with n chains the first is at 8 + 8n, so the code reads the second pointer's offset
  field as a BCD time. Checked on a dvdauthor title set with two chains (1:09 and 1:34): the four
  bytes read are 00 00 01 32 and the function returns 1, so the 2:44 title set is listed as
  00:00:01. Episode discs and most commercial discs have several chains per title set.
- **Evidence:** `let pgcTimeOffset = pgciSector * 2048 + 16 + 4 // first PGC header +4 is 4-byte BCD
  playback time`. Test disc: scratch exp2/dvd (lsdvd shows 01:09.934 and 01:34.900).
- **Suggested fix:** Read the chain's offset from its search pointer (table + the UInt32 at table +
  12), as `DVDVideoPlayAllNavigation.titleChains` does, and show the sum of the chains, since the
  row extracts the whole title set. Add a two-chain fixture to VideoKitTests.
- **Checked:** Read the parser, titleChains, and every use of videoExtractMinSeconds in Sources
  (declaration and two filters only; no setter or control). No test covers
  parseIFOPGCDurationSeconds.
- **Correction:** Severity high: affected title sets disappear from Extract Video Disc. Also fix the
  suggested fix: summing all chains double-counts discs whose play-all chain reuses the episode
  cells. Sum each distinct cell once (the secondsByCell / totalSeconds logic that readTitleSetCells
  already has), or take the longest chain. Never hide a title on the strength of a parsed duration
  alone.
- **Related:** FEAT-08, UX-06

### VID-05: Rescue mapfile is saved without flushing the image first, so after a power cut the map can list sectors the image does not hold

- **Where:** `Sources/RescueKit/DiscRescuer.swift:7`, `Sources/RescueKit/DiscRescuer.swift:34`,
  `Sources/RescueKit/DiscRescuer.swift:40`,
  `Sources/KroutonApp/Shell/StateAndModels/Workspaces/RescueController.swift:182` (at `758e19f`)
- **Severity:** medium · data loss · confidence medium · effort S
- **Status:** partly confirmed
- **How it happens:** Sectors are written through a FileHandle and reach the disk when the system
  decides; `synchronize()` runs only in `close()`. The mapfile is rewritten atomically every 3 s.
  After a power cut, a kernel panic or an unplugged destination drive, the newest map can be on disk
  while sectors it marks `+` are not. The resumed rescue skips them, the image holds zeros there,
  and the run can still end with "Every sector was copied". A crash of the app alone is harmless,
  since the file cache survives it.
- **Evidence:** `public func write(_ bytes: [UInt8], atByte offset: Int64) throws { try
  handle.seek(toOffset: UInt64(offset)); try handle.write(contentsOf: bytes) }`;
  `handle.synchronize()` appears only in `close()`; `SectorSink` has no flush.
- **Suggested fix:** Add `func flush() throws` to `SectorSink` with an empty default, implement it
  in `ImageFileSink` with `handle.synchronize()`, and have MapSaver's caller flush the image before
  each mapfile save. Krouton Server already keeps this order for its journal
  (dev-notes/open-questions.md:436).
- **Checked:** Read DiscRescuer.swift, MapSaver and rescue() in RescueController; grepped dev-notes
  for synchronize, fsync and power loss (only Krouton Server entries).
- **Correction:** The fix needs one addition: FileHandle.synchronize() is fsync, which on macOS does
  not flush the drive's own write cache. It covers a kernel panic, but for a power cut or an
  unplugged drive use fcntl(F_FULLFSYNC), with a fallback where the volume does not support it. The
  flush must also happen before the final and the error-path map saves, not only the 3 s ones.
- **Needs:** nothing to fix; a Mac to measure the cost of a flush every 3 seconds
- **Ask:** GNU ddrescue calls fsync on the output file before it writes its mapfile, as I remember
  its update_mapfile; please confirm against the ddrescue source.
- **Related:** BRN-01, FEAT-02, VID-01

### VID-07: The video disc scan ignores the chosen folder when any volume has a VIDEO_TS, and otherwise walks a whole external or network volume on the main thread

- **Where:** `Sources/VideoKit/OpticalDiscVolumeScanner.swift:64`,
  `Sources/VideoKit/OpticalDiscVolumeScanner.swift:91`,
  `Sources/VideoKit/OpticalDiscVolumeScanner.swift:251`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView+AudioExtraction.swift:49`,
  `Sources/KroutonApp/Features/Copy/CopyAndRipWorkspaceView.swift:143` (at `758e19f`)
- **Severity:** medium · wrong result · confidence medium · effort M
- **Status:** partly confirmed
- **How it happens:** The first pass tries the chosen folder and then every volume in /Volumes, and
  returns the first with VIDEO_TS, BDMV/STREAM, a .VOB or an .m2ts. A chosen folder of .mkv or .mp4
  files has none, so a mounted DVD (or any disk with a VOB at its root) is returned instead. With
  nothing matching and no folder chosen, the second pass takes the first volume that is removable,
  ejectable or not internal, which includes USB disks and network shares, and
  `scanGenericOpticalVolume` walks its whole tree with a `resourceValues` call per file. The call
  site is a synchronous view method, so the window is stuck meanwhile.
- **Evidence:** `return (vals.volumeIsRemovable == true) || (vals.volumeIsEjectable == true) ||
  (vals.volumeIsInternal == false)` … `return scanGenericOpticalVolume(volumeRoot: root)`, which
  runs `fm.enumerator(at: volumeRoot, …)` over everything.
- **Suggested fix:** When a path is given, scan only that path: structure first, then the generic
  listing. Otherwise look only at volumes on optical media (pass in the mounted optical volumes
  DriveKit already tracks), and run the scan off the main actor with cancellation.
- **Checked:** Read the whole scanner, its call sites, the Folder... handler and the onAppear call.
- **Correction:** Folder... makes a folder the scan source only if it is or contains VIDEO_TS or
  BDMV, or lies under /Volumes/ (CopyAndRipWorkspaceView+VideoUX.swift:16-27); any other folder of
  .mkv or .mp4 becomes the output folder. A chosen folder with VIDEO_TS/BDMV is first in the
  candidate list and wins. So only a structure-less folder under /Volumes can lose to another
  volume. The main-thread walk is wider in one way: it also runs from onAppear
  (CopyAndRipWorkspaceView.swift:141-145), so merely opening the view triggers it …
- **Needs:** a Mac with Xcode 27.2 and an external disk or network share to confirm the stall
- **Ask:** Is `CopyAndRipWorkspaceView`'s scan method (AudioExtraction.swift:12-61) ever called from
  a detached task? I saw none in the lines I read.

## Labels (LabelKit, label views and stores)

What was read: I read all 41 listed files (LabelKit, the label views, the label stores) and followed
calls into project save/open, the label models, the menu commands and the Settings preset editor. I
ran a small Python port of the undo recorder and of the Auto Label artwork arithmetic; no Swift was
built or run.

- **Not covered:** Tests/LabelKitTests and the four label tests in Tests/KroutonAppTests: searched
  by test name and a few assertions only, not read in full; IntelligenceSessionSlot (outside the
  scope list): not read, so any time-out or memory handling inside it is unchecked
- **Could not be run here:** No swift build, swift test or krouton-verify. On a Mac I would: run a
  unit test of LabelWorkspaceStore's undo sequences; run Auto Label on a square cover and inspect
  the exported PNG's alpha; export a linear gradient with and without Blur and compare; put Hebrew
  and Arabic text on an arc; export at 600 and 720 dpi while timing the main thread; and open a
  hand-edited .krut with very large numbers.
- **Security:** 1 finding from this part (LBL-06) is in the private report, not here (see
  `SECURITY.md`)

Worth keeping as it is:

- Background renders are keyed on a complete Hashable request (settings, adjustments, decode
  identity, size), with byte-budgeted LRU caches purged on memory pressure; no stale-key gap was
  found.
- Panorama and artwork decoding is bounded through ImageIO thumbnails, and the planet decode size
  accounts for EXIF orientation and has tests.
- On-screen background renders run off the main actor, one at a time, with canceled requests
  skipped, and the last image stays up meanwhile.
- Auto Label keeps fixed layer IDs so running it again replaces its own layers and leaves the
  person's layers alone.
- The on-device model prompt is tightly bounded and its answer trimmed and length-capped, with a
  clean fallback when the model is unavailable.

### LBL-02: Auto Label leaves a 12 mm unprinted band when it moves square or landscape artwork off the hub

- **Where:** `Sources/LabelKit/AutoLabelComposer.swift:184`,
  `Sources/LabelKit/LabelArtwork.swift:97`, `Tests/LabelKitTests/LabelArtworkTests.swift:48` (at
  `758e19f`)
- **Severity:** high · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Album art whose salient subject is within 0.16 of the center is shifted 0.14
  of the disc and scaled only 1.08. When the image height is the fill side, it then starts at (1 -
  1.08)/2 + 0.14 = 0.10 of the diameter, so 12 mm of a 120 mm disc has no picture (top or bottom).
  Nothing is drawn behind artwork, so the preview shows the pasteboard and the PNG and PDF are
  transparent or white there.
- **Evidence:** `return (CGSize(width: 0, height: shiftY), 1.08)` with `y: (side - h) / 2 +
  placement.offsetY * side`. The existing test asserts midY 64 and height 108 on a side of 100, so
  the bottom edge is at 10.
- **Suggested fix:** Make the scale cover the shift (at least 1 + 2 * |offset|, so 1.28 for 0.14),
  or reduce the shift to (scale - 1) / 2, and clamp offsets in fillRect so the square is always
  covered. Add a coverage assertion.
- **Checked:** Read placementClearOfHole, its caller, LabelArtwork.render and fillRect,
  DiscLabelBackgroundLayer.bitmapFill, the canvas body, applyInk, addBleed and the existing fillRect
  test (height 108, midY 64, so minY 10). Not rendered, since Swift cannot run here.
- **Needs:** a Mac with Xcode 27.2

### LBL-03: The Disc Size override is lost: Save as Preset stores the old preset, and projects never save or restore it

- **Where:** `Sources/KroutonApp/Features/Label/DiscLabelWorkspaceView+DiscSizeInspector.swift:93`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/ProjectFile.swift:236`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/StateStore+ProjectOpening.swift:131` (at
  `758e19f`)
- **Severity:** high · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** The sliders write workingGeometryOverride. 'Save as Preset' reads
  labelPresets[pIdx] instead, then selects the new index, whose onChange clears the override: the
  user's diameters and offsets vanish and the new preset is a copy of the old one. Saving a project
  also writes the preset's values, and opening reads only labelPresetIndex, so exports use another
  size than designed.
- **Evidence:** `let cur = store.labelPresets[pIdx]` then `outerDiameterMM: cur.outerDiameterMM`;
  ProjectFile: `let activePreset = self.labelPresets[...]`, not activeLabelGeometry.
- **Suggested fix:** Save the preset from activePreset. Write activeLabelGeometry into the project,
  and on open set the override from the saved diameters and offsets when they differ from the
  selected preset.
- **Checked:** Read the inspector, the manifest builder, project opening, activeLabelGeometry and
  every reference to workingGeometryOverride and labelPresets.
- **Related:** ARCH-03, LBL-04

### LBL-01: Label Undo is disabled after the first edit, and any slider or drag gesture overwrites the state from before it

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Label/LabelWorkspaceStore.swift:41`,
  `Sources/KroutonApp/Shell/StateAndModels/Label/LabelWorkspaceStore.swift:47`,
  `Sources/KroutonApp/Shell/StateAndModels/Label/LabelWorkspaceStore.swift:52`,
  `Sources/KroutonApp/Features/Label/DiscLabelWorkspaceView+BarsAndRails.swift:204` (at `758e19f`)
- **Severity:** high · data loss · confidence high · effort M
- **Status:** partly confirmed
- **How it happens:** Callers record before changing. On the first edit the history is seeded with
  that same state and nothing is appended, so canUndo stays false: open a project, click Blank, and
  every text and shape layer is gone with Undo grayed out. In a drag, tick 1 appends the pre-drag
  state, then tick 2 (within 0.45 s) replaces it with the mid-drag state. Undo never returns to the
  state before the gesture.
- **Evidence:** `guard current.isMeaningfullyDifferent(from: timeline[cursor]) else { return }` and
  `if coalesceWindow > 0, (now - lastEditTimestamp) < coalesceWindow, cursor > 0 { timeline[cursor]
  = current }`. A Python port gave history [A, text added, drag4]; the pre-drag state was gone.
  manual-06-labels.md:7 promises Edit > Undo takes Auto Label back.
- **Suggested fix:** Treat timeline entries as pre-change states: append on every discrete edit, and
  during a coalesced gesture keep the first entry and skip later ones. Base canUndo on whether the
  live state differs or an earlier entry exists. Add unit tests for first edit, drag, and undo/redo.
  Also record for the background and Adjust controls, which never do.
- **Checked:** Traced seed, record, undo and coalescing tick by tick for a fresh and a non-empty
  history, and grepped every caller of recordUndoSnapshot and the canUndo users (rail button and
  Edit menu).
- **Correction:** 'Any gesture overwrites the state from before it' is overstated. In a fresh
  history the first gesture keeps it: tick 1 only seeds S0, lastEditTimestamp stays 0, tick 2
  appends and later ticks replace entry 1, so the second Undo returns to S0. The same is true of a
  gesture made right after an Undo. The loss happens when the pre-gesture state is not yet in the
  timeline, which is the normal case after any earlier recorded edit; the first Undo then moves back
  only one drag tick and the next one skips past the pre-drag …
- **Needs:** a Mac with Xcode 27.2
- **Ask:** Trace the first-edit and drag sequences independently.
- **Related:** LBL-04

### LBL-04: Opening a project keeps the previous label's undo history, geometry override and panorama

- **Where:** `Sources/KroutonApp/Shell/StateAndModels/Project/StateStore+ProjectOpening.swift:44`,
  `Sources/KroutonApp/Shell/StateAndModels/Project/StateStore+ProjectOpening.swift:148`,
  `Sources/KroutonApp/Shell/StateAndModels/Label/LabelWorkspaceStore.swift:21` (at `758e19f`)
- **Severity:** medium · data loss · confidence high · effort S
- **Status:** confirmed
- **How it happens:** Edit label A, open project B, press Cmd-Z: A's layers and background are
  restored over B, and Save writes them into B. A's Disc Size override stays in effect. If B has no
  panorama, or its file is unreachable, A's photo URL and decoded source remain and are saved into
  B; with no earlier photo, saving B drops its planetPhotoPath.
- **Evidence:** `if let photoURL, let photo { applyPlanetPhoto(photo, from: photoURL) }` has no
  else; nothing else assigns labelPlanetPhotoURL, and LabelWorkspaceStore has no reset for timeline
  or workingGeometryOverride.
- **Suggested fix:** Add LabelWorkspaceStore.reset() (history, override, freehand flag) and call it
  in applyProjectSettings and New Blank Project. Clear the planet URL and source before loading, and
  keep the saved path when the photo cannot be read.
- **Checked:** Traced openProjectFile, applyProjectManifest and applyProjectSettings, grepped all
  writers of the planet URL and source, the override and LabelWorkspaceStore, and read New Blank
  Project in WorkspaceCommands.swift.
- **Related:** ARCH-01, ARCH-05, LBL-01, LBL-03

### LBL-05: A plain click on the disc moves the nearest text layer or shape to the click point

- **Where:** `Sources/KroutonApp/Features/Label/DiscLabelArtworkCanvas.swift:150`,
  `Sources/KroutonApp/Features/Label/DiscLabelArtworkCanvas.swift:195`,
  `Sources/KroutonApp/Features/Label/DiscLabelWorkspaceView.swift:107` (at `758e19f`)
- **Severity:** medium · user experience · confidence high · effort M
- **Status:** confirmed
- **How it happens:** The drag gesture has minimumDistance 0, so mouse-down alone calls onDrag for
  the nearest layer, with no hit-distance limit and no grab offset. Clicking the last letter of a
  curved title to select it rotates the title so its middle is there. Clicking empty background in
  any tool teleports a title there and switches to the Text tool. In Shapes, the nearest shape
  jumps.
- **Evidence:** `activeDragTargetID = nearest?.id ?? selectedTextID ?? textElements.last?.id` then
  `onDrag(targetID, clampedRadiusMM, snappedDeg)` with the absolute click position.
- **Suggested fix:** Select on mouse-down only when the hit distance is within a threshold; start
  moving after a few points of travel; apply the drag as a delta from the layer's starting angle and
  radius.
- **Checked:** Read the gesture (DiscLabelArtworkCanvas.swift:150-213), both callbacks in
  DiscLabelWorkspaceView.swift:107-127, polarHitDistance and nearestVectorShapeID.
- **Needs:** a Mac with Xcode 27.2

### LBL-07: Auto Label applies its result to whatever label is open when it finishes, overwriting edits or another project

- **Where:** `Sources/KroutonApp/Features/Label/AutoLabelStoreAdapter.swift:29`,
  `Sources/KroutonApp/Features/Label/AutoLabelStoreAdapter.swift:47`,
  `Sources/KroutonApp/Features/Label/DiscLabelWorkspaceView+BarsAndRails.swift:71` (at `758e19f`)
- **Severity:** medium · race · confidence high · effort S
- **Status:** confirmed
- **How it happens:** It captures title, performer and items, then awaits the on-device model (no
  time-out here) and artwork decoding, possibly from a slow volume. Meanwhile the button stays
  enabled and no progress shows. If the user opens project B, clicks New, or types a title, the old
  result then replaces title, background, colors and its text layers. Repeated clicks run in
  parallel.
- **Evidence:** `let composed = await AutoLabelComposer.compose(...)` followed unconditionally by
  `apply(composed, artwork: artwork, to: store)`; no task handle, generation check or running flag.
- **Suggested fix:** Keep one cancellable task in LabelWorkspaceStore with a generation counter
  bumped by project open and New; drop the result if it or the captured title changed. Disable the
  button and show progress while it runs.
- **Checked:** Read AutoLabelStoreAdapter, LabelSuggester.suggest and ask, and the three call sites
  (header button, stampTrackOrFileList, stampProjectTracklistOrManifestOnDisc).

### LBL-08: Any Adjust change mirrors a linear gradient vertically and drops its midpoint

- **Where:** `Sources/LabelKit/LabelGeometry+PhotoAdjustments.swift:126`,
  `Sources/LabelKit/LabelBackgroundRequest.swift:87`,
  `Sources/KroutonApp/Features/Label/DiscLabelBackgroundLayer.swift:125` (at `758e19f`)
- **Severity:** medium · wrong result · confidence high · effort S
- **Status:** confirmed
- **How it happens:** With no adjustment SwiftUI draws the gradient (y down, three stops with the
  midpoint). Moving Blur or Brightness slightly switches to a Core Graphics bitmap whose y axis
  points up and which has two stops. At 90 degrees the primary color jumps from top to bottom, and
  the Gradient Midpoint slider (default 0.85) stops having any effect, on screen and in exports.
  Angular gradients also become linear.
- **Evidence:** CG: `startPt = CGPoint(..., y: center.y - sin(rad) * dimension * 0.5)`, colors `[c1,
  c2]`, locations `[0.0, 1.0]`. SwiftUI: `startPoint: UnitPoint(..., y: 0.5 - 0.5 *
  sin(ang.radians))` with a midColor stop at midRatio.
- **Suggested fix:** In makeSimpleVectorGradientCIImage negate the sine term and use the same three
  stops as the SwiftUI fill; draw angular with a conic gradient. Add a pixel test comparing adjusted
  (near identity) with the expected orientation.
- **Checked:** Read LabelBackgroundRequest.kind, kaleidoscopeBackground (base image, adjustments,
  createCGImage), the gradient rasterizer, DiscLabelBackgroundLayer.vectorFill and the midpoint
  slider. Decided from Core Graphics coordinate rules; no pixel render was run, and the suggested
  pixel test would show it on a Mac.
- **Needs:** a Mac with Xcode 27.2
- **Ask:** Confirm the orientation by rendering at 90 degrees with and without a small blur.
