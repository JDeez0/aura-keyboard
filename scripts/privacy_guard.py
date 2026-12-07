#!/usr/bin/env python3
"""
privacy_guard.py — mechanical enforcement of Aura's privacy posture.

Aura's central product claim (pre-flight/03-privacy-posture.md) is:

    "Aura runs all text analysis on your device, in memory, and never stores,
     uploads, or transmits the words you type."

That posture doc says it "must be literally true and structurally enforced,
not a policy". This script is the structural enforcement. It is a static
analyser, not a proof: it catches the specific, known ways this invariant gets
broken by accident. Passing it is necessary, not sufficient.

RULES
  PG000  Malformed suppression comment (a suppression without a reason).
  PG001  A String-ish property was added to AuraSignal, or to any type that is
         serialized into the App Group. The signal struct is text-free BY
         CONSTRUCTION; a String field is how that guarantee dies.
  PG002  os_log/Logger emits a text-derived value at %{public} / .public
         privacy. Default os_log privacy for %@ is private; %{public} is an
         explicit opt-out of redaction, so it must never wrap typed text.
  PG003  The keyboard extension reaches for the network or an analytics SDK.
         The extension is the process that can see typed text. It must have no
         egress path at all.
  PG004  UserDefaults (or another persistence API) is written with a value that
         could be raw text.
  PG005  A committed secret (API key, token, private key, .p8).
  PG006  Raw text written to disk / Core Data / Keychain.

EXIT-CODE CONTRACT (stable; CI and the git hook depend on it)
  0  No findings at or above the severity threshold. Safe to merge.
  1  At least one finding at or above the threshold. Blocks.
  2  Invocation or configuration error (bad path, unreadable config, bad flag).
     Never confuse this with "clean" — CI must treat 2 as a hard failure too.

This tool has NO --fix. Every finding is a decision a human has to make about
the product's core promise; auto-rewriting that is exactly wrong.

SUPPRESSION
  Put this on the offending line, or the line directly above it:

      // privacy-guard: allow PG004 signals blob is Codable AuraSignal, no text

  The reason is mandatory and must be >= 8 characters. A suppression without a
  real reason is itself a finding (PG000), so "allow PG004 x" does not work.

USAGE
  python3 scripts/privacy_guard.py                      # scan the repo
  python3 scripts/privacy_guard.py app-host/            # scan a subtree
  python3 scripts/privacy_guard.py --format github      # Actions annotations
  python3 scripts/privacy_guard.py --min-severity warn  # stricter gate
  python3 scripts/privacy_guard.py --list-rules
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import os
import re
import sys
from dataclasses import dataclass, field

# --------------------------------------------------------------------------
# Severity
# --------------------------------------------------------------------------

SEVERITIES = {"info": 0, "warn": 1, "error": 2}


@dataclass
class Finding:
    rule: str
    severity: str
    path: str
    line: int
    message: str
    evidence: str = ""

    def sort_key(self):
        return (self.path, self.line, self.rule)


# --------------------------------------------------------------------------
# Default configuration
#
# Everything here is overridable from scripts/privacy_guard_config.json so that
# grandfathering an existing field is a reviewable diff rather than an edit to
# the analyser.
# --------------------------------------------------------------------------

DEFAULT_CONFIG = {
    # Directories never scanned. Fixtures are deliberately-bad files used by the
    # guard's own tests; scanning them would make the repo permanently red.
    "exclude_dirs": [
        ".git", ".venv", ".mlvenv", "venv", "__pycache__", "node_modules",
        "DerivedData", "build", ".build", "Pods", ".github/hooks",
    ],
    "exclude_globs": [
        "scripts/privacy_guard.py",          # contains the secret regexes itself
        "scripts/tests/fixtures/*",
        "scripts/tests/fixtures/**",
        "scripts/tests/*",                   # the guard's own test scaffolding
        "scripts/tests/**",
        "*.jpg", "*.jpeg", "*.png", "*.gif", "*.pdf", "*.zip", "*.mp4",
    ],

    # Types known to be serialized into the shared App Group container.
    # Auto-discovery cross-checks this list and complains if it goes stale.
    "app_group_types": ["AuraSignal"],

    # Source that runs inside the keyboard extension process.
    "keyboard_extension_globs": ["app-host/keyboards/**"],

    # ...minus test code. XCTest bundles are not part of the shipping target,
    # and a test that hashes a model fixture to assert its integrity is not a
    # privacy leak. Applying the no-derivation rule to tests would make the
    # keyboard's own tests unwriteable.
    "keyboard_exclude_globs": ["app-host/keyboards/**/Tests/**",
                               "app-host/keyboards/**/*Tests.swift"],

    # Grandfathered String fields: "<Type>.<field>": "<why this is not text>".
    # Adding an entry here is the thing a reviewer must argue about.
    "allow_string_fields": {
        "AuraSignal.ruleID": (
            "Model/rule version identifier, e.g. 'nb-v0'. Drawn from a closed "
            "set of build-time constants, never from the ring buffer."
        ),
        "AuraSignal.appBundleID": (
            "Host app bundle identifier, e.g. 'com.apple.MobileSMS'. Context, "
            "not content. Currently always nil (iOS does not expose it)."
        ),
    },
}

# Types that count as "could hold text" when found on a signal/App Group struct.
STRINGISH_TYPE_RE = re.compile(
    r"""^\s*(?:
          String
        | Substring
        | NSString
        | NSAttributedString
        | AttributedString
        | Character
        | \[\s*String\s*\]
        | Set\s*<\s*String\s*>
        | \[\s*String\s*:\s*(?:String|Any|AnyObject)\s*\]
        | Any
        | AnyObject
        | \[\s*Any\s*\]
      )\s*\??\s*$""",
    re.VERBOSE,
)

# Weaker signal: opaque containers that *can* smuggle text through Codable.
OPAQUE_TYPE_RE = re.compile(r"^\s*(?:Data|NSData|\[\s*UInt8\s*\])\s*\??\s*$")

# --------------------------------------------------------------------------
# Taint model
#
# Deliberately shallow: seed from the handful of APIs that can produce typed
# text, propagate through single-assignment `let x = <tainted>` within a file.
# It is not sound. It is meant to catch the realistic accident.
# --------------------------------------------------------------------------

TAINT_SOURCE_RE = re.compile(
    r"""(?:
          documentContext(?:Before|After)Input
        | textDocumentProxy
        | selectedText
        | \bbuffer\s*\.\s*snapshot\s*\(
        | \bringBuffer\b
        | \bTextRingBuffer\b
        | UIPasteboard\s*\.\s*general\s*\.\s*string
        | \.\s*documentContext\b
      )""",
    re.VERBOSE,
)

# Identifier substrings that suggest "this holds what the user typed".
TAINT_NAME_HINTS = (
    "text", "buffer", "typed", "content", "message", "draft", "transcript",
    "keystroke", "utterance", "snippet", "composed", "sentence", "phrase",
    "rawinput", "userinput", "bodytext",
)

# ...unless the identifier is clearly a measurement or an identifier of text,
# not the text itself. `messageLengthSnapshot` is an Int and must not trip.
#
# `hash` and `digest` are DELIBERATELY ABSENT from this list. The privacy audit
# (docs/audits/privacy-security-audit.md §4.1 CI-2c) verified that treating
# them as taint-clearing let a real leak through — the spike code in
# pre-flight/spike-1-keyboard-read/README.md logs `abs(sample.hashValue % 1000)`
# and called it a "derived signal". A hash of user text IS user text: it is a
# lossy encoding, not a different kind of thing. See PG007.
NON_TAINT_SUFFIXES = (
    "length", "count", "size", "score", "index", "id", "ids", "identifier",
    "offset", "capacity", "limit", "version", "key",
)

# Keys whose *name* implies the value is text.
TEXTY_KEY_RE = re.compile(
    r"(text|buffer|content|message|draft|typed|transcript|input|history|"
    r"composed|snippet|utterance|body)",
    re.IGNORECASE,
)

ANALYTICS_SDKS = [
    "Firebase", "FirebaseAnalytics", "FirebaseCrashlytics", "Crashlytics",
    "GoogleAnalytics", "GoogleSignIn", "Amplitude", "Mixpanel", "Segment",
    "Analytics", "Sentry", "Bugsnag", "AppsFlyerLib", "Adjust", "Braze",
    "Appboy", "OneSignal", "PostHog", "Datadog", "DatadogCore", "FBSDKCoreKit",
    "TelemetryDeck", "TelemetryClient", "Countly", "Matomo", "Heap",
    "Smartlook", "Instabug", "Embrace", "FlurrySDK", "UXCam", "Intercom",
    "Branch", "Kochava", "Singular", "Pendo", "LaunchDarkly", "StatsigSDK",
]

NETWORK_IMPORTS = [
    "Network", "CFNetwork", "CoreTelephony", "MultipeerConnectivity",
    "NetworkExtension", "Alamofire", "Starscream", "SocketIO", "Moya",
    "SwiftNIO", "NIO", "NIOCore", "AsyncHTTPClient", "Apollo",
]

NETWORK_SYMBOL_RE = re.compile(
    r"""\b(?:
          URLSession
        | NSURLSession
        | URLRequest
        | NSURLRequest
        | URLConnection
        | NSURLConnection
        | CFReadStreamCreateWithFTPURL
        | CFStreamCreatePairWithSocketToHost
        | NWConnection
        | NWBrowser
        | NWListener
        | CFSocket
        | getaddrinfo
        | WKWebView
        | SFSafariViewController
      )\b""",
    re.VERBOSE,
)


# R30 / CON9 (planning/04-risk-register.md, planning/06-classifier-design.md §1a):
# the EU AI Act (Commission Guidelines on Prohibited AI Practices ¶251) and
# Washington RCW 19.373.010(4)(b) both classify *how* someone types — timing,
# not content — as biometric data. Message length is safe; an interval between
# two keystrokes is not. This regex is the CI half of that boundary; the other
# half is the SAFE/FORBIDDEN table in the two docs above.
KEYSTROKE_TIMING_RE = re.compile(
    r"""(?ix)
        inter[-_]?key(?:stroke)?
      | keystroke[-_]?interval
      | key[-_]?press[-_]?interval
      | key(?:[-_]?down|[-_]?up)[-_]?time(?:stamp)?
      | typing[-_]?speed
      | words[-_]?per[-_]?minute
      | \bwpm\b
      | keystroke[-_]?cadence
      | typing[-_]?cadence
      | \bcadence\b
      | accelerando
      | pause[-_]?distribution
      | backspace[-_]?rhythm
      | touch[-_]?(?:force|pressure)
      | key[-_]?pressure
      | dwell[-_]?time
      | flight[-_]?time
      | keystroke[-_]?dynamics
    """,
)

PERSISTENCE_RE = re.compile(
    r"""\b(?:
          NSKeyedArchiver
        | NSManagedObjectContext
        | NSPersistentContainer
        | SecItemAdd
        | SecItemUpdate
        | FileHandle
        | FileManager
        | NSFileManager
        | createFile\s*\(
      )\b""",
    re.VERBOSE,
)

SECRET_PATTERNS = [
    ("AWS access key id",     re.compile(r"\bAKIA[0-9A-Z]{16}\b")),
    ("GitHub token",          re.compile(r"\bgh[pousr]_[A-Za-z0-9]{30,}\b")),
    ("Slack token",           re.compile(r"\bxox[baprs]-[A-Za-z0-9-]{10,}")),
    ("Private key block",     re.compile(r"-----BEGIN (?:RSA |EC |OPENSSH |PGP )?PRIVATE KEY-----")),
    ("OpenAI-style key",      re.compile(r"\bsk-(?:proj-|ant-)?[A-Za-z0-9_-]{20,}\b")),
    ("Google API key",        re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b")),
    ("JWT",                   re.compile(r"\beyJ[A-Za-z0-9_-]{8,}\.eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}")),
    ("Twilio account SID",    re.compile(r"\bAC[0-9a-fA-F]{32}\b")),
    ("Twilio API key SID",    re.compile(r"\bSK[0-9a-fA-F]{32}\b")),
    ("Twilio auth token",     re.compile(r"(?i)\b(?:twilio[_-]?)?auth[_-]?token\s*[:=]\s*['\"][0-9a-f]{32}['\"]")),
    ("Generic assigned secret", re.compile(
        r"(?i)\b(?:api[_-]?key|api[_-]?secret|client[_-]?secret|access[_-]?token|"
        r"secret[_-]?key|private[_-]?key|password|passwd)\s*[:=]\s*"
        r"['\"][A-Za-z0-9/+_\-]{16,}['\"]")),
]

# Placeholder values that look like secrets but are obviously not.
SECRET_PLACEHOLDER_RE = re.compile(
    r"(?i)(xxx+|yyy+|zzz+|placeholder|example|dummy|redacted|change[_-]?me|"
    r"\byour[_-]\w*|[_-]here\b|replace[_-]?me|insert[_-]?\w*[_-]?here|"
    r"<[^>]+>|\{\{[^}]*\}\}|\$\{|\$\(|1234567890|abcdefgh|"
    r"fake|sample|test[_-]?only|not[_-]?a[_-]?real|todo)"
)

SECRET_FILE_EXTS = (".p8", ".p12", ".cer", ".pem", ".mobileprovision", ".keystore", ".jks")

TEXT_EXTS = (
    ".swift", ".m", ".mm", ".h", ".c", ".cpp", ".py", ".sh", ".bash", ".rb",
    ".js", ".ts", ".json", ".yml", ".yaml", ".plist", ".entitlements",
    ".xcconfig", ".md", ".txt", ".cfg", ".ini", ".toml", ".env", ".pbxproj",
    ".kt", ".java", ".gradle", ".dart",
)

SUPPRESS_RE = re.compile(
    r"(?://|#)\s*(?:privacy-guard:\s*allow|aura:privacy-allow)\s+"
    r"(PG\d{3})\b[ \t]*(.*)$",
    re.IGNORECASE,
)

# --- Audit-specified rules (docs/audits/privacy-security-audit.md §4.1) ---

# CI-2c: "a hash of user text is user text". Unconditional inside the keyboard
# target — the audit's own guidance is "in practice: allow none, use the escape
# hatch with a written reason".
DERIVE_RE = re.compile(
    r"""(?:
          \.hashValue\b
        | \bhash\s*\(\s*into\s*:
        | \bHasher\s*\(
        | \bCC_MD5\b | \bCC_SHA\d*\b
        | \bSHA256\s*\.\s*hash\b | \bSHA1\b | \bMD5\b
        | \bInsecure\s*\.
        | \.base64EncodedString\b
        | \.data\s*\(\s*using\s*:
      )""",
    re.VERBOSE,
)

# CI-2a: any printf specifier in a keyboard-target log format string.
PRINTF_SPEC_RE = re.compile(r"%(?:\{[^}]*\})?[-+ #0-9.]*[@diouxXeEfgGcspa]")

LOG_CALL_RE = re.compile(
    r"\b(?:os_log|os_signpost)\s*\(|"
    r"\b(?:logger|log|Logger\s*\([^)]*\))\s*\.\s*"
    r"(?:log|trace|debug|info|notice|warning|error|critical|fault)\s*\("
)

# CI-2b: other output channels, and assertion messages that ship in crash logs.
OUTPUT_CHANNEL_RE = re.compile(
    r"\b(?:print|NSLog|debugPrint|dump|fatalError|precondition|assert|"
    r"preconditionFailure|assertionFailure)\s*\("
)

STRUCT_AURASIGNAL_RE = re.compile(r"^\s*(?:public\s+|internal\s+)?struct\s+AuraSignal\b")

# The line every failure must carry, per the audit's shared conventions.
BOUNDARY_NOTE = (
    "This is a privacy boundary. See docs/audits/privacy-security-audit.md "
    "§4.1. Do not silence this check; change the design or get an explicit "
    "privacy review."
)


# --------------------------------------------------------------------------
# File collection
# --------------------------------------------------------------------------

def load_config(path: str | None, root: str) -> dict:
    cfg = json.loads(json.dumps(DEFAULT_CONFIG))  # deep copy
    if path is None:
        candidate = os.path.join(root, "scripts", "privacy_guard_config.json")
        path = candidate if os.path.exists(candidate) else None
    if path:
        try:
            with open(path, "r", encoding="utf-8") as fh:
                user = json.load(fh)
        except (OSError, ValueError) as exc:
            raise SystemExit_(2, f"cannot read config {path}: {exc}")
        for key, val in user.items():
            if key.startswith("_"):
                continue  # `_README` and friends are comments
            if key not in cfg:
                raise SystemExit_(2, f"unknown config key {key!r} in {path}")
            if isinstance(val, dict):
                cfg[key].update(val)
            elif isinstance(val, list):
                cfg[key] = val
            else:
                cfg[key] = val
    return cfg


class SystemExit_(Exception):
    """Carries an exit code out of deep call stacks without os._exit."""

    def __init__(self, code: int, message: str):
        super().__init__(message)
        self.code = code
        self.message = message


def is_excluded(rel: str, cfg: dict) -> bool:
    parts = rel.split("/")
    for d in cfg["exclude_dirs"]:
        if d in parts or rel.startswith(d + "/"):
            return True
    for g in cfg["exclude_globs"]:
        if fnmatch.fnmatch(rel, g):
            return True
    return False


def collect_files(roots: list[str], repo_root: str, cfg: dict) -> list[str]:
    out: list[str] = []
    seen: set[str] = set()
    for root in roots:
        if os.path.isfile(root):
            rel = os.path.relpath(root, repo_root).replace(os.sep, "/")
            if rel not in seen:
                seen.add(rel)
                out.append(rel)
            continue
        if not os.path.isdir(root):
            raise SystemExit_(2, f"no such path: {root}")
        for dirpath, dirnames, filenames in os.walk(root):
            reldir = os.path.relpath(dirpath, repo_root).replace(os.sep, "/")
            if reldir == ".":
                reldir = ""
            dirnames[:] = [
                d for d in dirnames
                if not is_excluded(f"{reldir}/{d}".lstrip("/"), cfg)
            ]
            for fn in filenames:
                rel = f"{reldir}/{fn}".lstrip("/")
                if is_excluded(rel, cfg) or rel in seen:
                    continue
                seen.add(rel)
                out.append(rel)
    return sorted(out)


def read_text(abspath: str) -> list[str] | None:
    try:
        with open(abspath, "r", encoding="utf-8", errors="strict") as fh:
            return fh.read().splitlines()
    except (OSError, UnicodeDecodeError):
        return None


# --------------------------------------------------------------------------
# Suppressions
# --------------------------------------------------------------------------

@dataclass
class Suppressions:
    """rule -> set of line numbers it applies to."""
    by_rule: dict = field(default_factory=dict)
    malformed: list = field(default_factory=list)

    def covers(self, rule: str, line: int) -> bool:
        return line in self.by_rule.get(rule, set())


def parse_suppressions(lines: list[str]) -> Suppressions:
    sup = Suppressions()
    for i, text in enumerate(lines, start=1):
        m = SUPPRESS_RE.search(text)
        if not m:
            continue
        rule = m.group(1).upper()
        reason = m.group(2).strip().strip("-–—").strip()
        if len(reason) < 8:
            sup.malformed.append((i, rule, reason))
            continue
        # Applies to its own line and the line below (comment-above style).
        sup.by_rule.setdefault(rule, set()).update({i, i + 1})
    return sup


# --------------------------------------------------------------------------
# Swift helpers
# --------------------------------------------------------------------------

DECL_RE = re.compile(
    r"^\s*(?:@\w+\s+)*(?:public|internal|private|fileprivate|open)?\s*"
    r"(?:final\s+)?(struct|class|enum)\s+([A-Za-z_]\w*)"
)

PROPERTY_RE = re.compile(
    r"^\s*(?:@\w+\s+)*(?:public|internal|private|fileprivate|open)?\s*"
    r"(?P<storage>static\s+|class\s+)?(?P<kind>let|var)\s+"
    r"(?P<name>[A-Za-z_]\w*)\s*:\s*(?P<type>[^={\n]+?)\s*(?:=|//|$)"
)


def strip_line_comment(s: str) -> str:
    """Remove a // comment, ignoring // inside a string literal."""
    out, in_str, i = [], False, 0
    while i < len(s):
        c = s[i]
        if c == "\\" and in_str:
            out.append(s[i:i + 2])
            i += 2
            continue
        if c == '"':
            in_str = not in_str
        if not in_str and c == "/" and i + 1 < len(s) and s[i + 1] == "/":
            break
        out.append(c)
        i += 1
    return "".join(out)


def find_type_bodies(lines: list[str]) -> dict:
    """Return {TypeName: (decl_line, [(lineno, text), ...])} via brace matching.

    Only lines *directly* inside the type body are returned (brace depth 1).
    That deliberately excludes nested types, function bodies and computed
    property bodies: `enum WireKey { static let all: Set<String> }` nested in
    AuraSignal is a wire-key allowlist, not serialized instance state, and
    flagging it was a false positive.
    """
    bodies: dict = {}
    for idx, raw in enumerate(lines):
        m = DECL_RE.match(raw)
        if not m:
            continue
        name = m.group(2)
        depth = 0
        started = False
        body: list = []
        for j in range(idx, len(lines)):
            code = strip_line_comment(lines[j])
            opens = code.count("{")
            closes = code.count("}")
            if started and depth == 1:
                body.append((j + 1, lines[j]))
            if opens:
                started = True
            depth += opens - closes
            if started and depth <= 0:
                break
        if body:
            bodies.setdefault(name, (idx + 1, body))
    return bodies


def is_scalar_name(name: str) -> bool:
    """True if the identifier names a measurement *of* text rather than text.

    `messageLength`, `escalationScore`, `bufferCount` are all derived scalars.
    Letting taint flow into them is the main source of false positives, and a
    checker that cries wolf about `os_log("len=%{public}d", ..., messageLength)`
    is one everybody learns to ignore.
    """
    low = name.lower()
    return any(low.endswith(suf) for suf in NON_TAINT_SUFFIXES)


# RHS shapes that collapse text down to a scalar.
SCALAR_RHS_RE = re.compile(
    r"\.(?:count|length|isEmpty|hashValue|utf8\s*\.\s*count)\s*$"
)


def is_taint_name(name: str) -> bool:
    low = name.lower()
    if is_scalar_name(name):
        return False
    return any(h in low for h in TAINT_NAME_HINTS)


def logical_lines(lines: list[str]) -> list:
    """Join bracket-continued statements into one logical line.

    Without this, a multi-line literal hides the taint:

        let query: [String: Any] = [                 <- RHS looks empty
            kSecValueData as String: Data(draftText.utf8),
        ]

    Returns [(first_lineno, joined_code)].
    """
    out: list = []
    i = 0
    while i < len(lines):
        code = strip_line_comment(lines[i])
        start = i + 1
        depth = code.count("[") - code.count("]") + code.count("(") - code.count(")")
        joined = [code]
        while depth > 0 and i + 1 < len(lines):
            i += 1
            nxt = strip_line_comment(lines[i])
            joined.append(nxt)
            depth += (nxt.count("[") - nxt.count("]")
                      + nxt.count("(") - nxt.count(")"))
        out.append((start, " ".join(joined)))
        i += 1
    return out


def build_taint_set(lines: list[str], safe_types=()) -> set:
    """Identifiers in this file that plausibly hold user-typed text.

    `safe_types` are types whose fields PG001 has separately proven to be
    text-free (AuraSignal and friends). Constructing one *sanitizes*: it is
    exactly the intended way to turn typed text into a derived signal, so

        let signal = AuraSignal(..., messageLengthSnapshot: buffer.length())

    must not mark `signal` — and then the encoded blob, and then the
    UserDefaults write — as carrying text. Without this the legitimate emit
    path is flagged, which is the one thing that would get the whole checker
    switched off.
    """
    tainted: set = set()
    safe_ctor_re = re.compile(
        r"^\s*(?:try[?!]?\s*)?(?:" +
        "|".join(re.escape(t) for t in safe_types) +
        r")\s*\("
    ) if safe_types else None
    assign_re = re.compile(
        r"\b(?:let|var)\s+([A-Za-z_]\w*)\s*(?::[^=]+)?=\s*(.+)$"
    )
    param_re = re.compile(r"\b([A-Za-z_]\w*)\s*:\s*(?:String|Substring)\b")

    for _lineno, code in logical_lines(lines):
        for m in param_re.finditer(code):
            if is_taint_name(m.group(1)):
                tainted.add(m.group(1))
        m = assign_re.search(code)
        if m:
            name, rhs = m.group(1), m.group(2)
            # A scalar binding terminates the taint chain: `let n = text.count`
            # is a number, and so is anything named ...Length/...Score/...Count.
            if is_scalar_name(name) or SCALAR_RHS_RE.search(rhs.strip()):
                continue
            if safe_ctor_re and safe_ctor_re.match(rhs):
                continue
            if TAINT_SOURCE_RE.search(rhs) or is_taint_name(name):
                tainted.add(name)
            else:
                for t in list(tainted):
                    if re.search(rf"\b{re.escape(t)}\b", rhs):
                        tainted.add(name)
                        break
    return tainted


def expr_is_tainted(expr: str, tainted: set) -> bool:
    if TAINT_SOURCE_RE.search(expr):
        return True
    for t in tainted:
        if re.search(rf"\b{re.escape(t)}\b", expr):
            return True
    for m in re.finditer(r"\b([A-Za-z_]\w*)\b", expr):
        if is_taint_name(m.group(1)):
            return True
    return False


FUNC_RE = re.compile(r"^\s*(?:@\w+\s+)*(?:\w+\s+)*func\s+\w+\s*(?:<[^>]*>)?\s*\((.*)$")


def is_bare_param(expr: str, lines: list[str], lineno: int) -> bool:
    """True if `expr` is a bare identifier that is a String parameter of the
    enclosing function — i.e. an unconstrained sink rather than a known value."""
    expr = expr.strip()
    if not re.fullmatch(r"[A-Za-z_]\w*", expr):
        return False
    for j in range(lineno - 1, max(-1, lineno - 40), -1):
        m = FUNC_RE.match(lines[j])
        if not m:
            continue
        sig = m.group(1)
        return bool(re.search(
            rf"\b{re.escape(expr)}\s*:\s*(?:String|Substring)\b", sig
        ))
    return False


def split_args(s: str) -> list:
    """Split a call's argument list on top-level commas."""
    args, depth, cur, in_str = [], 0, [], False
    i = 0
    while i < len(s):
        c = s[i]
        if c == "\\" and in_str:
            cur.append(s[i:i + 2])
            i += 2
            continue
        if c == '"':
            in_str = not in_str
        if not in_str:
            if c in "([{":
                depth += 1
            elif c in ")]}":
                depth -= 1
            elif c == "," and depth == 0:
                args.append("".join(cur).strip())
                cur = []
                i += 1
                continue
        cur.append(c)
        i += 1
    if cur:
        args.append("".join(cur).strip())
    return args


# --------------------------------------------------------------------------
# Rules
# --------------------------------------------------------------------------

def rule_pg001(rel, lines, cfg, app_group_types, out):
    """String-ish property on AuraSignal or an App-Group-serialized type."""
    bodies = find_type_bodies(lines)
    for tname, (decl_line, body) in bodies.items():
        if tname not in app_group_types:
            continue
        for lineno, raw in body:
            m = PROPERTY_RE.match(raw)
            if not m:
                continue
            if m.group("storage"):
                continue  # static/class members are not encoded by Codable
            fname, ftype = m.group("name"), m.group("type").strip()
            key = f"{tname}.{fname}"
            if key in cfg["allow_string_fields"]:
                continue
            if STRINGISH_TYPE_RE.match(ftype):
                out.append(Finding(
                    "PG001", "error", rel, lineno,
                    f"{key} is `{ftype}` — a text-capable field on a type "
                    f"serialized into the App Group. {tname} is text-free by "
                    f"construction (pre-flight/03 §1). If this really is not "
                    f"typed text, add it to allow_string_fields in "
                    f"scripts/privacy_guard_config.json with a justification.",
                    raw.strip(),
                ))
            elif OPAQUE_TYPE_RE.match(ftype):
                out.append(Finding(
                    "PG001", "warn", rel, lineno,
                    f"{key} is `{ftype}` — an opaque blob on an App Group type. "
                    f"Nothing structurally prevents it carrying encoded text. "
                    f"Prefer a concrete non-text type.",
                    raw.strip(),
                ))


def rule_pg002(rel, lines, tainted, out):
    """%{public} / .public on a text-derived value."""
    for lineno, raw in enumerate(lines, start=1):
        code = strip_line_comment(raw)

        # Style A: os_log("... %{public}@ ...", log: l, type: .t, ARGS...)
        if "%{public}" in code:
            m = re.search(r"\bos_log\s*\((.*)$", code)
            if m:
                args = split_args(m.group(1).rstrip(") "))
                # Drop the format string and the labelled log:/type: args.
                value_args = [
                    a for a in args[1:]
                    if not re.match(r"^(log|type|dso)\s*:", a)
                ]
                for a in value_args:
                    if not expr_is_tainted(a, tainted):
                        continue
                    if is_bare_param(a, lines, lineno):
                        msg = (
                            f"unconstrained public log sink: this helper "
                            f"forwards its `{a}` parameter to os_log at "
                            f"%{{public}}, so EVERY caller — including ones "
                            f"added later — logs unredacted. The leak would "
                            f"then live at the call site, where this checker "
                            f"cannot see it. Drop %{{public}} (os_log's default "
                            f"for %@ is already redacted), or take a closed "
                            f"enum/StaticString instead of a String."
                        )
                    else:
                        msg = (
                            f"os_log emits `{a}` at %{{public}} — that value is "
                            f"derived from typed text. Public os_log entries "
                            f"persist in the system log and are readable off "
                            f"device. Drop %{{public}} (default is redacted)."
                        )
                    out.append(Finding("PG002", "error", rel, lineno, msg,
                                       code.strip()))
                    break

        # Style B: Logger — "\(x, privacy: .public)"
        for m in re.finditer(
            r"\\\(\s*([^,()]+?)\s*,\s*privacy:\s*\.public\s*\)", code
        ):
            expr = m.group(1)
            if expr_is_tainted(expr, tainted):
                out.append(Finding(
                    "PG002", "error", rel, lineno,
                    f"Logger interpolates `{expr}` with privacy: .public — "
                    f"that value is derived from typed text.",
                    code.strip(),
                ))

        # Style C: print()/NSLog of tainted text — goes to the device console.
        m = re.search(r"\b(?:print|NSLog|debugPrint|dump)\s*\((.*)$", code)
        if m and expr_is_tainted(m.group(1), tainted):
            out.append(Finding(
                "PG002", "error", rel, lineno,
                "print/NSLog of a text-derived value. Console output is not "
                "redacted and is visible to anyone with the device attached.",
                code.strip(),
            ))


def rule_pg003(rel, lines, cfg, out):
    """Keyboard extension must have no egress path."""
    if not in_keyboard_target(rel, cfg):
        return
    for lineno, raw in enumerate(lines, start=1):
        code = strip_line_comment(raw)
        m = re.match(r"^\s*import\s+([A-Za-z_]\w*)", code)
        if m:
            mod = m.group(1)
            if mod in NETWORK_IMPORTS:
                out.append(Finding(
                    "PG003", "error", rel, lineno,
                    f"keyboard extension imports `{mod}` — a networking module. "
                    f"The extension is the only process that sees typed text; "
                    f"it must have no egress capability at all "
                    f"(pre-flight/03 §2).",
                    code.strip(),
                ))
            elif mod in ANALYTICS_SDKS:
                out.append(Finding(
                    "PG003", "error", rel, lineno,
                    f"keyboard extension imports analytics/telemetry SDK "
                    f"`{mod}`. Third-party SDKs exfiltrate by default and their "
                    f"payloads are not auditable.",
                    code.strip(),
                ))
            continue
        nm = NETWORK_SYMBOL_RE.search(code)
        if nm:
            out.append(Finding(
                "PG003", "error", rel, lineno,
                f"keyboard extension references `{nm.group(0)}` — a networking "
                f"API. No network calls may exist in this target.",
                code.strip(),
            ))


def rule_pg004(rel, lines, tainted, cfg, app_group_types, out):
    """UserDefaults written with a possibly-textual value."""
    set_re = re.compile(
        r"\b([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)\s*\.\s*(set|setValue)\s*\((.*)$"
    )
    for lineno, raw in enumerate(lines, start=1):
        code = strip_line_comment(raw)
        m = set_re.search(code)
        if not m:
            continue
        receiver = m.group(1)
        args = split_args(m.group(3).rstrip(") "))
        if len(args) < 2:
            continue
        value_expr = args[0]
        key_expr = args[1]
        # Only care about defaults-like receivers.
        looks_like_defaults = (
            "default" in receiver.lower()
            or "UserDefaults" in code
            or re.search(r"forKey\s*:", code) is not None
        )
        if not looks_like_defaults:
            continue

        key_is_texty = bool(TEXTY_KEY_RE.search(key_expr))
        value_is_tainted = expr_is_tainted(value_expr, tainted)

        # An encoded blob of a known-safe App Group type is fine.
        encoded_safe = any(
            re.search(rf"\b{re.escape(t)}\b", code) for t in app_group_types
        ) and not value_is_tainted

        if value_is_tainted:
            out.append(Finding(
                "PG004", "error", rel, lineno,
                f"UserDefaults write of `{value_expr}` (key {key_expr}) — the "
                f"value is derived from typed text. Nothing the user types may "
                f"be persisted anywhere (pre-flight/03 §1).",
                code.strip(),
            ))
        elif key_is_texty and not encoded_safe:
            out.append(Finding(
                "PG004", "error", rel, lineno,
                f"UserDefaults write to key {key_expr} — the key name implies "
                f"the value is raw text. Rename the key or prove the value is "
                f"a derived signal, then suppress with a reason.",
                code.strip(),
            ))


def rule_pg005(rel, lines, out):
    """Committed secrets."""
    ext = os.path.splitext(rel)[1].lower()
    if ext in SECRET_FILE_EXTS:
        out.append(Finding(
            "PG005", "error", rel, 1,
            f"`{ext}` file is present in the working tree. Signing keys and "
            f"certificates must never be committed (.gitignore covers these — "
            f"verify this file is not tracked).",
            rel,
        ))
        return
    for lineno, raw in enumerate(lines, start=1):
        for label, pat in SECRET_PATTERNS:
            m = pat.search(raw)
            if not m:
                continue
            hit = m.group(0)
            if SECRET_PLACEHOLDER_RE.search(hit):
                continue
            redacted = hit[:6] + "…" + hit[-2:] if len(hit) > 12 else hit[:4] + "…"
            out.append(Finding(
                "PG005", "error", rel, lineno,
                f"possible committed secret ({label}). Rotate it, then remove "
                f"it from history — a secret in a public repo is compromised "
                f"the moment it is pushed.",
                f"matched `{redacted}`",
            ))
            break


def rule_pg006(rel, lines, tainted, out):
    """Raw text written to disk / Core Data / Keychain."""
    write_re = re.compile(
        r"\b([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)*)\s*\.\s*write\s*\(\s*to\s*:"
    )
    for lineno, raw in enumerate(lines, start=1):
        code = strip_line_comment(raw)
        m = write_re.search(code)
        if m and expr_is_tainted(m.group(1), tainted):
            out.append(Finding(
                "PG006", "error", rel, lineno,
                f"`{m.group(1)}.write(to:)` persists a text-derived value to "
                f"disk. The ring buffer is the only structure allowed to hold "
                f"typed text, and it is RAM-only.",
                code.strip(),
            ))
            continue
        pm = PERSISTENCE_RE.search(code)
        if pm and expr_is_tainted(code, tainted):
            out.append(Finding(
                "PG006", "error", rel, lineno,
                f"`{pm.group(0)}` used on a line carrying a text-derived value. "
                f"No persistence layer may receive typed text.",
                code.strip(),
            ))


def rule_pg007(rel, lines, cfg, out):
    """CI-2c — a hash/encoding of user text is user text."""
    if not in_keyboard_target(rel, cfg):
        return
    for lineno, raw in enumerate(lines, start=1):
        code = strip_line_comment(raw)
        m = DERIVE_RE.search(code)
        if not m:
            continue
        out.append(Finding(
            "PG007", "error", rel, lineno,
            f"`{m.group(0).strip()}` in the keyboard target. A hash, digest or "
            f"encoding of typed text is a lossy form of that text, not a "
            f"different kind of thing — the spike code logged "
            f"`abs(sample.hashValue % 1000)` and called it a derived signal. "
            f"Nothing in this target may derive a value from the buffer except "
            f"the classifier score. {BOUNDARY_NOTE}",
            code.strip(),
        ))


def rule_pg008(rel, lines, cfg, out):
    """CI-2a / CI-2b — the keyboard target logs constants or nothing."""
    if not in_keyboard_target(rel, cfg):
        return
    for lineno, code in logical_lines(lines):
        if LOG_CALL_RE.search(code):
            spec = PRINTF_SPEC_RE.search(code)
            if spec:
                out.append(Finding(
                    "PG008", "error", rel, lineno,
                    f"log format string in the keyboard target contains the "
                    f"format specifier `{spec.group(0)}`. The keyboard may log "
                    f"lifecycle constants and nothing else: a specifier-based "
                    f"rule that only bans %{{public}} misses the real case, "
                    f"because scalars like %d are not redacted either. "
                    f"{BOUNDARY_NOTE}",
                    code.strip()[:160],
                ))
                continue
            if re.search(r'"[^"]*\\\(', code):
                out.append(Finding(
                    "PG008", "error", rel, lineno,
                    f"Swift string interpolation inside a keyboard-target log "
                    f"message. Interpolated values are runtime data; the "
                    f"keyboard's log is for \"did it load\", not for data. "
                    f"{BOUNDARY_NOTE}",
                    code.strip()[:160],
                ))
                continue
        m = OUTPUT_CHANNEL_RE.search(code)
        if m and re.search(r'"[^"]*\\\(', code):
            out.append(Finding(
                "PG008", "error", rel, lineno,
                f"`{m.group(0)}` with an interpolated message in the keyboard "
                f"target. Assertion and fatalError messages are written into "
                f"crash reports, which ship from TestFlight builds. "
                f"{BOUNDARY_NOTE}",
                code.strip()[:160],
            ))


def rule_pg009(all_swift, out):
    """CI-1a — exactly one canonical `struct AuraSignal`, in the declared file."""
    canonical = "app-host/keyboards/ios/SignalEmitter.swift"
    decls = []
    for rel, lines in all_swift:
        for lineno, raw in enumerate(lines, start=1):
            if STRUCT_AURASIGNAL_RE.match(raw):
                decls.append((rel, lineno))
    if len(decls) <= 1:
        return
    where = ", ".join(f"{r}:{n}" for r, n in decls)
    for rel, lineno in decls:
        out.append(Finding(
            "PG009", "error", rel, lineno,
            f"{len(decls)} declarations of `struct AuraSignal` exist ({where}). "
            f"Exactly one may exist, and it is the definition of what crosses "
            f"the App Group boundary — duplicates drift apart silently and "
            f"then encode/decode mismatched wire formats. Keep the one in "
            f"{canonical} and import it. {BOUNDARY_NOTE}",
            "",
        ))


def rule_pg010(rel, lines, cfg, out):
    """R30 / CON9 — no inter-keystroke timing signal in the keyboard target.

    Message *length* is safe (see 06-classifier-design.md §1a); the *interval*
    between two keys is biometric data under the EU AI Act and Washington
    RCW 19.373 and must never be computed or stored anywhere in this target.
    """
    if not in_keyboard_target(rel, cfg):
        return
    for lineno, raw in enumerate(lines, start=1):
        code = strip_line_comment(raw)
        m = KEYSTROKE_TIMING_RE.search(code)
        if m:
            out.append(Finding(
                "PG010", "error", rel, lineno,
                f"`{m.group(0)}` in the keyboard target reads as inter-keystroke "
                f"timing (typing speed, cadence, dwell/flight time, or similar). "
                f"That is biometric data under the EU AI Act (Commission "
                f"Guidelines on Prohibited AI Practices ¶251) and Washington "
                f"RCW 19.373.010(4)(b) — see planning/04-risk-register.md R30. "
                f"Message length, word count, and punctuation are safe; the "
                f"time *between* keys is not, ever.",
                code.strip()[:160],
            ))


def in_keyboard_target(rel: str, cfg: dict) -> bool:
    if any(fnmatch.fnmatch(rel, g) for g in cfg.get("keyboard_exclude_globs", [])):
        return False
    return any(fnmatch.fnmatch(rel, g) for g in cfg["keyboard_extension_globs"])


SWIFT_FENCE_RE = re.compile(r"^\s*```+\s*(swift|)\s*$", re.IGNORECASE)


def swift_lines_in_markdown(lines: list[str]) -> list[str] | None:
    """Blank out everything except ```swift fenced blocks, preserving line
    numbers, so the Swift rules can run over code embedded in docs.

    The audit found the verified leak living in exactly such a block, in a
    README that tells contributors to copy the code. Code in docs gets pasted
    into production; if it is wrong there, it will be wrong in the app.
    """
    out = [""] * len(lines)
    in_swift = False
    found = False
    for i, raw in enumerate(lines):
        m = SWIFT_FENCE_RE.match(raw)
        if m:
            if in_swift:
                in_swift = False
            elif m.group(1).lower() == "swift":
                in_swift = True
                found = True
            continue
        if in_swift:
            out[i] = raw
    return out if found else None


def discover_app_group_types(files, repo_root, cfg, out):
    """Find Codable types serialized through UserDefaults(suiteName:)."""
    declared = set(cfg["app_group_types"])
    discovered: set = set()
    for rel in files:
        if not rel.endswith(".swift"):
            continue
        lines = read_text(os.path.join(repo_root, rel))
        if lines is None:
            continue
        blob = "\n".join(lines)
        if "suiteName" not in blob and "appGroup" not in blob:
            continue
        for m in re.finditer(
            r"\.decode\s*\(\s*\[?\s*([A-Za-z_]\w*)\s*\]?\s*\.self", blob
        ):
            discovered.add(m.group(1))
        for m in re.finditer(
            r"\b(?:var|let)\s+\w+\s*:\s*\[?\s*([A-Za-z_]\w*)\s*\]?\s*=\s*"
            r"\(try\?\s*JSONDecoder", blob
        ):
            discovered.add(m.group(1))
    stale = discovered - declared
    for t in sorted(stale):
        out.append(Finding(
            "PG001", "warn", "scripts/privacy_guard_config.json", 1,
            f"type `{t}` appears to be serialized into the App Group but is "
            f"not listed in app_group_types, so its fields are unchecked. Add "
            f"it to scripts/privacy_guard_config.json.",
            "",
        ))
    return declared | discovered


# --------------------------------------------------------------------------
# Driver
# --------------------------------------------------------------------------

RULE_DOCS = [
    ("PG001", "error", "String-ish field on AuraSignal / an App Group type"),
    ("PG002", "error", "%{public} or print() of a text-derived value"),
    ("PG003", "error", "Keyboard extension imports network or analytics"),
    ("PG004", "error", "UserDefaults write that could contain raw text"),
    ("PG005", "error", "Committed secret (key, token, .p8)"),
    ("PG006", "error", "Raw text written to disk / Core Data / Keychain"),
    ("PG007", "error", "Hash/digest/encoding of typed text (audit CI-2c)"),
    ("PG008", "error", "Keyboard target logs a runtime value (audit CI-2a/2b)"),
    ("PG009", "error", "More than one `struct AuraSignal` (audit CI-1a)"),
    ("PG010", "error", "Inter-keystroke timing signal in the keyboard target (R30/CON9)"),
    ("PG000", "error", "Suppression comment without a real reason"),
]


def scan(roots, repo_root, cfg):
    findings: list = []
    all_swift: list = []
    files = collect_files(roots, repo_root, cfg)
    app_group_types = discover_app_group_types(files, repo_root, cfg, findings)

    for rel in files:
        abspath = os.path.join(repo_root, rel)
        ext = os.path.splitext(rel)[1].lower()

        if ext in SECRET_FILE_EXTS:
            rule_pg005(rel, [], findings)
            continue
        if ext not in TEXT_EXTS:
            continue

        lines = read_text(abspath)
        if lines is None:
            continue

        sup = parse_suppressions(lines)
        for lineno, rule, reason in sup.malformed:
            findings.append(Finding(
                "PG000", "error", rel, lineno,
                f"suppression for {rule} has no usable reason "
                f"(got {reason!r}). A suppression must state why the code is "
                f"safe, in at least 8 characters.",
                lines[lineno - 1].strip(),
            ))

        file_findings: list = []
        rule_pg005(rel, lines, file_findings)

        # Swift rules run over real .swift files and over ```swift blocks
        # embedded in markdown (audit §4.1: the verified leak lives in one).
        swift_view = None
        if ext == ".swift":
            swift_view = lines
        elif ext == ".md":
            swift_view = swift_lines_in_markdown(lines)

        if swift_view is not None:
            tainted = build_taint_set(swift_view, safe_types=sorted(app_group_types))
            rule_pg001(rel, swift_view, cfg, app_group_types, file_findings)
            rule_pg002(rel, swift_view, tainted, file_findings)
            rule_pg003(rel, swift_view, cfg, file_findings)
            rule_pg004(rel, swift_view, tainted, cfg, app_group_types, file_findings)
            rule_pg006(rel, swift_view, tainted, file_findings)
            rule_pg007(rel, swift_view, cfg, file_findings)
            rule_pg008(rel, swift_view, cfg, file_findings)
            rule_pg010(rel, swift_view, cfg, file_findings)
            if ext == ".swift":
                all_swift.append((rel, lines))

        for f in file_findings:
            if not sup.covers(f.rule, f.line):
                findings.append(f)

    rule_pg009(all_swift, findings)

    findings.sort(key=lambda f: f.sort_key())
    return findings, files


def report_text(findings, files, threshold, stream):
    blocking = [f for f in findings if SEVERITIES[f.severity] >= threshold]
    other = [f for f in findings if SEVERITIES[f.severity] < threshold]

    for f in findings:
        mark = {"error": "ERROR", "warn": "WARN ", "info": "INFO "}[f.severity]
        print(f"{mark} {f.rule}  {f.path}:{f.line}", file=stream)
        print(f"      {f.message}", file=stream)
        if f.evidence:
            print(f"      > {f.evidence}", file=stream)
        print(file=stream)

    print(f"privacy-guard: scanned {len(files)} files", file=stream)
    if not findings:
        print("privacy-guard: clean", file=stream)
    else:
        print(f"privacy-guard: {len(blocking)} blocking, "
              f"{len(other)} below threshold", file=stream)
    return 1 if blocking else 0


def report_github(findings, files, threshold, stream):
    blocking = [f for f in findings if SEVERITIES[f.severity] >= threshold]
    for f in findings:
        level = "error" if SEVERITIES[f.severity] >= threshold else "warning"
        msg = f.message.replace("\n", " ")
        if f.evidence:
            msg += f"  |  {f.evidence}"
        # Actions annotations require %-escaping of newlines/commas in the body.
        msg = msg.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
        print(f"::{level} file={f.path},line={f.line},"
              f"title={f.rule}::{msg}", file=stream)
    print(f"privacy-guard: scanned {len(files)} files, "
          f"{len(blocking)} blocking findings", file=stream)
    return 1 if blocking else 0


def report_json(findings, files, threshold, stream):
    blocking = [f for f in findings if SEVERITIES[f.severity] >= threshold]
    json.dump({
        "files_scanned": len(files),
        "blocking": len(blocking),
        "findings": [
            {
                "rule": f.rule, "severity": f.severity, "path": f.path,
                "line": f.line, "message": f.message, "evidence": f.evidence,
            } for f in findings
        ],
    }, stream, indent=2)
    print(file=stream)
    return 1 if blocking else 0


def build_parser():
    p = argparse.ArgumentParser(
        prog="privacy_guard.py",
        description="Mechanically enforce Aura's no-raw-text privacy posture.",
    )
    p.add_argument("paths", nargs="*", default=None,
                   help="files or directories to scan (default: repo root)")
    p.add_argument("--config", default=None,
                   help="path to privacy_guard_config.json")
    p.add_argument("--repo-root", default=None,
                   help="repo root for relative paths (default: script's parent)")
    p.add_argument("--format", choices=("text", "json", "github"),
                   default="text")
    p.add_argument("--min-severity", choices=tuple(SEVERITIES), default="error",
                   help="lowest severity that blocks (default: error)")
    p.add_argument("--list-rules", action="store_true")
    return p


def main(argv=None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)

    if args.list_rules:
        for rid, sev, desc in RULE_DOCS:
            print(f"{rid}  [{sev}]  {desc}")
        return 0

    repo_root = args.repo_root or os.path.dirname(
        os.path.dirname(os.path.abspath(__file__))
    )
    if not os.path.isdir(repo_root):
        print(f"privacy-guard: bad --repo-root {repo_root}", file=sys.stderr)
        return 2

    try:
        cfg = load_config(args.config, repo_root)
        roots = [os.path.abspath(p) for p in (args.paths or [repo_root])]
        findings, files = scan(roots, repo_root, cfg)
    except SystemExit_ as exc:
        print(f"privacy-guard: {exc.message}", file=sys.stderr)
        return 2

    threshold = SEVERITIES[args.min_severity]
    reporter = {"text": report_text, "json": report_json,
                "github": report_github}[args.format]
    return reporter(findings, files, threshold, sys.stdout)


if __name__ == "__main__":
    sys.exit(main())
