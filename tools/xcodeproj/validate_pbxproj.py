#!/usr/bin/env python3
"""
validate_pbxproj.py — check an Xcode project.pbxproj without a Mac.

Why this exists
---------------
`Aura.xcodeproj` is generated on Linux by XcodeGen (see
`docs/ios-xcodeproj-generation.md`). Nothing on this box can open Xcode, and the two
obvious checks are both unavailable:

  * `plutil -lint` is macOS-only.
  * Python's `plistlib` reads XML and binary plists. A `project.pbxproj` is written in
    the **OpenStep / ASCII** plist dialect, which `plistlib` cannot read at all.

So this file contains a small OpenStep plist parser (stdlib only, ~150 lines) plus a set
of structural checks on the parsed object graph. It is deliberately an *independent*
reimplementation: it shares no code with XcodeGen or XcodeProj, so a bug in the generator
that produces a well-formed-but-wrong graph still has a chance of being caught here.

What it proves
--------------
  1. The file parses as a valid OpenStep property list.
  2. It has the required root keys and an `objects` dictionary.
  3. Every object has an `isa`.
  4. **Referential integrity**: every 24-hex-digit object ID mentioned anywhere in the
     graph resolves to an object that actually exists. A dangling reference is the single
     most common way a hand-edited or badly generated pbxproj makes Xcode refuse to open
     the project, and it is invisible to a pure syntax check.
  5. The `rootObject` is a `PBXProject` and its targets resolve.
  6. Per-target sanity: product type set, a build-configuration list that resolves, and
     every build phase resolving to a real phase object.

What it does NOT prove
----------------------
That Xcode will build it, or even open it. Build settings can be complete nonsense and
still parse. Only macOS can answer that — see `docs/ios-xcodeproj-generation.md` §"What
still needs a Mac".

Usage
-----
    python3 tools/xcodeproj/validate_pbxproj.py Aura.xcodeproj/project.pbxproj
    python3 tools/xcodeproj/validate_pbxproj.py Aura.xcodeproj          # dir also works

Exit code 0 = all checks passed. Non-zero = at least one check failed.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

# --------------------------------------------------------------------------------------
# OpenStep / ASCII property list parser
#
# Grammar actually used by project.pbxproj (a strict subset of the full OpenStep format):
#
#   value      := dict | array | quoted-string | bare-string
#   dict       := '{' ( key '=' value ';' )* '}'
#   array      := '(' ( value ',' )* value? ')'
#   key        := quoted-string | bare-string
#
# Comments are '/* ... */'. pbxproj uses them decoratively after every object ID; they
# carry no meaning and are skipped. '//' line comments appear only in the '// !$*UTF8*$!'
# header line.
# --------------------------------------------------------------------------------------

_BARE = re.compile(r"[A-Za-z0-9_$/:.\-]+")


class PlistSyntaxError(Exception):
    pass


class _Parser:
    def __init__(self, text: str) -> None:
        self.s = text
        self.i = 0
        self.n = len(text)

    # -- lexer helpers ------------------------------------------------------------------

    def _skip(self) -> None:
        """Skip whitespace and comments."""
        while self.i < self.n:
            c = self.s[self.i]
            if c in " \t\r\n":
                self.i += 1
            elif self.s.startswith("/*", self.i):
                end = self.s.find("*/", self.i + 2)
                if end == -1:
                    raise PlistSyntaxError(f"unterminated /* comment at offset {self.i}")
                self.i = end + 2
            elif self.s.startswith("//", self.i):
                end = self.s.find("\n", self.i)
                self.i = self.n if end == -1 else end + 1
            else:
                return

    def _expect(self, ch: str) -> None:
        self._skip()
        if self.i >= self.n or self.s[self.i] != ch:
            got = self.s[self.i : self.i + 20] if self.i < self.n else "<eof>"
            raise PlistSyntaxError(
                f"expected {ch!r} at offset {self.i} (line {self._line()}), got {got!r}"
            )
        self.i += 1

    def _line(self) -> int:
        return self.s.count("\n", 0, self.i) + 1

    # -- productions --------------------------------------------------------------------

    def parse_root(self):
        self._skip()
        value = self.parse_value()
        self._skip()
        if self.i != self.n:
            raise PlistSyntaxError(
                f"trailing data at offset {self.i} (line {self._line()})"
            )
        return value

    def parse_value(self):
        self._skip()
        if self.i >= self.n:
            raise PlistSyntaxError("unexpected end of input")
        c = self.s[self.i]
        if c == "{":
            return self.parse_dict()
        if c == "(":
            return self.parse_array()
        if c == '"':
            return self.parse_quoted()
        if c == "<":
            return self.parse_data()
        return self.parse_bare()

    def parse_dict(self) -> dict:
        self._expect("{")
        out: dict[str, object] = {}
        while True:
            self._skip()
            if self.i >= self.n:
                raise PlistSyntaxError("unterminated dict")
            if self.s[self.i] == "}":
                self.i += 1
                return out
            key = self.parse_value()
            if not isinstance(key, str):
                raise PlistSyntaxError(f"non-string dict key at line {self._line()}")
            self._expect("=")
            out[key] = self.parse_value()
            self._expect(";")

    def parse_array(self) -> list:
        self._expect("(")
        out: list[object] = []
        while True:
            self._skip()
            if self.i >= self.n:
                raise PlistSyntaxError("unterminated array")
            if self.s[self.i] == ")":
                self.i += 1
                return out
            out.append(self.parse_value())
            self._skip()
            if self.i < self.n and self.s[self.i] == ",":
                self.i += 1

    def parse_quoted(self) -> str:
        self._expect('"')
        buf: list[str] = []
        while True:
            if self.i >= self.n:
                raise PlistSyntaxError("unterminated quoted string")
            c = self.s[self.i]
            if c == "\\":
                nxt = self.s[self.i + 1]
                buf.append({"n": "\n", "t": "\t", "r": "\r"}.get(nxt, nxt))
                self.i += 2
            elif c == '"':
                self.i += 1
                return "".join(buf)
            else:
                buf.append(c)
                self.i += 1

    def parse_data(self) -> bytes:
        self._expect("<")
        end = self.s.find(">", self.i)
        if end == -1:
            raise PlistSyntaxError("unterminated <data>")
        hexs = re.sub(r"\s+", "", self.s[self.i : end])
        self.i = end + 1
        return bytes.fromhex(hexs)

    def parse_bare(self) -> str:
        m = _BARE.match(self.s, self.i)
        if not m:
            raise PlistSyntaxError(
                f"unparseable token at offset {self.i} (line {self._line()}): "
                f"{self.s[self.i:self.i + 20]!r}"
            )
        self.i = m.end()
        return m.group(0)


def parse_openstep_plist(text: str):
    return _Parser(text).parse_root()


# --------------------------------------------------------------------------------------
# pbxproj structural checks
# --------------------------------------------------------------------------------------

# Xcode object IDs are 24 uppercase hex digits (12 bytes). XcodeGen emits the same shape.
_OBJECT_ID = re.compile(r"^[0-9A-F]{24}$")

# Keys whose *values* are free-form strings that can coincidentally look like an object
# ID. Excluded from the reference walk to avoid false positives.
_NON_REFERENCE_KEYS = {
    "remoteGlobalIDString",  # points into another project file; may not resolve locally
}


class Report:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.checks: list[str] = []

    def ok(self, msg: str) -> None:
        self.checks.append(msg)

    def fail(self, msg: str) -> None:
        self.errors.append(msg)


def _walk_ids(node, objects, out, key_hint=None):
    """Collect every value that looks like an object ID, wherever it appears."""
    if isinstance(node, dict):
        for k, v in node.items():
            _walk_ids(v, objects, out, key_hint=k)
    elif isinstance(node, list):
        for v in node:
            _walk_ids(v, objects, out, key_hint=key_hint)
    elif isinstance(node, str):
        if key_hint not in _NON_REFERENCE_KEYS and _OBJECT_ID.match(node):
            out.add(node)


def validate(path: Path, report: Report) -> None:
    text = path.read_text(encoding="utf-8")

    # 1. parses at all
    try:
        root = parse_openstep_plist(text)
    except PlistSyntaxError as exc:
        report.fail(f"OpenStep plist parse failed: {exc}")
        return
    report.ok(f"parses as an OpenStep property list ({len(text)} bytes)")

    if not isinstance(root, dict):
        report.fail("root is not a dictionary")
        return

    # 2. required root keys
    for key in ("archiveVersion", "objectVersion", "objects", "rootObject"):
        if key not in root:
            report.fail(f"missing required root key {key!r}")
    if report.errors:
        return
    report.ok(
        f"root keys present (archiveVersion={root['archiveVersion']}, "
        f"objectVersion={root['objectVersion']})"
    )

    objects = root["objects"]
    if not isinstance(objects, dict):
        report.fail("`objects` is not a dictionary")
        return
    report.ok(f"objects table has {len(objects)} entries")

    # 3. every object has an isa
    isa_counts: dict[str, int] = {}
    for oid, obj in objects.items():
        if not isinstance(obj, dict):
            report.fail(f"object {oid} is not a dictionary")
            continue
        isa = obj.get("isa")
        if not isa:
            report.fail(f"object {oid} has no `isa`")
            continue
        isa_counts[isa] = isa_counts.get(isa, 0) + 1
    if not report.errors:
        report.ok(f"every object has an `isa` ({len(isa_counts)} distinct types)")

    # 4. referential integrity
    referenced: set[str] = set()
    _walk_ids(objects, objects, referenced)
    _walk_ids({k: v for k, v in root.items() if k != "objects"}, objects, referenced)
    dangling = sorted(r for r in referenced if r not in objects)
    if dangling:
        for d in dangling[:20]:
            report.fail(f"dangling object reference: {d}")
        if len(dangling) > 20:
            report.fail(f"...and {len(dangling) - 20} more dangling references")
    else:
        report.ok(f"all {len(referenced)} object references resolve")

    # 5. rootObject is a PBXProject and its targets resolve
    root_id = root["rootObject"]
    project = objects.get(root_id)
    if not isinstance(project, dict) or project.get("isa") != "PBXProject":
        report.fail(f"rootObject {root_id} is not a PBXProject")
        return
    report.ok("rootObject is a PBXProject")

    for key in ("mainGroup", "buildConfigurationList", "targets"):
        if key not in project:
            report.fail(f"PBXProject is missing {key!r}")

    targets = project.get("targets", [])
    if not targets:
        report.fail("PBXProject has no targets")

    # 6. per-target sanity
    names = []
    for tid in targets:
        target = objects.get(tid)
        if not isinstance(target, dict):
            report.fail(f"target {tid} does not resolve")
            continue
        name = target.get("name", f"<unnamed {tid}>")
        names.append(name)
        if target.get("isa") == "PBXNativeTarget" and not target.get("productType"):
            report.fail(f"target {name!r} has no productType")
        bcl_id = target.get("buildConfigurationList")
        bcl = objects.get(bcl_id) if bcl_id else None
        if not isinstance(bcl, dict) or bcl.get("isa") != "XCConfigurationList":
            report.fail(f"target {name!r} has no valid buildConfigurationList")
        else:
            for cfg_id in bcl.get("buildConfigurations", []):
                cfg = objects.get(cfg_id)
                if not isinstance(cfg, dict) or cfg.get("isa") != "XCBuildConfiguration":
                    report.fail(f"target {name!r} has a bad build configuration {cfg_id}")
        for phase_id in target.get("buildPhases", []):
            phase = objects.get(phase_id)
            if not isinstance(phase, dict) or not str(phase.get("isa", "")).startswith(
                "PBX"
            ):
                report.fail(f"target {name!r} has a bad build phase {phase_id}")
    if names:
        report.ok(f"{len(names)} targets resolve: {', '.join(sorted(names))}")

    # 7. every bundle that gets embedded carries an Info.plist
    #
    # `archive` runs a validation pass that plain `build` does not: every framework,
    # extension and app inside the product must contain an Info.plist. A target that
    # sets neither INFOPLIST_FILE nor GENERATE_INFOPLIST_FILE compiles, links, and
    # runs in the simulator perfectly well, then fails the archive with
    # "<name>.framework did not contain an Info.plist". No local build reaches that
    # code path, so it is checked here instead — this cost a real CI cycle when
    # AuraClassifierKit was added without the key its two sibling frameworks have.
    bundled = {
        "com.apple.product-type.framework": "framework",
        "com.apple.product-type.application": "app",
        "com.apple.product-type.app-extension": "extension",
    }
    checked = 0
    for tid in targets:
        target = objects.get(tid)
        if not isinstance(target, dict):
            continue
        kind = bundled.get(str(target.get("productType", "")))
        if kind is None:
            continue
        name = target.get("name", f"<unnamed {tid}>")
        bcl = objects.get(target.get("buildConfigurationList"))
        if not isinstance(bcl, dict):
            continue
        for cfg_id in bcl.get("buildConfigurations", []):
            cfg = objects.get(cfg_id)
            if not isinstance(cfg, dict):
                continue
            settings = cfg.get("buildSettings", {})
            if not isinstance(settings, dict):
                settings = {}
            generated = str(settings.get("GENERATE_INFOPLIST_FILE", "")).upper() == "YES"
            supplied = bool(settings.get("INFOPLIST_FILE"))
            if not (generated or supplied):
                report.fail(
                    f"{kind} target {name!r} ({cfg.get('name', '?')}) sets neither "
                    "INFOPLIST_FILE nor GENERATE_INFOPLIST_FILE — it will build but "
                    "fail `archive` with 'did not contain an Info.plist'"
                )
            checked += 1
    if checked:
        report.ok(f"all {checked} bundle configurations produce an Info.plist")

    # Informational: object type census, printed by main().
    report.isa_counts = isa_counts  # type: ignore[attr-defined]


def main(argv: list[str]) -> int:
    if len(argv) != 2:
        print(__doc__.strip().split("Usage\n-----\n")[-1], file=sys.stderr)
        return 2

    path = Path(argv[1])
    if path.is_dir():
        path = path / "project.pbxproj"
    if not path.is_file():
        print(f"not found: {path}", file=sys.stderr)
        return 2

    report = Report()
    validate(path, report)

    print(f"validating {path}")
    for c in report.checks:
        print(f"  ok    {c}")
    for e in report.errors:
        print(f"  FAIL  {e}")

    counts = getattr(report, "isa_counts", None)
    if counts:
        print("  object types:")
        for isa, count in sorted(counts.items(), key=lambda kv: (-kv[1], kv[0])):
            print(f"          {count:5d}  {isa}")

    if report.errors:
        print(f"\n{len(report.errors)} check(s) FAILED")
        return 1
    print(f"\nall {len(report.checks)} checks passed")
    print(
        "NOTE: this proves the file is well-formed and internally consistent. It does "
        "NOT prove Xcode can build it."
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
