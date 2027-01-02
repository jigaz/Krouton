# Developer notes

Notes for people working on Krouton's code: open questions, investigations, plans and decisions
that don't belong in the user manual. Read the top-level `README.md`, `CONTRIBUTING.md` and
`ARCHITECTURE.md` first. `CLAUDE.md` has the build commands and the checks every change must pass.

Index checked 2026-11-28.

## Current notes

| Note | What it's for | Read it if you | Status |
|---|---|---|---|
| [`open-questions.md`](open-questions.md) | Investigations and decisions waiting for an answer, each with what's known, how to answer it, whether it needs hardware, and who decides. | want something to work on. Start here. | Current; checked against `main` 2026-11-28 |
| [`../PENDING_INTEGRATION.md`](../PENDING_INTEGRATION.md) | Public library types nothing uses yet, each with a plan and a decide-by date. `krouton-verify` Suite 28 reads it. | add or wire up a public type. | Current; checked 2026-11-28 |
| [`readability-pass/`](readability-pass/README.md) | The December readability pass: decisions, phases, and the 14 area audits (member names, order inside files, placement, stale comments). | rename, move or reorder code, or wonder why a name changed. | Phases 0–4 done (PRs #94, #95, #97, #98, #105, #106); phase 5 left |
| [`naming-and-structure.md`](naming-and-structure.md) | The November 2026 naming rules and type/file rename plan that dropped the baking theme and `Krouton` prefixes. | check the naming rules or why a type or file was renamed. | Applied November 2026 (Montage chosen over Splice on 2026-12-04) |
| [`expert-mode.md`](expert-mode.md) | What each workspace hides by default and reveals when Expert Mode is turned on. | add a control, readout, or warning to a workspace. | Current |
| [`pure-swiftui-shell.md`](pure-swiftui-shell.md) | What is still AppKit in `Shell/App/AppKitBridge.swift`, what SwiftUI offers instead, and what to check with each new macOS SDK. | touch the app shell or the AppKit bridge. | Open investigation; checked against the macOS 27 SDK 2026-11-26 |
| [`icloud.md`](icloud.md) | What syncs through iCloud and what stays on each Mac, the developer-account setup, signing, and a test checklist. | work on settings sync, projects in iCloud Drive, or signing. | Current, 2026-11-28 |
| [`live-updates-iphone-watch-mac.md`](live-updates-iphone-watch-mac.md) | The plan for burn progress outside the window: Mac Live Activities, iPhone and Apple Watch. | work on the widget extension or Live Activities. | Plan, parked; updated 2026-11-28 |
| [`removed-formats.md`](removed-formats.md) | Formats taken out of Krouton (CD+G, SACD-R, PS3) and what bringing one back would take. | want to add a disc format. | Current, 2026-11-26 |
| [`demo.md`](demo.md) | Showing Krouton with no burner or discs: a simulated Krouton Server, sample files, pairing and reset. | give a demo or test burns without hardware. | Current, 2026-11-28 |
| [`keyboard-shortcuts.md`](keyboard-shortcuts.md) | Which shortcuts Krouton avoids because macOS or common utilities use them, the rules for a new one, and what the 2026-11-29 audit changed. | add or change a keyboard shortcut. | Current, 2026-11-29 |
| [`local-review.md`](local-review.md) | Running `Scripts/local-review.py` over Ollama on several Macs at once: host settings, per-Mac setup, models for 16 GB, LAN exposure, why not exo. | use the local reviewer, or add a Mac to it. | Current; fleet tested with fake servers 2026-12-01 |
| [`cross-review.md`](cross-review.md) | How Claude and Gemini review each other's code through GitHub issues: the thread, the finding format, verdicts, labels, and what only the owner decides. | ask the other AI to check code, or answer a cross-review. | Current; set up 2026-12-01 |
| [`deep-analysis-2027-01/`](deep-analysis-2027-01/README.md) | The January 2027 deep analysis of the app and Krouton Server by a team of AI agents: findings with ids, evidence, suggested fixes and a status, questions, and the work left for the next reviewer. | fix a defect, choose what to work on next, or review what another AI found. | Open for review from 2027-01-01 |
| [`antigravity-help-2027-01.md`](antigravity-help-2027-01.md) | A request for help, written for Gemini in Antigravity: troublesome code, project hygiene and documentation, with where to look, what's wanted and how to tell it's done. Also what needs a burner and what the owner has to decide. | want a well-described job, or are the other AI lead. | Open, 2027-01-02 |
| [`agents.md`](agents.md) | How a lead session runs AI subagents in their own git worktrees, and how their work comes back as draft PRs. | use AI coding agents on this repository. | Current, 2026-11-28 |

## Archive

Kept for the record. Not maintained, and may contradict the code; it says so at the top. For
history, use `git log` and `CHANGELOG.md`.

| Note | What it was |
|---|---|
| [`original-specification.md`](original-specification.md) | The brief Krouton was first built from. Its "Bakery" names (Toaster, Slice, Krumb) and REST daemon were not adopted. |

## Writing a note

- Put the date and a status line at the top: open, current, plan, or archived.
- Say what is true today, and check the code before describing behavior.
- Add the note to the table above. When a note's work is done, move what's still useful into the
  code, the manual or `CHANGELOG.md`, then move the note to the archive or delete it.
