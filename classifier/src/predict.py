"""
predict.py — CLI for the trained NB model + the reference implementation of
the inference object that ports to Swift (Phase-1 C4).

Usage:
  python3 src/predict.py "you always do this and i swear i'm done"
  python3 src/predict.py --file data/test.jsonl --threshold 0.5   # batch + confusion
"""
import json, os, sys
from collections import Counter

sys.path.insert(0, os.path.dirname(__file__))
from train import MultinomialNB, read_jsonl

HERE = os.path.dirname(__file__)
MODEL_PATH = os.path.join(HERE, "..", "models", "nb_v0.json")

class NBModel:
    """Thin wrapper that loads nb_v0.json (the serialized MultinomialNB).
    This is the exact object to re-implement in Swift — load the same JSON,
    featurize identically (see featurize.py), dot-product the log-likelihoods."""
    def __init__(self, path):
        with open(path) as f:
            m = json.load(f)
        self.classes = m["classes"]
        self.log_prior = m["log_prior"]
        self.default_ll = m["default_ll"]
        self.fll = m["fll"]

    def predict_proba(self, text):
        # local featurize (mirror of featurize.featurize) so this file is standalone
        import re
        toks = re.findall(r"[a-z0-9']+", text.lower())
        feats = {}
        for w in toks: feats[f"w:{w}"] = feats.get(f"w:{w}",0)+1
        for a,b in zip(toks,toks[1:]): feats[f"wb:{a}_{b}"] = feats.get(f"wb:{a}_{b}",0)+1
        s = " " + re.sub(r"\s+"," ", text.lower()).strip() + " "
        for n in (3,4,5):
            for i in range(len(s)-n+1):
                k = f"c{n}:{s[i:i+n]}"; feats[k] = feats.get(k,0)+1
        import math
        scores = {}
        for c in self.classes:
            sc = self.log_prior[c]
            ll = self.fll[c]; defll = self.default_ll[c]
            for f,cnt in feats.items():
                sc += ll.get(f, defll) * cnt
            scores[c] = sc
        m = max(scores.values())
        ex = {c: math.exp(scores[c]-m) for c in self.classes}
        Z = sum(ex.values())
        return {c: ex[c]/Z for c in self.classes}

    def predict(self, text, threshold=0.5):
        probs = self.predict_proba(text)
        best = max(probs, key=probs.get)
        return best, probs[best]

if __name__ == "__main__":
    args = sys.argv[1:]
    if not args:
        print(__doc__); sys.exit(0)
    model = NBModel(MODEL_PATH)

    if args[0] == "--file":
        path = args[1]; thr = float(args[2].split("=")[1]) if len(args)>2 and args[2].startswith("--threshold") else 0.5
        rows = read_jsonl(path)
        # confusion
        tp=Counter(); fp=Counter(); fn=Counter()
        for r in rows:
            pred,_ = model.predict(r["text"], thr); gold=r["label"]
            if pred==gold: tp[gold]+=1
            else: fp[pred]+=1; fn[gold]+=1
        for lab in sorted(set(r['label'] for r in rows)):
            p = tp[lab]/(tp[lab]+fp[lab]) if tp[lab]+fp[lab] else 0
            rc= tp[lab]/(tp[lab]+fn[lab]) if tp[lab]+fn[lab] else 0
            print(f"  {lab:18} P={p:.2f} R={rc:.2f}")
        sys.exit(0)

    text = " ".join(args)
    probs = model.predict_proba(text)
    best, p = model.predict(text)
    print(f"input: {text!r}")
    print(f"predicted: {best}  (p={p:.3f})")
    print("all probs:", {k: round(v,3) for k,v in probs.items()})
    nudge = best in ("escalating","high-regret-risk") and p >= 0.5
    print(f"=> {'NUDGE' if nudge else 'no nudge'}")
