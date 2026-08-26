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

# Evidence floor: nudge() refuses to fire below this many matched features,
# whatever the score. See docs/fixes/evidence-floor-fix.md.
#
# This MUST be emitted by to_dict(). It was hand-added to a shipped model once
# and left out of the trainer, so the next `python3 src/train.py` silently
# dropped it and the keyboard went back to nudging on "ok" (4 features, score
# 0.983) with nothing failing loudly.
#
# 2026-08-26: lowered from 60 to 40. The short-warm corpus taught the model
# that 41-feature messages like "you dirty karma theft" (score 0.985) and
# 47-feature "No youre a cunt" (score 0.944) are risk — those messages were
# correctly scored near 1.0 but silently blocked from nudging by the old
# floor of 60. The floor used to separate short neutral from short risk on
# feature count alone (gap 65..111), but the new corpus closes that gap
# (gap 41..65). Discrimination is now carried by the SCORE (call me when
# you can 0.755 < 0.78 < you dirty karma theft 0.985), not by feature count.
# If you re-tune it, the defensible range is 30-45; TestEvidenceFloor pins
# the min_risk >= 40 invariant.
DEFAULT_MIN_MATCHED_FEATURES = 40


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
        self.min_matched_features = int(sc.get("min_matched_features", 0))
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
        """Return True if the text should trigger a nudge.

        Applies the evidence floor: if fewer than min_matched_features are
        present, returns False regardless of score. This prevents short texts
        from producing unreliable high scores based on very few features.
        """
        # Apply evidence floor first
        if self.min_matched_features > 0:
            feats = self.features(text)
            n_matched = sum(feats.values())
            if n_matched < self.min_matched_features:
                return False

        # Normal scoring and threshold comparison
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
            # Consistent with `nudge()`: applies the evidence floor. `sc >= thr` alone
            # would re-introduce the short-text false positives the floor exists to stop,
            # and would make `explain`/`nudge` disagree — a foot-gun for every port.
            "nudge": self.nudge(text, threshold),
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

    def fit(self, rows, prune_register_correlated=0.0, class_mass_balance=False):
        """`prune_register_correlated`: drop this fraction of features (0.0-1.0),
        ranked by chi-square correlation with `rows[i]["dialect"]`, before the
        vocabulary is finalized. Requires `dialect` on every row when > 0.

        Measured (not assumed — see classifier/README.md "Register-invariant
        pruning"): at 0.10, this halves the signed AAVE score deviation on the
        paired-probe audit (-0.042 -> -0.023) with no measured cost to macro-F1
        or risk recall, and it shrinks the model. It does not close either bias
        gate on its own — the corpus is too small for that (see README) — but
        it is a real, free improvement on the metric it touches, not a claim.

        `class_mass_balance`: rescale every class's feature counts to a COMMON
        total mass before smoothing, so `denom` (and therefore `default_ll`) is
        identical across classes. OFF by default.

        Why this exists (measured 2026-07-31, README "What actually goes wrong
        when external neutral rows are added"). log P(f|c) is
        log((n + a) / (mass_c + a(V+1))), so a class that gains documents has
        every one of its features' log-probabilities pushed DOWN by the growth
        in its own denominator. When added data is class-imbalanced this becomes
        a systematic, content-independent shift in the risk-vs-neutral log-odds
        of every feature the new data does NOT contain. Adding the 100
        `data/external_neutral.jsonl` rows takes the neutral class's feature mass
        18,671 -> 43,339 (2.32x) while both risk classes are untouched, which
        shifts every external-uncovered feature by exactly
            d(log-denom neutral) - d(log-denom risk) = 0.6302 - 0.1836 = +0.4466
        nats toward "risk" — verified numerically, and it is why the top ~2,000
        most-shifted features all move by the identical amount rather than by
        anything to do with their meaning. A message absorbs that shift in
        proportion to the fraction of ITS features the new data fails to cover,
        which is why the register the external corpus covers least
        (internet-casual, 57.8% covered, vs sae 62.8%) takes the largest hit.

        This flag removes that artifact at its source. It is training-side only:
        the model JSON schema, `InferenceModel`, and therefore the Swift/Kotlin
        parity contract are all untouched. Measured effect is a real trade, not
        a free win — see the README table before enabling it.
        """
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

        pruned = set()
        if prune_register_correlated > 0:
            pruned = self._register_correlated_features(rows, vocab, prune_register_correlated)

        self.classes = sorted(class_doc_count)
        total_docs = sum(class_doc_count.values())
        V = len(vocab) - len(pruned)
        masses = {c: sum(n for f, n in feat_counts[c].items() if f not in pruned)
                  for c in self.classes}
        # Common target mass = the mean of the observed class masses, so the
        # count-to-alpha ratio (i.e. the effective smoothing strength) stays in
        # the same range as the unbalanced fit rather than being rescaled by an
        # arbitrary constant.
        target = sum(masses.values()) / len(masses) if masses else 0.0
        for c in self.classes:
            self.log_prior[c] = math.log(class_doc_count[c] / total_docs)
            if class_mass_balance:
                scale = (target / masses[c]) if masses[c] else 1.0
                total_feat_count = target
            else:
                scale = 1.0
                total_feat_count = masses[c]
            # +1 reserves one smoothing bucket for out-of-vocabulary mass. Kept
            # from v0 for schema/behaviour continuity; with closed_vocab
            # inference it is a ~1/V rounding effect, not a modelling choice.
            denom = total_feat_count + self.alpha * (V + 1)
            self.fll[c] = {f: math.log((n * scale + self.alpha) / denom)
                           for f, n in sorted(feat_counts[c].items()) if f not in pruned}
            self.default_ll[c] = math.log(self.alpha / denom)
        self.vocab = sorted(vocab - pruned)
        return self

    @staticmethod
    def _register_correlated_features(rows, vocab, drop_fraction):
        """Chi-square of (feature present/absent) vs. `dialect`, over the whole
        fit corpus (not per-class — register correlates with label by
        construction in a labeled corpus this small, and the goal is removing
        features that track *register*, not features that track the class they
        happen to co-occur with). Returns the set of feature keys to drop.
        """
        from collections import defaultdict
        dialects = sorted({r["dialect"] for r in rows})
        if len(dialects) < 2:
            return set()

        presence = defaultdict(lambda: defaultdict(int))  # feat -> dialect -> count
        dialect_totals = defaultdict(int)
        feats_by_row = []
        for r in rows:
            feats = set(featurize(r["text"], binary=True))
            feats_by_row.append(feats)
            dialect_totals[r["dialect"]] += 1
            for f in feats:
                presence[f][r["dialect"]] += 1

        n = len(rows)
        scores = {}
        for f in vocab:
            observed_present = presence.get(f, {})
            total_present = sum(observed_present.values())
            if total_present == 0 or total_present == n:
                continue  # constant feature; no dialect signal to measure
            chi2 = 0.0
            for d in dialects:
                d_total = dialect_totals[d]
                present_in_d = observed_present.get(d, 0)
                for present, row_total, col_total in (
                    (present_in_d, d_total, total_present),
                    (d_total - present_in_d, d_total, n - total_present),
                ):
                    expected = row_total * col_total / n
                    if expected > 0:
                        chi2 += (present - expected) ** 2 / expected
            scores[f] = chi2

        ranked = sorted(scores, key=lambda f: scores[f], reverse=True)
        cutoff = int(len(ranked) * drop_fraction)
        return set(ranked[:cutoff])

    def set_calibration(self, a, b):
        self.calibration = (float(a), float(b))
        return self

    def to_dict(self, threshold=DEFAULT_THRESHOLD,
                min_matched_features=DEFAULT_MIN_MATCHED_FEATURES):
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
                "min_matched_features": min_matched_features,
                "calibration": {"method": "platt_logit", "a": a, "b": b},
                "note": ("raw = sigmoid(mean_per_feature_ll[best risk class] "
                         "- mean_per_feature_ll[neutral]); priors excluded; "
                         "0 in-vocab features => raw 0.5. "
                         "score = sigmoid(a*logit(raw)+b)."),
            },
        }

    def to_json(self, path, threshold=DEFAULT_THRESHOLD,
                min_matched_features=DEFAULT_MIN_MATCHED_FEATURES):
        with open(path, "w", encoding="utf-8") as f:
            json.dump(self.to_dict(threshold, min_matched_features), f,
                      sort_keys=True)

    def inference(self, threshold=DEFAULT_THRESHOLD,
                  min_matched_features=DEFAULT_MIN_MATCHED_FEATURES) -> InferenceModel:
        return InferenceModel(self.to_dict(threshold, min_matched_features))
