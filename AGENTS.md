# AGENTS.md — Krouton

Start here before making any edits. This repository is developed by the project owner alongside peer AI agents (Claude and Gemini in Antigravity).

## Before your first edit

- **Worktree and branch prefix:** Work in a dedicated git worktree branched from `origin/main`. Gemini / Antigravity uses `gemini/<name>` (`AGENT_PREFIX=gemini Scripts/agent-worktree.sh add <name>`); Claude uses `agent/<name>` or `claude/<name>`. Never push to another lead's prefix, and claim files early with a draft pull request or issue comment.
- **Drafts, review slots, and auto-merge:** Open one draft pull request per item against `main`. At most **two** pull requests may be ready for review at once across both leads; keep all other pull requests as drafts. A lead may enable auto-merge for its own pull request once it is ready for review, has no open review comments, and does not need the owner. Never push directly to `main` or bypass a check.
- **Wait for the owner on:** `.github/`, `AGENTS.md`, `CLAUDE.md` and the agent rules (`dev-notes/agents.md`, `dev-notes/cross-review.md`), security, signing and releases, and any product choice.
- **CI pacing and `main` health:** Batch commits into one push. Re-run dropped runner jobs once at most. If `main` fails for a real reason, stop merging until `main` is fixed.
- **Checks before pushing:**
  - On macOS: `swift build && swift test && swift run krouton-verify`
  - Everywhere: `python3 Scripts/build-manual.py --check`, `python3 Scripts/extract-strings.py --check`, and `python3 Scripts/check-spelling.py --check`
  - For changes in `krouton-server/` or `Vectors/`: `cd krouton-server && cargo test --workspace && cargo clippy --workspace --all-targets && cargo fmt --all --check`
  - For changes to burning or erasing: add a real-drive test entry to [`dev-notes/open-questions.md`](dev-notes/open-questions.md).
- **Security issues:** This repository is public. Never report a security problem in an issue, pull request, or commit message; follow [`SECURITY.md`](SECURITY.md).

## Full documentation

- [`CLAUDE.md`](CLAUDE.md) — module architecture, `krouton-verify` gates, and coding invariants.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) — contributor workflow, vector regeneration, and full verification guide.
- [`dev-notes/agents.md`](dev-notes/agents.md) — worktree rules, auto-merge policy, and multi-agent coordination.
- [`dev-notes/cross-review.md`](dev-notes/cross-review.md) — cross-review protocol between Claude and Gemini.
