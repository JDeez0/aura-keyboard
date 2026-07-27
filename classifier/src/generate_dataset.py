#!/usr/bin/env python3
"""
generate_dataset.py — build train/test splits from data/seed_exemplars.jsonl.

Task framing (planning/06-classifier-design.md §1): 3-class escalation/regret-risk.
  neutral            ordinary messaging; no regret risk
  escalating         heated, charged, building toward something the sender may regret
  high_regret_risk   the message the sender very likely wishes they could undo

DETERMINISM CONTRACT
--------------------
Running this script twice on the same seed file must produce byte-identical
train.jsonl / test.jsonl. v0 did not: `vary()` built a `set` of strings and
sliced `list(out)[:6]`, and CPython salts string hashing per process
(PYTHONHASHSEED), so the six variants kept per seed were different on every
run despite `random.seed(42)`. Three consecutive v0 runs produced three
different sha256 digests. Every reported v0 metric was therefore
irreproducible.

The rules here:
  * no iteration over a `set` ever reaches the output;
  * every shuffle/choice uses an explicitly seeded `random.Random`, keyed by a
    sha256 of (GLOBAL_SEED, seed id) so a seed's variants do not depend on the
    order seeds are visited;
  * dedupe preserves insertion order via `dict.fromkeys`, never `set`;
  * `data/DATASET_MANIFEST.json` records a sha256 of every emitted file so CI
    can assert reproducibility (`python3 src/generate_dataset.py --check`).

SPLIT POLICY
------------
Split is BY SEED, stratified by label. Augmented variants of a seed never
straddle the split.

The TEST side is deliberately NOT augmented. v0 augmented both sides, which
turned 11 held-out seeds into 77 test rows — a 7x inflation of apparent sample
size carrying zero additional independent information, with no confidence
interval reported. Held-out rows here are real authored seeds, one row each,
so `support` in the metrics table is the true effective n.
"""
import argparse
import hashlib
import json
import os
import random
import sys
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nb import read_jsonl, write_jsonl  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.abspath(os.path.join(HERE, "..", "data"))
SEED_FILE = os.path.join(DATA, "seed_exemplars.jsonl")
CFA_FILE = os.path.join(DATA, "seed_exemplars_cfa.jsonl")
PROBE_FILE = os.path.join(DATA, "probe_pairs.jsonl")
MANIFEST = os.path.join(DATA, "DATASET_MANIFEST.json")

GLOBAL_SEED = 42
TEST_FRACTION = 0.20
MAX_VARIANTS = 4

# Augmentation is OFF by default. Measured, not assumed: at a matched neutral
# false-nudge rate of 10% on 5-fold out-of-fold CV over the 270-seed corpus
# (252 author-original + 18 hand-authored register-counterfactual, issue #16),
# augmentation moves macro-F1 0.688 (off) -> 0.697 (on) but matched-FNR risk
# recall is unchanged (0.775 both) and high_regret recall is slightly worse
# (0.837 -> 0.814) — no clear benefit on the metric that matters, inside the
# bootstrap CI either way. It also inflates the row count up to 5x, which makes
# the dataset look larger than the independent examples it actually contains.
# `--augment` re-enables it; see README "Augmentation ablation". Re-measure
# after any corpus change — these numbers move.
DEFAULT_AUGMENT = False

LABELS = ("neutral", "escalating", "high_regret_risk")
DIALECTS = ("sae", "aave", "internet-casual")

# Augmentation operators. Each is (name, weight, fn). Weights are honoured
# because we draw from a weighted list — v0 declared weights by repeating ""
# inside PREFIXES/SUFFIXES and then dropped every duplicate into a `set`,
# so the intended bias toward "leave it alone" was silently discarded.
_PREFIXES = ["ugh ", "smh ", "honestly ", "like ", "fr ", "ok so ", "wait "]
_SUFFIXES = ["...", ".", "?!", " smh", " lol", " fr", " ok", " anyway"]
_EMPHASIS = ["!!", "!!!", "?!?"]


def _rng_for(seed_id: str) -> random.Random:
    h = hashlib.sha256(f"{GLOBAL_SEED}:{seed_id}".encode("utf-8")).digest()
    return random.Random(int.from_bytes(h[:8], "big"))


def variants(text: str, seed_id: str, k: int = MAX_VARIANTS) -> list:
    """Deterministic, order-stable list of up to k surface variants.

    NOTE ON WHAT THIS IS AND IS NOT: these are punctuation/case/filler
    perturbations. They add surface robustness. They do NOT add semantic
    diversity and they do NOT add statistical power. Real volume comes from
    more authored seeds (data/seed_exemplars.jsonl) or LLM synthesis on a
    machine with model access. Off by default; --augment enables.
    """
    rng = _rng_for(seed_id)
    ops = []
    for p in _PREFIXES:
        ops.append(("prefix", p + text))
    for s in _SUFFIXES:
        ops.append(("suffix", text + s))
    for e in _EMPHASIS:
        ops.append(("emphasis", text + e))
    # NOTE: no `text.upper()` operator. featurize() lowercases before doing
    # anything else, so an uppercased variant produces a BYTE-IDENTICAL feature
    # dict — v0 emitted it as "light case variation" but it was a pure duplicate
    # row that silently doubled that seed's weight. Verified:
    #   featurize(t) == featurize(t.upper())  ->  True
    ops.append(("nopunct", "".join(ch for ch in text if ch not in ",.!?;:")))
    # Deterministic sample without replacement: shuffle a fixed-order list.
    idx = list(range(len(ops)))
    rng.shuffle(idx)
    out = []
    for i in idx:
        _, v = ops[i]
        v = v.strip()
        if v and v != text:
            out.append(v)
        if len(out) >= k:
            break
    # order-preserving dedupe (never a set)
    return list(dict.fromkeys(out))


def load_seeds(path=SEED_FILE, cfa_path=CFA_FILE):
    """Load the 252 hand-authored seeds and, if present, merge in
    `data/seed_exemplars_cfa.jsonl` — hand-authored register counterfactuals
    (issue #16: bias gate fail, AAVE under-triggering). Each counterfactual
    mirrors an existing seed's content/label but is written in a different
    register, so register is decorrelated from label rather than confounded
    with it. `path` is never rewritten; the counterfactual set lives in its
    own file so provenance stays visible (`source` field on every row: seeds
    from `path` are tagged `author-original` if untagged, rows from
    `cfa_path` are tagged `hand-authored-counterfactual`)."""
    rows = read_jsonl(path)
    for r in rows:
        r.setdefault("source", "author-original")
    if cfa_path and os.path.exists(cfa_path):
        cfa_rows = read_jsonl(cfa_path)
        for r in cfa_rows:
            r.setdefault("source", "hand-authored-counterfactual")
        rows = rows + cfa_rows
    ids = [r["id"] for r in rows]
    if len(set(ids)) != len(ids):
        dupes = [i for i, n in Counter(ids).items() if n > 1]
        raise SystemExit(f"duplicate seed ids: {dupes}")
    texts = [r["text"] for r in rows]
    if len(set(texts)) != len(texts):
        dupes = [t for t, n in Counter(texts).items() if n > 1]
        raise SystemExit(f"duplicate seed texts: {dupes}")
    for r in rows:
        if r["label"] not in LABELS:
            raise SystemExit(f"bad label {r['label']!r} on {r['id']}")
        if r["dialect"] not in DIALECTS:
            raise SystemExit(f"bad dialect {r['dialect']!r} on {r['id']}")
    # canonical order: by id, so downstream is independent of file order
    return sorted(rows, key=lambda r: r["id"])


def split_seeds(seeds, test_fraction=TEST_FRACTION):
    """Stratified by (label, dialect) so the held-out set stays register-balanced
    and the bias audit has cells to work with. Deterministic."""
    by_cell = defaultdict(list)
    for r in seeds:
        by_cell[(r["label"], r["dialect"])].append(r["id"])
    train_ids, test_ids = [], []
    for cell in sorted(by_cell):
        ids = sorted(by_cell[cell])
        rng = random.Random(int.from_bytes(
            hashlib.sha256(f"{GLOBAL_SEED}:split:{cell}".encode()).digest()[:8], "big"))
        rng.shuffle(ids)
        n_test = max(1, round(len(ids) * test_fraction))
        test_ids.extend(ids[:n_test])
        train_ids.extend(ids[n_test:])
    return sorted(train_ids), sorted(test_ids)


def expand(seeds, ids, augment=True):
    by_id = {r["id"]: r for r in seeds}
    rows = []
    for sid in sorted(ids):
        s = by_id[sid]
        base = {"text": s["text"], "label": s["label"], "dialect": s["dialect"],
                "sid": sid, "origin": "seed"}
        rows.append(base)
        if augment:
            for j, v in enumerate(variants(s["text"], sid)):
                rows.append({"text": v, "label": s["label"], "dialect": s["dialect"],
                             "sid": sid, "origin": f"aug{j}"})
    return rows


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def build(augment=DEFAULT_AUGMENT, test_fraction=TEST_FRACTION, quiet=False):
    seeds = load_seeds()
    train_ids, test_ids = split_seeds(seeds, test_fraction)
    train = expand(seeds, train_ids, augment=augment)
    test = expand(seeds, test_ids, augment=False)  # never augment the holdout

    write_jsonl(os.path.join(DATA, "train.jsonl"), train)
    write_jsonl(os.path.join(DATA, "test.jsonl"), test)

    manifest = {
        "global_seed": GLOBAL_SEED,
        "test_fraction": test_fraction,
        "augment_train": augment,
        "max_variants": MAX_VARIANTS,
        "augment_test": False,
        "counts": {
            "seeds": len(seeds),
            "train_seeds": len(train_ids),
            "test_seeds": len(test_ids),
            "train_rows": len(train),
            "test_rows": len(test),
        },
        "seed_label_dist": dict(sorted(Counter(r["label"] for r in seeds).items())),
        "seed_dialect_dist": dict(sorted(Counter(r["dialect"] for r in seeds).items())),
        "seed_source_dist": dict(sorted(Counter(r.get("source", "author-original")
                                                 for r in seeds).items())),
        "test_label_dist": dict(sorted(Counter(r["label"] for r in test).items())),
        "test_dialect_dist": dict(sorted(Counter(r["dialect"] for r in test).items())),
        "sha256": {
            "seed_exemplars.jsonl": sha256_file(SEED_FILE),
            "seed_exemplars_cfa.jsonl": sha256_file(CFA_FILE) if os.path.exists(CFA_FILE) else None,
            "probe_pairs.jsonl": sha256_file(PROBE_FILE) if os.path.exists(PROBE_FILE) else None,
            "train.jsonl": sha256_file(os.path.join(DATA, "train.jsonl")),
            "test.jsonl": sha256_file(os.path.join(DATA, "test.jsonl")),
        },
    }
    with open(MANIFEST, "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2, sort_keys=True)
        f.write("\n")

    if not quiet:
        print(f"seeds:            {len(seeds)}")
        print(f"  by label:       {manifest['seed_label_dist']}")
        print(f"  by dialect:     {manifest['seed_dialect_dist']}")
        print(f"  by source:      {manifest['seed_source_dist']}")
        print(f"split (by seed):  train={len(train_ids)} test={len(test_ids)}")
        print(f"rows:             train={len(train)} (augment={augment})  test={len(test)} (raw seeds)")
        print(f"  test by label:  {manifest['test_label_dist']}")
        print(f"  test by dialect:{manifest['test_dialect_dist']}")
        print("sha256:")
        for k, v in sorted(manifest["sha256"].items()):
            print(f"  {k:24} {v}")
        print(f"wrote data/train.jsonl, data/test.jsonl, data/DATASET_MANIFEST.json")
    return manifest


def check():
    """Regenerate and assert the digests match the committed manifest."""
    if not os.path.exists(MANIFEST):
        print("no DATASET_MANIFEST.json — run without --check first")
        return 1
    with open(MANIFEST, encoding="utf-8") as f:
        old = json.load(f)
    new = build(augment=old.get("augment_train", DEFAULT_AUGMENT),
                test_fraction=old.get("test_fraction", TEST_FRACTION), quiet=True)
    ok = True
    for k, v in sorted(old["sha256"].items()):
        got = new["sha256"].get(k)
        status = "ok" if got == v else "MISMATCH"
        if got != v:
            ok = False
        print(f"  {k:24} {status}")
        if got != v:
            print(f"      expected {v}\n      got      {got}")
    print("DETERMINISM:", "PASS" if ok else "FAIL")
    return 0 if ok else 1


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--augment", action="store_true",
                    help="enable templated augmentation (off by default; measured to add nothing)")
    ap.add_argument("--test-fraction", type=float, default=TEST_FRACTION)
    ap.add_argument("--check", action="store_true",
                    help="regenerate and verify sha256 against DATASET_MANIFEST.json")
    a = ap.parse_args()
    if a.check:
        sys.exit(check())
    build(augment=a.augment, test_fraction=a.test_fraction)
