"""
swift_reference.py — a faithful, statement-by-statement Python transliteration of
`app-host/keyboards/ios/AuraClassifier.swift`.

WHY THIS FILE EXISTS
--------------------
This repo's dev environment is Linux with no Swift toolchain, so the Swift
implementation cannot be compiled or executed here. This module is transliterated *from
the Swift source*, using the same data structures (UTF-8 byte feature keys, an
insertion-ordered feature list, parallel per-class arrays) and the same loop and
accumulation order. Running it against `classifier/src/nb.py` (`InferenceModel`, the
declared Swift contract) proves the two ALGORITHMS agree.

WHAT THIS PROVES / DOES NOT PROVE
---------------------------------
Proves:  the featurization, closed-vocabulary filter, log-scores, softmax, argmax and
         nudge score encoded in the Swift file reproduce `nb.InferenceModel` exactly,
         including on adversarial Unicode.
Does NOT that the Swift file compiles; that Swift `String.lowercased()` agrees with
prove:   Python `str.lower()` on every input; that Darwin's libm `exp` agrees
         bit-for-bit with glibc's. Those three need a Mac (see tools/parity/README.md).

KNOWN GAP — case mapping
------------------------
This transliteration calls Python `str.lower()` where the Swift calls `lowercased()`.
Both apply full, locale-independent Unicode case mapping, but they are different
implementations (CPython's own tables vs. the Swift stdlib's). That single step is
therefore assumed-equal here, not verified. `check_parity.py casemap` lists the inputs
where they are most likely to disagree so a Mac run can check them.

Pure stdlib. Python 3.9+.
"""

from __future__ import annotations

import json
import math
import os
import re

# ---------------------------------------------------------------------------
# AuraFeaturizer  (AuraClassifier.swift — enum AuraFeaturizer)
# ---------------------------------------------------------------------------

TOKEN_PATTERN = "[a-z0-9']+"
CHAR_NGRAMS = [3, 4, 5]
WORD_NGRAMS = [1, 2]
PAD_CHAR = " "
MAX_INPUT_SCALARS = 4096

# AuraFeaturizer.isPythonWhitespace — the exhaustive 29-code-point set the Swift switch
# enumerates, written out here so test_whitespace_set_matches_python() can prove the Swift
# switch equals Python's `\s` rather than assuming it.
_PY_WHITESPACE = frozenset(
    [0x09, 0x0A, 0x0B, 0x0C, 0x0D,
     0x1C, 0x1D, 0x1E, 0x1F,
     0x20, 0x85, 0xA0,
     0x1680]
    + list(range(0x2000, 0x200A + 1))
    + [0x2028, 0x2029, 0x202F, 0x205F, 0x3000]
)


def is_python_whitespace(v: int) -> bool:
    return v in _PY_WHITESPACE


def is_word_scalar(v: int) -> bool:
    return (0x61 <= v <= 0x7A) or (0x30 <= v <= 0x39) or v == 0x27


FEATURE_SCHEMA_VERSION = 3  # AuraFeaturizer.schemaVersion


def _bucket(n: int, edges) -> str:
    for edge, label in edges:
        if n < edge:
            return label
    return edges[-1][1]


def structural_features(text: str):
    """AuraFeaturizer.structuralFeatures -> [bytes], operating on the ORIGINAL `text`,
    not the lowercased/truncated scalars `featurize` computes for word/char n-grams —
    matches the Swift call site exactly. See featurize.py's "Typo/noise robustness"
    section for what these are and, deliberately, what is NOT here (caps-ratio/shouting,
    dropped for conflicting with case-fold invariance; any length feature, dropped for
    reintroducing the length-drift defect closed-vocab scoring exists to prevent)."""
    feats = []
    cps = [ord(ch) for ch in text]

    excl_max = 0
    quest_max = 0
    run = 0
    run_value = -1
    for v in cps:
        if v == 0x21 or v == 0x3F:  # "!" or "?"
            if v == run_value:
                run += 1
            else:
                run = 1
                run_value = v
            if v == 0x21:
                excl_max = max(excl_max, run)
            if v == 0x3F:
                quest_max = max(quest_max, run)
        else:
            run = 0
            run_value = -1
    if excl_max >= 1:
        feats.append(f"s:excl_run_{_bucket(excl_max, ((2, '1'), (3, '2'), (10**9, '3plus')))}".encode())
    if quest_max >= 1:
        feats.append(f"s:quest_run_{_bucket(quest_max, ((2, '1'), (3, '2'), (10**9, '3plus')))}".encode())

    mixed_adjacent = False
    i = 0
    while i < len(cps):
        if cps[i] == 0x21 or cps[i] == 0x3F:
            j = i + 1
            while j < len(cps) and is_python_whitespace(cps[j]):
                j += 1
            if j < len(cps) and (cps[j] == 0x21 or cps[j] == 0x3F):
                mixed_adjacent = True
                break
        i += 1
    has_excl = any(v == 0x21 for v in cps)
    has_quest = any(v == 0x3F for v in cps)
    if mixed_adjacent and has_excl and has_quest:
        feats.append(b"s:mixed_punct")

    # Case-SENSITIVE, matching Python's r"([a-zA-Z])\1{2,}" exactly — a backreference
    # requires the literal same character, not a case-folded equivalent.
    letter_run = 0
    letter_run_value = -1
    elongated = False
    for v in cps:
        is_letter = (0x41 <= v <= 0x5A) or (0x61 <= v <= 0x7A)
        if is_letter and v == letter_run_value:
            letter_run += 1
        elif is_letter:
            letter_run = 1
            letter_run_value = v
        else:
            letter_run = 0
            letter_run_value = -1
        if letter_run >= 3:
            elongated = True
            break
    if elongated:
        feats.append(b"s:elongated")

    return feats


def featurize(text: str, binary: bool):
    """AuraFeaturizer.featurize -> [(key: bytes, weight: int)] in insertion order."""
    order = []          # [bytes]
    counts = []         # [int]
    index = {}          # bytes -> position in order

    def bump(key: bytes) -> None:
        i = index.get(key)
        if i is not None:
            counts[i] += 1
        else:
            index[key] = len(order)
            order.append(key)
            counts.append(1)

    lowered = text.lower()

    scalars = [ord(ch) for ch in lowered]
    if len(scalars) > MAX_INPUT_SCALARS:
        scalars = scalars[:MAX_INPUT_SCALARS]

    # ---- word unigrams + bigrams ----
    words = []
    current = bytearray()
    for v in scalars:
        if is_word_scalar(v):
            current.append(v)
        elif current:
            words.append(bytes(current))
            current = bytearray()
    if current:
        words.append(bytes(current))

    for w in words:
        bump(b"w:" + w)
    if len(words) >= 2:
        for i in range(len(words) - 1):
            bump(b"wb:" + words[i] + b"_" + words[i + 1])

    # ---- char n-grams over " " + collapse_ws(lower(text)).strip() + " " ----
    collapsed = []
    in_ws_run = False
    for v in scalars:
        if is_python_whitespace(v):
            if not in_ws_run:
                collapsed.append(0x20)
                in_ws_run = True
        else:
            collapsed.append(v)
            in_ws_run = False

    lo, hi = 0, len(collapsed)
    while lo < hi and collapsed[lo] == 0x20:
        lo += 1
    while hi > lo and collapsed[hi - 1] == 0x20:
        hi -= 1

    s_scalars = [0x20] + collapsed[lo:hi] + [0x20]

    buf = bytearray()
    offsets = []
    for v in s_scalars:
        offsets.append(len(buf))
        buf += chr(v).encode("utf-8")
    offsets.append(len(buf))

    n0 = len(s_scalars)
    for n in CHAR_NGRAMS:
        if n0 < n:
            continue
        prefix = b"c" + bytes([0x30 + n]) + b":"
        for i in range(n0 - n + 1):
            bump(prefix + bytes(buf[offsets[i]:offsets[i + n]]))

    # Structural features read the ORIGINAL `text`, not `lowered`/`scalars`.
    for key in structural_features(text):
        bump(key)

    return [(order[i], 1 if binary else counts[i]) for i in range(len(order))]


def featurize_strings(text: str, binary: bool) -> dict:
    """AuraFeaturizer.featurizeStrings, as a dict for comparison with featurize.py."""
    return {k.decode("utf-8"): w for k, w in featurize(text, binary)}


# ---------------------------------------------------------------------------
# AuraNBModel + AuraClassifier  (AuraClassifier.swift)
# ---------------------------------------------------------------------------

MAX_SCHEMA_VERSION = 2
SCORING_METHOD = "length_normalized_logodds"
CALIBRATION_METHOD = "platt_logit"


# --- auraSigmoid / auraLogit / auraApplyPlatt (AuraClassifier.swift) ---

def aura_sigmoid(x: float) -> float:
    if x >= 0:
        return 1.0 / (1.0 + math.exp(-x))
    e = math.exp(x)
    return e / (1.0 + e)


def aura_logit(p: float, eps: float = 1e-12) -> float:
    q = min(max(p, eps), 1.0 - eps)
    return math.log(q / (1.0 - q))


def aura_apply_platt(raw: float, a: float, b: float) -> float:
    if a == 1.0 and b == 0.0:
        return raw
    return aura_sigmoid(a * aura_logit(raw) + b)


def aura_python_sum(values) -> float:
    """Transliteration of `auraPythonSum` in AuraClassifier.swift.

    Deliberately spelled out rather than delegating to the builtin `sum()`: the point of
    this function is to prove the *Swift* arithmetic reproduces CPython >= 3.12's Neumaier
    (improved Kahan-Babuska) compensation, so writing `return sum(values)` here would make
    the parity check assume exactly what it is supposed to verify.

    Only `nb._softmax`'s `z = sum(e.values())` uses this. `log_scores` and `raw_score`
    accumulate with a naive `s += ...` loop on both sides and must stay naive.
    """
    s = 0.0
    c = 0.0
    for x in values:
        t = s + x
        c += (s - t) + x if abs(s) >= abs(x) else (x - t) + s
        s = t
    return s + c


class SwiftReferenceError(Exception):
    """Stands in for AuraModelLoadError."""


class SwiftReferenceClassifier:
    """Transliteration of AuraNBModel(data:) + AuraClassifier.features/classify."""

    def __init__(self, path: str):
        with open(path, encoding="utf-8") as f:
            raw = json.load(f)

        sv = raw.get("schema_version")
        if sv is not None and sv > MAX_SCHEMA_VERSION:
            raise SwiftReferenceError(f"unsupportedSchemaVersion(found: {sv})")

        fc = raw.get("feature_config")
        if fc:
            if fc.get("token_pattern", TOKEN_PATTERN) != TOKEN_PATTERN:
                raise SwiftReferenceError("unsupportedFeatureConfig(token_pattern)")
            if fc.get("lowercase", True) is not True:
                raise SwiftReferenceError("unsupportedFeatureConfig(lowercase)")
            if list(fc.get("char_ngrams", CHAR_NGRAMS)) != CHAR_NGRAMS:
                raise SwiftReferenceError("unsupportedFeatureConfig(char_ngrams)")
            if list(fc.get("word_ngrams", WORD_NGRAMS)) != WORD_NGRAMS:
                raise SwiftReferenceError("unsupportedFeatureConfig(word_ngrams)")
            if fc.get("pad_char", PAD_CHAR) != PAD_CHAR:
                raise SwiftReferenceError("unsupportedFeatureConfig(pad_char)")
        self.binary = bool((fc or {}).get("binary", True))
        self.closed_vocab = bool((fc or {}).get("closed_vocab", True))

        sc = raw.get("scoring") or {}
        if sc.get("method") is not None and sc["method"] != SCORING_METHOD:
            raise SwiftReferenceError(f"unsupportedScoringMethod({sc['method']})")
        cal = sc.get("calibration") or {}
        if cal.get("method") is not None and cal["method"] != CALIBRATION_METHOD:
            raise SwiftReferenceError(f"unsupportedCalibrationMethod({cal['method']})")
        self.cal_a = float(cal.get("a", 1.0))
        self.cal_b = float(cal.get("b", 0.0))

        self.class_names = list(raw["classes"])
        if len(set(self.class_names)) != len(self.class_names):
            raise SwiftReferenceError("duplicateClass")

        self.log_prior = []
        self.default_ll = []
        self.fll = []
        self.vocab = set()
        for name in self.class_names:
            if name not in raw["log_prior"]:
                raise SwiftReferenceError(f"missingLogPrior({name})")
            if name not in raw["default_ll"]:
                raise SwiftReferenceError(f"missingDefaultLL({name})")
            table = raw["fll"].get(name)
            if not table:
                raise SwiftReferenceError(f"emptyLikelihoods({name})")
            p = raw["log_prior"][name]
            d = raw["default_ll"][name]
            if not (math.isfinite(p) and math.isfinite(d)):
                raise SwiftReferenceError(f"nonFiniteParameter({name})")
            byte_table = {}
            for feature, ll in table.items():
                if not math.isfinite(ll):
                    raise SwiftReferenceError(f"nonFiniteParameter({name})")
                key = feature.encode("utf-8")
                byte_table[key] = ll
                if self.closed_vocab:
                    self.vocab.add(key)
            self.log_prior.append(p)
            self.default_ll.append(d)
            self.fll.append(byte_table)

        neutral_name = sc.get("neutral_class", "neutral")
        risk_names = list(sc.get("risk_classes", ["escalating", "high_regret_risk"]))
        if neutral_name not in self.class_names:
            raise SwiftReferenceError("scoringClassesUnresolvable(neutral)")
        self.neutral_index = self.class_names.index(neutral_name)
        self.risk_indices = [self.class_names.index(c)
                             for c in risk_names if c in self.class_names]
        if not self.risk_indices:
            raise SwiftReferenceError("scoringClassesUnresolvable(risk)")

        self.vocab_size = raw.get("vocab_size", 0)
        self.threshold = float(sc.get("threshold", 0.60))

    # --- Step 1: features ---
    def features(self, text: str):
        feats = featurize(text, self.binary)
        if not self.closed_vocab:
            return feats
        return [(k, w) for k, w in feats if k in self.vocab]

    # --- Steps 2-4 ---
    def classify(self, text: str) -> dict:
        return self.classify_features(self.features(text))

    def classify_features(self, feats) -> dict:
        n = len(self.class_names)

        log_scores = [0.0] * n
        for ci in range(n):
            s = self.log_prior[ci]
            table = self.fll[ci]
            dflt = self.default_ll[ci]
            for key, weight in feats:
                s += table.get(key, dflt) * weight
            log_scores[ci] = s

        max_log = log_scores[0]
        for i in range(1, n):
            if log_scores[i] > max_log:
                max_log = log_scores[i]
        expv = [math.exp(log_scores[i] - max_log) for i in range(n)]
        # `z = sum(e.values())` in nb._softmax — Neumaier-compensated on CPython >= 3.12.
        z = aura_python_sum(expv)
        probs = [expv[i] / z for i in range(n)]

        ascending = sorted(range(n), key=lambda i: self.class_names[i])
        best = ascending[0]
        for i in ascending[1:]:
            if probs[i] > probs[best]:
                best = i

        total_weight = 0
        for _, w in feats:
            total_weight += w

        if total_weight == 0:
            raw_score = 0.5
        else:
            per = [0.0] * n
            for ci in range(n):
                s = 0.0
                table = self.fll[ci]
                dflt = self.default_ll[ci]
                for key, weight in feats:
                    s += table.get(key, dflt) * weight
                per[ci] = s / total_weight
            risk = per[self.risk_indices[0]]
            for i in self.risk_indices[1:]:
                if per[i] > risk:
                    risk = per[i]
            raw_score = aura_sigmoid(risk - per[self.neutral_index])

        score = aura_apply_platt(raw_score, self.cal_a, self.cal_b)

        return {
            "classes": list(self.class_names),
            "log_scores": {self.class_names[i]: log_scores[i] for i in range(n)},
            "probs": {self.class_names[i]: probs[i] for i in range(n)},
            "predicted": self.class_names[best],
            "confidence": probs[best],
            "raw_score": raw_score,
            "score": score,
            "n_features": len(feats),
        }

    def score(self, text: str) -> float:
        return self.classify(text)["score"]

    def raw_score(self, text: str) -> float:
        return self.classify(text)["raw_score"]

    def nudge(self, text: str, threshold=None) -> bool:
        return self.score(text) >= (self.threshold if threshold is None else threshold)


# ---------------------------------------------------------------------------
# Self-check of the assumption the Swift bakes in as a hardcoded switch
# ---------------------------------------------------------------------------

def test_whitespace_set_matches_python():
    """The Swift hardcodes 29 code points. Confirm that set == Python's `\\s` == the
    set `str.isspace()` accepts, over the entire scalar range. Returns (ok, detail)."""
    pat = re.compile(r"\s")
    re_set, isspace_set = set(), set()
    for cp in range(0x110000):
        if 0xD800 <= cp <= 0xDFFF:
            continue
        ch = chr(cp)
        if pat.match(ch):
            re_set.add(cp)
        if ch.isspace():
            isspace_set.add(cp)
    ok = (re_set == isspace_set == set(_PY_WHITESPACE))
    return ok, {
        "hardcoded": len(_PY_WHITESPACE),
        "re_backslash_s": len(re_set),
        "isspace": len(isspace_set),
        "missing_from_hardcoded": sorted(hex(c) for c in re_set - set(_PY_WHITESPACE)),
        "extra_in_hardcoded": sorted(hex(c) for c in set(_PY_WHITESPACE) - re_set),
    }


DEFAULT_MODEL = os.path.join(
    os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))),
    "classifier", "models", "nb_v0.json",
)
