# Deep analysis, January 2027: work that was planned and not run

Part of [`README.md`](README.md).

Each section is a brief another reviewer can take as it is. Report findings in the format of
`dev-notes/cross-review.md`, with a line and a sequence of events for each.

## Parts that were not analyzed

### Krouton Server, the krsp crate: frames, the JSON parser, control messages, bundles, Merkle manifests, pairing and the hand-written hashes

Scope:

- krouton-server/crates/krsp/ (src/ 16 files and tests/ 5 files, about 4,800 lines)
- Vectors/ (the files its tests read)

What to look at:

- frame.rs: every length and offset in header parsing, the 8 MiB cap enforced before allocation,
  unknown types, versions and flags.
- json.rs (a hand-written parser): the depth bound and the 256 KiB cap, number parsing (exponents,
  huge integers and precision for 64-bit sizes, negative zero), string escapes (surrogate pairs,
  lone surrogates, control characters), invalid UTF-8, duplicate keys (which one wins, and would the
  Swift side agree?), trailing bytes, stack use.
- control.rs: required fields, identifier rules (character set, length, the names . and .., case on
  case-insensitive file systems), number ranges, unknown enum values, and what a message from a
  newer client does.
- bundle.rs: the tar reader (header checksum, octal overflow, pax records that override size or
  path, entry types refused, limits on entry count, depth and total size, end-of-archive handling,
  trailing data), the name rules and how NFC is checked without a Unicode library, case-insensitive
  duplicates, sort order.
- manifest.rs: the RFC 6962 tree (domain separation of leaves and nodes, odd leaves, an empty file),
  limits on extent count and size, verification of each extent's index and length.
- pairing.rs, hkdf.rs, sha256.rs, identity.rs: the commit-then-reveal order, code derivation (modulo
  bias), constant-time comparisons; the hand-written SHA-256 and HKDF against the standard test
  vectors, at block boundaries, and for inputs of 4 GiB and more.
- lease.rs (expiry when the clock steps backward, overflow), endpoint.rs (address classification,
  IPv4-mapped IPv6), discovery.rs, telemetry.rs, capabilities.rs, pipeline.rs.
- tests/: what the vectors pin and what no test covers.
You can test dynamically and should: in your scratch copy add tests that feed truncated, mutated and
random inputs (a deterministic generator written in the test, no new crates) to the JSON, frame,
control and bundle parsers in a debug build, where integer overflow panics, and report any panic,
hang or acceptance of malformed input with the exact input bytes.

### Krouton Server, server-core: the burn backends (Linux, macOS, Windows, simulated), tool processes, read-back verification, and the ISO 9660 and UDF mastering code

Scope:

- krouton-server/crates/server-core/src/backend/ (mod.rs, tool.rs, linux.rs, macos.rs, windows.rs,
  probe.rs, verify.rs, simulate.rs, master_tests.rs)
- krouton-server/crates/server-core/src/disc/ (mod.rs, request.rs, tree.rs, layout.rs, iso.rs,
  udf.rs, ecma.rs, image.rs, copy.rs, tests.rs)
- krouton-server/scripts/check_disc_images.py
About 4,700 lines.

What to look at:

- backend/tool.rs: how child processes are started (arguments built from file names that begin with
  a dash or contain an equals sign or commas, how the executable is found and whether PATH or the
  working directory can change which binary a root service runs, the environment and locale for
  output that is parsed), draining of stdout and stderr, time-outs, kill on cancel, reaping,
  exit-status mapping.
- linux.rs, macos.rs, windows.rs: drive discovery and device-path validation, media detection,
  parsing of tool output, speed handling, and on Windows any script text built from paths or labels
  (quoting and injection).
- One drive, two jobs: can a drive ever be used by two jobs at once?
- verify.rs: does the read-back compare the whole image, what happens on a short read or a drive
  that pads, and can verification be skipped without saying so?
- simulate.rs: can a client turn on the simulated backend, or is it only an operator setting?
- disc/request.rs: validation of the volume label and other client-supplied values.
- disc/tree.rs: walking the extracted tree (symlinks, sort order, depth, names legal for ISO 9660,
  Joliet and UDF, very large folders).
- iso.rs, udf.rs, ecma.rs, layout.rs, image.rs, copy.rs: sector arithmetic for BD-50 and BDXL sizes,
  files of 4 GiB and more, directory records at sector boundaries, path tables, timestamps, write
  errors and a full disk part-way (is the job failed and cleaned up?), durability.
- disc/tests.rs and the UDF vectors: what is pinned, and which inputs are not.
You can test dynamically in your scratch copy: master small trees with awkward names, empty folders
and sparse large files, and check the images with scripts/check_disc_images.py or a reader of your
own.

### The unit tests: what is pinned, what is not, and how good the tests are

Scope:

- Tests/ (11 targets, about 140 files and 8,800 lines), read in full
- Sources/ only as far as needed to map what is and is not tested

What to look at:

- Build a map per module: the important source files and behaviors with no test at all. Rank the
  gaps by what a bug there would cost (data loss, a ruined disc, a crash), not by line count.
  NetworkSpool has no test target; say what that leaves uncovered beyond krouton-verify Suites 27
  and 29.
- Test quality: assertions too weak to catch a regression, tests that restate the implementation,
  tests that can pass when the feature is broken, missing negative cases for parsers (cue sheets,
  IFO files, M2TS, CDI images, mapfiles, KRSP frames, .krut projects).
- Flakiness: sleeps and real clocks, shared state such as UserDefaults.standard or fixed temporary
  paths, order dependence, tests that need a tool such as ffmpeg and skip without saying so.
- Which framework each target uses (XCTest or Swift Testing), how fixtures are built, what runs only
  in one CI job.
- Kinds of test that are missing: property or fuzz tests for binary parsers, tests with a scripted
  drive for the burn and Abort paths, performance tests for hot paths, coverage measurement.
- For each gap give the smallest test that would close it: which type, which input, which
  expectation.

## Cross-cutting lenses that were not run

A lens reads the whole repository for one kind of defect. Start each from a search inventory (the
brief names the patterns), then read the risky sites in full; do not judge a site from one search hit.

### Concurrency lens: Swift 6 tasks, actors, continuations and cancellation; Rust threads and locks

Swift: build an inventory by searching for Task, Task.detached, withCheckedContinuation and its
throwing and unsafe variants, withTaskCancellationHandler, AsyncStream, actor, MainActor,
nonisolated, assumeIsolated, DispatchQueue, locks and atomics, Sendable classes, terminationHandler,
NotificationCenter observers, timers, and callbacks from C APIs (IOKit, DiskArbitration,
DiscRecording, AVFoundation, VideoToolbox). Then read each site in full and check: is every
continuation resumed exactly once on every path, including cancellation and early errors? Does
cancellation reach long loops and child processes? Are unstructured tasks kept and canceled when
their owner goes away? Actor reentrancy: state checked before an await and assumed after it. Work
that blocks the main actor (synchronous file reads, folder enumeration, hashing, waiting for a
process, semaphores). A lock held across an await. The real-time audio path (CrossfadeRenderMailbox
and the montage auditioner): allocation or locks on the render thread. AsyncStream buffering without
bound and missing termination handlers. Progress callbacks that hop to the main actor at high
frequency.
Rust: every thread spawn (joined or detached, what happens at shutdown), every Mutex, RwLock and
Condvar (lock order across jobs, store, clients and events; locks held during disk writes,
child-process waits or sends to a slow client; wait loops and lost wake-ups), channels (growth
without bound, send to a closed receiver), socket time-outs, and what a panic does with panic =
abort in release builds while another drive is burning.
For each finding give the interleaving step by step. krouton-verify bans unchecked Sendable and
nonisolated(unsafe): confirm that holds, and look for the ways code works around the ban.

### Data-integrity lens: every write, replace, move and delete; temporary files; verification after a burn

Build an inventory of every place the app or the server writes, replaces, moves, truncates or
deletes a file or persistent state (search for removeItem, replaceItem, moveItem, copyItem,
createFile, write(to:, FileHandle(forWritingTo, truncate, temporaryDirectory, NSTemporaryDirectory,
and in Rust remove_file, remove_dir_all, rename, File::create, OpenOptions, set_len, temp_dir). For
each site decide what happens on: failure part-way, Abort or cancellation, a crash or power loss, a
full disk, a name that already exists (is anything overwritten without asking?), a destination that
is a symlink, an alias, a folder, read-only, on a network volume or an iCloud placeholder, a
case-insensitive name clash, source and destination being the same file, and two queue cards writing
the same path at once.
- Pull request 112 introduced rules for saving images without deleting what was there
  (Sources/OpticalCore/Files/OutputFileReplacement.swift). Audit every writer of user-visible output
  for the same care, and list the ones that still write straight to the final path or delete first.
- Is each write atomic where it matters, and durable where it matters (journals, the session, keys,
  the server's job state)?
- Temporary and staging files: are they removed on every exit path and swept at the next launch, or
  can they pile up (staging folders can hold tens of gigabytes)?
- Free-space checks against what is really needed.
- Verification after a burn: what is compared, when it is skipped, how a failure is shown, and
  whether every copy of a multi-copy run is verified.
- Hashes in set manifests when a source file changes during staging.
- The server: upload staging, job folders and their clean-up, mastering output, name collisions
  between concurrent jobs.
Rank by how likely the loss is in normal use.

### Error-handling lens: swallowed errors, and traps and panics reachable from real input

Swift inventory (search, count, then read the risky sites in full): try? and try!, catch blocks that
are empty or return a default, a default after a failable parse of data that matters, fatalError,
precondition, force unwraps and forced casts, subscripts with computed indexes on data from files,
discs or the network, narrowing integer conversions (Int32(x), UInt16(count), Int(someDouble) where
the double can be NaN or infinite), arithmetic on sizes that can overflow or underflow (unsigned
subtraction), division by zero (a progress fraction when the total is 0, rates, durations), ranges
whose lower bound can exceed the upper, Data slices indexed from 0 (a slice keeps its parent's
indexes), removeFirst with a count above the length, Dictionary(uniqueKeysWithValues:) with possible
duplicates, URL(string:) force-unwrapped.
For each swallowed error decide whether it is harmless or harmful: which ones hide a failed write,
delete or clean-up that the person should know about, and which let the app report success after a
step failed?
Rust inventory: the workspace lints deny unwrap, expect, panic and truncating casts, so look for
what the lints do not catch: indexing and slicing that can panic, arithmetic that panics in debug
and wraps in release, allow attributes that switch a lint off (list each with its reason), let _ =
and .ok() that discard a Result (ignored write, flush, sync or remove errors), and errors reduced to
a generic string so the cause is lost.
Give the inventory counts in scope_summary (for example how many try? there are and how many you
judged risky). Rank findings by whether untrusted input or normal use reaches them, times the
consequence.

### Performance lens: cost at realistic sizes, in the app and on a small server

- Hashing and copying: buffer sizes, double passes over the same data, the hand-written SHA-256 in
  krsp on a Pi against upload sizes (check which SHA-256 the server really uses where), per-extent
  syncs.
- Memory: whole files read into memory (images, audio, bundles), images or manifests built in
  memory, the Merkle manifest for 100 GB, arrays grown by appending in loops, waveform data for long
  audio, label renders and caches at 600 dpi, thumbnail caches.
- Algorithms: quadratic behavior in planners, sorting, duplicate detection, matchers and the
  staged-file list; file attributes fetched per row per render; folder enumeration on the main
  actor; regular expressions or formatters built per call.
- SwiftUI: how often progress updates redraw and how much of the interface observes them, work in
  body, Canvas redraws, lists that are not lazy, image decoding on the main actor.
- The server: one thread per connection, a lock held during disk writes, staging plus mastering
  needing twice the disc size in free space (could mastering stream to the burner?), the cost of the
  verify pass, writes on an SD card.
- Launch: what runs at start (feed fetch, catalog building, cache loading, keychain reads).
- Energy: polling loops and timers.
Open questions 25 to 30 already record several resource passes: read them first and report only what
is new, naming the entry in known_ref when you extend one.
Measure where you can: in a scratch copy, time the Rust SHA-256, the bundle reader and the UDF
writer in a release build and report MB/s with the CPU model of this machine. For Swift, say which
Instruments template or which timing test would settle each finding.

### User-experience lens: flows, accessibility and localization, read from the code

Walk these flows end to end through the views and stores: first launch and empty states; burning a
data disc; an audio CD with crossfades and CD-Text; copying, ripping and rescuing a disc; a
multi-disc set; pairing with a Krouton Server and burning on it; designing and printing a label;
video (DVD shrink, AVCHD); recovery after a crash; settings and reset. In each, look for dead ends,
states that mislead, destructive actions without confirmation (erasing a rewritable disc,
overwriting), success shown without a check, missing progress or cancel, errors that do not say what
to do next, and terms that differ between the interface and the manual.
Accessibility: custom controls and drawn views without labels, values or actions; icon-only buttons
without a label; color as the only signal; fixed font sizes; Reduce Motion and Increase Contrast;
focus in sheets; the order VoiceOver meets things; keyboard access to everything a pointer can do
(dev-notes/keyboard-shortcuts.md has the shortcut rules). Open question 15 records that VoiceOver
checks need a person: give those checks as concrete steps.
Localization: analyze Sources/KroutonApp/Resources/Localizable.xcstrings with a script in your
scratch directory: counts by language and state, keys with counts that need plural forms (for
example a sentence that would read 1 tracks), sentences glued from parts, format specifiers that
differ between languages, stale keys, keys differing only in case, punctuation or trailing spaces;
fixed number, date and unit formats (decimal separators, MB and MiB used inconsistently); layouts
that assume short English text. Open question 13 already records that text from library modules is
English: do not repeat it; add only specific, high-impact cases.
For each finding say what a person would do on a Mac to see it.

## Experiments that run code

Both need the same input folders. This script makes them (about 30 MB on disk; `big/` is sparse):

```python
import os, random, unicodedata
from pathlib import Path

T = Path("trees"); rnd = random.Random(20270101)
def put(p, data=b""):
    p.parent.mkdir(parents=True, exist_ok=True); p.write_bytes(data)

(T/"empty").mkdir(parents=True)
put(T/"one-empty-file"/"a.txt")
for n in (1, 2047, 2048, 2049, 4095, 4096, 4097, 65535, 65536, 65537, 1048576):
    put(T/"boundaries"/f"size-{n}.bin", rnd.randbytes(n))
d = T/"deep"
for i in range(1, 13):                      # ISO 9660 allows 8 levels
    d = d/f"level{i:02d}"; put(d/f"file{i:02d}.txt", f"level {i}\n".encode())
names = ["README.TXT", "readme.md", "Mixed Case Name.txt", "two  spaces.txt", ".hidden", "trailing.dot.",
         "no_extension", "semi;colon.txt", "plus+equals=.txt", "amp&ersand.txt", "quote'single.txt",
         "caf\u00e9.txt", unicodedata.normalize("NFD", "d\u00e9compos\u00e9.txt"), "\u65e5\u672c\u8a9e.txt",
         "emoji-\U0001F600-\U0001F4BF.txt", "\u0440\u0443\u0441\u0441\u043a\u0438\u0439.txt", "a" * 64 + ".txt",
         "b" * 100 + ".txt", "c" * 200 + ".txt", "d" * 251 + ".txt", "\u00e9" * 120 + ".txt", "\u65e5" * 80 + ".txt",
         "ends with space .txt", "-leading-dash.txt"]
for i, n in enumerate(names):
    put(T/"names"/n, f"{i}: {n}\n".encode())
for i in range(1, 13):                      # collide in 8.3
    put(T/"names"/"collide83"/f"longfilename{i}.txt", b"x")
for n in ("Case", "case", "CASE"):          # needs a case-sensitive volume
    put(T/"names"/"casecollide"/n/"inner.txt", n.encode())
for i in range(5000):
    put(T/"many"/"flat"/f"file-{i:05d}.dat", i.to_bytes(4, "big") * (1 + i % 7))
for i in range(300):
    put(T/"many"/"dirs"/f"dir-{i:03d}"/"x.txt", b"x")
(T/"video-dvd"/"AUDIO_TS").mkdir(parents=True)
for n, size in (("VIDEO_TS.IFO", 12288), ("VIDEO_TS.BUP", 12288), ("VIDEO_TS.VOB", 204800), ("VTS_01_0.IFO", 24576),
                ("VTS_01_0.BUP", 24576), ("VTS_01_0.VOB", 409600), ("VTS_01_1.VOB", 3072000)):
    put(T/"video-dvd"/"VIDEO_TS"/n, rnd.randbytes(size))
for n, size in (("index.bdmv", 320), ("MovieObject.bdmv", 180), ("PLAYLIST/00000.mpls", 400),
                ("CLIPINF/00000.clpi", 700), ("STREAM/00000.m2ts", 192 * 32 * 300)):
    put(T/"bdmv"/"BDMV"/n, rnd.randbytes(size))
L = T/"symlinks"; put(L/"real.txt", b"real\n"); put(L/"realdir"/"inside.txt", b"inside\n")
os.symlink("real.txt", L/"link-to-file"); os.symlink("realdir", L/"link-to-dir")
os.symlink("missing-target", L/"dangling"); os.symlink("..", L/"link-to-parent")
os.symlink("/etc/hosts", L/"absolute-outside"); os.link(L/"real.txt", L/"hardlink.txt")
put(T/"special"/"ordinary.txt", b"ordinary\n"); os.mkfifo(T/"special"/"a-fifo")   # read this tree under a time-out
(T/"big").mkdir(); put(T/"big"/"small.txt", b"small\n")
with open(T/"big"/"four-gib-plus-one.bin", "wb") as f:                            # sparse
    f.truncate(4 * 1024**3 + 1); f.seek(4 * 1024**3 - 3); f.write(b"TAILEND")
```

### Read Krouton Server's disc images with tools it did not write

Krouton Server masters images itself (`krouton-server/crates/server-core/src/disc/`): ISO 9660 +
Joliet + UDF 2.01 for data, ISO 9660 + UDF 1.02 for DVD-Video, UDF 2.50 with a metadata partition
for Blu-ray. Its tests compare against its own expectations and two hash vectors.

- Add a small driver (an example or an integration test in `server-core`) that calls
  `server_core::disc::master_folder` (`disc/mod.rs:55`) for a folder, an output path, a label and a
  fixed time.
- Master every tree above. Run `special/` under a time-out and `big/` last.
- Read each image with independent tools and compare with the input: `isoinfo -d`, `isoinfo -l` and
  `isoinfo -J -l` (cdrtools), `xorriso -indev IMG -toc`, `7z l` and `7z t`, then extract and compare
  every file's SHA-256 and the set of names; `udfinfo` (udftools, Linux); on a Mac, `hdiutil attach`
  and a comparison of the mounted volume; `bd_info` (libbluray) for `bdmv/`; `lsdvd` (libdvdread)
  for `video-dvd/`, and the on-disc order of the VIDEO_TS files.
- Look for: a tool that rejects or warns; names missing, duplicated, truncated or changed in one
  view (8.3 collisions, case collisions, long names, characters outside the Basic Multilingual
  Plane, decomposed accents); directories deeper than 8 levels; contents that differ; sizes and
  extents at the 2048-byte and 4 GiB boundaries; symlinks, hard links, a FIFO and an empty folder (a
  clear error is fine; a hang, a panic, a silent omission or a link followed out of the folder is a
  finding); volume labels that are empty, long, lowercase or not ASCII; and whether the same tree
  and time give the same bytes twice.

### Run ImageKit's writers, and compare them with the server's

On a Mac this needs no shims: a unit test or a small executable target is enough.

- Call `UDFImageWriter.build` (`Sources/ImageKit/UDFImageWriter.swift:59`) and
  `HFSImageWriter.build` (`Sources/ImageKit/HFSImageWriter.swift:76`) on the trees above, and
  `DiscImageClassifier.parseCueSheet` on hand-written cue sheets (several FILE lines, INDEX 00 and
  01, a PREGAP, a malformed time, 99 tracks).
- Check the UDF images as in the experiment above. Check the HFS images with `hdiutil attach` on a
  Mac that still mounts classic HFS read-only, or with hfsutils (`hmount`, `hls -lR`, `hcopy`); try
  names longer than 31 bytes, names that are not ASCII, an empty folder, each size in `boundaries/`,
  `many/`, a file over 32 MB (finding IMG-01), and a volume of more than 65,535 allocation blocks.
- Differential check: for `video-dvd/` and `bdmv/` with the same label and time, the Swift writer
  and the Rust writer are meant to give the same bytes (they share `Vectors/udf-bd-v1.sha256` and
  `Vectors/udf-dvd-v1.sha256`, which pin two small all-ASCII folders only; see IMG-06 and ARCH-06).
  Compare the two images byte for byte on every tree; a difference is a finding, with the sector and
  the descriptor it is in.
- The portable libraries (OpticalCore, ImageKit, RescueKit, Persistence) import only Foundation,
  CryptoKit, `os` and, in one file each, SwiftUI and Darwin. A Linux CI job for them would need
  swift-crypto behind a `CryptoKit` shim and a small `os` shim; say whether that is worth having.
