# AGENTS.md — Krouton

Start here before making any edits. This repository is developed by the project owner alongside peer AI agents (Claude and Gemini in Antigravity).

## Before your first edit

- **Worktree and branch prefix:** Work in a dedicated git worktree branched from `origin/main`. Gemini / Antigravity uses `gemini/<name>` (`AGENT_PREFIX=gemini Scripts/agent-worktree.sh add <name>`); Claude uses `agent/<name>`. Never push to another lead's prefix, and claim files early with a draft pull request or issue comment.
- **Draft pull requests only; never merge:** Open one draft pull request per item against `main`. Only the owner merges pull requests or pushes to `main`.
- **Checks before pushing:**
  - On macOS: `swift build && swift test && swift run krouton-verify`
  - Everywhere: `python3 Scripts/build-manual.py --check`, `python3 Scripts/extract-strings.py --check`, and `python3 Scripts/check-spelling.py --check`
  - For changes in `krouton-server/` or `Vectors/`: `cd krouton-server && cargo test --workspace && cargo clippy --workspace --all-targets && cargo fmt --all --check`
- **Security issues:** This repository is public. Never report a security problem in an issue, pull request, or commit message; follow [`SECURITY.md`](SECURITY.md).

## Full documentation

- [`CLAUDE.md`](CLAUDE.md) — module architecture, `krouton-verify` gates, and coding invariants.
- [`CONTRIBUTING.md`](CONTRIBUTING.md) — contributor workflow, vector regeneration, and full verification guide.
- [`dev-notes/agents.md`](dev-notes/agents.md) — worktree rules and multi-agent coordination.
- [`dev-notes/cross-review.md`](dev-notes/cross-review.md) — cross-review protocol between Claude and Gemini.
