#!/usr/bin/env python3
"""
check_docs_links.py — find markdown links and prose file references that point
at files which do not exist.

TWO CLASSES OF PROBLEM, TREATED DIFFERENTLY ON PURPOSE

  Broken markdown link   `[the scope doc](../planning/00-v1-scope.md)`
      Navigation. Annoying, but a reader can recover. During a docs
      reorganisation these break in bulk and briefly, so by default these are
      REPORTED and do not fail the build. `--links-strict` promotes them.

  Missing file reference  "see `planning/07-phase1-tasks-v2.md` §3"
      A factual claim inside the prose that a file exists. This repo is ~95%
      planning docs whose whole value is being accurate about the state of the
      code, and three competing build plans already cite each other's stale
      paths. A doc asserting a file that is not there is wrong, not merely
      inconvenient, so these FAIL by default.

  Broken anchor          `[§F](00-v1-scope.md#f-the-scope-check-rule)`
      Reported, never fatal — heading slugs are renderer-specific.

EXIT CODES
  0  no fatal findings
  1  fatal findings (missing file references, or broken links under --strict)
  2  invocation error
"""

from __future__ import annotations

import argparse
import os
import re
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

SKIP_DIRS = {".git", ".venv", ".mlvenv", "venv", "__pycache__", "node_modules",
             "DerivedData", "build", ".build", "Pods"}

# [text](target)  — target may carry a #fragment or a "title"
MD_LINK_RE = re.compile(r"\[(?P<text>[^\]\n]*)\]\((?P<target>[^)\s]+)(?:\s+\"[^\"]*\")?\)")

# `some/path/file.ext` in backticks — a prose claim that a file exists.
BACKTICK_PATH_RE = re.compile(
    r"`(?P<path>[A-Za-z0-9_.\-]+(?:/[A-Za-z0-9_.\-]+)+"
    r"\.(?:md|py|swift|json|jsonl|yml|yaml|sh|txt|plist|entitlements|xcodeproj))`"
)

EXTERNAL_RE = re.compile(r"^(?:https?:|mailto:|tel:|ftp:|#|data:)")

# Paths that are legitimately referenced before they exist.
#
# Two kinds:
#   * build artefacts that only exist on a Mac (no Xcode project in the repo
#     yet — see the ISSUES section of the CI report);
#   * PLANNED OUTPUTS: the phase-gate docs instruct an engineer to write their
#     results to a specific path. "Record the bias audit in
#     `notes/bias-audit.md`" is an instruction, not a claim that the file is
#     already there. Flagging those would make the gates unwriteable.
#
# Anything added here should be a path some doc *tells you to create*.
PLANNED_PREFIXES = (
    "app-host/ios/AuraHost.xcodeproj",
    "AuraKeyboard/KeyboardViewController.swift",  # spike step 4 tells you to write it (claims are matched unresolved, see :156)
    "scripts/tests/fixtures/pg002_trigram_hash.swift",  # PG002 regression fixture the audit tells you to add
    "app-host/ios/AuraKeyboard.xcodeproj",
    "notes/bias-audit.md",
    "notes/battery-results.md",
    "notes/spike-1-results.md",
    "notes/spike-2-results.md",
)


def slugify(heading: str) -> str:
    s = heading.strip().lower()
    s = re.sub(r"[^\w\s-]", "", s)
    return re.sub(r"[\s_]+", "-", s).strip("-")


def headings_of(path: str) -> set:
    out = set()
    try:
        with open(path, "r", encoding="utf-8") as fh:
            for line in fh:
                m = re.match(r"^#{1,6}\s+(.*)$", line)
                if m:
                    out.add(slugify(m.group(1)))
    except OSError:
        pass
    return out


def markdown_files(root: str) -> list:
    out = []
    for dirpath, dirnames, filenames in os.walk(root):
        dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
        for fn in filenames:
            if fn.endswith(".md"):
                out.append(os.path.join(dirpath, fn))
    return sorted(out)


def strip_code_blocks(text: str) -> list:
    """Return lines with fenced code-block contents blanked out, preserving
    line numbering. Examples inside ``` fences are illustrations, not claims."""
    lines = text.split("\n")
    out, in_fence = [], False
    for line in lines:
        if re.match(r"^\s*(```|~~~)", line):
            in_fence = not in_fence
            out.append("")
            continue
        out.append("" if in_fence else line)
    return out


def check_file(path: str, repo_root: str):
    rel = os.path.relpath(path, repo_root)
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        raw = fh.read()
    lines = strip_code_blocks(raw)
    here = os.path.dirname(path)
    findings = []

    for lineno, line in enumerate(lines, start=1):
        for m in MD_LINK_RE.finditer(line):
            target = m.group("target").strip()
            if EXTERNAL_RE.match(target):
                continue
            frag = ""
            if "#" in target:
                target, frag = target.split("#", 1)
            if not target:
                continue
            target = target.replace("%20", " ")
            resolved = os.path.normpath(os.path.join(here, target))
            if any(os.path.relpath(resolved, repo_root).startswith(p)
                   for p in PLANNED_PREFIXES):
                continue
            if not os.path.exists(resolved):
                findings.append(("link", lineno, rel,
                                 f"link [{m.group('text')}]({m.group('target')}) "
                                 f"-> {os.path.relpath(resolved, repo_root)} "
                                 f"does not exist"))
            elif frag and resolved.endswith(".md"):
                if slugify(frag) not in headings_of(resolved):
                    findings.append(("anchor", lineno, rel,
                                     f"anchor #{frag} not found in "
                                     f"{os.path.relpath(resolved, repo_root)}"))

        for m in BACKTICK_PATH_RE.finditer(line):
            claim = m.group("path")
            if EXTERNAL_RE.match(claim):
                continue
            if any(claim.startswith(p) for p in PLANNED_PREFIXES):
                continue
            # Resolve against the repo root, the containing directory, and
            # every ancestor in between. A README inside classifier/tests/
            # that says `models/nb_v0.json` means classifier/models/nb_v0.json;
            # demanding a fully-qualified path in every mention would be
            # pedantry that gets the check switched off.
            candidates = [os.path.normpath(os.path.join(repo_root, claim))]
            probe = here
            while True:
                candidates.append(os.path.normpath(os.path.join(probe, claim)))
                if os.path.normpath(probe) == os.path.normpath(repo_root):
                    break
                parent = os.path.dirname(probe)
                if parent == probe:
                    break
                probe = parent
            if not any(os.path.exists(c) for c in candidates):
                findings.append(("ref", lineno, rel,
                                 f"prose references `{claim}`, which does not "
                                 f"exist at the repo root or relative to this "
                                 f"file"))
    return findings


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="check_docs_links.py")
    p.add_argument("root", nargs="?", default=REPO_ROOT)
    p.add_argument("--links-strict", action="store_true",
                   help="treat broken markdown links as fatal too")
    p.add_argument("--no-fail", action="store_true",
                   help="report everything, always exit 0")
    p.add_argument("--include-archive", action="store_true",
                   help="also enforce inside **/archive/** (off by default: "
                        "archived docs describe a past state on purpose)")
    p.add_argument("--format", choices=("text", "github"), default="text")
    args = p.parse_args(argv)

    root = os.path.abspath(args.root)
    if not os.path.isdir(root):
        print(f"check-docs-links: no such directory {root}", file=sys.stderr)
        return 2

    all_findings = []
    files = markdown_files(root)
    for path in files:
        all_findings.extend(check_file(path, REPO_ROOT))

    # Archived docs are historical records. They describe the repo as it was,
    # so their references to since-deleted files are correct-as-history, not
    # rot. Failing on them would mean either rewriting history or never
    # archiving anything.
    def archived(rel):
        return not args.include_archive and (
            "/archive/" in f"/{rel}" or rel.startswith("archive/")
        )

    buckets = {"ref": [], "link": [], "anchor": []}
    archived_count = 0
    for kind, lineno, rel, msg in all_findings:
        if archived(rel):
            archived_count += 1
            continue
        buckets[kind].append((rel, lineno, msg))

    titles = {
        "ref": "MISSING FILE REFERENCES (fatal — a doc claims a file exists and it does not)",
        "link": "BROKEN LINKS" + ("" if args.links_strict else " (reported, not fatal)"),
        "anchor": "BROKEN ANCHORS (reported, not fatal)",
    }
    for kind in ("ref", "link", "anchor"):
        items = buckets[kind]
        if not items:
            continue
        print(f"\n{titles[kind]}  [{len(items)}]")
        for rel, lineno, msg in sorted(items):
            if args.format == "github":
                level = "error" if (kind == "ref" or (kind == "link" and args.links_strict)) else "warning"
                print(f"::{level} file={rel},line={lineno}::{msg}")
            else:
                print(f"  {rel}:{lineno}: {msg}")

    fatal = len(buckets["ref"]) + (len(buckets["link"]) if args.links_strict else 0)
    print(f"\ncheck-docs-links: {len(files)} markdown files; "
          f"{len(buckets['ref'])} missing refs, {len(buckets['link'])} broken links, "
          f"{len(buckets['anchor'])} broken anchors"
          + (f"; {archived_count} suppressed under **/archive/**"
             if archived_count else ""))

    if args.no_fail:
        return 0
    return 1 if fatal else 0


if __name__ == "__main__":
    sys.exit(main())
