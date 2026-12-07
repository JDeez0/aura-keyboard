#!/usr/bin/env python3
"""
lint_text.py — whitespace, encoding and JSON hygiene, stdlib only.

This is the enforcement half of .editorconfig. EditorConfig is honoured by
editors, which means it is honoured by contributors who have the plugin and
ignored by everyone else, including CI. These checks are the part that fails a
build.

Deliberately narrow. It checks things that are unambiguously wrong and cheap to
fix, and it does NOT reformat code — there is no stdlib formatter, and a
half-formatter that disagrees with whatever the team eventually adopts is worse
than none.

CHECKS
  T001  CRLF line ending
  T002  trailing whitespace
  T003  file does not end with exactly one newline
  T004  tab used for indentation in a space-indented language
  T005  non-UTF-8 bytes
  T006  invalid JSON
  T007  line longer than the configured limit (Python/Swift only)

EXIT CODES
  0 clean   1 findings   2 invocation error
"""

from __future__ import annotations

import argparse
import json
import os
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

SKIP_DIRS = {".git", ".venv", ".mlvenv", "venv", "__pycache__", "node_modules",
             "DerivedData", "build", ".build", "Pods", "xcuserdata"}

SPACE_INDENTED = {".py", ".swift", ".yml", ".yaml", ".json", ".md", ".sh"}
CHECKED = SPACE_INDENTED | {".txt", ".cfg", ".toml", ".editorconfig",
                            ".gitattributes", ".entitlements", ".plist"}

# Off by default. SwiftLint owns line length for Swift (see .swiftlint.yml),
# and imposing a column limit on Python that no formatter enforces is
# bikeshedding that produces churn rather than clarity. Available via
# --line-length for anyone who wants to audit.
LINE_LIMITS = {".py": 100, ".swift": 120}

# Fixtures contain deliberately odd content; the guard's own tests own them.
SKIP_FILES = {"scripts/tests/fixtures/pg005_secrets.txt"}

# Machine-written files. `json.dump` does not emit a trailing newline, and
# demanding one means patching every emitter to satisfy a linter — the tail
# wagging the dog. Archived docs are frozen historical records.
SKIP_GLOBS = (
    "classifier/models/",
    "app-host/keyboards/ios/nb_v0.json",
    "classifier/data/",
)


def should_skip(rel: str) -> bool:
    """Single source of truth for exclusions.

    Both the repo walker and scripts/preflight.sh (which checks staged files
    one at a time) route through this. They used to disagree: preflight called
    check() directly and so flagged archived docs that `make lint` skipped,
    which meant the pre-commit hook blocked commits CI would have accepted.
    A hook that is stricter than CI gets bypassed, and then it is not a hook.
    """
    rel = rel.replace(os.sep, "/")
    if rel in SKIP_FILES:
        return True
    if any(rel.startswith(g) or rel == g for g in SKIP_GLOBS):
        return True
    if "/archive/" in f"/{rel}":
        return True
    if any(part in SKIP_DIRS for part in rel.split("/")):
        return True
    return False


def is_checked(name: str) -> bool:
    ext = os.path.splitext(name)[1].lower()
    return ext in CHECKED or os.path.basename(name) in (".editorconfig",
                                                        ".gitattributes")


def iter_files(root):
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for fn in sorted(filenames):
            path = os.path.join(dirpath, fn)
            rel = os.path.relpath(path, REPO_ROOT).replace(os.sep, "/")
            if should_skip(rel) or not is_checked(fn):
                continue
            yield rel, path


CHECK_LINE_LENGTH = False


def check(rel, path):
    out = []
    ext = os.path.splitext(path)[1].lower()
    with open(path, "rb") as fh:
        data = fh.read()
    if not data:
        return out

    try:
        text = data.decode("utf-8")
    except UnicodeDecodeError as exc:
        return [(rel, 1, "T005", f"not valid UTF-8: {exc}")]

    if b"\r\n" in data:
        out.append((rel, 1, "T001", "CRLF line endings; the repo is LF-only "
                                    "(see .gitattributes)"))
    if not data.endswith(b"\n"):
        out.append((rel, text.count("\n") + 1, "T003", "no newline at end of file"))
    elif data.endswith(b"\n\n"):
        out.append((rel, text.count("\n"), "T003", "blank line(s) at end of file"))

    limit = LINE_LIMITS.get(ext) if CHECK_LINE_LENGTH else None
    for i, line in enumerate(text.split("\n"), start=1):
        if line != line.rstrip():
            out.append((rel, i, "T002", "trailing whitespace"))
        if ext in SPACE_INDENTED:
            indent = line[: len(line) - len(line.lstrip())]
            if "\t" in indent:
                out.append((rel, i, "T004", "tab used for indentation"))
        if limit and len(line) > limit:
            out.append((rel, i, "T007", f"line is {len(line)} chars (limit {limit})"))

    if ext == ".json":
        try:
            json.loads(text)
        except ValueError as exc:
            out.append((rel, getattr(exc, "lineno", 1), "T006",
                        f"invalid JSON: {exc.msg}"))
    return out


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="lint_text.py")
    p.add_argument("root", nargs="?", default=REPO_ROOT)
    p.add_argument("--format", choices=("text", "github"), default="text")
    p.add_argument("--line-length", action="store_true",
                   help="also check line length (off by default; SwiftLint "
                        "owns this for Swift)")
    args = p.parse_args(argv)

    global CHECK_LINE_LENGTH
    CHECK_LINE_LENGTH = args.line_length

    if not os.path.isdir(args.root):
        print(f"lint-text: no such directory {args.root}", file=sys.stderr)
        return 2

    findings, n = [], 0
    for rel, path in iter_files(args.root):
        n += 1
        findings.extend(check(rel, path))

    # Collapse runs of the same code in the same file so a file with 200
    # trailing-whitespace lines produces one actionable line, not 200.
    shown, seen = [], {}
    for rel, line, code, msg in findings:
        key = (rel, code)
        seen[key] = seen.get(key, 0) + 1
        if seen[key] <= 3:
            shown.append((rel, line, code, msg))

    for rel, line, code, msg in shown:
        if args.format == "github":
            print(f"::error file={rel},line={line},title={code}::{msg}")
        else:
            print(f"{rel}:{line}: {code} {msg}")
    for (rel, code), count in sorted(seen.items()):
        if count > 3:
            print(f"{rel}: {code} x{count} ({count - 3} more not shown)")

    print(f"lint-text: {n} files checked, {len(findings)} finding(s)")
    return 1 if findings else 0


if __name__ == "__main__":
    sys.exit(main())
