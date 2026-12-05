#!/usr/bin/env python3
"""Keep Krouton in US English: color, behavior, center, gray, license, catalog, analyze, -ize.

Looks at every word in the repository's text files, including the words inside identifiers
(`colourScheme` is read as "colour" + "Scheme", `LABELLED_PATH` as "LABELLED" + "PATH"), and
reports the British spellings it knows, with the US spelling to use.

  python3 Scripts/check-spelling.py           # list offenders (file:line: word -> fix)
  python3 Scripts/check-spelling.py --check   # the same, and exit 1 if there are any (CI)
  python3 Scripts/check-spelling.py --fix     # rewrite them in place, keeping the case

The word list is explicit rather than a pattern: "-ise" becomes "-ize" only for the verbs listed
in IZE_ROOTS, so precise, promise, exercise, advise, surprise, otherwise, noise, raise, wise,
expertise, franchise, compromise, enterprise, disguise, revise, supervise, devise and comprise
are never touched. A word the list doesn't know is never changed.

Deliberate exceptions live in Scripts/spelling-allow.txt, one per line, with a `#` reason:

  path-glob                     # skip these files entirely
  token                         # allow this exact text anywhere
  path-glob token               # allow this exact text in these files only

A single field is a path glob when it contains "/" or "*" and a token otherwise. A token is
matched as exact, case-sensitive text that covers the flagged word on its line, so it can carry
context: `isCancelled` allows Apple's property, `"cancelled"` allows only the quoted wire
string, `.cancelled` only the enum case.

Not checked: .git, Vectors/ (compared byte for byte), the generated String Catalog (run
extract-strings.py) and docs/manual (run build-manual.py), the rename history
(Scripts/renames.tsv, Scripts/apply-renames.py), the dated readability-pass records, the
review-case snapshots (Scripts/local-review-cases.json) and the released sections of
CHANGELOG.md (only [Unreleased] is checked). Standard library only.
"""

import fnmatch
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
ALLOW_FILE = ROOT / "Scripts" / "spelling-allow.txt"

EXTENSIONS = {".swift", ".rs", ".md", ".py", ".yml", ".yaml", ".html", ".css", ".sh", ".toml",
              ".json", ".txt"}

EXCLUDED = [
    ".git/*",
    "Vectors/*",
    "Sources/KroutonApp/Resources/Localizable.xcstrings",
    "docs/manual/*",
    "Scripts/renames.tsv",
    "Scripts/apply-renames.py",
    "Scripts/check-spelling.py",      # holds the British spellings on purpose
    "Scripts/spelling-allow.txt",
    "Scripts/local-review-cases.json",
    "dev-notes/readability-pass/0*-*.md",
    "dev-notes/readability-pass/1*-*.md",
]

# MARK: - The word list

# British -our words: the stem with "u", and the US stem.
OUR_STEMS = {
    "colour": "color", "behaviour": "behavior", "favour": "favor", "honour": "honor",
    "harbour": "harbor", "neighbour": "neighbor", "rumour": "rumor", "humour": "humor",
    "labour": "labor", "flavour": "flavor", "savour": "savor", "vigour": "vigor",
    "vapour": "vapor", "odour": "odor", "armour": "armor", "endeavour": "endeavor",
    "clamour": "clamor", "candour": "candor", "ardour": "ardor", "rigour": "rigor",
    "splendour": "splendor", "tumour": "tumor", "valour": "valor", "fervour": "fervor",
    "saviour": "savior", "parlour": "parlor", "demeanour": "demeanor",
    "misdemeanour": "misdemeanor", "arbour": "arbor", "smoulder": "smolder", "mould": "mold",
}
OUR_SUFFIXES = ["", "s", "ed", "ing", "ings", "ful", "fully", "less", "able", "ably", "ite",
                "ites", "al", "ally", "ist", "ists", "er", "ers", "y", "ise", "ised", "ises",
                "ising", "isation", "ize", "ized", "izes", "izing", "ization", "way", "ways"]
OUR_PREFIXES = ["", "re", "dis", "multi", "mis", "un", "bi", "tri", "water", "off", "true"]

# Verbs whose British "-ise" is "-ize" in US English (the part before "ise").
IZE_ROOTS = """
agon alphabet amort anaesthet anonym antagon apolog atom author bapt brutal cannibal capital
carbon categor cauter central character civil colon commercial compartmental computer
conceptual container contextual critic criminal crystall custom decentral dehuman demon
demoral denormal deput deserial desensit desynchron destabil diar digit digital
discret dramat econom emphas empath energ epitom equal eulog evangel extempor external
factor familiar fantas fertil fictional final formal fossil fratern galvan general global
harmon hospital human hybrid hypnot hypothes ideal immortal immun incentiv individual
industrial initial institutional internal international ion italic item jeopard legal
legitim liberal linear lion local magnet marginal material maxim mechan memor memorial
mesmer metabol militar miniatur minim mobil modern modular monet monopol moral national
natural neutral normal notar optim organ ostrac oxid parameter parametr pasteur patron penal
personal philosoph plagiar polar politic popular pressur priorit recogn privat professional
proselyt public pulver quant radical random raster rational real regular reorgan revital
revolution romantic sanit satir scandal scrutin secular sensation sensit serial social
special stabil standard steril stigmat styl subsid summar symbol sympath synchron synthes
systemat tantal terror theor token tranquil trivial tyrann union urban util vapor vector
verbal victim visual vocal vulgar canonical binar
""".split()
IZE_ENDINGS = {"ise": "ize", "ised": "ized", "ises": "izes", "ising": "izing",
               "isation": "ization", "isations": "izations", "iser": "izer", "isers": "izers",
               "isable": "izable", "isational": "izational"}
IZE_PREFIXES = ["", "re", "de", "un", "non", "pre", "auto", "over", "under", "mis"]

# "-yse" verbs. "analyses"/"paralyses" are left alone: they are also the plurals of the nouns.
YSE_ROOTS = ["anal", "paral", "catal", "dial", "electrol", "hydrol", "psychoanal"]
YSE_ENDINGS = {"yse": "yze", "ysed": "yzed", "ysing": "yzing", "yser": "yzer", "ysers": "yzers",
               "ysable": "yzable"}
YSE_PREFIXES = ["", "re", "un", "pre", "over"]

# Doubled "l" before a suffix (US keeps one when the stress is not on the last syllable).
LL_STEMS = ["label", "model", "travel", "cancel", "signal", "channel", "tunnel", "level",
            "total", "fuel", "marvel", "dial", "counsel", "equal", "rival", "shovel", "duel",
            "grovel", "panel", "pencil", "quarrel", "enamel", "funnel", "unravel", "parcel",
            "initial", "journal", "jewel", "chisel", "snorkel", "spiral", "tassel", "yodel",
            "bevel", "kernel", "libel", "pummel", "swivel", "ravel", "revel", "barrel"]
LL_ENDINGS = ["ed", "ing", "ings", "er", "ers"]
LL_PREFIXES = ["", "re", "un", "mis", "pre", "de"]

WORDS = {
    # -re
    "centre": "center", "centres": "centers", "centred": "centered", "centring": "centering",
    "centreline": "centerline", "centrelines": "centerlines", "centrepiece": "centerpiece",
    "recentre": "recenter", "recentred": "recentered", "recentring": "recentering",
    "metre": "meter", "metres": "meters", "millimetre": "millimeter",
    "millimetres": "millimeters", "centimetre": "centimeter", "centimetres": "centimeters",
    "kilometre": "kilometer", "kilometres": "kilometers", "micrometre": "micrometer",
    "micrometres": "micrometers", "nanometre": "nanometer", "nanometres": "nanometers",
    "litre": "liter", "litres": "liters", "millilitre": "milliliter",
    "fibre": "fiber", "fibres": "fibers", "theatre": "theater", "theatres": "theaters",
    "calibre": "caliber", "lustre": "luster", "sombre": "somber", "meagre": "meager",
    "sabre": "saber", "spectre": "specter", "manoeuvre": "maneuver",
    "manoeuvres": "maneuvers", "manoeuvred": "maneuvered", "manoeuvring": "maneuvering",
    # -ogue
    "catalogue": "catalog", "catalogues": "catalogs", "catalogued": "cataloged",
    "cataloguing": "cataloging", "analogue": "analog", "analogues": "analogs",
    # -ence
    "defence": "defense", "defences": "defenses", "offence": "offense",
    "offences": "offenses", "pretence": "pretense", "licence": "license",
    "licences": "licenses", "licenced": "licensed", "sublicence": "sublicense",
    "practise": "practice", "practised": "practiced", "practises": "practices",
    "practising": "practicing",
    # gray
    "grey": "gray", "greys": "grays", "greyed": "grayed", "greying": "graying",
    "greyish": "grayish", "greyscale": "grayscale", "greyness": "grayness",
    "greybeard": "graybeard", "greyout": "grayout",
    # single words
    "whilst": "while", "amongst": "among", "judgement": "judgment",
    "judgements": "judgments", "acknowledgement": "acknowledgment",
    "acknowledgements": "acknowledgments", "ageing": "aging", "learnt": "learned",
    "unlearnt": "unlearned", "spelt": "spelled", "misspelt": "misspelled",
    "dreamt": "dreamed", "spoilt": "spoiled", "maths": "math", "programme": "program",
    "programmes": "programs", "artefact": "artifact", "artefacts": "artifacts",
    "tyre": "tire", "tyres": "tires", "aluminium": "aluminum", "sceptical": "skeptical",
    "sceptic": "skeptic", "scepticism": "skepticism", "aeroplane": "airplane",
    "anaesthetic": "anesthetic", "encyclopaedia": "encyclopedia", "mediaeval": "medieval",
    "speciality": "specialty", "specialities": "specialties", "orientated": "oriented",
    "enquiry": "inquiry", "enquiries": "inquiries", "enquire": "inquire",
    "enquired": "inquired", "enquiring": "inquiring", "plough": "plow", "kerb": "curb",
    "pyjamas": "pajamas", "cosy": "cozy", "woollen": "woolen", "jewellery": "jewelry",
    "marvellous": "marvelous", "focussed": "focused", "focussing": "focusing",
    "fulfil": "fulfill", "fulfils": "fulfills", "fulfilment": "fulfillment",
    "enrol": "enroll", "enrols": "enrolls", "enrolment": "enrollment", "instil": "instill",
    "instils": "instills", "distil": "distill", "distils": "distills",
    "instalment": "installment", "instalments": "installments", "skilful": "skillful",
    "skilfully": "skillfully", "wilful": "willful", "wilfully": "willfully",
    "anticlockwise": "counterclockwise", "counsellor": "counselor",
    "counsellors": "counselors", "storeys": "stories", "cheque": "check",
    "cheques": "checks", "draughts": "drafts",
}


def build_map():
    words = dict(WORDS)
    for gb, us in OUR_STEMS.items():
        for prefix in OUR_PREFIXES:
            for suffix in OUR_SUFFIXES:
                us_suffix = suffix.replace("is", "iz") if suffix.startswith("is") else suffix
                words.setdefault(prefix + gb + suffix, prefix + us + us_suffix)
    for root in IZE_ROOTS:
        for prefix in IZE_PREFIXES:
            for gb, us in IZE_ENDINGS.items():
                words.setdefault(prefix + root + gb, prefix + root + us)
    for root in YSE_ROOTS:
        for prefix in YSE_PREFIXES:
            for gb, us in YSE_ENDINGS.items():
                words.setdefault(prefix + root + gb, prefix + root + us)
    for stem in LL_STEMS:
        for prefix in LL_PREFIXES:
            for ending in LL_ENDINGS:
                words.setdefault(prefix + stem + "l" + ending, prefix + stem + ending)
    # -ize words with -ise derived from -our stems (colourise) were added above; the -ll-
    # list must not turn US words that double their "l" (controlled, propelled) into errors:
    # none of those stems are listed.
    return words


SPELLING = build_map()

# MARK: - Words in a line

IDENTIFIER = re.compile(r"[A-Za-z]+")
# camelCase and UPPER_CASE parts: "URLColourScheme" -> URL, Colour, Scheme.
PART = re.compile(r"[A-Z]+(?=[A-Z][a-z])|[A-Z]?[a-z]+|[A-Z]+")


def match_case(word, fix):
    if word.isupper() and len(word) > 1:
        return fix.upper()
    if word[0].isupper():
        return fix[0].upper() + fix[1:]
    return fix


def offenses(line):
    """Yields (start, end, word, fix) for each British word in the line."""
    for run in IDENTIFIER.finditer(line):
        for part in PART.finditer(run.group(0)):
            word = part.group(0)
            fix = SPELLING.get(word.lower())
            if fix is None:
                continue
            # A lone capitalized part inside an all-caps run is fine; a mixed part such as
            # "cOLOUR" is not a word.
            if not (word.islower() or word.isupper() or word[1:].islower()):
                continue
            start = run.start() + part.start()
            yield start, start + len(word), word, match_case(word, fix)

# MARK: - Exceptions


def load_allow():
    skipped, tokens = [], []
    if not ALLOW_FILE.exists():
        return skipped, tokens
    for raw in ALLOW_FILE.read_text(encoding="utf-8").splitlines():
        fields = raw.split("#", 1)[0].split()
        if not fields:
            continue
        if len(fields) == 1:
            if "/" in fields[0] or "*" in fields[0]:
                skipped.append(fields[0])
            else:
                tokens.append(("*", fields[0]))
        else:
            tokens.append((fields[0], fields[1]))
    return skipped, tokens


def glob_match(path, pattern):
    return fnmatch.fnmatchcase(path, pattern) or (
        pattern.endswith("/*") and path.startswith(pattern[:-1]))


def allowed(line, start, end, tokens):
    for token in tokens:
        i = line.find(token)
        while i != -1:
            if i <= start and end <= i + len(token):
                return True
            i = line.find(token, i + 1)
    return False

# MARK: - Files


def tracked_files():
    try:
        out = subprocess.run(["git", "ls-files", "-co", "--exclude-standard"], cwd=ROOT,
                             capture_output=True, text=True, check=True).stdout
        return sorted(set(out.splitlines()))
    except (OSError, subprocess.CalledProcessError):
        return sorted(str(p.relative_to(ROOT)) for p in ROOT.rglob("*") if p.is_file())


def checked_range(path, lines):
    """The line indexes to check: CHANGELOG.md only up to its first released version."""
    if path != "CHANGELOG.md":
        return range(len(lines))
    released = [i for i, line in enumerate(lines)
                if line.startswith("## [") and not line.startswith("## [Unreleased]")]
    return range(0, released[0] if released else len(lines))


def main(argv):
    fix = "--fix" in argv
    check = "--check" in argv
    skipped, allow = load_allow()
    found = 0
    for path in tracked_files():
        if Path(path).suffix not in EXTENSIONS:
            continue
        if any(glob_match(path, g) for g in EXCLUDED + skipped):
            continue
        full = ROOT / path
        if not full.is_file():
            continue
        try:
            text = full.read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        tokens = [t for g, t in allow if g == "*" or glob_match(path, g)]
        lines = text.split("\n")
        changed = False
        for i in checked_range(path, lines):
            line = lines[i]
            hits = [h for h in offenses(line) if not allowed(line, h[0], h[1], tokens)]
            if not hits:
                continue
            found += len(hits)
            for _, _, word, us in hits:
                print(f"{path}:{i + 1}: {word} -> {us}")
            if fix:
                for start, end, _, us in reversed(hits):
                    line = line[:start] + us + line[end:]
                lines[i] = line
                changed = True
        if changed:
            full.write_text("\n".join(lines), encoding="utf-8")
    if found:
        verb = "fixed" if fix else "found"
        print(f"{found} British spelling(s) {verb}. US English is the rule (CLAUDE.md); "
              "a deliberate exception goes in Scripts/spelling-allow.txt with its reason.",
              file=sys.stderr)
    return 1 if (check and found and not fix) else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
