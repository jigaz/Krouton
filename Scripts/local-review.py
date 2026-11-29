#!/usr/bin/env python3
"""A second-opinion code review from a model running on your own Mac (Ollama).

    python3 Scripts/local-review.py                  # this branch against origin/main
    python3 Scripts/local-review.py --base origin/main --head HEAD
    git diff main... | python3 Scripts/local-review.py --stdin

It sends the diff one file (or a few small files) at a time to Ollama's /api/chat, with a
larger context window than Ollama's 4,096-token default, and prints each file's comments as
Markdown. Nothing leaves the machine Ollama runs on.

Settings, from the environment:
    OLLAMA_HOST           where Ollama listens (default http://localhost:11434), e.g.
                          http://layia.local:11434 for the rack Mac
    KROUTON_REVIEW_MODEL  the model (default gpt-oss:20b, which fits a 16 GB Mac)
    KROUTON_REVIEW_CTX    the context window in tokens (default 32768)
    KROUTON_REVIEW_THINK  how long gpt-oss reasons first: low, medium or high (default
                          medium; about 20 tokens a second on an M4 mini, so a small file
                          takes a few minutes at medium)

The comments are a second opinion to check, not changes to make: a small local model
misreads Swift concurrency and Krouton's own rules often enough that each comment needs a
look at the code before anything changes.
"""

import argparse
import json
import os
import subprocess
import sys
import urllib.error
import urllib.request

HOST = os.environ.get("OLLAMA_HOST", "http://localhost:11434").rstrip("/")
if not HOST.startswith("http"):
    HOST = "http://" + HOST
MODEL = os.environ.get("KROUTON_REVIEW_MODEL", "gpt-oss:20b")
CONTEXT = int(os.environ.get("KROUTON_REVIEW_CTX", "32768"))
THINK = os.environ.get("KROUTON_REVIEW_THINK", "medium")
# A chunk's diff stays well inside the context, leaving room for the rules and the answer.
CHUNK_CHARS = CONTEXT * 2

RULES = """You review one part of a pull request to Krouton, a native macOS optical-disc app
(Swift 6.4, SwiftUI, macOS 14+) with a Rust server. Report only real problems in the changed
lines: bugs, data races and actor-isolation mistakes, crashes, resource leaks, wrong error
handling, security issues, and breaks of these project rules:
- Files under Sources/KroutonApp/Features and Shell are pure SwiftUI: no AppKit, NSColor,
  NSView, NSImage, NSWorkspace, NSPasteboard (Shell/App/AppKitBridge.swift is the exception).
- No shells or subprocess networking (/bin/sh, popen, system, curl, ssh); Process only with an
  explicit executable and argument array, only in imaging/transcoding code.
- Interface text is a SwiftUI literal or KroutonL10n.tr("..."); data is Text(verbatim:).
- Cross-actor values are Sendable; UI state is @Observable.
- Size limits: view files 400 lines, other files 500, functions 200.
Do not comment on style, naming or formatting, and do not restate what the code does.
For each problem give: the file and line, what goes wrong and when, and a fix in one or two
sentences. If you find nothing, answer exactly: No problems found."""


def run_git(*args):
    return subprocess.run(["git", *args], check=True, capture_output=True, text=True).stdout


def split_by_file(diff):
    """The diff as [(path, text)], one entry per file."""
    files, current, path = [], [], None
    for line in diff.splitlines(keepends=True):
        if line.startswith("diff --git "):
            if current:
                files.append((path, "".join(current)))
            current, path = [line], line.split(" b/", 1)[-1].strip()
        elif current:
            current.append(line)
    if current:
        files.append((path, "".join(current)))
    return files


def chunks(files):
    """Groups small files together and cuts a large one into pieces under CHUNK_CHARS."""
    batch, size = [], 0
    for path, text in files:
        if path.endswith((".xcstrings", ".lock", ".png", ".tar", ".sha256")) or path.startswith("docs/"):
            continue  # generated or binary: nothing a reviewer can act on
        pieces = [text[i:i + CHUNK_CHARS] for i in range(0, len(text), CHUNK_CHARS)] or [text]
        for piece in pieces:
            if batch and size + len(piece) > CHUNK_CHARS:
                yield batch
                batch, size = [], 0
            batch.append((path, piece))
            size += len(piece)
    if batch:
        yield batch


def ask(diff_text):
    body = json.dumps({
        "model": MODEL,
        "stream": False,
        "think": THINK,
        "options": {"num_ctx": CONTEXT, "temperature": 0.2},
        "messages": [
            {"role": "system", "content": RULES},
            {"role": "user", "content": "Review this diff:\n\n" + diff_text},
        ],
    }).encode()
    request = urllib.request.Request(HOST + "/api/chat", data=body, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=900) as response:
        return json.load(response)["message"]["content"].strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--base", default="origin/main", help="what the branch is compared with")
    parser.add_argument("--head", default="HEAD", help="the branch to review")
    parser.add_argument("--stdin", action="store_true", help="read a unified diff from standard input")
    args = parser.parse_args()

    diff = sys.stdin.read() if args.stdin else run_git("diff", f"{args.base}...{args.head}")
    files = split_by_file(diff)
    if not files:
        print("No changes to review.")
        return
    print(f"# Local review ({MODEL} on {HOST})\n")
    for batch in chunks(files):
        names = ", ".join(sorted({path for path, _ in batch}))
        print(f"## {names}\n", flush=True)
        try:
            print(ask("".join(text for _, text in batch)) + "\n", flush=True)
        except (urllib.error.URLError, TimeoutError) as error:
            sys.exit(f"Ollama at {HOST} didn't answer ({error}). Is it running, with {MODEL} pulled?")


if __name__ == "__main__":
    main()
