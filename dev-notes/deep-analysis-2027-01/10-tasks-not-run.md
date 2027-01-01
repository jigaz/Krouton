# Deep analysis, January 2027: work that was planned and not run

Part of [`README.md`](README.md).

Each section is a brief another reviewer can take as it is. Report findings in the format of
`dev-notes/cross-review.md`, with a line and a sequence of events for each.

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
- For finding CONF-01: build an image of a DVD-Video folder that has no main menu (the commands are
  at the end of this file) with `UDFImageWriter`, and run `dvd-layout.py` (also there) on it. The
  server's writer fails that check; the app's writer orders the files the same way
  (`Sources/ImageKit/UDFImageWriter.swift:228`) and was not run.
- Differential check: for `video-dvd/` and `bdmv/` with the same label and time, the Swift writer
  and the Rust writer are meant to give the same bytes (they share `Vectors/udf-bd-v1.sha256` and
  `Vectors/udf-dvd-v1.sha256`, which pin two small all-ASCII folders only; see IMG-06 and ARCH-06).
  Compare the two images byte for byte on every tree; a difference is a finding, with the sector and
  the descriptor it is in.
- The portable libraries (OpticalCore, ImageKit, RescueKit, Persistence) import only Foundation,
  CryptoKit, `os` and, in one file each, SwiftUI and Darwin. A Linux CI job for them would need
  swift-crypto behind a `CryptoKit` shim and a small `os` shim; say whether that is worth having.

## From the experiment that did run: check a DVD-Video image against its own IFO files

Finding CONF-01 (`05-krouton-server.md`) came from these three pieces. They are printed here so that
a reviewer can repeat the check, and run it on an image from the app's own writer
(`UDFImageWriter`), which was not possible without a Mac.

- Make a DVD-Video folder with no main menu (ffmpeg and dvdauthor), and a reference image of it with
  genisoimage, which pads the files to the sectors the IFO files record:

```bash
export VIDEO_FORMAT=NTSC
ffmpeg -loglevel error -f lavfi -i testsrc=duration=3:size=720x480:rate=30000/1001 \
  -f lavfi -i sine=frequency=440:duration=3 -target ntsc-dvd -y v.mpg
dvdauthor -o dvd -t v.mpg && dvdauthor -o dvd -T && mkdir -p dvd/AUDIO_TS
genisoimage -quiet -dvd-video -V REAL_DVD -o reference.iso dvd
```

- Master the same folder with Krouton Server's writer. This driver goes in
  `krouton-server/crates/server-core/examples/master.rs` (do not commit it) and runs with `cargo run
  --release -p server-core --example master -- dvd krouton.iso REAL_DVD 1795000000`:

```rust
//! Driver for the conformance experiment: master <tree> <output> <label> <unix-time>
use server_core::disc::{MasterRequest, master_folder};
use std::path::Path;
use std::sync::atomic::AtomicBool;

fn main() {
    let a: Vec<String> = std::env::args().collect();
    if a.len() != 5 {
        eprintln!("usage: master <tree> <output> <label> <unix-time>");
        std::process::exit(2);
    }
    let cancel = AtomicBool::new(false);
    let request = MasterRequest {
        tree: Path::new(&a[1]),
        output: Path::new(&a[2]),
        label: &a[3],
        largest_file: 0,
        cancel: &cancel,
    };
    let now: u64 = a[4].parse().expect("time");
    match master_folder(&request, now, &mut |_| {}) {
        Ok(systems) => {
            let names: Vec<_> = systems.iter().map(|s| s.to_string()).collect();
            println!("OK {}", names.join(" + "));
        }
        Err(e) => {
            println!("ERR {e}");
            std::process::exit(1);
        }
    }
}
```

- Run `python3 dvd-layout.py krouton.iso` and `python3 dvd-layout.py reference.iso`. The script
  reads the ISO 9660 directory of `VIDEO_TS` and compares where the files are with the sector
  numbers inside the IFO files. At `758e19f` the server's image gives three problems (the title set
  is at sector +6 where `VIDEO_TS.IFO` says +32, and `VIDEO_TS.BUP` shares an ECC block with its
  IFO) and the reference gives none:

```python
#!/usr/bin/env python3
"""dvd-layout.py IMAGE: read the ISO 9660 directory of VIDEO_TS from a Krouton Server image and check
   (1) ascending order IFO < VOBs < BUP, (2) IFO and BUP in different 16-sector ECC blocks,
   (3) the sector offsets the IFOs themselves record (last sector of the set, of the IFO, start of the VOBs)
       against where the files really are."""
import struct, sys
f = open(sys.argv[1], 'rb')
def sec(n, count=1): f.seek(n * 2048); return f.read(2048 * count)
pvd = sec(16); root_lba, root_len = struct.unpack_from('<I', pvd, 158)[0], struct.unpack_from('<I', pvd, 166)[0]
def listing(lba, length):
    d, out, at = sec(lba, (length + 2047) // 2048), {}, 0
    while at < length:
        n = d[at]
        if n == 0: at = (at // 2048 + 1) * 2048; continue
        name = d[at + 33: at + 33 + d[at + 32]].decode('latin-1').split(';')[0]
        out[name] = (struct.unpack_from('<I', d, at + 2)[0], struct.unpack_from('<I', d, at + 10)[0], d[at + 25] & 2)
        at += n
    return out
root = listing(root_lba, root_len); v = listing(root['VIDEO_TS'][0], root['VIDEO_TS'][1])
files = {k: (a, (b + 2047) // 2048) for k, (a, b, isdir) in v.items() if not isdir and len(k) > 1}
for k in sorted(files, key=lambda k: files[k][0]): print(f"  {k:14s} lba {files[k][0]:7d} sectors {files[k][1]:6d}  ECC block {files[k][0] // 16}")
bad = 0
sets = sorted({k[:-6] if k.startswith('VTS') else 'VIDEO_TS' for k in files if k.endswith('.IFO')})
for s in sets:
    ifo = 'VIDEO_TS.IFO' if s == 'VIDEO_TS' else s + '_0.IFO'; bup = ifo[:-3] + 'BUP'
    vobs = sorted(k for k in files if k.endswith('.VOB') and (k == 'VIDEO_TS.VOB' if s == 'VIDEO_TS' else k.startswith(s)))
    i, b = files[ifo], files[bup]
    ifo_last, bup_first = (i[0] + i[1] - 1) // 16, b[0] // 16
    if ifo_last == bup_first: bad += 1; print(f"FAIL {ifo} (last sector {i[0]+i[1]-1}) and {bup} (first sector {b[0]}) share ECC block {bup_first}")
    h = sec(i[0])
    set_last, ifo_last_rel = struct.unpack_from('>I', h, 0x0C)[0], struct.unpack_from('>I', h, 0x1C)[0]
    menu_vob, title_vob = struct.unpack_from('>I', h, 0xC0)[0], struct.unpack_from('>I', h, 0xC4)[0]
    real_last = b[0] + b[1] - 1 - i[0]
    print(f"  {ifo}: IFO says last sector of set = {set_last}, real = {real_last}; IFO says its own last sector = {ifo_last_rel}, real = {i[1]-1}")
    if set_last != real_last: bad += 1; print("FAIL last sector of the set differs from the IFO")
    menus = [k for k in vobs if k.endswith('_0.VOB') or k == 'VIDEO_TS.VOB']; titles = [k for k in vobs if k not in menus]
    if menus and menu_vob != files[menus[0]][0] - i[0]: bad += 1; print(f"FAIL menu VOB start {files[menus[0]][0]-i[0]} != IFO {menu_vob}")
    if titles and s != 'VIDEO_TS' and title_vob != files[titles[0]][0] - i[0]: bad += 1; print(f"FAIL title VOB start {files[titles[0]][0]-i[0]} != IFO {title_vob}")
    order = [files[ifo][0]] + [files[k][0] for k in vobs] + [files[bup][0]]
    if order != sorted(order): bad += 1; print("FAIL order", order)
# VMG title table: the sector of each title set's IFO, counted from VIDEO_TS.IFO (players jump there directly)
vmg = files['VIDEO_TS.IFO']; h = sec(vmg[0]); tt = struct.unpack_from('>I', h, 0xC4)[0]
t = sec(vmg[0] + tt); count = struct.unpack_from('>H', t, 0)[0]
for n in range(count):
    e = t[8 + 12 * n: 20 + 12 * n]; vts, start = e[6], struct.unpack_from('>I', e, 8)[0]
    real = files['VTS_%02d_0.IFO' % vts][0] - vmg[0]
    print(f"  title {n+1}: VIDEO_TS.IFO says title set {vts} starts at sector +{start} (LBA {vmg[0]+start}); VTS_{vts:02d}_0.IFO is at +{real} (LBA {vmg[0]+real})")
    if start != real: bad += 1; print(f"FAIL the title set is not where VIDEO_TS.IFO points")
print("RESULT:", "OK" if bad == 0 else f"{bad} problem(s)"); sys.exit(1 if bad else 0)
```
