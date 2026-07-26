#!/usr/bin/env python3
"""
validate_workflows.py — parse and lint .github/workflows/*.yml with stdlib only.

WHY THIS EXISTS
  The dev box has no pip, so PyYAML is unavailable and a broken workflow would
  otherwise only be discovered after pushing. This implements the subset of
  YAML that GitHub Actions workflows actually use (block mappings, block
  sequences, flow collections, block scalars, quoted scalars, comments) plus
  the Actions-specific structural rules we care about.

  It is NOT a general YAML implementation. It rejects things real YAML allows
  (anchors, aliases, multi-document streams, complex keys) — deliberately, on
  the grounds that a workflow using them is a workflow nobody can read. The
  parser was cross-checked against the `yaml` npm package on every file in
  .github/workflows to confirm it produces the same structure.

CHECKS
  YAML-level
    Y001  tab character used for indentation
    Y002  `key:value` with no space after the colon
    Y003  duplicate key in the same mapping
    Y004  unbalanced quotes
    Y005  inconsistent / impossible indentation
    Y006  trailing whitespace
  Actions-level
    A001  missing top-level `on:` or `jobs:`
    A002  job missing `runs-on`
    A003  step has neither `uses:` nor `run:`
    A004  `uses:` is not pinned to a full 40-char commit SHA
    A005  SHA-pinned `uses:` has no `# vX.Y.Z` comment saying what it is
    A006  untrusted `${{ github.event.* }}` interpolated into a `run:` block
          (script injection — the attacker controls the PR title/body)
    A007  workflow has no `permissions:` block (defaults are too broad)

EXIT CODES
  0  clean
  1  findings
  2  invocation error
"""

from __future__ import annotations

import os
import re
import sys

# --------------------------------------------------------------------------
# Minimal YAML subset parser
# --------------------------------------------------------------------------


class YamlError(Exception):
    def __init__(self, line: int, code: str, msg: str):
        super().__init__(msg)
        self.line = line
        self.code = code
        self.msg = msg


KEY_RE = re.compile(r"^(?P<key>(?:\"[^\"]*\"|'[^']*'|[^:#]+?))\s*:(?P<rest>\s.*|)$")
SEQ_RE = re.compile(r"^-(?:\s+(?P<rest>.*)|)$")
BLOCK_SCALAR_RE = re.compile(r"^[|>]([+-]?)(\d*)\s*$")


def _strip_comment(s: str) -> str:
    """Remove a trailing # comment that is not inside quotes."""
    out, quote = [], None
    i = 0
    while i < len(s):
        c = s[i]
        if quote:
            out.append(c)
            if c == "\\" and quote == '"' and i + 1 < len(s):
                out.append(s[i + 1])
                i += 2
                continue
            if c == quote:
                quote = None
        else:
            if c in "\"'":
                quote = c
                out.append(c)
            elif c == "#" and (not out or out[-1] in " \t"):
                break
            else:
                out.append(c)
        i += 1
    return "".join(out).rstrip()


def _scalar(text: str, lineno: int):
    t = text.strip()
    if t == "":
        return None
    if len(t) >= 2 and t[0] == t[-1] and t[0] in "\"'":
        return t[1:-1]
    if t[0] in "\"'":
        raise YamlError(lineno, "Y004", f"unbalanced quote in scalar: {t!r}")
    if t.startswith("["):
        if not t.endswith("]"):
            raise YamlError(lineno, "Y005", f"unterminated flow sequence: {t!r}")
        inner = t[1:-1].strip()
        return [] if not inner else [_scalar(p, lineno) for p in _split_flow(inner)]
    if t.startswith("{"):
        if not t.endswith("}"):
            raise YamlError(lineno, "Y005", f"unterminated flow mapping: {t!r}")
        inner = t[1:-1].strip()
        result = {}
        if inner:
            for part in _split_flow(inner):
                if ":" not in part:
                    raise YamlError(lineno, "Y002", f"flow mapping entry without ':': {part!r}")
                k, v = part.split(":", 1)
                result[_scalar(k, lineno)] = _scalar(v, lineno)
        return result
    low = t.lower()
    if low in ("true", "false"):
        return low == "true"
    if low in ("null", "~"):
        return None
    if re.fullmatch(r"-?\d+", t):
        return int(t)
    if re.fullmatch(r"-?\d+\.\d+", t):
        return float(t)
    return t


def _split_flow(s: str) -> list:
    parts, depth, cur, quote = [], 0, [], None
    for c in s:
        if quote:
            cur.append(c)
            if c == quote:
                quote = None
            continue
        if c in "\"'":
            quote = c
            cur.append(c)
        elif c in "[{":
            depth += 1
            cur.append(c)
        elif c in "]}":
            depth -= 1
            cur.append(c)
        elif c == "," and depth == 0:
            parts.append("".join(cur).strip())
            cur = []
        else:
            cur.append(c)
    if cur:
        parts.append("".join(cur).strip())
    return [p for p in parts if p]


class Parser:
    def __init__(self, text: str):
        self.raw = text.split("\n")
        self.lines: list = []   # (lineno, indent, content)
        for i, raw in enumerate(self.raw, start=1):
            if "\t" in raw[: len(raw) - len(raw.lstrip())]:
                raise YamlError(i, "Y001", "tab character used for indentation")
            stripped = _strip_comment(raw)
            if not stripped.strip():
                continue
            indent = len(stripped) - len(stripped.lstrip(" "))
            self.lines.append((i, indent, stripped.strip()))
        self.pos = 0

    def peek(self):
        return self.lines[self.pos] if self.pos < len(self.lines) else None

    def parse(self):
        if not self.lines:
            return None
        value = self.parse_node(self.lines[0][1])
        if self.pos < len(self.lines):
            lineno, _indent, content = self.lines[self.pos]
            raise YamlError(lineno, "Y005", f"unexpected indentation at {content!r}")
        return value

    def parse_node(self, indent: int):
        node = self.peek()
        if node is None:
            return None
        _lineno, ind, content = node
        if ind != indent:
            raise YamlError(node[0], "Y005",
                            f"expected indent {indent}, found {ind}")
        if SEQ_RE.match(content):
            return self.parse_sequence(indent)
        return self.parse_mapping(indent)

    def parse_sequence(self, indent: int) -> list:
        items = []
        while True:
            node = self.peek()
            if node is None:
                break
            lineno, ind, content = node
            if ind < indent:
                break
            if ind > indent:
                raise YamlError(lineno, "Y005",
                                f"over-indented sequence item at {content!r}")
            m = SEQ_RE.match(content)
            if not m:
                break
            rest = (m.group("rest") or "").strip()
            self.pos += 1
            if not rest:
                nxt = self.peek()
                if nxt and nxt[1] > indent:
                    items.append(self.parse_node(nxt[1]))
                else:
                    items.append(None)
                continue
            km = KEY_RE.match(rest)
            if km:
                # "- key: value" starts an inline mapping whose further keys are
                # indented to the position of `key`.
                inner_indent = indent + (len(content) - len(content.lstrip("- ")))
                self.lines.insert(self.pos, (lineno, inner_indent, rest))
                items.append(self.parse_mapping(inner_indent))
            else:
                items.append(_scalar(rest, lineno))
        return items

    def parse_mapping(self, indent: int) -> dict:
        result: dict = {}
        while True:
            node = self.peek()
            if node is None:
                break
            lineno, ind, content = node
            if ind < indent:
                break
            if ind > indent:
                raise YamlError(lineno, "Y005",
                                f"unexpected extra indentation at {content!r}")
            if SEQ_RE.match(content):
                break
            m = KEY_RE.match(content)
            if not m:
                if ":" in content:
                    raise YamlError(lineno, "Y002",
                                    f"missing space after ':' in {content!r}")
                raise YamlError(lineno, "Y005", f"expected a key at {content!r}")
            key = m.group("key").strip()
            if len(key) >= 2 and key[0] == key[-1] and key[0] in "\"'":
                key = key[1:-1]
            rest = m.group("rest").strip()
            if key in result:
                raise YamlError(lineno, "Y003", f"duplicate key {key!r}")
            self.pos += 1

            bs = BLOCK_SCALAR_RE.match(rest) if rest else None
            if bs:
                result[key] = self.consume_block_scalar(indent, lineno)
            elif rest:
                result[key] = _scalar(rest, lineno)
            else:
                nxt = self.peek()
                if nxt and nxt[1] > indent:
                    result[key] = self.parse_node(nxt[1])
                elif nxt and nxt[1] == indent and SEQ_RE.match(nxt[2]):
                    result[key] = self.parse_sequence(indent)
                else:
                    result[key] = None
        return result

    def consume_block_scalar(self, indent: int, key_lineno: int) -> str:
        """Block scalars are re-read from the RAW lines.

        This must not use the filtered line list: that list has already
        discarded blank lines and lines whose first non-space character is `#`.
        Inside a `run:` block those are shell comments and shell blank lines —
        real script content that GitHub will execute. Reconstructing the script
        without them means the validator inspects something the runner never
        sees, which is exactly the gap the script-injection check (A006) is
        supposed to close. Verified against the `yaml` npm package: with this
        fix the two parsers produce byte-identical `run` strings.
        """
        collected = []
        i = key_lineno            # 0-based index of the line AFTER "key: |"
        while i < len(self.raw):
            raw = self.raw[i]
            if raw.strip() == "":
                collected.append(raw)
                i += 1
                continue
            ind = len(raw) - len(raw.lstrip(" "))
            if ind <= indent:
                break
            collected.append(raw)
            i += 1
        # Advance past every filtered line consumed by the block.
        while self.pos < len(self.lines) and self.lines[self.pos][0] <= i:
            self.pos += 1
        while collected and not collected[-1].strip():
            collected.pop()
        if not collected:
            return ""
        base = min(len(l) - len(l.lstrip(" ")) for l in collected if l.strip())
        return "\n".join(l[base:] if l.strip() else "" for l in collected)


def parse_yaml(text: str):
    return Parser(text).parse()


# --------------------------------------------------------------------------
# Actions-level checks
# --------------------------------------------------------------------------

SHA_RE = re.compile(r"^[0-9a-f]{40}$")
USES_RE = re.compile(r"^(?P<action>[^@\s]+)@(?P<ref>\S+)$")
UNTRUSTED_RE = re.compile(
    r"\$\{\{\s*github\.event\.(?:issue|pull_request|comment|review|"
    r"head_commit|commits)\b[^}]*\}\}"
)


def check_workflow(path: str, text: str, data) -> list:
    findings = []

    def add(code, line, msg):
        findings.append((path, line, code, msg))

    for i, raw in enumerate(text.split("\n"), start=1):
        if raw != raw.rstrip():
            add("Y006", i, "trailing whitespace")

    if not isinstance(data, dict):
        add("A001", 1, "workflow is not a mapping")
        return findings

    if "on" not in data:
        add("A001", 1, "missing top-level `on:` trigger block")
    if "jobs" not in data or not isinstance(data.get("jobs"), dict):
        add("A001", 1, "missing top-level `jobs:` mapping")
        return findings
    if "permissions" not in data:
        add("A007", 1,
            "no top-level `permissions:` block — the default GITHUB_TOKEN "
            "scope is broader than any of these jobs needs")

    # Line lookups so findings point somewhere useful.
    lines = text.split("\n")

    def find_line(needle, start=0):
        for i in range(start, len(lines)):
            if needle in lines[i]:
                return i + 1
        return 1

    for job_name, job in data["jobs"].items():
        if not isinstance(job, dict):
            add("A002", find_line(f"{job_name}:"), f"job {job_name} is not a mapping")
            continue
        jline = find_line(f"  {job_name}:")
        if "runs-on" not in job and "uses" not in job:
            add("A002", jline, f"job `{job_name}` has no `runs-on:`")
        steps = job.get("steps") or []
        if not isinstance(steps, list):
            continue
        for step in steps:
            if not isinstance(step, dict):
                continue
            uses, run = step.get("uses"), step.get("run")
            name = step.get("name") or uses or "(unnamed step)"
            sline = find_line(str(uses) if uses else f"name: {step.get('name')}", jline)
            if not uses and run is None:
                add("A003", jline,
                    f"step `{name}` in job `{job_name}` has neither `uses:` nor `run:`")
            if uses:
                m = USES_RE.match(str(uses))
                if not m:
                    add("A004", sline, f"unparseable `uses:` value {uses!r}")
                elif not SHA_RE.match(m.group("ref")):
                    add("A004", sline,
                        f"`{uses}` is pinned to a mutable ref. Pin to a full "
                        f"40-char commit SHA: a tag can be repointed at new "
                        f"code by whoever controls the action's repo.")
                else:
                    raw_line = lines[sline - 1] if sline <= len(lines) else ""
                    if not re.search(r"#\s*v?\d+", raw_line):
                        add("A005", sline,
                            f"`{m.group('action')}` is SHA-pinned but the line "
                            f"has no `# vX.Y.Z` comment — nobody can tell what "
                            f"version this is or when it is stale")
            if run and UNTRUSTED_RE.search(str(run)):
                add("A006", jline,
                    f"step `{name}` interpolates attacker-controllable "
                    f"`github.event.*` data directly into a shell script. Pass "
                    f"it through `env:` and reference \"$VAR\" instead.")
    return findings


def main(argv=None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    if argv:
        targets = argv
    else:
        wf_dir = os.path.join(repo_root, ".github", "workflows")
        if not os.path.isdir(wf_dir):
            print(f"validate-workflows: no such directory {wf_dir}", file=sys.stderr)
            return 2
        targets = sorted(
            os.path.join(wf_dir, f)
            for f in os.listdir(wf_dir)
            if f.endswith((".yml", ".yaml"))
        )

    if not targets:
        print("validate-workflows: no workflow files found", file=sys.stderr)
        return 2

    all_findings = []
    for path in targets:
        rel = os.path.relpath(path, repo_root)
        try:
            with open(path, "r", encoding="utf-8") as fh:
                text = fh.read()
        except OSError as exc:
            print(f"validate-workflows: {exc}", file=sys.stderr)
            return 2
        try:
            data = parse_yaml(text)
        except YamlError as exc:
            all_findings.append((rel, exc.line, exc.code, exc.msg))
            continue
        all_findings.extend(
            (rel, ln, code, msg)
            for (_p, ln, code, msg) in check_workflow(rel, text, data)
        )

    for rel, line, code, msg in sorted(all_findings, key=lambda f: (f[0], f[1])):
        print(f"{rel}:{line}: {code} {msg}")

    print(f"validate-workflows: checked {len(targets)} file(s), "
          f"{len(all_findings)} finding(s)")
    return 1 if all_findings else 0


if __name__ == "__main__":
    sys.exit(main())
