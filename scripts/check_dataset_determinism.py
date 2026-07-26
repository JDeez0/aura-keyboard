#!/usr/bin/env python3
"""
check_dataset_determinism.py — build the dataset twice, from scratch, in two
throwaway copies of the tree, and assert the outputs are byte-identical and
match classifier/data/DATASET_MANIFEST.json.

WHY THIS IS SEPARATE FROM `generate_dataset.py --check`
  That flag regenerates in-place and compares against the manifest, which is
  the right everyday check. It cannot catch a generator that is deterministic
  *within* one process but not *across* processes — which is precisely the bug
  the v0 generator had: `vary()` iterated over a `set` and sliced the first six
  elements, and CPython salts string hashing per process, so `random.seed(42)`
  bought nothing. Three consecutive runs produced three different sha256s and
  every reported v0 metric was irreproducible.

  So this script runs each build in a SEPARATE interpreter with a DIFFERENT
  PYTHONHASHSEED. Pinning PYTHONHASHSEED would make the check pass while the
  bug was still there, which is worse than not checking.

IT DOES NOT TOUCH THE WORKING TREE.
  The classifier tree is copied into a temp directory first. A determinism
  check that rewrites the files it is checking is not a check.

EXIT CODES
  0  deterministic and manifest-consistent
  1  non-deterministic, or does not match the manifest
  2  invocation error
"""

from __future__ import annotations

import hashlib
import os
import shutil
import subprocess
import sys
import tempfile

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CLASSIFIER = os.path.join(REPO_ROOT, "classifier")
OUTPUTS = ("train.jsonl", "test.jsonl")

# Two arbitrary, different, non-zero hash seeds. Different is the point.
HASH_SEEDS = ("1", "524287")


def sha256(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def build_once(workdir: str, hashseed: str):
    """Copy the classifier tree, regenerate, return {filename: sha256}."""
    dest = os.path.join(workdir, f"seed{hashseed}")
    shutil.copytree(
        CLASSIFIER, dest,
        ignore=shutil.ignore_patterns("__pycache__", ".venv", "*.pyc"),
    )
    env = dict(os.environ, PYTHONHASHSEED=hashseed, PYTHONDONTWRITEBYTECODE="1")
    proc = subprocess.run(
        [sys.executable, os.path.join("src", "generate_dataset.py")],
        cwd=dest, env=env, capture_output=True, text=True,
    )
    if proc.returncode != 0:
        print(f"generate_dataset.py failed under PYTHONHASHSEED={hashseed}:",
              file=sys.stderr)
        print(proc.stdout, file=sys.stderr)
        print(proc.stderr, file=sys.stderr)
        raise SystemExit(1)
    return {
        name: sha256(os.path.join(dest, "data", name))
        for name in OUTPUTS
    }


def main() -> int:
    if not os.path.isdir(CLASSIFIER):
        print(f"check-dataset-determinism: no classifier/ at {CLASSIFIER}",
              file=sys.stderr)
        return 2

    with tempfile.TemporaryDirectory(prefix="aura-determinism-") as tmp:
        try:
            runs = [(seed, build_once(tmp, seed)) for seed in HASH_SEEDS]
        except SystemExit as exc:
            return int(exc.code or 1)

    (seed_a, run_a), (seed_b, run_b) = runs

    print(f"Two independent builds, PYTHONHASHSEED={seed_a} and ={seed_b}:\n")
    width = max(len(n) for n in OUTPUTS)
    ok = True
    for name in OUTPUTS:
        same = run_a[name] == run_b[name]
        ok = ok and same
        print(f"  {name:<{width}}  {run_a[name][:16]}…  "
              f"{'MATCH' if same else 'DIFFER'}")
        if not same:
            print(f"  {'':<{width}}  {run_b[name][:16]}…  <- second run")

    if not ok:
        print("\nFAIL: the dataset generator is not reproducible across "
              "processes.\nEvery metric derived from this dataset is "
              "unreproducible until it is.\nLook for iteration over a set(), "
              "dict ordering assumptions, or an\nunseeded random draw.",
              file=sys.stderr)
        return 1

    # Cross-check against the committed manifest.
    manifest_path = os.path.join(CLASSIFIER, "data", "DATASET_MANIFEST.json")
    if not os.path.exists(manifest_path):
        print("\nWARNING: no data/DATASET_MANIFEST.json — the builds agree "
              "with each other but there is nothing to pin them to.")
        return 0

    import json
    with open(manifest_path, encoding="utf-8") as fh:
        manifest = json.load(fh)
    recorded = manifest.get("sha256", {})

    print("\nAgainst data/DATASET_MANIFEST.json:\n")
    mismatched = []
    for name in OUTPUTS:
        want = recorded.get(name)
        got = run_a[name]
        if want is None:
            print(f"  {name:<{width}}  NOT IN MANIFEST")
            mismatched.append(name)
        elif want != got:
            print(f"  {name:<{width}}  MISMATCH")
            print(f"  {'':<{width}}  manifest {want[:16]}…  rebuilt {got[:16]}…")
            mismatched.append(name)
        else:
            print(f"  {name:<{width}}  {got[:16]}…  MATCH")

    if mismatched:
        print("\nFAIL: the committed dataset does not match what the generator "
              "produces.\nEither the data files were hand-edited, or the "
              "generator changed without\nregenerating. Run "
              "`python3 src/generate_dataset.py` and commit the result.",
              file=sys.stderr)
        return 1

    print("\ncheck-dataset-determinism: reproducible and manifest-consistent")
    return 0


if __name__ == "__main__":
    sys.exit(main())
