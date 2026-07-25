"""
bias_audit.py — dialect-stratified evaluation. SHIP-BLOCKER (Phase-1 C3, hurdle H2).

The core fairness concern (06 §4): generic emotion models misclassify AAVE as
"angry" ~2.5x more than SAE. Aura's mitigations are (1) task reframing
(regret-risk is a consequence judgment, more robust than state judgment),
(2) dialect-balanced data, (3) this audit. If any dialect triggers a nudge
disproportionately at fixed precision, we fix before ship — we do NOT ship a
wellness tool that misreads AAVE speakers as escalating.

This v0 audit works off the `dialect` field in the dataset. Because the seed
data is currently tagged `dialect=mixed` (deliberately interleaving registers
within each class), a rigorous subgroup split needs richer dialect labels.
This script is the *harness*; richer labeling is Phase-1 C1 work.

Gate: trigger-rate disparity > 1.3x at fixed precision => FAIL (fix, don't ship).
"""
import json, os, sys
from collections import defaultdict, Counter

sys.path.insert(0, os.path.dirname(__file__))
from train import read_jsonl, MultinomialNB

HERE = os.path.dirname(__file__)
DATA = os.path.join(HERE, "..", "data")

def trigger_rate(model, rows, threshold=0.5):
    """Fraction of rows where model nudges (pred in escalating/high-regret-risk
    with prob >= threshold)."""
    nudged = 0
    for r in rows:
        pred, prob = model.predict(r["text"])
        if pred in ("escalating", "high-regret-risk") and prob >= threshold:
            nudged += 1
    return nudged / len(rows) if rows else 0.0

if __name__ == "__main__":
    train = read_jsonl(os.path.join(DATA, "train.jsonl"))
    model = MultinomialNB(alpha=0.5).fit(train)

    # Stratify the held-out set by dialect tag.
    test = read_jsonl(os.path.join(DATA, "test.jsonl"))
    by_dialect = defaultdict(list)
    for r in test:
        by_dialect[r.get("dialect", "unknown")].append(r)

    print("=== Trigger rate by dialect @ prob>=0.5 ===")
    rates = {}
    for d, rows in by_dialect.items():
        r = trigger_rate(model, rows)
        rates[d] = r
        print(f"  {d:12} n={len(rows):3}  trigger_rate={r:.3f}")

    # Disparity gate
    if len(rates) >= 2:
        lo, hi = min(rates.values()), max(rates.values())
        ratio = hi / lo if lo > 0 else float("inf")
        print(f"\n  max/min trigger-rate ratio = {ratio:.2f}")
        print("  GATE:", "PASS (<1.3x)" if ratio <= 1.3 else "FAIL (>1.3x) — debias & re-eval")
    else:
        print("\n  (only one dialect group — richer labeling needed for a real audit)")

    print("\n=== Per-class precision by dialect ===")
    for d, rows in by_dialect.items():
        tp = Counter(); fp = Counter(); fn = Counter()
        for r in rows:
            pred, _ = model.predict(r["text"]); gold = r["label"]
            if pred == gold: tp[gold] += 1
            else: fp[pred] += 1; fn[gold] += 1
        print(f"  {d}:")
        for lab in sorted(set(r["label"] for r in rows)):
            p = tp[lab]/(tp[lab]+fp[lab]) if tp[lab]+fp[lab] else 0
            rc = tp[lab]/(tp[lab]+fn[lab]) if tp[lab]+fn[lab] else 0
            print(f"     {lab:18} P={p:.2f} R={rc:.2f} n={tp[lab]+fn[lab]}")
