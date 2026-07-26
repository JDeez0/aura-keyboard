#!/usr/bin/env python3
"""Regenerate the Swift and Kotlin crisis-term arrays from the authored list.

`classifier/data/crisis_terms.txt` is the single source of truth for the crisis
lexicon. Two ports embed it as a literal array, because neither can read a file
at the point it is needed:

  * `Shared/AuraSafetyKit/CrisisLexicon.swift`
  * `android/app/core/src/main/kotlin/com/jasper/aura/core/safety/CrisisLexicon.kt`

Both were previously hand-copied. Both have a drift test that catches a mismatch
*after* someone has already shipped the edit to one file and forgotten the other;
this script closes the loop by making the copy mechanical.

WHAT IT TOUCHES
---------------
Only the lines strictly between `GENERATED-TERMS-START` and `GENERATED-TERMS-END`
in each target. Everything else in both files — the header essay, the matcher,
the normaliser, the tests' entry points — is left byte-for-byte alone. If either
marker is missing or out of order the script refuses to write anything rather
than guessing where the block is.

USAGE
-----
    python3 scripts/generate_crisis_lexicons.py           # write both files
    python3 scripts/generate_crisis_lexicons.py --check    # CI: exit 1 on drift

Stdlib only, Python 3.9+. No third-party dependencies exist in this repo and
none may be introduced (see the environment notes in CONTRIBUTING.md).

NOT A REVIEW GATE. This script makes the three copies agree. It says nothing
about whether a term *belongs* on the list — that judgement lives in the .txt's
own header (principles P1-P3, the exclusions, the known false matches) and is a
human decision that still has not been through counsel.
"""

from __future__ import annotations

import argparse
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

SOURCE = os.path.join(REPO_ROOT, "classifier", "data", "crisis_terms.txt")

SWIFT_TARGET = os.path.join(REPO_ROOT, "Shared", "AuraSafetyKit", "CrisisLexicon.swift")
KOTLIN_TARGET = os.path.join(
    REPO_ROOT, "android", "app", "core", "src", "main", "kotlin",
    "com", "jasper", "aura", "core", "safety", "CrisisLexicon.kt",
)

START_MARKER = "GENERATED-TERMS-START"
END_MARKER = "GENERATED-TERMS-END"

# A marker line is a *bare* comment holding nothing but the token. Requiring the
# whole line to match is what lets the banner underneath the START marker mention
# `GENERATED-TERMS-END` in prose without the script mistaking it for the end of
# the block — which it did on the first run of this script.
MARKER_RE = re.compile(r"^\s*(?://|#)\s*(GENERATED-TERMS-(?:START|END))\s*$")

# `# --- Section title -----------------------------------------` in the .txt.
SECTION_RE = re.compile(r"^#\s*-{2,}\s*(.*?)\s*-*\s*$")


class GeneratorError(Exception):
    """Anything that means "refuse to write" rather than "write something odd"."""


# ---------------------------------------------------------------------------
# Parse
# ---------------------------------------------------------------------------

def parse_source(path: str):
    """Return the authored list as an ordered list of ('section', title) and
    ('term', text) tuples.

    Section headers are carried through because both ports already reproduce
    them as `//` comments, and a 99-entry array with no structure is unreadable
    in review — which is exactly when this list most needs to be readable.

    Ordinary prose comments (the file's long header, the per-section rationale)
    are dropped: they are the authored file's own argument for itself and belong
    there, not duplicated into two more languages.
    """
    with open(path, encoding="utf-8") as handle:
        raw = handle.read()

    items = []
    seen = set()
    for lineno, line in enumerate(raw.split("\n"), start=1):
        stripped = line.strip()
        if not stripped:
            continue
        if stripped.startswith("#"):
            match = SECTION_RE.match(stripped)
            # A section header is `# --- Title ---...`. Everything else starting
            # with `#` is prose and is skipped. A `# ===` banner also matches
            # `-{2,}`? No: the character class is a hyphen, so it does not.
            if match and match.group(1):
                items.append(("section", match.group(1)))
            continue

        if stripped in seen:
            raise GeneratorError(
                f"{path}:{lineno}: duplicate term {stripped!r}. The drift tests "
                f"assert uniqueness; fix the authored file."
            )
        seen.add(stripped)
        items.append(("term", stripped))

    terms = [value for kind, value in items if kind == "term"]
    if not terms:
        raise GeneratorError(f"{path}: parsed zero terms — refusing to empty the lexicon.")
    return items, terms


# ---------------------------------------------------------------------------
# Escape
# ---------------------------------------------------------------------------

def _assert_plain(term: str) -> None:
    """Every authored term today is printable ASCII with no quoting hazards.

    Rather than silently emitting an escape sequence whose Swift and Kotlin
    spellings differ, refuse. A term that needs escaping is a term someone should
    look at: the matcher normalises curly apostrophes and hyphens away anyway
    (`CrisisTextNormalizer`), so a literal `\\` or `"` in the source list is far
    more likely a typo than an intention.
    """
    for char in term:
        if not (32 <= ord(char) < 127):
            raise GeneratorError(
                f"term {term!r} contains a non-printable-ASCII character "
                f"U+{ord(char):04X}. The normaliser folds curly punctuation, so "
                f"write the plain ASCII form in crisis_terms.txt."
            )
    for char in '"\\$':
        if char in term:
            raise GeneratorError(
                f"term {term!r} contains {char!r}, which needs language-specific "
                f"escaping. Escaping is deliberately not implemented — decide "
                f"whether the term is really meant to contain it."
            )


# ---------------------------------------------------------------------------
# Render
# ---------------------------------------------------------------------------

def _banner(indent: str):
    """The "do not hand-edit" comment that sits under the START marker.

    Generated rather than preserved-in-place. The first cut of this script tried
    to keep whatever `//` lines already followed the marker, which silently ate
    Swift's `///` doc comment (a `///` line also starts with `//`) and duplicated
    it on every run. Emitting the banner removes the ambiguity entirely.
    """
    return [
        f"{indent}// Everything between this marker and GENERATED-TERMS-END is emitted by",
        f"{indent}// `scripts/generate_crisis_lexicons.py` from `classifier/data/crisis_terms.txt`.",
        f"{indent}// Do not hand-edit: `generate_crisis_lexicons.py --check` fails CI on drift.",
    ]


def render_swift(items) -> str:
    """The Swift block, including its doc comment. Indented to `struct` body depth.

    Layout matches what was hand-written before this script existed: a blank line
    before every section comment, including the first (so the array opens with
    air rather than a wall of strings).
    """
    out = _banner("    ") + [
        "    /// Verbatim from `classifier/data/crisis_terms.txt`, in file order.",
        "    /// **Do not edit here alone** — see the sync note in the file header.",
        "    public static let authoredTerms: [String] = [",
    ]
    for kind, value in items:
        if kind == "section":
            out.append("")
            out.append(f"        // {value}")
        else:
            _assert_plain(value)
            out.append(f'        "{value}",')
    out.append("    ]")
    return "\n".join(out)


def render_kotlin(items) -> str:
    """The Kotlin block, including its KDoc. Indented to `companion object` depth.

    Two deliberate differences from the Swift rendering, both preserving what the
    files already contained so this script's first run is a no-op:
      * no blank line between `listOf(` and the first section comment;
      * the elements sit at the same indent as `val`, not one level deeper —
        ktlint's continuation rule is not enforced on this module and rewrapping
        99 lines would bury the real diff the next time a term changes.
    """
    out = _banner("        ") + [
        "        /**",
        "         * Verbatim from `classifier/data/crisis_terms.txt`, in file order, section comments",
        "         * preserved. **Do not edit here alone** — see the sync note in the class header.",
        "         */",
        "        val authoredTerms: List<String> = listOf(",
    ]
    first = True
    for kind, value in items:
        if kind == "section":
            if not first:
                out.append("")
            out.append(f"        // {value}")
        else:
            _assert_plain(value)
            out.append(f'        "{value}",')
        first = False
    out.append("        )")
    return "\n".join(out)


# ---------------------------------------------------------------------------
# Splice
# ---------------------------------------------------------------------------

def splice(path: str, block: str) -> str:
    """Return `path`'s full contents with the marked region replaced by `block`.

    The marker lines themselves are kept. Everything between them is discarded,
    so the marker comments must sit *outside* anything that has to stay.
    """
    with open(path, encoding="utf-8") as handle:
        contents = handle.read()

    lines = contents.split("\n")
    marked = [(i, MARKER_RE.match(line)) for i, line in enumerate(lines)]
    starts = [i for i, m in marked if m and m.group(1) == START_MARKER]
    ends = [i for i, m in marked if m and m.group(1) == END_MARKER]

    if len(starts) != 1 or len(ends) != 1:
        raise GeneratorError(
            f"{path}: expected exactly one {START_MARKER} and one {END_MARKER}; "
            f"found {len(starts)} and {len(ends)}."
        )
    start, end = starts[0], ends[0]
    if end <= start:
        raise GeneratorError(f"{path}: {END_MARKER} appears before {START_MARKER}.")

    # Everything strictly between the two marker lines is replaced, banner
    # comment included — see `_banner`. Nothing inside the region is preserved,
    # which is the property that makes this idempotent.
    rebuilt = lines[: start + 1] + block.split("\n") + lines[end:]
    return "\n".join(rebuilt)


# ---------------------------------------------------------------------------
# Entry point
# ---------------------------------------------------------------------------

def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument(
        "--check",
        action="store_true",
        help="do not write; exit 1 if regenerating would change either file",
    )
    args = parser.parse_args(argv)

    try:
        items, terms = parse_source(SOURCE)
        plan = [
            (SWIFT_TARGET, splice(SWIFT_TARGET, render_swift(items))),
            (KOTLIN_TARGET, splice(KOTLIN_TARGET, render_kotlin(items))),
        ]
    except GeneratorError as error:
        print(f"error: {error}", file=sys.stderr)
        return 2

    sections = sum(1 for kind, _ in items if kind == "section")
    print(f"[source] {os.path.relpath(SOURCE, REPO_ROOT)}: "
          f"{len(terms)} terms in {sections} sections")

    drifted = []
    for path, generated in plan:
        with open(path, encoding="utf-8") as handle:
            current = handle.read()
        rel = os.path.relpath(path, REPO_ROOT)
        if current == generated:
            print(f"[ok]     {rel}: up to date")
            continue
        drifted.append((path, rel, generated))
        if args.check:
            # Report where, not just that. A whole-file diff is noise when the
            # block is 110 lines long and one term moved.
            for lineno, (before, after) in enumerate(
                zip(current.split("\n"), generated.split("\n")), start=1
            ):
                if before != after:
                    print(f"[drift]  {rel}:{lineno}")
                    print(f"           have: {before!r}")
                    print(f"           want: {after!r}")
                    break
            else:
                print(f"[drift]  {rel}: differs in length only")

    if args.check:
        if drifted:
            print(f"\nRESULT: DRIFT ({len(drifted)} file(s) out of date). "
                  f"Run scripts/generate_crisis_lexicons.py to fix.")
            return 1
        print("\nRESULT: NO DRIFT")
        return 0

    for path, rel, generated in drifted:
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(generated)
        print(f"[wrote]  {rel}")

    print(f"\nRESULT: {len(drifted)} file(s) written, "
          f"{len(plan) - len(drifted)} already current")
    return 0


if __name__ == "__main__":
    sys.exit(main())
