#!/usr/bin/env python3
"""Copy the trained classifier model into the keyboard target's bundle resource.

`classifier/models/nb_v0.json` is the trained model — the source of truth, produced by
`classifier/src/train.py`. `app-host/keyboards/ios/nb_v0.json` is a copy, bundled as a
resource so the keyboard extension can load it without a network fetch. It was
previously updated by hand, which is exactly the failure mode that caused KNOWN-1: the
two files drifted (the bundled copy was still the v0 schema — `classes`/`default_ll`/
`fll`/`log_prior`/`vocab_size` only, missing `feature_config`/`schema_version`/`scoring`,
and a `high-regret-risk` label where the trainer now emits `high_regret_risk`) while
`AuraClassifier.swift` had moved on to validate the newer schema at load time and
`load()` would fail, silently falling back to the keyword-based `StubClassifier` — the
exact symptom KNOWN-1 originally described, from a different cause.

This script makes the copy mechanical instead of manual, exactly like
`generate_crisis_lexicons.py` does for the crisis term list.

USAGE
-----
    python3 scripts/sync_classifier_model.py            # copy source -> bundled copy
    python3 scripts/sync_classifier_model.py --check    # CI: exit 1 if they differ

Stdlib only, Python 3.9+.
"""

from __future__ import annotations

import argparse
import filecmp
import hashlib
import shutil
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
SOURCE = REPO_ROOT / "classifier" / "models" / "nb_v0.json"
BUNDLED = REPO_ROOT / "app-host" / "keyboards" / "ios" / "nb_v0.json"


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--check",
        action="store_true",
        help="exit 1 if the bundled copy differs from the source, without writing anything",
    )
    args = parser.parse_args()

    if not SOURCE.is_file():
        print(f"[error] source model not found: {SOURCE}", file=sys.stderr)
        print("        run: python3 classifier/src/train.py", file=sys.stderr)
        return 1

    in_sync = BUNDLED.is_file() and filecmp.cmp(SOURCE, BUNDLED, shallow=False)

    if args.check:
        if in_sync:
            print(f"[ok] {BUNDLED.relative_to(REPO_ROOT)} matches {SOURCE.relative_to(REPO_ROOT)}")
            print(f"     sha256 {sha256(SOURCE)}")
            return 0
        print(f"[FAIL] {BUNDLED.relative_to(REPO_ROOT)} is stale", file=sys.stderr)
        if BUNDLED.is_file():
            print(f"       bundled sha256 {sha256(BUNDLED)}", file=sys.stderr)
        else:
            print("       bundled copy does not exist", file=sys.stderr)
        print(f"       source  sha256 {sha256(SOURCE)}", file=sys.stderr)
        print("       run: python3 scripts/sync_classifier_model.py", file=sys.stderr)
        return 1

    if in_sync:
        print(f"[ok] already in sync: {BUNDLED.relative_to(REPO_ROOT)}")
        return 0

    BUNDLED.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SOURCE, BUNDLED)
    print(f"[write] {BUNDLED.relative_to(REPO_ROOT)}")
    print(f"        sha256 {sha256(SOURCE)}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
