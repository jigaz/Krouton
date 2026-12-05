# Readability audit rubric (Krouton)

Goal: make the code base easy for a human to read top to bottom. You are AUDITING, not editing:
do not change, commit or push anything in the repository. Write your findings to the report file
named in your prompt, and nothing else.

Repository: /home/claude/krouton (branch main, up to date). Read CLAUDE.md and
dev-notes/naming-and-structure.md first: its rules 1–8 are the naming standard. The type and file
renames in it are already applied; this audit is the next pass. Do NOT re-propose anything in its
"Kept on purpose" list. PR #92 is open and touches `Sources/VideoKit/CarAudioDiscPreparer.swift`,
`StateStore+BurnInput.swift` and `StateStore+PhysicalBurn.swift`: audit them but mark findings there
"after #92".

## What to look for (in this priority order)

1. **Member names** (rule 7, not yet done anywhere): functions, properties, parameters, enum
   cases whose name hides what they do or breaks the Swift API Design Guidelines (Rust: the Rust
   API guidelines). Examples: `get…`, `compute…`, `do…`, `handle…` that hides the action,
   `formatFramesToMMSSFF` (→ `timecode(frames:)`), unclear abbreviations, Bools not read as
   assertions (`isX`, `hasX`, `canX`, `shouldX`), the same concept spelled two ways in one module
   (e.g. `discLabel` / `volumeTitle` / `volumeName`), names that still carry the old food/theme
   words, misleading names (the name says one thing, the body does another).
   Count call sites for each proposed rename (`grep -rnw`), and list them across modules.
2. **Order inside a file**, to this house standard:
   - Swift: imports; a one-paragraph file comment saying what the file is for (if missing and the
     file is > 60 lines); then the main type: nested types → static constants → stored properties
     (public first) → init → the public/internal API in the order a reader meets it (entry point
     first, then the steps in the order they run, lifecycle order for views/controllers) →
     private helpers placed after the code that calls them. Protocol conformances in their own
     `extension Type: Protocol` with `// MARK: - Protocol`. In SwiftUI views: properties →
     `body` → sub-views in the order `body` uses them → actions.
   - MARK headers name the subject (`// MARK: - Track Rows`), not the kind (`// MARK: - Helpers`
     is fine only for true leftovers), and match the order above.
   - Rust: `use` → module doc → public types → `impl` blocks with `pub fn` first in call order →
     private fns after their callers → `#[cfg(test)] mod tests` last.
   Flag files where the order makes the reader jump around; say the order you propose (list of
   section/function names), not every line.
3. **Which file and folder a thing lives in**: types or functions in the wrong file for their
   subject; extensions `Type+Role.swift` whose Role doesn't describe the content; a folder that
   mixes unrelated subjects or is too big to scan (> ~20 files: propose subfolders by subject,
   with the file list for each). Don't propose moving things between SPM modules unless it is
   clearly wrong (and say what depends on it).
4. **Doc comments** that are stale or describe something other than what the code does (only
   flag clear cases).

Skip: style nits (spacing, line length), anything a formatter does, the size limits (CI checks
them), interface text and localization, test-only renames unless the test name misleads.
Don't propose churn for its own sake: every finding must say how it helps a reader.

## Report format (Markdown, in your report file)

```
# <Area>
## Summary
3–6 lines: how readable the area is now, the biggest problems.
## Top 10 (most help to a reader first)
1. ...
## Member renames
| File | Current | Proposed | Why | Call sites (count; other modules) | Saved/Codable? |
## File order
| File | Problem | Proposed section order |
## File and folder placement
| What | From | To | Why |
## Stale doc comments
| File:line | Says | Actually |
## Estimate
How many files a full pass would touch, and anything that conflicts with other areas.
```

Be concrete (file:line), keep it under ~400 lines, and finish with the report written. Your final
message to me: the report path and the Summary section only.
