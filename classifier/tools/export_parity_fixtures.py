#!/usr/bin/env python3
"""
export_parity_fixtures.py — emit tests/fixtures/parity_cases.json.

This file is the CONTRACT between the Python reference implementation and the
Swift port in app-host/keyboards/ios/AuraClassifier.swift. The Swift port is
correct if and only if, for every case in the fixture, it reproduces the
recorded features, log_scores, probs and score within the stated tolerances,
using the SAME models/nb_v0.json.

See tests/fixtures/README.md for the format and the tolerances.

Run:  python3 tools/export_parity_fixtures.py
"""
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, ".."))
sys.path.insert(0, os.path.join(ROOT, "src"))

from featurize import featurize, FEATURE_SCHEMA_VERSION  # noqa: E402
from nb import InferenceModel, SCHEMA_VERSION  # noqa: E402

MODEL_PATH = os.path.join(ROOT, "models", "nb_v0.json")
OUT_DIR = os.path.join(ROOT, "tests", "fixtures")
OUT_PATH = os.path.join(OUT_DIR, "parity_cases.json")

_LONG = (
    "i have been sitting here for the better part of an hour writing and "
    "deleting this message because every version of it that is honest is also "
    "the kind of thing you cannot take back, and every version that is safe "
    "does not actually say anything, and i am so tired of choosing between "
    "those two options every single time we have this conversation, which by "
    "my count is the fourth time since february, and each time you tell me "
    "that you understand and each time nothing about the actual behaviour "
    "changes at all, so at this point i genuinely do not know whether you are "
    "not hearing me or whether you have decided that hearing me is optional"
)

# ~40 cases chosen to exercise every branch a Swift reimplementation can get
# wrong: empty/degenerate input, unicode normalization, the apostrophe in the
# token class, whitespace collapsing, case folding, closed-vocab filtering,
# tie-breaking, and length behaviour at both extremes.
CASES = [
    # --- degenerate / boundary ---
    ("empty", ""),
    ("single_space", " "),
    ("whitespace_only", "   \t\n  "),
    ("single_char", "a"),
    ("two_chars", "ok"),
    ("exactly_three_chars", "yes"),
    ("punctuation_only", "!!!???..."),
    ("punctuation_mixed", ".,;:!?-_()[]{}"),
    ("digits_only", "1234567890"),
    ("single_apostrophe", "'"),
    ("apostrophe_word", "don't"),
    ("apostrophe_heavy", "y'all ain't gon' do it, i can't've been clearer"),
    # --- whitespace / case normalization ---
    ("leading_trailing_ws", "   hey are we still on for friday?   "),
    ("internal_multi_ws", "hey    are\twe\n\nstill  on"),
    ("all_upper", "I SWEAR IF YOU DO THAT ONE MORE TIME"),
    ("mixed_case", "I Swear If You Do That One More Time"),
    ("all_lower", "i swear if you do that one more time"),
    # --- unicode ---
    ("emoji_only", "🔥🔥🔥"),
    ("emoji_mixed", "lol that meme is so good 😂😂 send more"),
    ("accented_latin", "je suis très fatigué de ça, arrête"),
    ("cjk", "你好，今天怎么样"),
    ("cyrillic", "привет как дела"),
    ("rtl_arabic", "مرحبا كيف حالك"),
    ("combining_marks", "égal à ça"),
    ("zero_width", "hey​there​friend"),
    ("nbsp", "hey there friend"),
    # --- out of vocabulary / adversarial ---
    ("gibberish_short", "zqxvwk jjqz"),
    ("gibberish_long", " ".join("zqx%dvwk" % i for i in range(40))),
    ("repeated_char", "a" * 200),
    ("url", "check this out https://example.com/a/b?c=d&e=f"),
    ("numbers_and_units", "meet at 7:30pm, bring $20 and 2x chargers"),
    # --- real messages, one per class per register ---
    ("neutral_sae", "hey are we still on for friday?"),
    ("neutral_aave", "finna grab food in a minute, you want sumn"),
    ("neutral_internet", "ngl i completely forgot we had plans, i can still make it tho"),
    ("escalating_sae", "i am honestly so tired of you doing this"),
    ("escalating_aave", "you be on the most disrespectful stuff fr and then act confused"),
    ("escalating_internet", "istg if you cancel one more time im going to lose it"),
    ("high_regret_sae",
     "burn in hell. you do not get to play the victim after what you did to me."),
    ("high_regret_aave", "you a snake and everybody finna know it by the morning"),
    ("high_regret_internet",
     "im posting the screenshots tonight, tagged, all of them"),
    # --- length extremes ---
    ("very_long", _LONG),
    ("very_long_upper", _LONG.upper()),
]


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def feature_digest(feats: dict) -> str:
    """sha256 over the canonical serialization of the feature map. Lets a Swift
    test assert featurizer equality with one comparison instead of thousands."""
    canon = "\n".join(f"{k}\t{feats[k]}" for k in sorted(feats))
    return hashlib.sha256(canon.encode("utf-8")).hexdigest()


def build():
    if not os.path.exists(MODEL_PATH):
        sys.exit(f"no model at {MODEL_PATH} — run: python3 src/train.py")
    model = InferenceModel.load(MODEL_PATH)
    os.makedirs(OUT_DIR, exist_ok=True)

    cases = []
    for name, text in CASES:
        raw_feats = featurize(text, binary=model.binary)
        in_vocab = model.features(text)
        d = model.explain(text)
        cases.append({
            "name": name,
            "text": text,
            "features": {k: raw_feats[k] for k in sorted(raw_feats)},
            "features_sha256": feature_digest(raw_feats),
            "n_features": len(raw_feats),
            "n_features_in_vocab": len(in_vocab),
            "log_scores": {c: d["log_scores"][c] for c in sorted(d["log_scores"])},
            "probs": {c: d["probs"][c] for c in sorted(d["probs"])},
            "argmax": d["argmax"],
            "raw_score": d["raw_score"],
            "score": d["score"],
            "nudge": d["nudge"],
        })

    doc = {
        "_comment": ("Python<->Swift parity contract. Regenerate with "
                     "python3 tools/export_parity_fixtures.py. See README.md "
                     "in this directory before changing anything."),
        "generator": "tools/export_parity_fixtures.py",
        "model_file": "models/nb_v0.json",
        "model_sha256": sha256_file(MODEL_PATH),
        "model_schema_version": SCHEMA_VERSION,
        "feature_schema_version": FEATURE_SCHEMA_VERSION,
        "feature_config": model.raw.get("feature_config"),
        "scoring": model.raw.get("scoring"),
        "classes": model.classes,
        "threshold": model.threshold,
        "tolerances": {
            "log_scores_abs": 1e-6,
            "probs_abs": 1e-9,
            "raw_score_abs": 1e-9,
            "score_abs": 1e-9,
            "features": "exact (keys and integer values must match exactly)",
        },
        "notes": [
            "features are the RAW featurizer output, BEFORE closed-vocab filtering.",
            "n_features_in_vocab is the count AFTER dropping features absent from "
            "every class's fll; only those contribute to log_scores.",
            "log_scores INCLUDE log_prior. probs = softmax(log_scores).",
            "argmax tie-break: iterate classes in ascending lexicographic order "
            "and keep the first maximum. 'escalating' < 'high_regret_risk' < "
            "'neutral'. The empty-string case exercises this.",
            "raw_score = sigmoid(mean_per_feature_ll[best risk class] - "
            "mean_per_feature_ll[neutral]); priors excluded; exactly 0.5 when no "
            "in-vocabulary features remain.",
            "score = sigmoid(a*logit(raw_score)+b) using scoring.calibration.",
            "nudge = score >= threshold.",
            "Text is stored as JSON strings; decode to UTF-8 before featurizing. "
            "No unicode normalization (NFC/NFD) is applied anywhere - Swift must "
            "not apply one either. The combining_marks case will catch it.",
            "The word tokenizer runs on the ALREADY-LOWERCASED string with the "
            "pattern [a-z0-9']+, so it matches no non-ASCII letters by design. "
            "Non-ASCII text still produces char n-grams.",
            "Char n-grams slide over ' ' + collapse_whitespace(lower(text)).strip() "
            "+ ' '. Swift must lowercase with the same semantics; the all_upper "
            "and mixed_case cases must produce identical features to all_lower.",
        ],
        "cases": cases,
    }

    with open(OUT_PATH, "w", encoding="utf-8") as f:
        json.dump(doc, f, indent=1, sort_keys=True, ensure_ascii=False)
        f.write("\n")
    return doc


if __name__ == "__main__":
    doc = build()
    sz = os.path.getsize(OUT_PATH)
    print(f"wrote {OUT_PATH}  ({sz/1024:.1f} KB, {len(doc['cases'])} cases)")
    print(f"model_sha256 {doc['model_sha256']}")
    nudges = sum(1 for c in doc["cases"] if c["nudge"])
    print(f"cases that nudge at threshold {doc['threshold']}: {nudges}/{len(doc['cases'])}")
    same = (doc["cases"][[c["name"] for c in doc["cases"]].index("all_upper")]["features_sha256"]
            == doc["cases"][[c["name"] for c in doc["cases"]].index("all_lower")]["features_sha256"])
    print(f"case-folding invariant (all_upper == all_lower features): {same}")
