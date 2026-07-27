#!/usr/bin/env python3
"""
verify_guard_fixtures.py — prove, visibly, that the privacy guard catches each
deliberately-bad fixture, and stays silent on the good one.

The unit tests in scripts/tests/test_privacy_guard.py assert this in detail.
This script exists because a passing test suite is a green tick, and a green
tick is not evidence anybody can read. It prints a table showing which rule
fired on which fixture, so a reviewer — or an auditor asking "how do you know
your privacy checks work?" — can see the answer rather than trust it.

EXIT CODES
  0  every fixture behaved as declared
  1  a fixture did not produce its expected rule, or the clean control produced
     a finding
  2  invocation error
"""

from __future__ import annotations

import os
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO_ROOT, "scripts"))

import privacy_guard as pg  # noqa: E402

FIXTURES = os.path.join(REPO_ROOT, "scripts", "tests", "fixtures")
FIXTURE_REL = "scripts/tests/fixtures"

# fixture -> rules that MUST fire (empty tuple = must produce nothing at all)
EXPECTATIONS = {
    "pg001_signal_string_field.swift":       ("PG001",),
    "pg002_public_log.swift":                ("PG002",),
    "pg003_network_egress.swift":            ("PG003",),
    "pg004_userdefaults_text.swift":         ("PG004",),
    "pg005_secrets.txt":                     ("PG005",),
    "pg006_disk_write.swift":                ("PG006",),
    "pg007_pg008_keyboard_derive.swift":     ("PG007", "PG008"),
    "pg010_keystroke_timing.swift":          ("PG010",),
    "pg000_bad_suppression.swift":           ("PG000", "PG004"),
    "clean_ok.swift":                        (),
}

DESCRIPTIONS = {
    "PG000": "suppression with no reason",
    "PG001": "text-capable field on an App Group type",
    "PG002": "typed text logged at public privacy",
    "PG003": "keyboard target reaching the network",
    "PG004": "UserDefaults write that could carry text",
    "PG005": "committed secret",
    "PG006": "raw text persisted to disk/Keychain",
    "PG007": "hash/encoding of typed text (audit CI-2c)",
    "PG008": "keyboard logs a runtime value (audit CI-2a/2b)",
    "PG009": "duplicate `struct AuraSignal` (audit CI-1a)",
    "PG010": "inter-keystroke timing signal in the keyboard target (R30/CON9)",
}


def config():
    cfg = pg.load_config(None, REPO_ROOT)
    cfg["exclude_globs"] = []
    cfg["exclude_dirs"] = [".git", "__pycache__"]
    cfg["keyboard_extension_globs"] = [
        f"{FIXTURE_REL}/pg003_network_egress.swift",
        f"{FIXTURE_REL}/pg007_pg008_keyboard_derive.swift",
        f"{FIXTURE_REL}/pg010_keystroke_timing.swift",
    ]
    cfg["keyboard_exclude_globs"] = []
    cfg["app_group_types"] = ["AuraSignal", "FixtureSignal"]
    cfg["allow_string_fields"] = dict(cfg["allow_string_fields"])
    cfg["allow_string_fields"]["FixtureSignal.ruleID"] = (
        "Fixture mirror of AuraSignal.ruleID — closed set of build-time constants."
    )
    return cfg


def main() -> int:
    if not os.path.isdir(FIXTURES):
        print(f"verify-guard-fixtures: no fixtures at {FIXTURES}", file=sys.stderr)
        return 2

    cfg = config()
    failures = []

    print("Each fixture below is deliberately wrong in one specific way.")
    print("The guard must catch it. `clean_ok.swift` is correct and must be silent.\n")
    header = f"{'FIXTURE':<40} {'EXPECTED':<12} {'FIRED':<26} RESULT"
    print(header)
    print("-" * len(header))

    for fixture, expected in sorted(EXPECTATIONS.items()):
        path = os.path.join(FIXTURES, fixture)
        if not os.path.exists(path):
            failures.append(f"{fixture}: fixture file is missing")
            print(f"{fixture:<40} {'/'.join(expected) or '(none)':<12} "
                  f"{'-':<26} MISSING")
            continue
        findings, _ = pg.scan([path], REPO_ROOT, cfg)
        fired = sorted({f.rule for f in findings})
        counts = {r: sum(1 for f in findings if f.rule == r) for r in fired}
        fired_str = ", ".join(f"{r}x{counts[r]}" for r in fired) or "(none)"

        if expected:
            missing = [r for r in expected if r not in fired]
            ok = not missing
            if missing:
                failures.append(f"{fixture}: expected {missing} but the guard "
                                f"did not fire them")
        else:
            ok = not findings
            if findings:
                failures.append(
                    f"{fixture}: control fixture must be silent, but got " +
                    "; ".join(f"{f.rule} line {f.line}" for f in findings))

        print(f"{fixture:<40} {'/'.join(expected) or '(none)':<12} "
              f"{fired_str:<26} {'PASS' if ok else 'FAIL'}")

    print("\nRules exercised:")
    for rule in sorted(DESCRIPTIONS):
        print(f"  {rule}  {DESCRIPTIONS[rule]}")

    if failures:
        print("\nFAILURES:")
        for f in failures:
            print(f"  - {f}")
        return 1

    print("\nverify-guard-fixtures: all fixtures behaved as declared")
    return 0


if __name__ == "__main__":
    sys.exit(main())
