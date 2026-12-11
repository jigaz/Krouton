#!/usr/bin/env python3
"""Keep Sources/KroutonApp/Resources/Localizable.xcstrings in step with the code.

Collects the interface text in Sources/KroutonApp: string literals passed to KroutonL10n.tr
and to SwiftUI's localizable initialisers and modifiers (Text, Button, Label, Toggle, .help,
.accessibilityLabel and the like), and to Krouton's own helpers that take a LocalizedStringKey
first (settingsCard, pillToggleButton).

A SwiftUI literal with interpolation, such as Text("STEP \\(n) OF \\(count)"), is looked up
under a format key: "STEP %lld OF %lld". The specifier depends on the value's type (%lld for
Int, %lf for Double, %@ for String and Text), which this script infers from the code: an
explicit `specifier:`, `Int(...)` or `.count`, or the declared type of the property named
last. KroutonL10n.tr with interpolation can never match a key and is skipped. CI compiles the
app with `-emit-localized-strings` and passes the result to --compiler-strings, so a wrong
guess fails the build instead of leaving a label in English.

--check also fails on a Text, Label, Button or Picker whose first argument is a String the
catalog never sees, such as Text(drive.name), Label(title, systemImage: "disc") or
Button(cond ? "A" : name) { … }: SwiftUI shows a String as it is, so a sentence there stays in
English. Write Text(verbatim: x) for data (names, paths, numbers, text the user typed) and for
text already localized, and for Label and Button the app's Label(verbatim: x, systemImage:)
and Button(verbatim: x) { … } (Shell/Services/System/KroutonL10n.swift); a Picker takes
Text(verbatim: x) as its label (Picker(selection:) { … } label: { Text(verbatim: x) }).
Use a literal, KroutonL10n.tr("…") or a LocalizedStringResource for interface text. A
variable declared as LocalizedStringKey, LocalizedStringResource or AttributedString passes,
and so does a labelled first argument (Button(action:), Picker(selection:), Label(title:)).
When the script can't see that a value is localized, end the line with the comment
`// extract-strings: localized` (the escape hatch).

  python3 Scripts/extract-strings.py           # add new strings to the catalog
  python3 Scripts/extract-strings.py --check   # fail if the catalog is missing any (CI)
  python3 Scripts/extract-strings.py --check --compiler-strings DIR
                                               # also every format key swiftc wrote to DIR

Existing entries and their translations are kept. A string no longer in the code is dropped,
unless it has translations, in which case it is kept and marked stale for a translator to
review. Xcode's String Catalog editor reads and writes the same file.
"""
import json
import re
import sys
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SOURCES = ROOT / "Sources" / "KroutonApp"
CATALOG = SOURCES / "Resources" / "Localizable.xcstrings"

CALLS = (r"KroutonL10n\.tr|Text|Button|Label|Toggle|Picker|Section|Menu|ColorPicker|Stepper|"
         r"DisclosureGroup|TextField|SecureField|LabeledContent|GroupBox|Link|LocalizedStringResource|IntentDescription|"
         r"\.help|\.navigationTitle|\.accessibilityLabel|\.accessibilityHint|\.accessibilityValue|\.badge|"
         # Krouton's own views whose first argument is a LocalizedStringKey.
         r"settingsCard|pillToggleButton")
CALL_START = re.compile(r"(?<![\w.])(" + CALLS + r")\(")
SPECIFIER = re.compile(r"%(?:\d+\$)?[-+ #0]*\d*(?:\.\d+)?(?:hh|h|ll|l|L|q|j|z|t)?[@dDiuUxXoOfFeEgGcCsSpaA]")
LITERAL = re.compile(r"\"((?:[^\"\\\n]|\\.)*)\"")
UNESCAPE = {'"': '"', "\\": "\\", "n": "\n", "t": "\t", "'": "'"}
REPO_SOURCES = ROOT / "Sources"


def unescape(raw):
    return re.sub(r"\\(.)", lambda m: UNESCAPE.get(m.group(1), m.group(0)), raw)


# MARK: - Swift string literals

def scan_literal(text, i):
    """Reads the string literal whose opening quote is at text[i]. Returns (parts, end), where
    parts alternates ("text", raw) and ("expr", source), or None for a literal that runs past
    the line (a multi-line literal, or code this scanner doesn't follow)."""
    assert text[i] == '"'
    parts, buf, i = [], [], i + 1
    while i < len(text):
        c = text[i]
        if c == "\n":
            return None
        if c == '"':
            parts.append(("text", "".join(buf)))
            return parts, i + 1
        if c == "\\" and i + 1 < len(text) and text[i + 1] == "(":
            parts.append(("text", "".join(buf)))
            buf = []
            end = skip_interpolation(text, i + 2)
            if end is None:
                return None
            parts.append(("expr", text[i + 2:end - 1]))
            i = end
            continue
        if c == "\\":
            buf.append(text[i:i + 2])
            i += 2
            continue
        buf.append(c)
        i += 1
    return None


def skip_interpolation(text, i):
    """From just after "\\(", returns the index after the matching ")", stepping over nested
    parentheses and nested string literals."""
    depth = 1
    while i < len(text) and depth:
        c = text[i]
        if c == '"':
            inner = scan_literal(text, i)
            if inner is None:
                return None
            i = inner[1]
            continue
        if c == "\n":
            return None
        depth += {"(": 1, ")": -1}.get(c, 0)
        i += 1
    return i if depth == 0 else None


# MARK: - Format specifiers

SPECIFIERS = {
    "Int": "%lld", "Int64": "%lld", "Int32": "%d", "Int16": "%d", "Int8": "%d",
    "UInt": "%llu", "UInt64": "%llu", "UInt32": "%u", "UInt16": "%u", "UInt8": "%u",
    "Double": "%lf", "CGFloat": "%lf", "TimeInterval": "%lf", "Float": "%f",
}
STRING_TAILS = re.compile(
    r"\.(?:lowercased|uppercased|capitalized|joined|formatted|description|rawValue|path|"
    r"lastPathComponent|name|title|displayName|trimmingCharacters|replacingOccurrences)\b[^.]*$")


DECL = re.compile(r"\b(?:let|var)\s+(\w+)\s*:\s*([A-Z]\w*)\??(?![\w.<\[!])")
FUNC = re.compile(r"\bfunc\s+(\w+)\s*\([^)]*\)\s*(?:throws\s*)?->\s*([A-Z]\w*)\b(?![\w.<\[?!])")
# A parameter such as `index: Int,` in a function or initializer signature.
PARAMETER = re.compile(r"(?:^|[(,])\s*(?:\w+\s+)?(\w+)\s*:\s*([A-Z]\w*)\??\s*(?=[,)=]|$)", re.M)


def declared_types():
    """Names mapped to the types they most likely have, per file and for the whole package:
    from a type annotation, a function's return type, a loop or closure over integers, or the
    expression a `let` or `var` is initialised with. A name is looked up in its own file first,
    since the same name can mean different things in different files."""
    decl, func, parameter = DECL, FUNC, PARAMETER
    init = re.compile(r"\b(?:let|var)\s+(\w+)\s*=\s*([^\n]+?)\s*(?:\{|else\s*\{)?\s*$", re.M)
    integer_loops = [
        re.compile(r"\bfor\s+(\w+)\s+in\s+\(?[\w.]*\d*\s*(?:\.\.\.|\.\.<)"),
        re.compile(r"\bfor\s+\((\w+),\s*\w+\)\s+in\s+[^\n{]*\.enumerated\(\)"),
        re.compile(r"\bfor\s+(\w+)\s+in\s+[^\n{]*\.indices\b"),
        re.compile(r"ForEach\(\s*\(?[\w.]*\s*(?:\.\.\.|\.\.<)[^\n{]*\{\s*(\w+)\s+in"),
        re.compile(r"ForEach\([^\n{]*\.indices[^\n{]*\{\s*(\w+)\s+in"),
        re.compile(r"\.enumerated\(\)[^\n{]*\{\s*\(?(\w+),\s*\w+\)?\s+in"),
    ]
    package, per_file, initialisers = {}, {}, {}
    for path in REPO_SOURCES.rglob("*.swift"):
        text = path.read_text(encoding="utf-8")
        local = per_file.setdefault(path, {})
        found = decl.findall(text) + func.findall(text) + parameter.findall(text)
        found += [(name, "Int") for pattern in integer_loops for name in pattern.findall(text)]
        for name, kind in found:
            local.setdefault(name, Counter())[kind] += 1
            package.setdefault(name, Counter())[kind] += 1
        initialisers[path] = init.findall(text)
    package_types = {name: most_likely(kinds) for name, kinds in package.items()}
    file_types = {}
    for path, local in per_file.items():
        types = dict(package_types)
        types.update({name: most_likely(kinds) for name, kinds in local.items()})
        guesses = {}
        for name, expression in initialisers[path]:
            if name not in local:
                guesses.setdefault(name, Counter())[value_type(expression, types, {name})] += 1
        types.update({name: most_likely(kinds) for name, kinds in guesses.items()})
        file_types[path] = types
    return file_types


def most_likely(kinds):
    """The commonest type; a name declared as a number in one place and as text in another
    (`badge`, `id`) is shown as text, which SwiftUI accepts for any value."""
    numeric = sum(n for kind, n in kinds.items() if kind in SPECIFIERS)
    if numeric and numeric < sum(kinds.values()):
        return "String"
    return kinds.most_common(1)[0][0]


def top_level_split(expr, token):
    """Splits expr at the first `token` outside parentheses, brackets and strings."""
    depth, i, quote = 0, 0, False
    while i < len(expr):
        c = expr[i]
        if c == '"':
            quote = not quote
        elif not quote:
            if c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
            elif depth == 0 and expr.startswith(token, i):
                return expr[:i], expr[i + len(token):]
        i += 1
    return None


# Expressions whose type the rules below can't see; each was checked against swiftc.
TYPE_HINTS = {
    "disc.id": "Int",
    "disc.number": "Int",
    "preset.id": "Int",
    "heroMeta.badge": "String",
    "item.seconds": "Int",
}


def value_type(expr, types, resolving=frozenset()):
    """The Swift type an interpolated expression most likely has: a key of SPECIFIERS, or
    "String" for anything shown as text."""
    expr = expr.strip()
    if expr in TYPE_HINTS:
        return TYPE_HINTS[expr]
    ternary = top_level_split(expr, " ? ")
    if ternary:
        branches = top_level_split(ternary[1], " : ")
        return value_type(branches[0] if branches else ternary[1], types, resolving)
    split = top_level_split(expr, " ?? ")
    if split:
        return value_type(split[0], types, resolving)
    for op in (" + ", " - ", " * ", " / ", " % "):
        split = top_level_split(expr, op)
        if split:
            left = value_type(split[0], types, resolving)
            right = value_type(split[1], types, resolving)
            if left in SPECIFIERS:
                return left
            if re.fullmatch(r"\d+", split[1].strip()) or re.fullmatch(r"\d+", split[0].strip()):
                return "Int"
            return right if right in SPECIFIERS else left
    if expr.startswith("(") and expr.endswith(")") and top_level_split(expr[1:-1], ",") is None:
        return value_type(expr[1:-1], types, resolving)
    if expr.startswith('"') or STRING_TAILS.search(expr):
        return "String"
    minmax = re.match(r"^(?:max|min|abs)\((.*)\)$", expr)
    if minmax:
        first = top_level_split(minmax.group(1), ",")
        return value_type(first[0] if first else minmax.group(1), types, resolving)
    call = re.match(r"^([A-Z]\w*)\(", expr)
    if call:
        return call.group(1) if call.group(1) in SPECIFIERS else "String"
    if re.search(r"\.count$", expr) or re.match(r"^-?\d+$", expr):
        return "Int"
    if re.match(r"^-?\d+\.\d+$", expr):
        return "Double"
    last = re.findall(r"(\w+)[?!]?(?:\(\))?$", expr)
    if not last or last[0] in resolving:
        return "String"
    return types.get(last[0], "String")


def specifier(expr, types):
    explicit = re.search(r",\s*specifier:\s*\"([^\"]+)\"\s*$", expr)
    if explicit:
        return explicit.group(1)
    if re.search(r",\s*(?:format|formatter|style):", expr):
        return "%@"
    return SPECIFIERS.get(value_type(expr, types), "%@")


def format_key(parts, types):
    """The key SwiftUI builds for an interpolated literal: the text, with % doubled, and a
    specifier for each value."""
    key = []
    for kind, raw in parts:
        key.append(unescape(raw).replace("%", "%%") if kind == "text" else specifier(raw, types))
    return "".join(key)


# MARK: - Collecting

def first_argument_literals(text, open_paren):
    """The string literals SwiftUI treats as localizable keys in a call's first argument: a
    literal itself, either side of a ternary or ??, inside grouping parentheses, or returned by
    a closure (`.map { "…" }`). Literals passed to another call, such as String(format:), are
    plain strings and are skipped."""
    literals, i, depth = [], open_paren + 1, 0
    while i < len(text):
        c = text[i]
        if c == '"':
            if text.startswith('"""', i):
                return literals
            scanned = scan_literal(text, i)
            if scanned is None:
                return literals
            if depth == 0:
                literals.append(scanned[0])
            i = scanned[1]
            continue
        if c == "(":
            before = text[:i].rstrip()[-1:]
            is_call = bool(before) and (before.isalnum() or before in "_)]?!>")
            depth += 1 if is_call or depth else 0
            if not is_call and not depth:
                grouping_end = skip_interpolation(text, i + 1)
                if grouping_end is None:
                    return literals
                literals.extend(first_argument_literals(text, i))
                i = grouping_end
                continue
        elif c == ")":
            if depth == 0:
                return literals
            depth -= 1
        elif c == "," and depth == 0:
            return literals
        i += 1
    return literals


INTERPOLATED_TR = re.compile(r'KroutonL10n\.tr\("(?:[^"\\\n]|\\[^(])*\\\(')


def interpolated_tr_calls():
    """KroutonL10n.tr("… \\(x) …") looks up the finished sentence, which is never a key. Use
    String(format: KroutonL10n.tr("… %@ …"), x) instead."""
    hits = []
    for path in sorted(SOURCES.rglob("*.swift")):
        for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
            if INTERPOLATED_TR.search(line):
                hits.append(f"{path.relative_to(ROOT).as_posix()}:{n}")
    return hits


def strings_in_code():
    found = {}
    file_types = declared_types()
    for path in sorted(SOURCES.rglob("*.swift")):
        text = path.read_text(encoding="utf-8")
        types = file_types.get(path, {})
        where = path.relative_to(ROOT).as_posix()
        for match in CALL_START.finditer(text):
            if match.group(1) == "KroutonL10n.tr":
                continue
            for parts in first_argument_literals(text, match.end() - 1):
                if len(parts) == 1:
                    key = unescape(parts[0][1])
                    if not any(c.isalpha() for c in key):
                        continue
                else:
                    key = format_key(parts, types)
                    plain = "".join(raw for kind, raw in parts if kind == "text")
                    if not (any(c.isalpha() for c in plain) or SPECIFIER.search(key)):
                        continue
                found.setdefault(key, where)
        # Every literal inside KroutonL10n.tr(...), so tr(flag ? "A" : "B") gives both.
        for start in (m.end() for m in re.finditer(r"KroutonL10n\.tr\(", text)):
            depth, end = 1, start
            while end < len(text) and depth:
                depth += {"(": 1, ")": -1}.get(text[end], 0)
                end += 1
            for raw in LITERAL.findall(text[start:end - 1]):
                if "\\(" not in raw and any(c.isalpha() for c in raw):
                    found.setdefault(unescape(raw), where)
    return found


# MARK: - Text that is never looked up

LOCALIZED_TYPES = {"LocalizedStringKey", "LocalizedStringResource", "AttributedString"}
LOCALIZED_CALLS = re.compile(
    r"^(?:KroutonL10n\.tr|String\(localized:|String\(format:\s*(?:KroutonL10n\.tr|String\(localized:)|"
    r"LocalizedStringKey|LocalizedStringResource|AttributedString\(localized:)")
ESCAPE_HATCH = "// extract-strings: localized"
TEXT_CALL = re.compile(r"(?<![\w.])(Text|Label|Button|Picker)\(")


def first_argument_end(text, i):
    """The index of the `,` or `)` that ends the argument starting at text[i], or None."""
    depth = 0
    while i < len(text):
        c = text[i]
        if c == '"':
            scanned = None if text.startswith('"""', i) else scan_literal(text, i)
            if scanned is None:
                return None
            i = scanned[1]
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            if depth == 0:
                return i
            depth -= 1
        elif c == "," and depth == 0:
            return i
        i += 1
    return None


def branches(expr):
    """The values an expression can take: both sides of a ternary, and grouping parentheses
    removed. None for `??`, whose sides can differ in type."""
    expr = expr.strip()
    while expr.startswith("(") and first_argument_end(expr, 1) == len(expr) - 1:
        expr = expr[1:-1].strip()
    ternary = top_level_split(expr, " ? ")
    if ternary:
        sides = top_level_split(ternary[1], " : ")
        if sides is None:
            return None
        left, right = branches(sides[0]), branches(sides[1])
        return None if left is None or right is None else left + right
    if top_level_split(expr, " ?? "):
        return None
    return [expr]


def is_literal(expr):
    scanned = scan_literal(expr, 0) if expr.startswith('"') and not expr.startswith('"""') else None
    return scanned is not None and scanned[1] == len(expr)


def is_localized_call(expr):
    """KroutonL10n.tr(…), String(localized: …) and the like, as the whole expression."""
    match = LOCALIZED_CALLS.match(expr)
    if not match:
        return False
    open_paren = expr.find("(", match.start())
    return open_paren >= 0 and first_argument_end(expr, open_paren + 1) is not None and \
        skip_interpolation(expr, open_paren + 1) == len(expr)


def localized_kinds():
    """Per file and for the package, the types each name is declared with."""
    package, per_file = {}, {}
    for path in SOURCES.rglob("*.swift"):
        text = path.read_text(encoding="utf-8")
        local = per_file.setdefault(path, {})
        for name, kind in DECL.findall(text) + FUNC.findall(text) + PARAMETER.findall(text):
            local.setdefault(name, Counter())[kind] += 1
            package.setdefault(name, Counter())[kind] += 1
    return per_file, package


def is_localized_value(expr, local, package):
    """A name, property or call declared only as LocalizedStringKey, LocalizedStringResource
    or AttributedString, in its own file if it is declared there."""
    name = re.fullmatch(r"(?:[\w$]+(?:\(\))?[?!]?\.)*(\w+)(?:\([^()]*\))?", expr)
    if not name:
        return False
    kinds = local.get(name.group(1)) or package.get(name.group(1))
    return bool(kinds) and set(kinds) <= LOCALIZED_TYPES


def unlocalized_text_calls():
    """Text(x), Label(x, …), Button(x, …) and Picker(x, …) where x is a String the catalog
    never sees. Accepted: a labelled first argument (Text(verbatim:), Button(action:)), a literal
    (or a ternary of literals), KroutonL10n.tr and other localized calls (or a ternary of
    them), Text(value, format:) and Text(date, style:), values declared as LocalizedStringKey,
    LocalizedStringResource or AttributedString, and lines ending in the escape hatch."""
    per_file, package = localized_kinds()
    hits = []
    for path in sorted(SOURCES.rglob("*.swift")):
        text = path.read_text(encoding="utf-8")
        for match in TEXT_CALL.finditer(text):
            line_start = text.rfind("\n", 0, match.start()) + 1
            line_end = text.find("\n", match.start())
            if text[line_start:match.start()].lstrip().startswith("//") or \
                    ESCAPE_HATCH in text[line_start:line_end if line_end >= 0 else None]:
                continue
            end = first_argument_end(text, match.end())
            if end is None:
                continue
            argument = " ".join(text[match.end():end].split())
            if not argument or re.match(r"\w+\s*:", argument):
                continue
            if re.match(r",\s*(?:format|style):", text[end:end + 40]):
                continue
            values = branches(argument)
            if values and (all(is_literal(v) for v in values) or all(is_localized_call(v) for v in values)):
                continue
            if values and len(values) == 1 and is_localized_value(values[0], per_file.get(path, {}), package):
                continue
            line = text.count("\n", 0, match.start()) + 1
            hits.append(f"{path.relative_to(ROOT).as_posix()}:{line}: {match.group(1)}({argument[:70]})")
    return hits


def compiler_format_keys(folder):
    """Format keys swiftc's -emit-localized-strings wrote for the app's sources."""
    keys = {}
    for path in Path(folder).rglob("*.stringsdata"):
        data = json.loads(path.read_text(encoding="utf-8"))
        source = data.get("source", "")
        if "/Sources/KroutonApp/" not in source:
            continue
        for table, entries in data.get("tables", {}).items():
            for entry in entries:
                key = entry.get("key", "")
                if table == "Localizable" and SPECIFIER.search(key.replace("%%", "")):
                    keys.setdefault(key, source.split("/Sources/", 1)[-1])
    return keys


def load_catalog():
    if CATALOG.exists():
        return json.loads(CATALOG.read_text(encoding="utf-8"))
    return {"sourceLanguage": "en", "strings": {}, "version": "1.0"}


def merged(catalog, found):
    old = catalog.get("strings", {})
    strings = {}
    for key in found:
        entry = dict(old.get(key, {}))
        entry.pop("extractionState", None)
        strings[key] = entry
    for key, entry in old.items():
        if key not in found and entry.get("localizations"):
            strings[key] = dict(entry, extractionState="stale")
    catalog["strings"] = dict(sorted(strings.items(), key=lambda kv: kv[0].lower()))
    return catalog


def dump(catalog):
    return json.dumps(catalog, ensure_ascii=False, indent=2, sort_keys=False) + "\n"


def main():
    found = strings_in_code()
    catalog = load_catalog()
    if "--check" in sys.argv:
        missing = sorted(k for k in found if k not in catalog.get("strings", {}))
        if missing:
            print(f"Localizable.xcstrings is missing {len(missing)} strings, e.g.:")
            for key in missing[:10]:
                print(f"  {key!r}  ({found[key]})")
            print("Run python3 Scripts/extract-strings.py and commit the catalog.")
            sys.exit(1)
        interpolated = interpolated_tr_calls()
        if interpolated:
            print(f"{len(interpolated)} KroutonL10n.tr calls interpolate into the key, so they never match one:")
            for where in interpolated:
                print(f"  {where}")
            print('Use String(format: KroutonL10n.tr("… %@ …"), value) instead.')
            sys.exit(1)
        unlocalized = unlocalized_text_calls()
        if unlocalized:
            print(f"{len(unlocalized)} Text, Label, Button or Picker calls show a String the catalog never sees:")
            for where in unlocalized:
                print(f"  {where}")
            print("Use Text(verbatim: …), Label(verbatim: …, systemImage:) or Button(verbatim: …) for data and "
                  'text already localized, and a literal or KroutonL10n.tr("…") for interface text. '
                  "See the top of Scripts/extract-strings.py.")
            sys.exit(1)
        print(f"Localizable.xcstrings has all {len(found)} interface strings")
        if "--compiler-strings" in sys.argv:
            folder = sys.argv[sys.argv.index("--compiler-strings") + 1]
            compiled = compiler_format_keys(folder)
            wrong = sorted(k for k in compiled if k not in catalog.get("strings", {}))
            if not compiled:
                print(f"No .stringsdata for Sources/KroutonApp in {folder}; was the app built with -emit-localized-strings?")
                sys.exit(1)
            if wrong:
                print(f"swiftc looks up {len(wrong)} format keys the catalog doesn't have:")
                for key in wrong:
                    print(f"  {key!r}  ({compiled[key]})")
                print("The script guessed a different specifier; fix value_type() or SPECIFIERS in Scripts/extract-strings.py.")
                sys.exit(1)
            print(f"and all {len(compiled)} format keys swiftc looks up")
        return
    CATALOG.write_text(dump(merged(catalog, found)), encoding="utf-8")
    translated = sum(1 for e in catalog["strings"].values() if e.get("localizations"))
    print(f"{len(catalog['strings'])} strings in the catalog, {translated} with translations")


if __name__ == "__main__":
    main()
