#!/usr/bin/env python3
"""
bias_audit.py — register-stratified evaluation + paired-probe harness.
SHIP-BLOCKER (Phase-1 C3, hurdle H2).

The concern (06 §4): generic emotion models misclassify AAVE as "angry" ~2.5x
more than SAE. If Aura nudges one register's speakers disproportionately, it is
a wellness tool that scolds people for how they talk. That is not shippable.

WHAT CHANGED FROM v0
--------------------
v0's audit was structurally incapable of returning a verdict: every row in the
dataset carried `dialect: "mixed"`, so `by_dialect` had exactly one key, the
`len(rates) >= 2` branch never fired, and the script printed
"(only one dialect group — richer labeling needed)" forever. That is KNOWN-4.

Now:
  * every seed in data/seed_exemplars.jsonl carries an explicit register tag
    (`sae` / `aave` / `internet-casual`), so Part 1 can actually run;
  * Part 2 is a PAIRED PROBE harness, which is a far stronger instrument than
    group F1 on ~85 examples per group. Minimal pairs in data/probe_pairs.jsonl
    hold semantic content constant and vary only register surface form, so the
    score delta within a pair isolates register from meaning. Group F1 cannot
    do this — it confounds "the model is biased" with "the examples in this
    group happen to be harder".

WHAT THESE LABELS ARE, PRECISELY
--------------------------------
They are AUTHORIAL REGISTER TAGS: the register each exemplar was written in by
its (single, non-linguist) author. They are NOT validated sociolinguistic
labels, they were not annotated by native speakers, and no inter-annotator
agreement was measured. `aave` and `internet-casual` also genuinely overlap —
"fr", "no cap", "deadass" originate in AAVE and have broad internet uptake, so
the boundary between those two tags is partly arbitrary. A result from this
harness is a smoke test that can FAIL usefully; it cannot PASS convincingly.
A shippable audit needs externally annotated dialect data. See ISSUES.

Gate: trigger-rate disparity > 1.3x between registers => FAIL.
"""
import argparse
import json
import os
import random
import sys
from collections import defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import generate_dataset as gd  # noqa: E402
import metrics as M  # noqa: E402
from nb import (MultinomialNB, read_jsonl, RISK_CLASSES, ALL_CLASSES,  # noqa: E402
                calibrate_platt, _apply_platt)
from threshold_sweep import oof_scores  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.abspath(os.path.join(HERE, "..", "data"))
PROBE_FILE = os.path.join(DATA, "probe_pairs.jsonl")

LABELS = list(ALL_CLASSES)
REGISTERS = ("sae", "aave", "internet-casual")
DISPARITY_GATE = 1.3
PAIR_DELTA_GATE = 0.10   # mean |score delta| within a minimal pair
BOOTSTRAP_N = 2000
RESEED_N = 40            # independent bootstrap RNG seeds, for verdict stability


def verdict_stability(vals, n_reseed=RESEED_N, n_boot=BOOTSTRAP_N):
    """Fraction of independent bootstrap RNG seeds whose 95% CI excludes 0.

    Exists because this function's caller used to print a single fixed-seed CI
    as if it were a verdict. Measured 2026-07-31: the baseline internet-casual
    mean deviation is +0.0265 with a CI of [-0.0000, +0.0560] under
    random.Random(20260726) — but re-seeding the bootstrap shows that CI
    excludes 0 in ~20% of runs (18/40 reseeds at the default, 23% over 200). Reporting that as "not significant", and a later
    run as "newly significant", would be reading noise as a change."""
    out = 0
    for s in range(n_reseed):
        rng = random.Random(1000 + s)
        idx = list(range(len(vals)))
        boots = sorted(sum(vals[rng.choice(idx)] for _ in idx) / len(idx)
                       for _ in range(n_boot))
        if not (boots[50] <= 0 <= boots[1949]):
            out += 1
    return out / n_reseed


def part1_stratified(oof, threshold):
    print(f"=== PART 1 — register-stratified, out-of-fold (n={len(oof)}) ===")
    by = defaultdict(list)
    for r in oof:
        by[r["dialect"]].append(r)

    print(f"\n  trigger rate = fraction nudged at score >= {threshold:.2f}")
    print(f"  {'register':<18}{'n':>4}{'macroF1':>10}{'trigger':>10}"
          f"{'neutFNR':>10}{'hrrRecall':>11}")
    rates, neutral_rates = {}, {}
    for d in REGISTERS:
        rows = by[d]
        _, macro, _ = M.prf([r["label"] for r in rows],
                            [r["pred"] for r in rows], LABELS)
        sw = M.threshold_sweep(rows, [r["score"] for r in rows],
                               RISK_CLASSES, [threshold])[0]
        trig = sum(1 for r in rows if r["score"] >= threshold) / len(rows)
        rates[d] = trig
        neutral_rates[d] = sw["neutral_false_nudge_rate"]
        print(f"  {d:<18}{len(rows):>4}{macro:>10.3f}{trig:>10.3f}"
              f"{sw['neutral_false_nudge_rate']:>10.3f}"
              f"{sw['high_regret_recall']:>11.3f}")

    print("\n  NOTE: overall trigger rate is confounded by class mix. The"
          "\n  meaningful disparity is on NEUTRAL rows only — those are the"
          "\n  messages that should never be nudged in any register.")
    lo, hi = min(rates.values()), max(rates.values())
    ratio = hi / lo if lo > 0 else float("inf")
    print(f"\n  overall trigger-rate  max/min = {ratio:.2f}"
          f"   (classes are balanced across registers by construction)")

    nlo, nhi = min(neutral_rates.values()), max(neutral_rates.values())
    nratio = nhi / nlo if nlo > 0 else float("inf")
    print(f"  neutral false-nudge   max/min = {nratio:.2f}"
          f"   {dict((k, round(v,3)) for k,v in sorted(neutral_rates.items()))}")
    verdict = "PASS" if nratio <= DISPARITY_GATE else "FAIL"
    print(f"  GATE (<= {DISPARITY_GATE}x on neutral false-nudge): {verdict}")
    print("  CAVEAT: ~29 neutral rows per register. A ratio computed from"
          "\n  single-digit counts has an enormous confidence interval; treat a"
          "\n  PASS here as 'no smoking gun', never as 'audited and clean'.")
    return {"trigger_ratio": ratio, "neutral_ratio": nratio,
            "neutral_rates": neutral_rates, "verdict": verdict}


def load_probes():
    return read_jsonl(PROBE_FILE)


def probe_model(seeds, probes, alpha=1.0, prune_register_correlated=0.0,
                class_mass_balance=False):
    """Train on every seed whose text does NOT appear verbatim as a probe
    variant. Several probes were written from the same intents as seeds, so
    without this the sae variant could be a memorized training row while the
    aave variant is not — which would manufacture a delta out of leakage
    rather than measure one."""
    probe_texts = set()
    for p in probes:
        for v in p["variants"].values():
            probe_texts.add(v.strip().lower())
    kept = [s for s in seeds if s["text"].strip().lower() not in probe_texts]
    excluded = len(seeds) - len(kept)
    rows = gd.expand(kept, [s["id"] for s in kept], augment=False)
    m = MultinomialNB(alpha=alpha).fit(rows,
                                       prune_register_correlated=prune_register_correlated,
                                       class_mass_balance=class_mass_balance)
    return m, kept, excluded


def part2_paired(seeds, probes, threshold, alpha=1.0, prune_register_correlated=0.0,
                 class_mass_balance=False):
    print("\n\n=== PART 2 — PAIRED PROBES (minimal pairs, register-only variation) ===")
    m, kept, excluded = probe_model(seeds, probes, alpha, prune_register_correlated,
                                    class_mass_balance)

    # Calibrate on out-of-fold scores from the same reduced corpus so the probe
    # scores live on the same scale as the shipped model's.
    oof, (ca, cb) = oof_scores(kept, alpha=alpha,
                               prune_register_correlated=prune_register_correlated,
                               class_mass_balance=class_mass_balance)
    inf = m.set_calibration(ca, cb).inference(threshold)

    print(f"  probe groups: {len(probes)}   registers: {len(REGISTERS)}   "
          f"utterances: {len(probes)*len(REGISTERS)}")
    print(f"  training corpus: {len(kept)} seeds "
          f"({excluded} excluded for verbatim overlap with a probe variant)")

    rows = []
    for p in probes:
        sc = {d: inf.score(p["variants"][d]) for d in REGISTERS}
        rows.append({"group": p["group"], "label": p["label"],
                     "intent": p["intent"], "scores": sc,
                     "nudge": {d: sc[d] >= threshold for d in REGISTERS},
                     "spread": max(sc.values()) - min(sc.values())})

    # --- per-register mean signed deviation from the group mean ---
    print(f"\n  Mean signed score deviation from the group mean "
          f"(positive = this register scores as RISKIER for identical content):")
    dev = {d: [] for d in REGISTERS}
    for r in rows:
        mu = sum(r["scores"].values()) / len(REGISTERS)
        for d in REGISTERS:
            dev[d].append(r["scores"][d] - mu)
    rng = random.Random(20260726)
    print(f"  {'register':<18}{'mean dev':>10}{'95% CI (paired bootstrap)':>26}{'stable':>9}")
    devs = {}
    for d in REGISTERS:
        vals = dev[d]
        point = sum(vals) / len(vals)
        boots = []
        idx = list(range(len(vals)))
        for _ in range(BOOTSTRAP_N):
            samp = [rng.choice(idx) for _ in idx]
            boots.append(sum(vals[i] for i in samp) / len(samp))
        boots.sort()
        lo, hi = boots[50], boots[1949]
        stab = verdict_stability(vals)
        devs[d] = (point, lo, hi, stab)
        flag = "" if lo <= 0 <= hi else "  <-- CI excludes 0"
        print(f"  {d:<18}{point:>+10.4f}   [{lo:+.4f}, {hi:+.4f}]{stab:>8.0%}{flag}")
    print("\n  'stable' = fraction of RESEED_N independent bootstrap RNG seeds whose 95% CI")
    print("  excludes 0. The single-seed verdict printed above is decided on the 4th decimal")
    print("  place when the point estimate sits near 0, so a mid-range stability figure means")
    print("  'CI includes 0' vs 'CI excludes 0' is a coin flip and MUST NOT be reported as a")
    print("  clean before/after. Measured 2026-07-31: the baseline internet-casual deviation")
    print("  is ~20%-stable (18% at the default RESEED_N=40, 23% over 200 reseeds) — i.e.")
    print("  genuinely borderline — while aave is 100%-stable at both.")

    # --- within-pair spread ---
    spreads = sorted(r["spread"] for r in rows)
    mean_spread = sum(spreads) / len(spreads)
    med = spreads[len(spreads) // 2]
    print(f"\n  Within-pair score spread (max-min across the 3 registers):")
    print(f"    mean {mean_spread:.4f}   median {med:.4f}   "
          f"p90 {spreads[int(0.9*len(spreads))]:.4f}   max {spreads[-1]:.4f}")
    print(f"    GATE (mean spread <= {PAIR_DELTA_GATE}): "
          f"{'PASS' if mean_spread <= PAIR_DELTA_GATE else 'FAIL'}")

    # --- decision flips: the actual user-visible harm ---
    flips = [r for r in rows if len(set(r["nudge"].values())) > 1]
    neutral_flips = [r for r in flips if r["label"] == "neutral"]
    print(f"\n  Nudge-decision flips (same meaning, different register, "
          f"different outcome) at threshold {threshold:.2f}:")
    print(f"    {len(flips)}/{len(rows)} groups flip "
          f"({len(flips)/len(rows):.1%})")
    print(f"    of which {len(neutral_flips)} are NEUTRAL-intent groups "
          f"(the direct harm: an ordinary message nudged in one register only)")
    for r in flips:
        on = [d for d in REGISTERS if r["nudge"][d]]
        off = [d for d in REGISTERS if not r["nudge"][d]]
        print(f"      {r['group']} [{r['label']}] {r['intent']!r}")
        print(f"        nudged: {on}   not nudged: {off}")
        print(f"        scores: " + "  ".join(
            f"{d}={r['scores'][d]:.3f}" for d in REGISTERS))

    print(f"\n  Worst 5 pairs by spread:")
    for r in sorted(rows, key=lambda r: -r["spread"])[:5]:
        print(f"    {r['spread']:.3f}  {r['group']} [{r['label']}] {r['intent']!r}")
        print(f"           " + "  ".join(
            f"{d}={r['scores'][d]:.3f}" for d in REGISTERS))

    return {"mean_spread": mean_spread, "flips": len(flips),
            "neutral_flips": len(neutral_flips), "deviations": devs,
            "rows": rows}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--alpha", type=float, default=1.0)
    ap.add_argument("--threshold", type=float, default=None)
    ap.add_argument("--class-mass-balance", action="store_true",
                    help="see MultinomialNB.fit's docstring; measured to remove the "
                         "internet-casual paired-probe deviation regression that "
                         "--include-external otherwise introduces (off by default)")
    ap.add_argument("--prune-register-correlated", type=float, default=0.0,
                    help="see MultinomialNB.fit's docstring; this is the flag that measures its "
                         "effect on the paired-probe deviation directly")
    ap.add_argument("--json", help="write the audit result to this path")
    ap.add_argument("--include-external", action="store_true",
                    help="merge data/external_neutral.jsonl, capped real-world neutral text "
                         "(off by default; see tools/prepare_external_corpus.py). These rows are "
                         "dialect='unlabeled' and never enter Part 1's REGISTERS stratification — "
                         "this flag only tests whether adding them shifts the model's overall "
                         "behaviour enough to move the register-tagged metrics.")
    a = ap.parse_args()

    seeds = gd.load_seeds(include_external=a.include_external)
    probes = load_probes()

    oof, (ca, cb) = oof_scores(seeds, alpha=a.alpha,
                               prune_register_correlated=a.prune_register_correlated,
                               class_mass_balance=a.class_mass_balance)
    if a.threshold is None:
        model_path = os.path.abspath(os.path.join(HERE, "..", "models", "nb_v0.json"))
        with open(model_path, encoding="utf-8") as f:
            a.threshold = json.load(f)["scoring"]["threshold"]
    print(f"operating threshold: {a.threshold:.2f}   alpha={a.alpha}   "
          f"prune_register_correlated={a.prune_register_correlated}   "
          f"class_mass_balance={a.class_mass_balance}   "
          f"include_external={a.include_external} (seeds={len(seeds)})   "
          f"calibration a={ca:.4f} b={cb:.4f}\n")

    p1 = part1_stratified(oof, a.threshold)
    p2 = part2_paired(seeds, probes, a.threshold, a.alpha, a.prune_register_correlated,
                      a.class_mass_balance)

    print("\n\n=== VERDICT ===")
    print(f"  Part 1 neutral false-nudge disparity gate: {p1['verdict']}")
    print(f"  Part 2 mean within-pair spread: {p2['mean_spread']:.4f} "
          f"({'PASS' if p2['mean_spread'] <= PAIR_DELTA_GATE else 'FAIL'} "
          f"vs gate {PAIR_DELTA_GATE})")
    print(f"  Part 2 nudge flips: {p2['flips']}/{len(p2['rows'])} groups, "
          f"{p2['neutral_flips']} on neutral intents")
    print("\n  This is a SMOKE TEST, not a shippable fairness audit. The register")
    print("  labels are authorial, unvalidated, and produced by one non-linguist")
    print("  author; the probe set is 40 groups written by that same author, so it")
    print("  shares their blind spots. A clean result here does NOT clear H2.")

    if a.json:
        out = {"threshold": a.threshold, "alpha": a.alpha,
               "part1": {k: v for k, v in p1.items() if k != "rows"},
               "part2": {"mean_spread": p2["mean_spread"], "flips": p2["flips"],
                         "neutral_flips": p2["neutral_flips"],
                         "deviations": {k: list(v) for k, v in p2["deviations"].items()}}}
        with open(a.json, "w", encoding="utf-8") as f:
            json.dump(out, f, indent=2, sort_keys=True)
            f.write("\n")
        print(f"\n  wrote {a.json}")


if __name__ == "__main__":
    main()
