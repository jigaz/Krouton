#!/usr/bin/env python3
"""A second-opinion code review from a model running on your own Mac (Ollama).

    python3 Scripts/local-review.py                  # this branch against origin/main
    python3 Scripts/local-review.py --base origin/main --head HEAD
    python3 Scripts/local-review.py --self-test      # score the model on planted bugs first

Each changed file goes to Ollama's /api/chat on its own: the whole file after the change, with
line numbers, and the file's diff, under the rules in Scripts/local-review-rules.md. A file that
uses tasks, actors or locks is asked a second time about those alone
(Scripts/local-review-focus.md). The comments print as Markdown. Nothing leaves the machine
Ollama runs on.

--self-test sends Scripts/local-review-cases.json: real Krouton files with bugs planted in them
and changes that are fine. It prints what the model caught, missed and invented, so a new model
or setting can be checked before its comments are trusted.

Settings, from the environment:
    OLLAMA_HOST           where Ollama listens (default http://localhost:11434), e.g.
                          http://layia.local:11434 for the rack Mac
    KROUTON_REVIEW_MODEL  the model (default gpt-oss:20b, which fits a 16 GB Mac)
    KROUTON_REVIEW_CTX    the context window in tokens (default 32768; Ollama's own is 4096)
    KROUTON_REVIEW_THINK  how long gpt-oss reasons first: low, medium or high (default low,
                          which scored better than medium on the self-test and is about four
                          times faster; about 20 tokens a second on an M4 mini)

The comments are a second opinion to check, not changes to make: a small local model misreads
Swift concurrency and Krouton's own rules often enough that each comment needs a look at the
code before anything changes.
"""

# MARK: - Settings

import argparse
import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
HOST = os.environ.get("OLLAMA_HOST", "http://localhost:11434").rstrip("/")
if not HOST.startswith("http"):
    HOST = "http://" + HOST
MODEL = os.environ.get("KROUTON_REVIEW_MODEL", "gpt-oss:20b")
CONTEXT = int(os.environ.get("KROUTON_REVIEW_CTX", "32768"))
THINK = os.environ.get("KROUTON_REVIEW_THINK", "low")
# The most tokens one answer may take, thinking included (about 6 minutes on an M4 mini). A
# model that has not answered by then is going round in circles.
MAX_ANSWER_TOKENS = int(os.environ.get("KROUTON_REVIEW_MAX_TOKENS", "8192"))
# A file and its diff stay well inside the context, leaving room for the rules and the answer.
MAX_PROMPT_CHARS = CONTEXT * 2
SKIPPED_SUFFIXES = (".md", ".json", ".xcstrings", ".lock", ".png", ".jpg", ".tar", ".sha256", ".pdf", ".txt")


def rules():
    return (HERE / "local-review-rules.md").read_text()


def focus():
    return (HERE / "local-review-focus.md").read_text()


# Code that runs work on another thread or holds locks gets a second, narrower question: a
# small model misses isolation and lock-order bugs in a general review but finds them when
# asked about nothing else.
CONCURRENT = re.compile(r"Task\.detached|@MainActor|nonisolated|\bactor\b|Mutex|\.lock\(\)|\.await|\bawait\b|DispatchQueue")


# MARK: - Prompt

HUNK = re.compile(r"^@@ -\d+(?:,\d+)? \+(\d+)(?:,\d+)? @@")


def changed_lines(diff):
    """The new-file line numbers a diff adds, and those just after each line it removes."""
    added, near, new_line = set(), set(), None
    for row in diff.splitlines():
        header = HUNK.match(row)
        if header:
            new_line = int(header.group(1))
        elif new_line is None or row.startswith(("+++", "---", "\\")):
            continue
        elif row.startswith("+"):
            added.add(new_line)
            new_line += 1
        elif row.startswith("-"):
            near.add(new_line)
        else:
            new_line += 1
    return added | near


def marked_file(after, diff):
    """The file after the change, numbered, with each line the change adds marked + and each
    line it removes shown, unnumbered, as -, where it was. One copy of every line: given the
    file and the diff apart, a small model reads an added function as defined twice."""
    lines = after.splitlines()
    added, removed_before = set(), {}
    new_line = None
    for row in diff.splitlines():
        header = HUNK.match(row)
        if header:
            new_line = int(header.group(1))
        elif new_line is None or row.startswith(("+++", "---", "\\")):
            continue
        elif row.startswith("+"):
            added.add(new_line)
            new_line += 1
        elif row.startswith("-"):
            removed_before.setdefault(new_line, []).append(row[1:])
        else:
            new_line += 1
    out = []
    for number in range(1, len(lines) + 2):
        out.extend(f"     -  {text}\n" for text in removed_before.get(number, []))
        if number <= len(lines):
            out.append(f"{number:4d} {'+' if number in added else ' '}  {lines[number - 1]}\n")
    return "".join(out)


def user_message(path, after, diff):
    """The request for one file: the whole file after the change with the change marked in it.
    A file too large for the context, or one the change deletes, goes as its diff alone."""
    if after is not None and len(after) + len(diff) < MAX_PROMPT_CHARS:
        return (f"File: {path}\n\nThe whole file after the change. Lines marked + are new or changed;"
                " lines marked - were removed and are no longer in the file:\n```\n"
                + marked_file(after, diff) + "```\n")
    return f"File: {path}\n\nThe change (only part of the file):\n```diff\n{diff}```\n"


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


def reviewable(path, diff):
    if path.endswith(SKIPPED_SUFFIXES) or path.startswith(("docs/", "Vectors/")):
        return False  # prose, generated or binary: nothing a code reviewer can act on
    return "\n+++ /dev/null" not in diff  # a deleted file has nothing left to review


# MARK: - Ollama

def review(path, after, diff):
    """The general review of one file, then the concurrency pass when the file needs one."""
    message = user_message(path, after, diff)
    answers = [ask(message)]
    if CONCURRENT.search(after or diff):
        answers.append(ask(message + "\n" + focus()))
    if after is None:
        return merged(*answers)  # diff only: its line numbers can't be checked against the file
    return merged(*(near_the_change(answer, diff) for answer in answers))


def merged(*answers):
    """One answer from several: their problems, without a second report for the same line."""
    seen, lines = set(), []
    for answer in answers:
        for number, text in problems(answer):
            if number not in seen:
                seen.add(number)
                lines.append(text)
        if not problems(answer) and answer.startswith("(No answer"):
            lines.append(answer)
    return "\n".join(lines) if lines else "No problems found."


def ask(message):
    body = json.dumps({
        "model": MODEL,
        "stream": False,
        "think": THINK,
        "options": {"num_ctx": CONTEXT, "num_predict": MAX_ANSWER_TOKENS, "temperature": 0.2},
        "messages": [{"role": "system", "content": rules()}, {"role": "user", "content": message}],
    }).encode()
    request = urllib.request.Request(HOST + "/api/chat", data=body, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=1800) as response:
        reply = json.load(response)
    if reply.get("prompt_eval_count", 0) >= CONTEXT:
        print(f"warning: the prompt filled the {CONTEXT}-token context and was cut", file=sys.stderr)
    answer = reply["message"]["content"].strip()
    if not answer and reply.get("done_reason") == "length":
        return "(No answer: the model was still thinking after the token limit, KROUTON_REVIEW_MAX_TOKENS.)"
    return without_compile_claims(answer)


PROBLEM_LINE = re.compile(r"(?im)^\s*[-*]?\s*\**line\s+(\d+)(?:\s*[-\u2010-\u2013]\s*(\d+))?")
NEAR_A_CHANGE = 3
COMPILE_CLAIM = re.compile(r"(?i)compil\w*\W{1,3}(time\W)?(\w+\W){0,3}(error|conflict)|duplicate (definition|declaration|symbol)|redeclar|does(n't| not) compile|won't compile|fails? to compile")


def problems(answer):
    """The answer's problem lines as [(line number, text)]."""
    return [(first, text) for first, _, text in problem_spans(answer)]


def problem_spans(answer):
    """The answer's problems as [(first line, last line, text)]; "line 115-119" spans five."""
    marks = list(PROBLEM_LINE.finditer(answer))
    spans = []
    for i, m in enumerate(marks):
        first = int(m.group(1))
        last = max(first, int(m.group(2))) if m.group(2) else first
        spans.append((first, last, answer[m.start():marks[i + 1].start() if i + 1 < len(marks) else len(answer)].strip()))
    return spans


def near_the_change(answer, diff):
    """Drops problems more than a few lines from any line the change adds or removes: the model
    is asked about the change, and its comments on untouched code are almost all mistaken."""
    changed = changed_lines(diff)
    spans = problem_spans(answer)
    if not spans or not changed:
        return answer
    kept = [text for first, last, text in spans
            if any(first - NEAR_A_CHANGE <= n <= last + NEAR_A_CHANGE for n in changed)]
    if len(kept) == len(spans):
        return answer
    return "\n".join(kept) if kept else "No problems found."


# Claims a small model can't back up from one file: guesses about code it was not shown, syntax
# that CI already compiled, and callers of a removed declaration (CI fails if any remain).
UNSUPPORTED = re.compile(r"(?i)\b(likely|probably|presumably|might be|may be (a|an)\b)|\bif (it|that|this|the \w+) (method|function|property|type|call)?\s*(is|accesses|touches|expects)\b"
                         r"|\binvalid (syntax|initiali[sz]er)|syntax (is )?invalid|\bis invalid\b"
                         r"|\bwas removed\b.*\b(code|callers?) that\b")
NOT_A_PROBLEM = re.compile(r"(?i)\bno (issue|problem|change needed)\b|\bis (fine|correct|acceptable)\b[^.]*\.?\s*$")


def without_compile_claims(answer):
    """Drops problems that are only a claimed compile error (CI compiles every change, and a
    small model's compile claims, a missing await or a "duplicate", are mostly wrong), guesses
    about code it was not shown, and lines that say there is no problem after all."""
    found = problems(answer)
    kept = [text for _, text in found
            if not COMPILE_CLAIM.search(text) and not NOT_A_PROBLEM.search(text) and not UNSUPPORTED.search(text)]
    if not found or len(kept) == len(found):
        return answer
    return "\n".join(kept) if kept else "No problems found."


def reported_lines(answer):
    """The line numbers an answer points at; empty for 'No problems found.'"""
    return [n for n, _ in problems(answer)]


# MARK: - Self-test

def self_test():
    cases = json.loads((HERE / "local-review-cases.json").read_text())
    caught = missed = clean_ok = invented = 0
    for case in cases:
        started = time.time()
        answer = review(case["path"], case["after"], case["diff"])
        lines = reported_lines(answer)
        expected = case["expect_line"]
        if expected is None:
            verdict = "clean, ok" if not lines else "clean, but reported"
            clean_ok += not lines
            invented += bool(lines)
        else:
            words = case.get("expect_words", [])
            hit = any(abs(n - expected) <= 4 and (not words or any(w in text.lower() for w in words))
                      for n, text in problems(answer))
            verdict = "caught" if hit else "missed"
            caught += hit
            missed += not hit
        if case.get("heldout"):
            verdict += ", held out"
        print(f"## {case['name']} ({verdict}, {time.time() - started:.0f} s)\n\nPlanted: {case['note']}\n\n{answer}\n")
    print(f"Caught {caught} of {caught + missed} planted bugs; "
          f"{clean_ok} of {clean_ok + invented} clean changes left alone.")


# MARK: - Review

def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--base", default="origin/main", help="what the branch is compared with")
    parser.add_argument("--head", default="HEAD", help="the branch to review")
    parser.add_argument("--self-test", action="store_true", help="score the model on planted bugs")
    args = parser.parse_args()
    try:
        if args.self_test:
            return self_test()
        diff = subprocess.run(["git", "diff", "-M", f"{args.base}...{args.head}"],
                              check=True, capture_output=True, text=True).stdout
        files = [(p, d) for p, d in split_by_file(diff) if reviewable(p, d)]
        if not files:
            print("Nothing to review.")
            return
        print(f"# Local review: {MODEL}, {len(files)} file(s)\n")
        for path, file_diff in files:
            shown = subprocess.run(["git", "show", f"{args.head}:{path}"], capture_output=True, text=True)
            after = shown.stdout if shown.returncode == 0 else None
            print(f"## {path}\n\n{review(path, after, file_diff)}\n", flush=True)
    except urllib.error.URLError as error:
        sys.exit(f"Could not reach Ollama at {HOST} ({error.reason}). Is it running? Try: ollama serve")


if __name__ == "__main__":
    main()
