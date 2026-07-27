"""
metrics.py — evaluation utilities the v0 pipeline did not have.

v0 printed per-class P/R/F1 and a macro-F1 and stopped. Missing, all of which
matter when the held-out set is 52 rows:
  * confusion matrix (which class is eating which)
  * confidence intervals (a macro-F1 of 0.63 on n=11 has a CI wider than the
    entire useful range; without one the number is decoration)
  * calibration / reliability (v0 scores were 92% saturated above 0.999)
  * a threshold sweep (v0's documented 0.5 knob was inert)

Bootstrap CIs use a fixed seed so numbers in the README are reproducible.
"""
import math
import random
from collections import Counter, defaultdict

BOOTSTRAP_SEED = 20260726
BOOTSTRAP_N = 2000


def prf(gold, pred, labels):
    """Per-class precision/recall/F1 + macro and micro. gold/pred are parallel lists."""
    tp, fp, fn = Counter(), Counter(), Counter()
    for g, p in zip(gold, pred):
        if g == p:
            tp[g] += 1
        else:
            fp[p] += 1
            fn[g] += 1
    out = {}
    for lab in labels:
        P = tp[lab] / (tp[lab] + fp[lab]) if (tp[lab] + fp[lab]) else 0.0
        R = tp[lab] / (tp[lab] + fn[lab]) if (tp[lab] + fn[lab]) else 0.0
        F = 2 * P * R / (P + R) if (P + R) else 0.0
        out[lab] = {"precision": P, "recall": R, "f1": F,
                    "support": tp[lab] + fn[lab]}
    macro_f1 = sum(out[l]["f1"] for l in labels) / len(labels)
    acc = sum(1 for g, p in zip(gold, pred) if g == p) / len(gold) if gold else 0.0
    return out, macro_f1, acc


def confusion(gold, pred, labels):
    m = {g: {p: 0 for p in labels} for g in labels}
    for g, p in zip(gold, pred):
        m[g][p] += 1
    return m


def format_confusion(m, labels):
    w = max(len(l) for l in labels) + 2
    head = " " * (w + 2) + "".join(f"{l[:10]:>12}" for l in labels) + "   (rows=gold)"
    lines = [head]
    for g in labels:
        row = f"  {g:<{w}}" + "".join(f"{m[g][p]:>12}" for p in labels)
        lines.append(row)
    return "\n".join(lines)


def bootstrap_ci(gold, pred, labels, stat="macro_f1", n=BOOTSTRAP_N, alpha=0.05,
                 seed=BOOTSTRAP_SEED):
    """Percentile bootstrap over held-out ITEMS. Returns (point, lo, hi).

    Caveat that belongs next to every number this produces: bootstrap resampling
    of a 52-item set estimates sampling variance of THIS corpus. It says nothing
    about how the corpus generalizes to real user messages, because the corpus is
    a few hundred examples written by one author (plus a small hand-authored
    register-counterfactual set, issue #16 — see classifier/README.md).
    """
    rng = random.Random(seed)
    idx = list(range(len(gold)))

    def compute(sample):
        g = [gold[i] for i in sample]
        p = [pred[i] for i in sample]
        per, macro, acc = prf(g, p, labels)
        if stat == "macro_f1":
            return macro
        if stat == "accuracy":
            return acc
        return per[stat]["f1"]

    point = compute(idx)
    vals = []
    for _ in range(n):
        sample = [rng.choice(idx) for _ in idx]
        vals.append(compute(sample))
    vals.sort()
    lo = vals[int(alpha / 2 * n)]
    hi = vals[int((1 - alpha / 2) * n) - 1]
    return point, lo, hi


def wilson_ci(k, n, z=1.96):
    """Wilson score interval for a rate — the right tool for the neutral
    false-nudge rate, which is a binomial proportion over a small n."""
    if n == 0:
        return (0.0, 0.0, 0.0)
    p = k / n
    d = 1 + z * z / n
    c = p + z * z / (2 * n)
    s = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n))
    lo = min(max((c - s) / d, 0.0), 1.0)
    hi = min(max((c + s) / d, 0.0), 1.0)
    # At k=0 the lower bound is analytically exactly 0, and at k=n the upper
    # bound is analytically exactly 1; the closed form lands ~1e-16 off both.
    # Snap them so the interval always brackets the point estimate.
    if k == 0:
        lo = 0.0
    if k == n:
        hi = 1.0
    return p, lo, hi


def threshold_sweep(rows, scores, risk_labels, thresholds):
    """rows: [{label,...}]; scores: parallel list of nudge scores in [0,1].

    A nudge fires when score >= threshold. Reports the three quantities the
    acceptance criteria in README are written against:
      precision  = of the messages we nudge, how many were genuinely risky
      recall     = of the genuinely risky messages, how many we caught
      neutral_fnr = of neutral messages, how many got a nudge (the trust killer)
    Plus high_regret_recall, because missing the worst class is the failure the
    product exists to prevent.
    """
    out = []
    for thr in thresholds:
        tp = fp = fn = 0
        neutral_n = neutral_nudged = 0
        hrr_n = hrr_caught = 0
        for r, s in zip(rows, scores):
            risky = r["label"] in risk_labels
            nudged = s >= thr
            if r["label"] == "neutral":
                neutral_n += 1
                neutral_nudged += 1 if nudged else 0
            if r["label"] == "high_regret_risk":
                hrr_n += 1
                hrr_caught += 1 if nudged else 0
            if nudged and risky:
                tp += 1
            elif nudged and not risky:
                fp += 1
            elif not nudged and risky:
                fn += 1
        P = tp / (tp + fp) if (tp + fp) else 0.0
        R = tp / (tp + fn) if (tp + fn) else 0.0
        F = 2 * P * R / (P + R) if (P + R) else 0.0
        out.append({
            "threshold": thr,
            "precision": P, "recall": R, "f1": F,
            "nudges": tp + fp,
            "neutral_false_nudge_rate": (neutral_nudged / neutral_n) if neutral_n else 0.0,
            "neutral_nudged": neutral_nudged, "neutral_n": neutral_n,
            "high_regret_recall": (hrr_caught / hrr_n) if hrr_n else 0.0,
            "hrr_caught": hrr_caught, "hrr_n": hrr_n,
        })
    return out


def format_sweep(sweep):
    lines = ["  thr    P      R      F1     nudges  neutFNR (k/n)      hrrRecall (k/n)"]
    for r in sweep:
        lines.append(
            f"  {r['threshold']:.2f}  {r['precision']:.3f}  {r['recall']:.3f}  "
            f"{r['f1']:.3f}  {r['nudges']:>5}   "
            f"{r['neutral_false_nudge_rate']:.3f} ({r['neutral_nudged']}/{r['neutral_n']})".ljust(78)
            + f"{r['high_regret_recall']:.3f} ({r['hrr_caught']}/{r['hrr_n']})")
    return "\n".join(lines)


def reliability(scores, is_risky, nbins=10):
    """Calibration table: in each score bucket, predicted vs observed risk rate.
    Also returns Brier score and expected calibration error (ECE)."""
    buckets = defaultdict(lambda: {"n": 0, "sum_score": 0.0, "pos": 0})
    for s, y in zip(scores, is_risky):
        b = min(int(s * nbins), nbins - 1)
        buckets[b]["n"] += 1
        buckets[b]["sum_score"] += s
        buckets[b]["pos"] += 1 if y else 0
    rows, ece, n_total = [], 0.0, len(scores)
    for b in sorted(buckets):
        d = buckets[b]
        mean_score = d["sum_score"] / d["n"]
        obs = d["pos"] / d["n"]
        ece += d["n"] / n_total * abs(mean_score - obs)
        rows.append({"bin": f"[{b/nbins:.1f},{(b+1)/nbins:.1f})", "n": d["n"],
                     "mean_score": mean_score, "observed": obs})
    brier = sum((s - (1.0 if y else 0.0)) ** 2 for s, y in zip(scores, is_risky)) / n_total
    return rows, brier, ece


def format_reliability(rows, brier, ece):
    lines = ["  bin          n   mean_score  observed_risk_rate  gap"]
    for r in rows:
        lines.append(f"  {r['bin']:<11} {r['n']:>3}   {r['mean_score']:.3f}       "
                     f"{r['observed']:.3f}              {r['mean_score']-r['observed']:+.3f}")
    lines.append(f"  Brier = {brier:.4f}   ECE = {ece:.4f}")
    return "\n".join(lines)
