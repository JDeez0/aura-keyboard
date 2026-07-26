#!/usr/bin/env python3
"""
train.py — train the multinomial NB, evaluate honestly, write models/nb_v0.json.

What this reports that v0 did not:
  * 5-fold stratified cross-validation over ALL seeds (out-of-fold predictions
    for every seed), not just one 52-row holdout. With a corpus this size a
    single split is mostly noise.
  * confusion matrix
  * bootstrap 95% CIs on macro-F1, and a Wilson interval on the neutral
    false-nudge rate
  * calibration / reliability table + Brier + ECE
  * a threshold sweep over the nudge score (see threshold_sweep.py for the
    operating-point decision)
  * an alpha sweep, so the smoothing constant is chosen rather than asserted
    (v0 hardcoded alpha=0.5 against a class default of 1.0, with no note)

Usage:
  python3 src/train.py                  # CV + holdout + write model
  python3 src/train.py --augment        # re-enable templated augmentation
  python3 src/train.py --counts         # ablate binary features (use raw counts)
  python3 src/train.py --open-vocab     # ablate closed-vocab inference
  python3 src/train.py --alpha-sweep
"""
import argparse
import hashlib
import json
import os
import sys
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nb import (MultinomialNB, InferenceModel, read_jsonl, ALL_CLASSES,  # noqa: E402
                RISK_CLASSES, DEFAULT_THRESHOLD, calibrate_platt, _apply_platt)
import generate_dataset as gd  # noqa: E402
import metrics as M  # noqa: E402
from featurize import feature_type_mass  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.abspath(os.path.join(HERE, "..", "data"))
MODELS = os.path.abspath(os.path.join(HERE, "..", "models"))
os.makedirs(MODELS, exist_ok=True)

LABELS = list(ALL_CLASSES)
N_FOLDS = 5


def fold_of(seed_id: str, n_folds=N_FOLDS) -> int:
    """Deterministic fold assignment from a sha256 of the seed id — stable
    regardless of iteration order or Python version."""
    h = hashlib.sha256(f"cvfold:{seed_id}".encode("utf-8")).digest()
    return int.from_bytes(h[:4], "big") % n_folds


def cross_validate(seeds, alpha, binary, closed_vocab, augment, n_folds=N_FOLDS):
    """Stratified-ish k-fold by seed id. Train folds are augmented (if enabled);
    the held-out fold is always raw authored seeds. Returns out-of-fold
    predictions and scores for every seed."""
    # balance folds within each (label, dialect) cell
    by_cell = defaultdict(list)
    for r in seeds:
        by_cell[(r["label"], r["dialect"])].append(r)
    assign = {}
    for cell in sorted(by_cell):
        rows = sorted(by_cell[cell], key=lambda r: fold_of(r["id"]))
        for i, r in enumerate(rows):
            assign[r["id"]] = i % n_folds

    oof = []
    for k in range(n_folds):
        tr_ids = [r["id"] for r in seeds if assign[r["id"]] != k]
        te = [r for r in seeds if assign[r["id"]] == k]
        tr_rows = gd.expand(seeds, tr_ids, augment=augment)
        m = MultinomialNB(alpha=alpha, binary=binary,
                          closed_vocab=closed_vocab).fit(tr_rows)
        inf = m.inference()
        for r in te:
            pred, prob = inf.predict(r["text"])
            raw = inf.raw_score(r["text"])
            oof.append({**r, "pred": pred, "prob": prob,
                        "raw_score": raw, "score": raw, "fold": k})
    return sorted(oof, key=lambda r: r["id"])


ACCEPT_MAX_NEUTRAL_FNR = 0.10
ACCEPT_MIN_PRECISION = 0.70


def pick_operating_point(sweep,
                         max_neutral_fnr=ACCEPT_MAX_NEUTRAL_FNR,
                         min_precision=ACCEPT_MIN_PRECISION):
    """Highest recall subject to the README acceptance criteria:
    neutral false-nudge rate < 10% AND risk precision >= 0.70.
    Returns (row, met) — met=False means no threshold satisfies both, which is
    itself the honest answer and must be reported as such."""
    ok = [r for r in sweep
          if r["neutral_false_nudge_rate"] < max_neutral_fnr
          and r["precision"] >= min_precision]
    if ok:
        return max(ok, key=lambda r: (r["recall"], -r["threshold"])), True
    return max(sweep, key=lambda r: r["f1"]), False


def report_block(title, rows, labels=LABELS):
    gold = [r["label"] for r in rows]
    pred = [r["pred"] for r in rows]
    per, macro, acc = M.prf(gold, pred, labels)
    pt, lo, hi = M.bootstrap_ci(gold, pred, labels, "macro_f1")
    print(f"\n=== {title} (n={len(rows)}) ===")
    print(f"  {'class':<18}{'P':>7}{'R':>7}{'F1':>7}{'support':>9}")
    for lab in labels:
        d = per[lab]
        print(f"  {lab:<18}{d['precision']:>7.3f}{d['recall']:>7.3f}"
              f"{d['f1']:>7.3f}{d['support']:>9}")
    print(f"  accuracy   {acc:.3f}")
    print(f"  macro F1   {macro:.3f}   95% CI [{lo:.3f}, {hi:.3f}]  (item bootstrap, n=2000)")
    print("\n  confusion matrix:")
    print(M.format_confusion(M.confusion(gold, pred, labels), labels))
    return macro, (lo, hi), per


def nudge_report(rows, threshold):
    scores = [r["score"] for r in rows]
    sweep = M.threshold_sweep(rows, scores, RISK_CLASSES, [threshold])[0]
    p, lo, hi = M.wilson_ci(sweep["neutral_nudged"], sweep["neutral_n"])
    print(f"\n  nudge @ score >= {threshold:.2f}")
    print(f"    risk precision        {sweep['precision']:.3f}")
    print(f"    risk recall           {sweep['recall']:.3f}")
    print(f"    high_regret recall    {sweep['high_regret_recall']:.3f} "
          f"({sweep['hrr_caught']}/{sweep['hrr_n']})")
    print(f"    neutral false-nudge   {p:.3f} ({sweep['neutral_nudged']}/{sweep['neutral_n']}) "
          f"95% CI [{lo:.3f}, {hi:.3f}]  (Wilson)")
    return sweep


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--alpha", type=float, default=1.0)
    ap.add_argument("--threshold", type=float, default=None,
                    help="override the auto-selected operating point")
    ap.add_argument("--augment", action="store_true",
                    help="enable templated augmentation (off by default)")
    ap.add_argument("--counts", action="store_true", help="raw counts instead of binary")
    ap.add_argument("--open-vocab", action="store_true", help="score OOV feats at default_ll")
    ap.add_argument("--alpha-sweep", action="store_true")
    ap.add_argument("--no-write", action="store_true")
    a = ap.parse_args()
    a.threshold_explicit = a.threshold is not None
    if a.threshold is None:
        a.threshold = DEFAULT_THRESHOLD

    augment = a.augment
    binary = not a.counts
    closed = not a.open_vocab

    seeds = gd.load_seeds()
    print(f"config: alpha={a.alpha} binary={binary} closed_vocab={closed} "
          f"augment_train={augment} folds={N_FOLDS}")
    print(f"seeds: {len(seeds)}  "
          f"labels={dict(sorted(Counter(r['label'] for r in seeds).items()))}  "
          f"dialects={dict(sorted(Counter(r['dialect'] for r in seeds).items()))}")

    if a.alpha_sweep:
        print("\n=== ALPHA SWEEP (5-fold CV macro-F1 over all seeds) ===")
        print("  alpha   macroF1   neutral_FNR@0.60")
        for al in (0.1, 0.25, 0.5, 1.0, 2.0, 3.0, 5.0):
            oof = cross_validate(seeds, al, binary, closed, augment)
            _, macro, _ = M.prf([r["label"] for r in oof], [r["pred"] for r in oof], LABELS)
            sw = M.threshold_sweep(oof, [r["score"] for r in oof], RISK_CLASSES,
                                   [a.threshold])[0]
            print(f"  {al:<7} {macro:.3f}     {sw['neutral_false_nudge_rate']:.3f}")
        return

    # --- feature-space composition (the README's "word signal" claim) ---
    mass = feature_type_mass([r["text"] for r in seeds], binary=binary)
    tt = sum(mass["types"].values())
    char_types = sum(v for k, v in mass["types"].items() if k.startswith("c"))
    print(f"\nfeature space over seeds: {tt} types; "
          f"char-ngrams {char_types}/{tt} = {char_types/tt:.1%}; "
          f"word feats {(tt-char_types)/tt:.1%}")

    # --- cross-validation: the headline number ---
    oof = cross_validate(seeds, a.alpha, binary, closed, augment)
    cv_macro, cv_ci, _ = report_block(f"{N_FOLDS}-FOLD CV, out-of-fold, raw seeds", oof)

    is_risky = [r["label"] in RISK_CLASSES for r in oof]
    raw = [r["raw_score"] for r in oof]

    _, brier0, ece0 = M.reliability(raw, is_risky)
    cal_a, cal_b = calibrate_platt(raw, is_risky)
    for r in oof:
        r["score"] = _apply_platt(r["raw_score"], cal_a, cal_b)
    rel, brier, ece = M.reliability([r["score"] for r in oof], is_risky)
    print(f"\n  Platt calibration fitted out-of-fold: a={cal_a:.4f} b={cal_b:.4f}")
    print(f"  uncalibrated: Brier={brier0:.4f} ECE={ece0:.4f}  ->  "
          f"calibrated: Brier={brier:.4f} ECE={ece:.4f}")
    print("  reliability of the calibrated nudge score (out-of-fold):")
    print(M.format_reliability(rel, brier, ece))

    grid = [round(0.02 * i, 2) for i in range(2, 50)]
    sweep = M.threshold_sweep(oof, [r["score"] for r in oof], RISK_CLASSES, grid)
    op, met = pick_operating_point(sweep)
    threshold = a.threshold if a.threshold_explicit else op["threshold"]
    print("\n  threshold sweep (out-of-fold, calibrated score):")
    print(M.format_sweep([r for r in sweep if round(r["threshold"] * 100) % 5 == 0]))
    print(f"\n  acceptance criteria: neutral FNR < {ACCEPT_MAX_NEUTRAL_FNR:.0%} "
          f"AND risk precision >= {ACCEPT_MIN_PRECISION:.2f}")
    if met:
        print(f"  MET at threshold {op['threshold']:.2f}: P={op['precision']:.3f} "
              f"R={op['recall']:.3f} neutralFNR={op['neutral_false_nudge_rate']:.3f} "
              f"hrrRecall={op['high_regret_recall']:.3f}")
    else:
        print("  NOT MET at any threshold — falling back to best-F1 point "
              f"{op['threshold']:.2f}")
    print(f"  selected operating threshold: {threshold:.2f}")

    cv_sweep = nudge_report(oof, threshold)

    # --- fixed holdout, for the shipped model + golden tests ---
    gd.build(augment=augment, quiet=True)
    train_rows = read_jsonl(os.path.join(DATA, "train.jsonl"))
    test_rows = read_jsonl(os.path.join(DATA, "test.jsonl"))
    model = (MultinomialNB(alpha=a.alpha, binary=binary, closed_vocab=closed)
             .fit(train_rows).set_calibration(cal_a, cal_b))
    inf = model.inference(threshold)

    for r in train_rows:
        r["pred"], r["prob"] = inf.predict(r["text"])
        r["score"] = inf.score(r["text"])
    for r in test_rows:
        r["pred"], r["prob"] = inf.predict(r["text"])
        r["score"] = inf.score(r["text"])

    report_block("TRAIN (fit, not a generalization estimate)", train_rows)
    report_block(f"HOLDOUT ({len(test_rows)} raw seeds, never augmented)", test_rows)
    ho_sweep = nudge_report(test_rows, threshold)

    if not a.no_write:
        out = os.path.join(MODELS, "nb_v0.json")
        model.to_json(out, threshold)
        sz = os.path.getsize(out)
        print(f"\nwrote {out}  ({sz/1024:.1f} KB, vocab_size={len(model.vocab)}, "
              f"schema_version=2)")
        summary = {
            "config": {"alpha": a.alpha, "binary": binary, "closed_vocab": closed,
                       "augment_train": augment, "threshold": threshold,
                       "folds": N_FOLDS,
                       "calibration": {"a": round(cal_a, 6), "b": round(cal_b, 6)},
                       "acceptance_met": met},
            "cv_macro_f1": round(cv_macro, 4),
            "cv_macro_f1_ci95": [round(cv_ci[0], 4), round(cv_ci[1], 4)],
            "cv_nudge": {k: (round(v, 4) if isinstance(v, float) else v)
                         for k, v in cv_sweep.items()},
            "holdout_nudge": {k: (round(v, 4) if isinstance(v, float) else v)
                              for k, v in ho_sweep.items()},
            "calibration": {"brier": round(brier, 4), "ece": round(ece, 4),
                            "brier_uncalibrated": round(brier0, 4),
                            "ece_uncalibrated": round(ece0, 4)},
            "model_bytes": sz, "vocab_size": len(model.vocab),
        }
        with open(os.path.join(MODELS, "metrics.json"), "w", encoding="utf-8") as f:
            json.dump(summary, f, indent=2, sort_keys=True)
            f.write("\n")
        print(f"wrote {os.path.join(MODELS, 'metrics.json')}")


if __name__ == "__main__":
    main()
