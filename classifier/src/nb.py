"""
nb.py — the multinomial Naive Bayes model: fit, serialize, load, score.

This is the ONE implementation. train.py, predict.py, bias_audit.py,
threshold_sweep.py and tools/export_parity_fixtures.py all import from here,
and the Swift port must reproduce `InferenceModel` exactly (see
tests/fixtures/parity_cases.json).

Model JSON schema (v2)
----------------------
The five core keys are unchanged in shape from v0 so an existing Swift loader
keeps working:

  classes     [str]                  sorted class names
  log_prior   {cls: float}           log P(class)
  fll         {cls: {feat: float}}   log P(feat | class), sparse
  default_ll  {cls: float}           log P(unseen feat | class)
  vocab_size  int

v2 ADDS (additive only — no key removed or renamed):

  schema_version  2
  feature_config  {...}   featurizer parameters (see featurize.feature_config)
  scoring         {...}   how to turn class log-scores into a 0..1 nudge score

Labels are `neutral` / `escalating` / `high_regret_risk` (UNDERSCORES — v0
Python emitted `high-regret-risk` with hyphens, which did not match the Swift
enum rawValue in AuraClassifier.swift:38).

Inference differs from v0 in two measured, deliberate ways
----------------------------------------------------------
1. CLOSED VOCAB. Features absent from every class's `fll` are dropped instead
   of scored at `default_ll`. `default_ll` is per-class, so under v0 a document
   of purely unseen n-grams accumulated a per-class constant times its length
   and marched toward the class with the largest `default_ll`. Measured on v0:
   pure gibberish scored `escalating` at p=1.000 regardless of content. The
   vocabulary is recoverable from the JSON as the union of the `fll` key sets,
   so this needs no new field. `default_ll` is still used for features that ARE
   in the vocabulary but unseen in a particular class — that is its correct job.
2. LENGTH-NORMALIZED LOG-ODDS SCORE. Raw softmax over NB log-scores saturates:
   on the v0 test set 92.2% of predictions had max-prob > 0.999, which made the
   documented 0.5 probability threshold an inert knob. The nudge score is
   instead a logistic over the mean per-feature log-odds of (best risk class)
   against (neutral). It stays inside (0, 1) and responds to a threshold.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from featurize import featurize, feature_config  # noqa: E402

SCHEMA_VERSION = 2

NEUTRAL_CLASS = "neutral"
RISK_CLASSES = ("escalating", "high_regret_risk")
ALL_CLASSES = ("escalating", "high_regret_risk", "neutral")

DEFAULT_THRESHOLD = 0.60


def read_jsonl(path):
    rows = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.strip()
            if line:
                rows.append(json.loads(line))
    return rows


def write_jsonl(path, rows):
    with open(path, "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, sort_keys=True, ensure_ascii=False) + "\n")


def _sigmoid(x):
    # numerically stable, matches a straightforward Swift implementation
    if x >= 0:
        return 1.0 / (1.0 + math.exp(-x))
    e = math.exp(x)
    return e / (1.0 + e)


def _logit(p, eps=1e-12):
    p = min(max(p, eps), 1.0 - eps)
    return math.log(p / (1.0 - p))


def _apply_platt(raw, a, b):
    if a == 1.0 and b == 0.0:
        return raw
    return _sigmoid(a * _logit(raw) + b)


def calibrate_platt(raw_scores, is_positive, iters=4000, lr=0.5):
    """Fit (a, b) for score = sigmoid(a*logit(raw) + b) by full-batch gradient
    descent on log-loss. Pure stdlib, deterministic (no randomness, fixed init,
    fixed iteration count). Returns (a, b, before_ece_inputs unchanged).

    Fit this on OUT-OF-FOLD scores only. Fitting on training scores would learn
    the memorization, not the calibration.
    """
    xs = [_logit(s) for s in raw_scores]
    ys = [1.0 if y else 0.0 for y in is_positive]
    n = len(xs)
    if n == 0:
        return 1.0, 0.0
    a, b = 1.0, 0.0
    for _ in range(iters):
        ga = gb = 0.0
        for x, y in zip(xs, ys):
            p = _sigmoid(a * x + b)
            d = p - y
            ga += d * x
            gb += d
        a -= lr * ga / n
        b -= lr * gb / n
    return a, b


def _softmax(scores):
    m = max(scores.values())
    e = {c: math.exp(v - m) for c, v in scores.items()}
    z = sum(e.values())
    return {c: v / z for c, v in e.items()}


class InferenceModel:
    """Read-only scorer over a loaded model dict. THIS is the Swift contract."""

    def __init__(self, m: dict):
        self.raw = m
        self.classes = list(m["classes"])
        self.log_prior = dict(m["log_prior"])
        self.default_ll = dict(m["default_ll"])
        self.fll = {c: m["fll"][c] for c in self.classes}
        self.vocab_size = m.get("vocab_size", 0)
        fc = m.get("feature_config") or feature_config()
        self.binary = bool(fc.get("binary", True))
        self.closed_vocab = bool(fc.get("closed_vocab", True))
        sc = m.get("scoring") or {}
        self.neutral_class = sc.get("neutral_class", NEUTRAL_CLASS)
        self.risk_classes = list(sc.get("risk_classes", RISK_CLASSES))
        self.threshold = float(sc.get("threshold", DEFAULT_THRESHOLD))
        cal = sc.get("calibration") or {}
        self.cal_a = float(cal.get("a", 1.0))
        self.cal_b = float(cal.get("b", 0.0))
        # Vocabulary = union of feature keys across classes. Derived, not stored,
        # so the JSON does not double in size.
        self.vocab = set()
        for c in self.classes:
            self.vocab.update(self.fll[c].keys())

    @classmethod
    def load(cls, path):
        with open(path, encoding="utf-8") as f:
            return cls(json.load(f))

    # --- the four steps the Swift port must reproduce, in this order ---

    def features(self, text: str) -> dict:
        feats = featurize(text, binary=self.binary)
        if self.closed_vocab:
            feats = {k: v for k, v in feats.items() if k in self.vocab}
        return feats

    def log_scores(self, text: str) -> dict:
        feats = self.features(text)
        out = {}
        for c in self.classes:
            fc, dl = self.fll[c], self.default_ll[c]
            s = self.log_prior[c]
            for f, w in feats.items():
                s += fc.get(f, dl) * w
            out[c] = s
        return out

    def probs(self, text: str) -> dict:
        return _softmax(self.log_scores(text))

    def raw_score(self, text: str) -> float:
        """UNCALIBRATED nudge score in (0, 1). Mean per-feature log-odds of the
        strongest risk class over neutral, squashed by a logistic.

        Priors are deliberately excluded: the score answers "does this text
        look risky", not "is risky text common". n is the total feature weight
        (== number of retained features under binary featurization); n == 0
        (no in-vocabulary features at all) yields exactly 0.5, the no-evidence
        point."""
        feats = self.features(text)
        n = sum(feats.values())
        if n == 0:
            return 0.5
        per = {}
        for c in self.classes:
            fc, dl = self.fll[c], self.default_ll[c]
            s = 0.0
            for f, w in feats.items():
                s += fc.get(f, dl) * w
            per[c] = s / n
        risk = max(per[c] for c in self.risk_classes if c in per)
        return _sigmoid(risk - per[self.neutral_class])

    def score(self, text: str) -> float:
        """CALIBRATED nudge score in (0, 1) — this is what the keyboard shows
        and thresholds against, and what Swift's `escalationScore` must equal.

        Calibration is a Platt-style affine map in logit space:
            score = sigmoid(a * logit(raw_score) + b)
        with (a, b) fitted out-of-fold (see calibrate_platt). It is strictly
        monotone, so precision/recall at matched operating points are identical
        to the uncalibrated score — it only makes the NUMBER mean something.
        Identity calibration is (a=1, b=0)."""
        return _apply_platt(self.raw_score(text), self.cal_a, self.cal_b)

    def predict(self, text: str):
        """(argmax_class, max_prob). Argmax over log_scores; note that argmax
        and the nudge score are separate decisions — see `nudge`."""
        p = self.probs(text)
        best = max(sorted(p), key=lambda c: p[c])
        return best, p[best]

    def nudge(self, text: str, threshold: float = None) -> bool:
        thr = self.threshold if threshold is None else threshold
        return self.score(text) >= thr

    def explain(self, text: str, threshold: float = None) -> dict:
        thr = self.threshold if threshold is None else threshold
        feats = self.features(text)
        ls = self.log_scores(text)
        pr = _softmax(ls)
        raw = self.raw_score(text)
        sc = _apply_platt(raw, self.cal_a, self.cal_b)
        best = max(sorted(pr), key=lambda c: pr[c])
        return {
            "text": text,
            "n_features": len(feats),
            "n_features_raw": len(featurize(text, binary=self.binary)),
            "log_scores": ls,
            "probs": pr,
            "argmax": best,
            "raw_score": raw,
            "score": sc,
            "threshold": thr,
            "nudge": sc >= thr,
        }


class MultinomialNB:
    """Trainer. Produces a model dict consumable by InferenceModel."""

    def __init__(self, alpha=0.5, binary=True, closed_vocab=True):
        self.alpha = alpha
        self.binary = binary
        self.closed_vocab = closed_vocab
        self.calibration = (1.0, 0.0)   # set via set_calibration() after CV
        self.classes = []
        self.log_prior = {}
        self.fll = {}
        self.default_ll = {}
        self.vocab = []

    def fit(self, rows):
        from collections import defaultdict, Counter
        feat_counts = defaultdict(Counter)
        class_doc_count = Counter()
        vocab = set()
        for r in rows:
            c = r["label"]
            class_doc_count[c] += 1
            for feat, cnt in featurize(r["text"], binary=self.binary).items():
                feat_counts[c][feat] += cnt
                vocab.add(feat)
        self.classes = sorted(class_doc_count)
        total_docs = sum(class_doc_count.values())
        V = len(vocab)
        for c in self.classes:
            self.log_prior[c] = math.log(class_doc_count[c] / total_docs)
            total_feat_count = sum(feat_counts[c].values())
            # +1 reserves one smoothing bucket for out-of-vocabulary mass. Kept
            # from v0 for schema/behaviour continuity; with closed_vocab
            # inference it is a ~1/V rounding effect, not a modelling choice.
            denom = total_feat_count + self.alpha * (V + 1)
            self.fll[c] = {f: math.log((n + self.alpha) / denom)
                           for f, n in sorted(feat_counts[c].items())}
            self.default_ll[c] = math.log(self.alpha / denom)
        self.vocab = sorted(vocab)
        return self

    def set_calibration(self, a, b):
        self.calibration = (float(a), float(b))
        return self

    def to_dict(self, threshold=DEFAULT_THRESHOLD):
        a, b = self.calibration
        return {
            "schema_version": SCHEMA_VERSION,
            "classes": self.classes,
            "log_prior": {c: self.log_prior[c] for c in self.classes},
            "default_ll": {c: self.default_ll[c] for c in self.classes},
            "fll": {c: self.fll[c] for c in self.classes},
            "vocab_size": len(self.vocab),
            "feature_config": feature_config(self.binary, self.closed_vocab),
            "scoring": {
                "method": "length_normalized_logodds",
                "neutral_class": NEUTRAL_CLASS,
                "risk_classes": [c for c in RISK_CLASSES if c in self.classes],
                "threshold": threshold,
                "calibration": {"method": "platt_logit", "a": a, "b": b},
                "note": ("raw = sigmoid(mean_per_feature_ll[best risk class] "
                         "- mean_per_feature_ll[neutral]); priors excluded; "
                         "0 in-vocab features => raw 0.5. "
                         "score = sigmoid(a*logit(raw)+b)."),
            },
        }

    def to_json(self, path, threshold=DEFAULT_THRESHOLD):
        with open(path, "w", encoding="utf-8") as f:
            json.dump(self.to_dict(threshold), f, sort_keys=True)

    def inference(self, threshold=DEFAULT_THRESHOLD) -> InferenceModel:
        return InferenceModel(self.to_dict(threshold))
