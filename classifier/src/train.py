"""
train.py — multinomial Naive Bayes over word + char-ngram features.

Pure stdlib (no sklearn/numpy). Multinomial NB with Laplace smoothing is a
strong, well-understood baseline for short-text classification; FastText/char-CNN
(Phase-1 C2) should beat it and will be a drop-in swap.

Outputs:
  models/nb_v0.json   — the trained model (log-priors + per-class feature
                        log-likelihoods) for the Swift port (Phase-1 C4)
  + prints held-out precision / recall / F1 per class + macro.
"""
import json, os, math, sys
from collections import defaultdict, Counter

sys.path.insert(0, os.path.dirname(__file__))
from featurize import featurize

HERE = os.path.dirname(__file__)
DATA = os.path.join(HERE, "..", "data")
MODELS = os.path.join(HERE, "..", "models")
os.makedirs(MODELS, exist_ok=True)

def read_jsonl(path):
    rows = []
    with open(path) as f:
        for line in f:
            line = line.strip()
            if line:
                rows.append(json.loads(line))
    return rows

class MultinomialNB:
    def __init__(self, alpha=1.0):
        self.alpha = alpha
        self.classes = []
        self.log_prior = {}
        # feature log likelihood: {cls: {feat: log_prob}}
        self.fll = {}
        self.default_ll = {}   # per-class ll for unseen features (closed-vocab smooth fallback)

    def fit(self, rows):
        # gather per-class feature counts and doc counts
        feat_counts = defaultdict(Counter)   # cls -> Counter(feat->count)
        class_doc_count = Counter()
        vocab = set()
        for r in rows:
            c = r["label"]
            class_doc_count[c] += 1
            for feat, cnt in featurize(r["text"]).items():
                feat_counts[c][feat] += cnt
                vocab.add(feat)
        self.classes = sorted(class_doc_count.keys())
        total_docs = sum(class_doc_count.values())
        V = len(vocab)
        for c in self.classes:
            self.log_prior[c] = math.log(class_doc_count[c] / total_docs)
            total_feat_count = sum(feat_counts[c].values())
            denom = total_feat_count + self.alpha * (V + 1)
            self.fll[c] = {feat: math.log((cnt + self.alpha) / denom)
                           for feat, cnt in feat_counts[c].items()}
            # smoothed fallback for unseen features (for inference robustness)
            self.default_ll[c] = math.log(self.alpha / denom)
        self.vocab = sorted(vocab)
        return self

    def _score_logp(self, feats, c):
        s = self.log_prior[c]
        for feat, cnt in feats.items():
            s += self.fll[c].get(feat, self.default_ll[c]) * cnt
        return s

    def predict_proba(self, text):
        feats = featurize(text)
        logp = {c: self._score_logp(feats, c) for c in self.classes}
        m = max(logp.values())
        expv = {c: math.exp(logp[c] - m) for c in self.classes}
        Z = sum(expv.values())
        return {c: expv[c] / Z for c in self.classes}

    def predict(self, text):
        probs = self.predict_proba(text)
        best = max(probs, key=probs.get)
        return best, probs[best]

    # --- serialization for the Swift port ---
    def to_json(self, path):
        # compact: vocab, classes, log_prior, fll (sparse), default_ll
        out = {
            "classes": self.classes,
            "log_prior": self.log_prior,
            "default_ll": self.default_ll,
            "fll": {c: self.fll[c] for c in self.classes},
            # NB inference doesn't strictly need vocab (unseen features use default_ll),
            # but we keep vocab size for the record.
            "vocab_size": len(self.vocab),
        }
        with open(path, "w") as f:
            json.dump(out, f)

def evaluate(model, rows, labels):
    tp = Counter(); fp = Counter(); fn = Counter()
    for r in rows:
        pred, _ = model.predict(r["text"])
        gold = r["label"]
        if pred == gold: tp[gold] += 1
        else:
            fp[pred] += 1
            fn[gold] += 1
    metrics = {}
    for lab in labels:
        p = tp[lab] / (tp[lab] + fp[lab]) if (tp[lab] + fp[lab]) else 0.0
        r = tp[lab] / (tp[lab] + fn[lab]) if (tp[lab] + fn[lab]) else 0.0
        f1 = 2*p*r/(p+r) if (p+r) else 0.0
        metrics[lab] = {"precision": round(p,3), "recall": round(r,3), "f1": round(f1,3), "support": tp[lab]+fn[lab]}
    macro_f1 = round(sum(m["f1"] for m in metrics.values())/len(metrics), 3)
    return metrics, macro_f1

if __name__ == "__main__":
    train = read_jsonl(os.path.join(DATA, "train.jsonl"))
    test = read_jsonl(os.path.join(DATA, "test.jsonl"))
    model = MultinomialNB(alpha=0.5).fit(train)

    labels = sorted({r["label"] for r in train})
    tr_metrics, tr_macro = evaluate(model, train, labels)
    te_metrics, te_macro = evaluate(model, test, labels)

    print("=== TRAIN ===")
    for lab in labels: print(f"  {lab:18} {tr_metrics[lab]}")
    print(f"  macro F1: {tr_macro}")
    print("=== TEST ===")
    for lab in labels: print(f"  {lab:18} {te_metrics[lab]}")
    print(f"  macro F1: {te_macro}")

    out = os.path.join(MODELS, "nb_v0.json")
    model.to_json(out)
    sz = os.path.getsize(out)
    print(f"\nwrote {out}  ({sz/1024:.1f} KB, vocab_size={len(model.vocab)})")

    # Also dump a "trigger rate" view: at operating point where we NUDGE if
    # argmax is escalating OR high-regret-risk with prob >= 0.5, what fraction of
    # neutral test examples get nudged (false-positive rate)? Precision over recall
    # is the design choice (06 §6) — FPs are cheap but chronic misfires erode trust.
    nudge = 0; neutral_total = 0
    for r in test:
        if r["label"] == "neutral":
            neutral_total += 1
            pred, prob = model.predict(r["text"])
            if pred in ("escalating","high-regret-risk") and prob >= 0.5:
                nudge += 1
    print(f"\nNeutral false-nudge rate @ prob>=0.5: {nudge}/{neutral_total} "
          f"= {nudge/neutral_total:.3f}")
