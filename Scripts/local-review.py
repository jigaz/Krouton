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
    KROUTON_REVIEW_HOSTS  several Ollama hosts, comma-separated, to spread the work over (see
                          below); when set it replaces OLLAMA_HOST. --hosts does the same.
    KROUTON_REVIEW_MODEL  the model (default gpt-oss:20b, which fits a 16 GB Mac)
    KROUTON_REVIEW_CTX    the context window in tokens (default 32768; Ollama's own is 4096)
    KROUTON_REVIEW_THINK  how long gpt-oss reasons first: low, medium or high (default low,
                          which scored better than medium on the self-test and is about four
                          times faster; about 20 tokens a second on an M4 mini)

Several Macs: each runs its own Ollama and the jobs (one request per file, one more per
concurrency pass, or one self-test case) go to whichever host is free. Each entry is
`url[=model][*slots]`: a different model for that host (a 16 GB laptop can use a smaller one) and how
many requests it takes at once (default 1). For example:
    KROUTON_REVIEW_HOSTS="http://abies.local:11434,http://layia.local:11434,http://losa.local:11434=qwen3:8b"
Hosts that do not answer /api/tags or lack their model are skipped at the start with a note. A host
that fails mid-job is dropped and the job retried once on another. Results print in the order of
the files. --dry-run probes the hosts and lists the jobs without calling a model. With one host
nothing changes.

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
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from urllib.parse import urlsplit

HERE = Path(__file__).resolve().parent
def with_scheme(url):
    url = url.strip().rstrip("/")
    return url if url.startswith("http") else "http://" + url


HOST = with_scheme(os.environ.get("OLLAMA_HOST", "http://localhost:11434"))
MODEL = os.environ.get("KROUTON_REVIEW_MODEL", "gpt-oss:20b")
CONTEXT = int(os.environ.get("KROUTON_REVIEW_CTX", "32768"))
THINK = os.environ.get("KROUTON_REVIEW_THINK", "low")
# The most tokens one answer may take, thinking included (about 6 minutes on an M4 mini). A
# model that has not answered by then is going round in circles.
MAX_ANSWER_TOKENS = int(os.environ.get("KROUTON_REVIEW_MAX_TOKENS", "8192"))
REQUEST_TIMEOUT = 1800  # seconds one request may take
PROBE_TIMEOUT = float(os.environ.get("KROUTON_REVIEW_PROBE_TIMEOUT", "5"))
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

def requests_for(path, after, diff):
    """The requests one file needs: the general review, then the concurrency pass when the file
    needs one."""
    message = user_message(path, after, diff)
    if CONCURRENT.search(after or diff):
        return [message, message + "\n" + focus()]
    return [message]


def combine(after, diff, answers):
    """One review from the answers to a file's requests."""
    if after is None:
        return merged(*answers)  # diff only: its line numbers can't be checked against the file
    return merged(*(near_the_change(answer, diff) for answer in answers))


def review(path, after, diff, host=None):
    """The review of one file, every request on one host."""
    return combine(after, diff, [ask(m, host) for m in requests_for(path, after, diff)])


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


def ask(message, host=None):
    host = host or Host(HOST, MODEL)
    body = json.dumps({
        "model": host.model,
        "stream": False,
        "think": THINK,
        "options": {"num_ctx": CONTEXT, "num_predict": MAX_ANSWER_TOKENS, "temperature": 0.2},
        "messages": [{"role": "system", "content": rules()}, {"role": "user", "content": message}],
    }).encode()
    request = urllib.request.Request(host.url + "/api/chat", data=body, headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=REQUEST_TIMEOUT) as response:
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


# MARK: - Hosts

class Host:
    """One Ollama: where it is, the model it runs, and how many requests it takes at once."""

    def __init__(self, url, model, slots=1):
        self.url, self.model, self.slots = with_scheme(url), model, max(1, slots)
        self.dead = False

    @property
    def label(self):
        return f"{self.model} on {urlsplit(self.url).netloc}"


def parse_hosts(spec, default_model=None):
    """Hosts from "url[=model][*slots],url..."; models never contain = or *, so the split is exact."""
    hosts = []
    for entry in spec.split(","):
        entry = entry.strip()
        if not entry:
            continue
        slots = 1
        head, star, tail = entry.rpartition("*")
        if star and tail.strip().isdigit():
            entry, slots = head, int(tail)
        url, equals, model = entry.partition("=")
        hosts.append(Host(url, model.strip() if equals and model.strip() else (default_model or MODEL), slots))
    return hosts


def configured_hosts(cli_hosts=None):
    """The hosts to use: --hosts, else KROUTON_REVIEW_HOSTS, else OLLAMA_HOST (one host)."""
    spec = cli_hosts or os.environ.get("KROUTON_REVIEW_HOSTS", "").strip()
    hosts = parse_hosts(spec) if spec else []
    return hosts or [Host(HOST, MODEL)]


def probe(host):
    """None when the host answers /api/tags and has its model, else the reason it can't be used."""
    try:
        with urllib.request.urlopen(host.url + "/api/tags", timeout=PROBE_TIMEOUT) as response:
            names = {m.get("name") for m in json.load(response).get("models", [])}
    except Exception as error:
        return f"unreachable ({getattr(error, 'reason', error)})"
    if host.model in names or (":" not in host.model and host.model + ":latest" in names):
        return None
    return f"model {host.model} not pulled (ollama pull {host.model})"


def usable_hosts(hosts):
    """The hosts that pass the probe, probed in parallel; one note per host that does not."""
    reasons = {}

    def check(host):
        reasons[id(host)] = probe(host)

    threads = [threading.Thread(target=check, args=(h,)) for h in hosts]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    live = []
    for host in hosts:
        reason = reasons[id(host)]
        if reason:
            print(f"note: skipping {urlsplit(host.url).netloc}: {reason}", file=sys.stderr)
        else:
            live.append(host)
    return live


# MARK: - Work queue

class Job:
    """One unit of work: fn(host) -> value. wait() gives (value, host) or raises JobFailed."""

    def __init__(self, fn, name):
        self.fn, self.name, self.tried = fn, name, set()
        self.done, self.value, self.host, self.error = threading.Event(), None, None, None

    def wait(self):
        self.done.wait()
        if self.error:
            raise JobFailed(self.error)
        return self.value, self.host


class JobFailed(Exception):
    pass


class Fleet:
    """Runs jobs on whichever host is free. A host that fails a job is dropped for good and the
    job goes once more to another host; a job that fails twice, or has no host left, fails."""

    MAX_ATTEMPTS = 2

    def __init__(self, hosts):
        self.hosts, self.pending, self.closed = hosts, [], False
        self.cond = threading.Condition()
        for host in hosts:
            for _ in range(host.slots):
                threading.Thread(target=self._work, args=(host,), daemon=True).start()

    def submit(self, fn, name="job"):
        job = Job(fn, name)
        with self.cond:
            self.pending.append(job)
            self._fail_stranded()
            self.cond.notify_all()
        return job

    def close(self):
        with self.cond:
            self.closed = True
            self.cond.notify_all()

    def _eligible(self, job):
        return [h for h in self.hosts if not h.dead and h not in job.tried]

    def _fail_stranded(self):
        """Fails the waiting jobs no live host may still take. Call with the lock held."""
        for job in list(self.pending):
            if not self._eligible(job):
                self.pending.remove(job)
                job.error = job.error or "no host left to run it"
                job.done.set()

    def _work(self, host):
        while True:
            with self.cond:
                job = None
                while job is None:
                    if host.dead or self.closed:
                        return
                    job = next((j for j in self.pending if host not in j.tried), None)
                    if job is None:
                        self.cond.wait()
                self.pending.remove(job)
            try:
                value = job.fn(host)
            except Exception as error:
                self._failed(host, job, error)
                return
            job.value, job.host, job.error = value, host, None
            job.done.set()

    def _failed(self, host, job, error):
        reason = str(getattr(error, "reason", None) or error) or type(error).__name__
        with self.cond:
            first = not host.dead
            host.dead = True
            job.tried.add(host)
            job.error = f"{urlsplit(host.url).netloc}: {reason}"
            retry = len(job.tried) < self.MAX_ATTEMPTS and self._eligible(job)
            if first:
                print(f"note: {urlsplit(host.url).netloc} failed on {job.name} ({reason}); not using it again"
                      + ("; retrying on another host" if retry else ""), file=sys.stderr)
            if retry:
                self.pending.insert(0, job)
            else:
                job.done.set()
            self._fail_stranded()
            self.cond.notify_all()


# MARK: - Self-test

def self_test(fleet, hosts):
    cases = json.loads((HERE / "local-review-cases.json").read_text())
    many = len(hosts) > 1

    def run_case(case):
        def job(host):
            started = time.time()
            return review(case["path"], case["after"], case["diff"], host), time.time() - started
        return fleet.submit(job, case["name"])

    jobs = [(case, run_case(case)) for case in cases]
    caught = missed = clean_ok = invented = failed = 0
    by_host = {}  # label -> [caught, planted, clean ok, clean]
    for case, job in jobs:
        try:
            (answer, seconds), host = job.wait()
        except JobFailed as error:
            if not many:
                raise
            failed += 1
            print(f"## {case['name']} (failed)\n\nPlanted: {case['note']}\n\nNo host could review it: {error}\n")
            continue
        tally = by_host.setdefault(host.label, [0, 0, 0, 0])
        lines = reported_lines(answer)
        expected = case["expect_line"]
        if expected is None:
            verdict = "clean, ok" if not lines else "clean, but reported"
            clean_ok += not lines
            invented += bool(lines)
            tally[2] += not lines
            tally[3] += 1
        else:
            words = case.get("expect_words", [])
            hit = any(abs(n - expected) <= 4 and (not words or any(w in text.lower() for w in words))
                      for n, text in problems(answer))
            verdict = "caught" if hit else "missed"
            caught += hit
            missed += not hit
            tally[0] += hit
            tally[1] += 1
        if case.get("heldout"):
            verdict += ", held out"
        where = f", {host.label}" if many else ""
        print(f"## {case['name']} ({verdict}, {seconds:.0f} s{where})\n\nPlanted: {case['note']}\n\n{answer}\n")
    print(f"Caught {caught} of {caught + missed} planted bugs; "
          f"{clean_ok} of {clean_ok + invented} clean changes left alone.")
    if many:
        for label, (hit, planted, ok, clean) in sorted(by_host.items()):
            print(f"- {label}: caught {hit} of {planted}; {ok} of {clean} clean changes left alone")
        if failed:
            print(f"- {failed} case(s) failed on every host they were tried on")


# MARK: - Review

def review_files(fleet, hosts, files, head):
    """Prints each file's review in order, as soon as the requests for it have finished."""
    many = len(hosts) > 1
    queued = []
    for path, file_diff in files:
        shown = subprocess.run(["git", "show", f"{head}:{path}"], capture_output=True, text=True)
        after = shown.stdout if shown.returncode == 0 else None
        jobs = [fleet.submit(lambda host, m=m: ask(m, host), path) for m in requests_for(path, after, file_diff)]
        queued.append((path, after, file_diff, jobs))
    for path, after, file_diff, jobs in queued:
        answers, labels = [], []
        for job in jobs:
            try:
                answer, host = job.wait()
            except JobFailed as error:
                if not many:
                    raise
                answer = f"(No answer: no host could run it: {error})"
                host = None
            answers.append(answer)
            if host and host.label not in labels:
                labels.append(host.label)
        by = f"Reviewed by: {', '.join(labels) or 'nobody'}\n\n" if many else ""
        print(f"## {path}\n\n{by}{combine(after, file_diff, answers)}\n", flush=True)


def dry_run(hosts, files):
    for host in hosts:
        print(f"host {host.label}, {host.slots} at a time")
    for path, file_diff in files:
        print(f"job {path}: {len(requests_for(path, None, file_diff))} request(s)")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--base", default="origin/main", help="what the branch is compared with")
    parser.add_argument("--head", default="HEAD", help="the branch to review")
    parser.add_argument("--self-test", action="store_true", help="score the model on planted bugs")
    parser.add_argument("--hosts", help="Ollama hosts, like KROUTON_REVIEW_HOSTS: url[=model][*slots],...")
    parser.add_argument("--dry-run", action="store_true", help="probe the hosts and list the jobs; call no model")
    args = parser.parse_args()
    configured = configured_hosts(args.hosts)
    hosts = usable_hosts(configured)
    if not hosts:
        if len(configured) == 1:
            reason = probe(configured[0])
            sys.exit(f"Could not use Ollama at {configured[0].url}: {reason}. Is it running? Try: ollama serve")
        sys.exit("None of the Ollama hosts can be used; see the notes above.")
    try:
        files = []
        if not args.self_test:
            diff = subprocess.run(["git", "diff", "-M", f"{args.base}...{args.head}"],
                                  check=True, capture_output=True, text=True).stdout
            files = [(p, d) for p, d in split_by_file(diff) if reviewable(p, d)]
            if not files:
                print("Nothing to review.")
                return
        if args.dry_run:
            return dry_run(hosts, files or [(c["path"], c["diff"]) for c in json.loads((HERE / "local-review-cases.json").read_text())])
        fleet = Fleet(hosts)
        if args.self_test:
            return self_test(fleet, hosts)
        if len(hosts) == 1:
            print(f"# Local review: {hosts[0].model}, {len(files)} file(s)\n")
        else:
            print(f"# Local review: {len(files)} file(s) on {len(hosts)} hosts: {', '.join(h.label for h in hosts)}\n")
        review_files(fleet, hosts, files, args.head)
    except JobFailed as error:
        sys.exit(f"Could not reach Ollama at {hosts[0].url} ({error}). Is it running? Try: ollama serve")
    finally:
        if "fleet" in locals():
            fleet.close()


if __name__ == "__main__":
    main()
