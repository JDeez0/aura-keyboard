#!/usr/bin/env python3
"""
predict.py — CLI over the trained model.

This file NO LONGER re-implements featurization. v0 inlined a hand-copied
mirror of featurize.featurize() inside NBModel.predict_proba (predict.py:31-40)
"so this file is standalone", which guaranteed silent drift the moment either
copy was touched — and this is the file the Swift port was told to mirror. The
reference implementation now lives in exactly one place: nb.InferenceModel,
over featurize.featurize.

Usage:
  python3 src/predict.py "you always do this and i swear i'm done"
  python3 src/predict.py --explain "text"
  python3 src/predict.py --file data/test.jsonl
  python3 src/predict.py --file data/test.jsonl --threshold 0.75
  python3 src/predict.py --file data/test.jsonl --sweep
"""
import argparse
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import metrics as M  # noqa: E402
from nb import InferenceModel, read_jsonl, RISK_CLASSES, ALL_CLASSES  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
MODEL_PATH = os.path.abspath(os.path.join(HERE, "..", "models", "nb_v0.json"))


def run_file(model, path, threshold, sweep):
    rows = read_jsonl(path)
    labels = [l for l in ALL_CLASSES if any(r["label"] == l for r in rows)]
    gold = [r["label"] for r in rows]
    pred = [model.predict(r["text"])[0] for r in rows]
    scores = [model.score(r["text"]) for r in rows]

    per, macro, acc = M.prf(gold, pred, labels)
    print(f"file: {path}  n={len(rows)}")
    print(f"  {'class':<18}{'P':>7}{'R':>7}{'F1':>7}{'support':>9}")
    for lab in labels:
        d = per[lab]
        print(f"  {lab:<18}{d['precision']:>7.3f}{d['recall']:>7.3f}"
              f"{d['f1']:>7.3f}{d['support']:>9}")
    print(f"  accuracy {acc:.3f}   macro F1 {macro:.3f}")
    print("\n  confusion matrix:")
    print(M.format_confusion(M.confusion(gold, pred, labels), labels))

    if sweep:
        print("\n  threshold sweep:")
        print(M.format_sweep(M.threshold_sweep(
            rows, scores, RISK_CLASSES, [round(0.05 * i, 2) for i in range(1, 20)])))
    else:
        s = M.threshold_sweep(rows, scores, RISK_CLASSES, [threshold])[0]
        p, lo, hi = M.wilson_ci(s["neutral_nudged"], s["neutral_n"])
        print(f"\n  nudge @ score >= {threshold:.2f}: "
              f"P={s['precision']:.3f} R={s['recall']:.3f} "
              f"neutralFNR={p:.3f} [{lo:.3f}, {hi:.3f}]")


def main():
    ap = argparse.ArgumentParser(add_help=True)
    ap.add_argument("text", nargs="*", help="text to score")
    ap.add_argument("--model", default=MODEL_PATH)
    ap.add_argument("--file", help="score a jsonl file and report metrics")
    ap.add_argument("--threshold", type=float, default=None,
                    help="override the model's stored operating point")
    ap.add_argument("--sweep", action="store_true", help="with --file: full sweep")
    ap.add_argument("--explain", action="store_true", help="dump full scoring detail")
    ap.add_argument("--json", action="store_true", help="machine-readable output")
    a = ap.parse_args()

    if not os.path.exists(a.model):
        sys.exit(f"no model at {a.model} — run: python3 src/train.py")
    model = InferenceModel.load(a.model)
    threshold = a.threshold if a.threshold is not None else model.threshold

    if a.file:
        run_file(model, a.file, threshold, a.sweep)
        return 0

    if not a.text:
        ap.print_help()
        return 0

    text = " ".join(a.text)
    d = model.explain(text, threshold)
    if a.json:
        print(json.dumps(d, sort_keys=True))
        return 0
    if a.explain:
        print(f"input:        {text!r}")
        print(f"features:     {d['n_features']} in-vocab "
              f"(of {d['n_features_raw']} extracted; "
              f"{d['n_features_raw'] - d['n_features']} dropped as OOV)")
        print(f"log_scores:   " + "  ".join(
            f"{c}={d['log_scores'][c]:.4f}" for c in sorted(d["log_scores"])))
        print(f"probs:        " + "  ".join(
            f"{c}={d['probs'][c]:.4f}" for c in sorted(d["probs"])))
        print(f"argmax:       {d['argmax']}")
        print(f"raw score:    {d['raw_score']:.4f}")
        print(f"nudge score:  {d['score']:.4f}   (calibrated)")
        print(f"threshold:    {d['threshold']:.2f}")
        print(f"=> {'NUDGE' if d['nudge'] else 'no nudge'}")
    else:
        print(f"input:     {text!r}")
        print(f"predicted: {d['argmax']}  (p={d['probs'][d['argmax']]:.3f})")
        print("all probs:", {k: round(v, 3) for k, v in sorted(d["probs"].items())})
        print(f"score:     {d['score']:.3f}  (threshold {d['threshold']:.2f})")
        print(f"=> {'NUDGE' if d['nudge'] else 'no nudge'}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
