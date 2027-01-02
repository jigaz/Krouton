# Readability pass (December 2026)

The second naming pass, after `dev-notes/naming-and-structure.md` (types and files, done in
November). This one covers what that plan left: member names (its rule 7), the order of code inside
files, which file and folder code lives in, duplicated concepts and stale comments. The goal is a
code base a person can read top to bottom.

`01`–`14` are the read-only audits of every area, written against `00-rubric.md` on 2026-12-04 at
`a557222`. Each lists its findings with file:line and call-site counts. They are the work list;
line numbers drift as the phases land.

## Decisions (owner, 2026-12-04)

- **Montage, not Splice.** The crossfade editor is "Track Montage Editor" to users, so the code says
  Montage too (`Splice…` types and files become `Montage…`). The window id `"track-montage"` stays.
- **`volumeLabel`** is the one word for a disc's name (it replaces `volumeTitle` and `volumeName`
  where they mean the same thing; `BurnSessionReport.volumeName`, which also carries file names, gets
  a name for what it holds).
- **Saved names:** Swift names may change, but anything stored (Codable properties, raw values,
  UserDefaults keys, window ids, wire keys) keeps its spelling through `CodingKeys` or an explicit raw
  value. Nothing saved breaks.
- **US English everywhere** (naming rule 6): identifiers, comments, docs, the manual and interface
  text. Names that sit next to Apple's API keep its spelling (`isCancelled`). New text is written in
  US English from now on; existing text is converted in phase 3 (code, comments, interface text)
  and by a docs sweep (dev-notes, manual, README and the other top-level docs, the web site).
- **Bugs the audit found are fixed first, in their own PR**, so behavior changes stay apart from moves.

## Phases

Each phase is one or more PRs. A later phase starts from `main` after the earlier one merged, so
renames don't fight file moves. The plan and area audits landed in PR #94; phases 0 through 4 are
done, and only phase 5 remains.

0. **Fixes (done: PR #97).** The real bugs: a canceled rescue's partial result (`DiscRescuer.run`),
   suites 28, 29, 37 and 38 missing from `swift test`, the two ways of picking a format behaving
   differently, the always-same icon in the telemetry popovers, the raw UserDefaults key in
   `BurnSetSheetView`, dead code (dead `@State`s, `ToolEvent`, the unused second boot
   classification). Rust's `COM0` disagreement went with phase 4.
1. **Moves only (done: PRs #95 and #105)** (`git mv` plus the path strings in krouton-verify,
   scripts and docs; no content changes): app folders by subject (`Shell/StateAndModels` into
   subfolders, `Shell/Services` split, `ModalsAndSettings` and `NavigationAndRack` into
   `Settings/`, `DestinationQueue/`, `Help/`, `PhaseScope/`, `Workspace/`; `Features/Rip` →
   `Features/Copy`), file names that match their type (`AudioMasteringWorkspaces.swift` →
   `RedBookAudioWorkspaceView.swift` and the like), and subject folders in DriveKit, AudioKit and
   KroutonVerify.
2. **Shared vocabulary (done: PR #105)**, one concept per commit, across modules: Montage;
   `volumeLabel`; sector counts that say "LBA"; the leftover "Bank" (`beginBankWork`,
   `isExecutingQueue` → what they mean); format/workflow/recipe; node/server in NetworkSpool; CD
   frames vs sample frames, the pregap spelling and the crossfade handle names.
3. **Per module (done: PRs #105 and #106):** member renames, the house order inside files, files
   that hold several types split one per type, extension files whose role is wrong, stale comments
   and design notes, duplicated helpers made one, and US English checks.
4. **Krouton Server (Rust) (done: PRs #98 and #105):** `jobs.rs` into `jobs/` submodules, the
   connection pump out of `lib.rs`, shared helpers (`unix_now`, file writes) in one place, a
   file-system enum, names that mean two things, the `COM0` check, stale protocol docs. Wire names
   and `job.json` keys stay.
5. **Guides for readers (not yet done):** a short README for each module (what it is for, its main
   types, where to start reading, how it connects to the others) and `ARCHITECTURE.md` brought up to
   date. None of the module READMEs exist yet.

## Rules for the agents doing it

- Work in a worktree (`Scripts/agent-worktree.sh`), one draft PR per piece, claiming its files.
- Behavior must not change outside phase 0. Every PR passes CI (`swift test`, `krouton-verify`,
  `extract-strings.py --check`, `build-manual.py --check`; cargo for the server).
- Update path and name strings that krouton-verify, `Scripts/`, `CLAUDE.md`, `PENDING_INTEGRATION.md`
  and `dev-notes` use, in the same PR.
- Keep each PR reviewable: a move PR moves; a rename PR renames.
