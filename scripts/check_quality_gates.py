#!/usr/bin/env python3
"""
check_quality_gates.py — fail the build when classifier quality regresses.

Reads the gate definitions from classifier/quality_gates.json and the measured
numbers from the metrics file that `python3 src/train.py` writes
(classifier/models/metrics.json), and compares them.

WHY A FILE AND NOT A NUMBER IN THE WORKFLOW
  A gate that lives in CI YAML gets edited in the same commit that breaks it,
  by the person whose build is red, and nobody reviews it. In a checked-in
  file with a mandatory `note`, lowering a gate is a visible diff on a
  standalone line that a reviewer has to approve.

EXIT CODES
  0  all gates pass
  1  at least one gate fails
  2  invocation error, missing/corrupt file, or a gate naming a metric that
     does not exist (a typo in a gate must never read as "passing")
"""

from __future__ import annotations

import argparse
import json
import os
import sys

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def dotted_get(data, path):
    cur = data
    for part in path.split("."):
        if not isinstance(cur, dict) or part not in cur:
            return None, False
        cur = cur[part]
    return cur, True


def load_json(path, what):
    if not os.path.exists(path):
        raise SystemExit(f"check-quality-gates: no {what} at {path}\n"
                         f"  (run `python3 src/train.py` in classifier/ first)")
    try:
        with open(path, "r", encoding="utf-8") as fh:
            return json.load(fh)
    except ValueError as exc:
        raise SystemExit(f"check-quality-gates: {what} at {path} is not valid "
                         f"JSON: {exc}")


def main(argv=None) -> int:
    p = argparse.ArgumentParser(prog="check_quality_gates.py")
    p.add_argument("--gates",
                   default=os.path.join(REPO_ROOT, "classifier", "quality_gates.json"))
    p.add_argument("--metrics", default=None,
                   help="override the metrics file named in the gates file")
    p.add_argument("--format", choices=("text", "github"), default="text")
    args = p.parse_args(argv)

    try:
        gates_doc = load_json(args.gates, "gate file")
        metrics_path = args.metrics or os.path.join(
            REPO_ROOT, gates_doc.get("metrics_file",
                                     "classifier/models/metrics.json"))
        metrics = load_json(metrics_path, "metrics file")
    except SystemExit as exc:
        print(exc, file=sys.stderr)
        return 2

    gates = gates_doc.get("gates")
    if not isinstance(gates, list) or not gates:
        print("check-quality-gates: gate file defines no gates", file=sys.stderr)
        return 2

    placeholder = str(gates_doc.get("_status", "")).upper().startswith("PLACEHOLDER")

    failures, unknown, rows = [], [], []
    for gate in gates:
        metric = gate.get("metric")
        direction = gate.get("direction")
        threshold = gate.get("value")
        if metric is None or direction not in ("min", "max") or threshold is None:
            print(f"check-quality-gates: malformed gate {gate!r}", file=sys.stderr)
            return 2
        if not str(gate.get("note", "")).strip():
            print(f"check-quality-gates: gate on `{metric}` has no `note`. "
                  f"Every gate must say why that number is the line.",
                  file=sys.stderr)
            return 2

        actual, found = dotted_get(metrics, metric)
        if not found:
            unknown.append(metric)
            continue
        if not isinstance(actual, (int, float)):
            unknown.append(metric)
            continue

        ok = actual >= threshold if direction == "min" else actual <= threshold
        rows.append((metric, direction, threshold, actual, ok))
        if not ok:
            failures.append((metric, direction, threshold, actual, gate.get("note", "")))

    width = max((len(r[0]) for r in rows), default=10)
    for metric, direction, threshold, actual, ok in rows:
        cmp_ = ">=" if direction == "min" else "<="
        print(f"  {'PASS' if ok else 'FAIL'}  {metric:<{width}}  "
              f"{actual:.4f} {cmp_} {threshold}")

    if unknown:
        for metric in unknown:
            msg = (f"gate references `{metric}`, which is not a number in "
                   f"{os.path.relpath(metrics_path, REPO_ROOT)}. A gate that "
                   f"silently matches nothing is worse than no gate.")
            if args.format == "github":
                print(f"::error file=classifier/quality_gates.json::{msg}")
            else:
                print(f"  ERROR {msg}", file=sys.stderr)
        return 2

    for metric, direction, threshold, actual, note in failures:
        cmp_ = "below the minimum" if direction == "min" else "above the maximum"
        msg = (f"{metric} = {actual:.4f}, {cmp_} of {threshold}. {note} "
               f"If this regression is intentional, change the gate in "
               f"classifier/quality_gates.json in this PR and say why.")
        if args.format == "github":
            print(f"::error file=classifier/quality_gates.json,title="
                  f"quality gate {metric}::{msg}")
        else:
            print(f"\nGATE FAILED: {msg}", file=sys.stderr)

    if placeholder:
        warn = ("classifier/quality_gates.json is still marked PLACEHOLDER. "
                "The gate mechanism works, but these numbers are not yet a "
                "product decision. Classifier owner: set real ones.")
        if args.format == "github":
            print(f"::warning file=classifier/quality_gates.json::{warn}")
        else:
            print(f"\nNOTE: {warn}")

    print(f"\ncheck-quality-gates: {len(rows) - len(failures)}/{len(rows)} passed")
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
