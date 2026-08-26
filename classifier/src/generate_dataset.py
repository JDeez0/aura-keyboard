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
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "tools"))
import noise as _noise  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.abspath(os.path.join(HERE, "..", "data"))
SEED_FILE = os.path.join(DATA, "seed_exemplars.jsonl")
CFA_FILE = os.path.join(DATA, "seed_exemplars_cfa.jsonl")
EXTERNAL_FILE = os.path.join(DATA, "external_neutral.jsonl")
# Real warm/affectionate text, merged into the neutral class. The corpus had
# ~1 warm message in 113 neutrals, so the model had never been shown affection
# and filed it with the attacks (AUC hostility-vs-warmth 0.530, a coin flip).
# See tools/prepare_warm_corpus.py for the measurement and the ablation.
WARM_FILE = os.path.join(DATA, "external_warm.jsonl")
# Real hostile text for the POSITIVE class. Its companion above does not work
# alone: warm negatives by themselves only lower the volume (real-hostility
# catch 18.5% -> 2.3%). Both sides together take AUC 0.554 -> 0.940.
HOSTILE_FILE = os.path.join(DATA, "external_hostile.jsonl")
# Short warm text (≤6 words). The longer-message filter on WARM_FILE
# excluded the very messages the founder sends to friends: "miss you",
# "love you", "thank you". Without this, the model over-fires on short
# warm text because the warm corpus never taught it what warm short text
# looks like. See tools/prepare_short_warm_corpus.py for the measurement.
SHORT_WARM_FILE = os.path.join(DATA, "external_short_warm.jsonl")
PROBE_FILE = os.path.join(DATA, "probe_pairs.jsonl")
MANIFEST = os.path.join(DATA, "DATASET_MANIFEST.json")

GLOBAL_SEED = 42
TEST_FRACTION = 0.20
MAX_VARIANTS = 4

# Off by default, like every other knob on this page — see
# tools/prepare_external_corpus.py's module docstring for the measured
# before/after (macro-F1 0.697 -> 0.727, no escalating-recall collapse at this
# cap) and why an unbounded dump of the same source collapsed escalating
# recall 0.707 -> 0.087. `--include-external` on generate_dataset.py/train.py/
# threshold_sweep.py/bias_audit.py re-enables it.
# ON as of 2026-08-16. Measured, and it is the single biggest quality change
# available: the model had been trained almost entirely on text we wrote
# ourselves, which it fits perfectly (0% false alarms on anything it has seen)
# and which does not resemble real messages (~18% on anything it has not).
# Training against real ordinary text cut false alarms on held-out REAL messages
# from 8.6% to 2.9%, at a cost of at most 8 points of risk recall — and that
# cost is overstated, because the risky holdout is made of seeds the old model
# trained on. For a product whose whole risk is interrupting people wrongly,
# that is the right side of the trade.
#
# The counter-experiment is why this is not simply "more data": adding 270 MORE
# HAND-AUTHORED examples the same day moved cross-validated macro-F1 from 0.684
# to 0.872 while making real-world false alarms WORSE, 17.6% to 23%. More of the
# same kind of data inflates the scoreboard and degrades the product.
DEFAULT_INCLUDE_EXTERNAL = True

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

# Noise augmentation is a SEPARATE mechanism from the templated `--augment`
# above, added later, and off by default for the same reason: measure before
# shipping. It exists to close a real, confirmed gap — the corpus was 100%
# correctly-spelled and the model's own n-gram vocabulary had therefore never
# seen a typo'd token, even though `tools/noise.py`-simulated noise showed the
# TRAINED model degrades gracefully at inference time anyway (95% -> 90% risk
# recall from 0% to 20% simulated char error, well above the ~1-8% real
# mobile-typing error rates in the HCI literature). This adds noisy variants
# to TRAIN only, never TEST, matching the existing augmentation's split
# policy — `expand()`'s test call is hardcoded `augment=False` regardless.
NOISE_RATES = (0.05, 0.10)


def noisy_variants(text: str, seed_id: str, rates=NOISE_RATES) -> list:
    """One noisy variant per rate in `rates`, deterministic per seed id."""
    rng = _rng_for(f"noise:{seed_id}")
    out = []
    for rate in rates:
        v = _noise.inject(text, rate, rng)
        if v and v != text:
            out.append(v)
    return list(dict.fromkeys(out))

LABELS = ("neutral", "escalating", "high_regret_risk")
# The three AUTHORIAL register tags on the hand-authored seed corpus. Kept at
# exactly these three on purpose — tests/test_dataset.py asserts every
# (label, dialect) cell in DIALECTS is populated and balanced across the seed
# corpus, and probe_pairs.jsonl carries one variant per DIALECTS entry, so
# this tuple is "the registers the hand-authored corpus deliberately covers",
# not "every dialect tag that appears anywhere in the pipeline".
DIALECTS = ("sae", "aave", "internet-casual")

# data/external_neutral.jsonl (real-world text, no register annotation at
# all — see tools/prepare_external_corpus.py) is tagged with this instead of
# a DIALECTS member: labeling it "internet-casual" or any other register
# would be a fabricated annotation, not a recovered one. It is validated
# against this constant, not against DIALECTS, and bias_audit.py's REGISTERS
# tuple deliberately excludes it too — those rows train and cross-validate
# normally but never enter a fairness stratification they have no annotation
# to support.
EXTERNAL_DIALECT = "unlabeled"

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


def load_seeds(path=SEED_FILE, cfa_path=CFA_FILE, external_path=EXTERNAL_FILE,
                include_external=DEFAULT_INCLUDE_EXTERNAL, warm_path=WARM_FILE,
                hostile_path=HOSTILE_FILE, short_warm_path=SHORT_WARM_FILE):
    """Load the 252 hand-authored seeds and, if present, merge in
    `data/seed_exemplars_cfa.jsonl` — hand-authored register counterfactuals
    (issue #16: bias gate fail, AAVE under-triggering). Each counterfactual
    mirrors an existing seed's content/label but is written in a different
    register, so register is decorrelated from label rather than confounded
    with it. `path` is never rewritten; the counterfactual set lives in its
    own file so provenance stays visible (`source` field on every row: seeds
    from `path` are tagged `author-original` if untagged, rows from
    `cfa_path` are tagged `hand-authored-counterfactual`).

    If `include_external` is set, also merges `external_path` — capped,
    real-world neutral text from a third-party corpus (see
    tools/prepare_external_corpus.py). Off by default; every consumer of
    this function exposes `--include-external` to opt in, measured before
    shipping like every other knob in this pipeline."""
    rows = read_jsonl(path)
    for r in rows:
        r.setdefault("source", "author-original")
    if cfa_path and os.path.exists(cfa_path):
        cfa_rows = read_jsonl(cfa_path)
        for r in cfa_rows:
            r.setdefault("source", "hand-authored-counterfactual")
        rows = rows + cfa_rows
    for r in rows:
        if r["label"] not in LABELS:
            raise SystemExit(f"bad label {r['label']!r} on {r['id']}")
        if r["dialect"] not in DIALECTS:
            raise SystemExit(f"bad dialect {r['dialect']!r} on {r['id']}")
    ext_rows = []
    if include_external:
        for src_path, tag in ((external_path, "external-corpus"),
                              (warm_path, "external-corpus-warm"),
                              (hostile_path, "external-corpus-hostile"),
                              (short_warm_path, "external-corpus-short-warm")):
            if not src_path or not os.path.exists(src_path):
                continue
            batch = read_jsonl(src_path)
            for r in batch:
                r.setdefault("source", tag)
                if r["label"] not in LABELS:
                    raise SystemExit(f"bad label {r['label']!r} on {r['id']}")
                if r["dialect"] != EXTERNAL_DIALECT:
                    raise SystemExit(
                        f"external row {r['id']} has dialect {r['dialect']!r}, "
                        f"expected {EXTERNAL_DIALECT!r}")
            ext_rows = ext_rows + batch
    rows = rows + ext_rows
    ids = [r["id"] for r in rows]
    if len(set(ids)) != len(ids):
        dupes = [i for i, n in Counter(ids).items() if n > 1]
        raise SystemExit(f"duplicate seed ids: {dupes}")
    texts = [r["text"] for r in rows]
    if len(set(texts)) != len(texts):
        dupes = [t for t, n in Counter(texts).items() if n > 1]
        raise SystemExit(f"duplicate seed texts: {dupes}")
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


def expand(seeds, ids, augment=True, augment_noise=False):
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
        if augment_noise:
            for j, v in enumerate(noisy_variants(s["text"], sid)):
                rows.append({"text": v, "label": s["label"], "dialect": s["dialect"],
                             "sid": sid, "origin": f"noise{j}"})
    return rows


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def build(augment=DEFAULT_AUGMENT, augment_noise=False, test_fraction=TEST_FRACTION, quiet=False,
          include_external=DEFAULT_INCLUDE_EXTERNAL):
    seeds = load_seeds(include_external=include_external)
    train_ids, test_ids = split_seeds(seeds, test_fraction)
    train = expand(seeds, train_ids, augment=augment, augment_noise=augment_noise)
    test = expand(seeds, test_ids, augment=False, augment_noise=False)  # never augment the holdout

    write_jsonl(os.path.join(DATA, "train.jsonl"), train)
    write_jsonl(os.path.join(DATA, "test.jsonl"), test)

    manifest = {
        "global_seed": GLOBAL_SEED,
        "test_fraction": test_fraction,
        "augment_train": augment,
        "augment_noise_train": augment_noise,
        "noise_rates": list(NOISE_RATES) if augment_noise else [],
        "include_external": include_external,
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
            "external_neutral.jsonl": sha256_file(EXTERNAL_FILE) if os.path.exists(EXTERNAL_FILE) else None,
            "external_short_warm.jsonl": sha256_file(SHORT_WARM_FILE) if os.path.exists(SHORT_WARM_FILE) else None,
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
                augment_noise=old.get("augment_noise_train", False),
                test_fraction=old.get("test_fraction", TEST_FRACTION),
                include_external=old.get("include_external", DEFAULT_INCLUDE_EXTERNAL), quiet=True)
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
    ap.add_argument("--augment-noise", action="store_true",
                    help="add simulated-typo variants of train rows (off by default; see NOISE_RATES)")
    # Defaults to the module constant, which is ON. It used to be a bare
    # store_true, so the CLI silently disagreed with `train.py` about whether
    # real messages are training data: train.py wrote 255 rows WITH them and
    # fitted the shipped model, then the CLI rewrote 215 rows WITHOUT them, and
    # whichever ran last decided what got committed. The determinism gate could
    # not see it — it checks the CLI against the manifest, and both were
    # self-consistent while neither matched the model.
    ap.add_argument("--include-external", action="store_true",
                    default=DEFAULT_INCLUDE_EXTERNAL,
                    help="merge data/external_neutral.jsonl (capped real-world neutral text; "
                         "off by default, see tools/prepare_external_corpus.py)")
    ap.add_argument("--no-include-external", dest="include_external",
                    action="store_false",
                    help="hand-authored seeds only, as before 2026-08-16")
    ap.add_argument("--test-fraction", type=float, default=TEST_FRACTION)
    ap.add_argument("--check", action="store_true",
                    help="regenerate and verify sha256 against DATASET_MANIFEST.json")
    a = ap.parse_args()
    if a.check:
        sys.exit(check())
    build(augment=a.augment, augment_noise=a.augment_noise, test_fraction=a.test_fraction,
          include_external=a.include_external)
