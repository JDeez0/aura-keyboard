#!/usr/bin/env python3
"""
threshold_sweep.py — operating-point tooling.

Two jobs:

1.  `python3 src/threshold_sweep.py`
    Full sweep of the nudge threshold against the README acceptance criteria,
    printing (threshold -> precision, recall, neutral-false-nudge-rate,
    high_regret recall) and naming the chosen operating point.

2.  `python3 src/threshold_sweep.py --compare`
    Config ablations compared AT A MATCHED OPERATING POINT.

Why #2 exists: comparing two configs at a FIXED threshold is invalid whenever
they produce differently-scaled scores, which every one of these ablations does.
The v0-era habit of quoting "neutral false-nudge rate @ prob>=0.5" across
different models compares a knob position, not a model. The honest comparison
holds the neutral false-nudge rate constant (the quantity the product cares
about capping) and asks which config recovers the most risk recall there.

All numbers come from 5-fold out-of-fold predictions over all seeds (252
author-original + a hand-authored register-counterfactual set, issue #16),
never from the training fit.
"""
import argparse
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_dataset as gd  # noqa: E402
import metrics as M  # noqa: E402
from nb import RISK_CLASSES, calibrate_platt, _apply_platt  # noqa: E402
from train import (cross_validate, pick_operating_point, LABELS,  # noqa: E402
                   ACCEPT_MAX_NEUTRAL_FNR, ACCEPT_MIN_PRECISION)

GRID = [round(0.01 * i, 2) for i in range(1, 100)]


def oof_scores(seeds, alpha=1.0, binary=True, closed=True, augment=False,
               prune_register_correlated=0.0, calibrate=True,
               class_mass_balance=False):
    oof = cross_validate(seeds, alpha, binary, closed, augment,
                          prune_register_correlated=prune_register_correlated,
                          class_mass_balance=class_mass_balance)
    is_risky = [r["label"] in RISK_CLASSES for r in oof]
    raw = [r["raw_score"] for r in oof]
    if calibrate:
        a, b = calibrate_platt(raw, is_risky)
        for r in oof:
            r["score"] = _apply_platt(r["raw_score"], a, b)
    else:
        a, b = 1.0, 0.0
        for r in oof:
            r["score"] = r["raw_score"]
    return oof, (a, b)


def at_matched_fnr(sweep, target_fnr):
    """Highest-recall row whose neutral false-nudge rate is <= target."""
    ok = [r for r in sweep if r["neutral_false_nudge_rate"] <= target_fnr]
    if not ok:
        return None
    return max(ok, key=lambda r: (r["recall"], -r["threshold"]))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--compare", action="store_true")
    ap.add_argument("--target-fnr", type=float, default=ACCEPT_MAX_NEUTRAL_FNR)
    ap.add_argument("--include-external", action="store_true",
                    help="merge data/external_neutral.jsonl, capped real-world neutral text "
                         "(off by default; see tools/prepare_external_corpus.py)")
    ap.add_argument("--class-mass-balance", action="store_true",
                    help="see MultinomialNB.fit's docstring (off by default)")
    a = ap.parse_args()

    seeds = gd.load_seeds(include_external=a.include_external)

    print(f"seeds: {len(seeds)}  include_external={a.include_external}")
    if a.compare:
        configs = [
            ("baseline (alpha=1.0, binary, closed, no aug)", dict()),
            ("+ templated augmentation", dict(augment=True)),
            ("raw counts (not binary)", dict(binary=False)),
            ("open vocab (v0 OOV behaviour)", dict(closed=False)),
            ("alpha=0.1", dict(alpha=0.1)),
            ("alpha=0.5", dict(alpha=0.5)),
            ("alpha=2.0", dict(alpha=2.0)),
            ("alpha=5.0", dict(alpha=5.0)),
            ("uncalibrated score", dict(calibrate=False)),
        ]
        print(f"Matched operating point: neutral false-nudge rate <= {a.target_fnr:.0%}")
        print(f"(5-fold out-of-fold over {len(seeds)} seeds; higher risk recall is better)\n")
        print(f"  {'config':<44}{'macroF1':>9}{'thr':>7}{'P':>8}{'R':>8}"
              f"{'neutFNR':>10}{'hrrRec':>9}")
        for name, kw in configs:
            kw = dict(kw)
            kw.setdefault("class_mass_balance", a.class_mass_balance)
            oof, _ = oof_scores(seeds, **kw)
            _, macro, _ = M.prf([r["label"] for r in oof],
                                [r["pred"] for r in oof], LABELS)
            sweep = M.threshold_sweep(oof, [r["score"] for r in oof],
                                      RISK_CLASSES, GRID)
            row = at_matched_fnr(sweep, a.target_fnr)
            if row is None:
                print(f"  {name:<44}{macro:>9.3f}   -- cannot reach target FNR --")
                continue
            print(f"  {name:<44}{macro:>9.3f}{row['threshold']:>7.2f}"
                  f"{row['precision']:>8.3f}{row['recall']:>8.3f}"
                  f"{row['neutral_false_nudge_rate']:>10.3f}"
                  f"{row['high_regret_recall']:>9.3f}")
        return

    oof, (ca, cb) = oof_scores(seeds, class_mass_balance=a.class_mass_balance)
    sweep = M.threshold_sweep(oof, [r["score"] for r in oof], RISK_CLASSES, GRID)
    print(f"Platt calibration a={ca:.4f} b={cb:.4f}")
    print(f"\nFull threshold sweep (out-of-fold, n={len(seeds)}):")
    print(M.format_sweep([r for r in sweep if round(r["threshold"] * 100) % 5 == 0]))
    op, met = pick_operating_point(sweep)
    print(f"\nAcceptance criteria (classifier/README.md): "
          f"neutral FNR < {ACCEPT_MAX_NEUTRAL_FNR:.0%}, "
          f"risk precision >= {ACCEPT_MIN_PRECISION:.2f}")
    print("Criteria met:", "YES" if met else "NO")
    print(f"Chosen operating point: threshold = {op['threshold']:.2f}")
    print(f"  risk precision        {op['precision']:.3f}")
    print(f"  risk recall           {op['recall']:.3f}")
    print(f"  neutral false-nudge   {op['neutral_false_nudge_rate']:.3f} "
          f"({op['neutral_nudged']}/{op['neutral_n']})")
    print(f"  high_regret recall    {op['high_regret_recall']:.3f} "
          f"({op['hrr_caught']}/{op['hrr_n']})")
    print("\nJustification: the acceptance criteria cap the neutral false-nudge")
    print("rate at 10% and floor risk precision at 0.70. Among thresholds meeting")
    print("both, this is the one with the highest risk recall. Precision-first is")
    print("the declared design choice (06 §6): a nudge is dismissable and cheap,")
    print("but chronic misfires on ordinary messages destroy trust in the product.")
    print("The cost is visible and must be stated: at this point roughly 3 in 10")
    print("high_regret_risk messages get no nudge at all.")


if __name__ == "__main__":
    main()
