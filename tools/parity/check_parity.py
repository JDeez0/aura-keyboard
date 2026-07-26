#!/usr/bin/env python3
"""
check_parity.py — close the Swift<->Python classifier parity loop.

Ground truth is `classifier/src/nb.py` -> `InferenceModel`, which that file declares to be
"the Swift contract". Everything else (predict.py, train.py, the Swift) must go through
it; the v0 bug was a hand-copied second featurizer drifting from the first.

Subcommands
-----------
  verify    Run the Swift transliteration (swift_reference.py) against InferenceModel
            over a large corpus including adversarial Unicode. Prints real diff counts.
            Exit 1 on any diff. This runs on Linux CI with no Swift toolchain.

  gen       Regenerate the parity fixtures consumed by the XCTest suite
            (default: classifier/tests/fixtures/parity_cases.json).

  diff      Compare a JSON dump produced by the Swift side against InferenceModel.
            Exit 1 on any diff outside tolerance. This is the step that needs a Mac.

  casemap   List inputs where Swift `String.lowercased()` may diverge from Python
            `str.lower()` — the one step the Linux harness cannot verify.

Pure stdlib. Python 3.9+.
"""

from __future__ import annotations

import argparse
import json
import math
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, "classifier", "src"))

import swift_reference as SR          # noqa: E402  the transliterated Swift
from nb import InferenceModel         # noqa: E402  the declared Python contract

MODEL_PATH = os.path.join(ROOT, "classifier", "models", "nb_v0.json")
FIXTURE_PATH = os.path.join(ROOT, "classifier", "tests", "fixtures", "parity_cases.json")

# ---------------------------------------------------------------------------
# Tolerances — justified in tools/parity/README.md "Tolerance".
# ---------------------------------------------------------------------------
TOL_LOG_SCORE = 1e-9    # expected EXACT; slack only for decimal->binary parse quirks
TOL_PROB = 1e-9         # only libm exp() can differ across platforms (<= 1 ulp)
TOL_SCORE = 1e-9
TOL_RAW_SCORE = 1e-9


def python_reference(model: InferenceModel, text: str) -> dict:
    """Ground truth, straight from nb.InferenceModel."""
    feats = model.features(text)
    ls = model.log_scores(text)
    return {
        "features": feats,
        "log_scores": ls,
        "probs": model.probs(text),
        "raw_score": model.raw_score(text),
        "score": model.score(text),
        "n_features": len(feats),
    }


# ---------------------------------------------------------------------------
# Corpus
# ---------------------------------------------------------------------------

ADVERSARIAL = [
    # --- empty / whitespace-only (the old Swift returned nil here) ---
    "", " ", "   ", "\n", "\t\t", " ", "　 ", "",
    # --- minimal ---
    "a", "ab", "abc", "a b", "'", "''", "'''",
    # --- apostrophes: Python KEEPS U+0027 inside a token, SPLITS on U+2019 ---
    "i'm done", "don't you dare", "y'all'll", "don’t you dare", "it''s",
    # --- digits and symbols (everything outside [a-z0-9'] is a separator) ---
    "911 4ever", "u+1 = 2", "$100 !!!", "a-b-c", "e_mail", "a@b.c",
    # --- case mapping edge cases ---
    "I HATE YOU", "İSTANBUL", "ıstanbul", "STRASSE", "STRAẞE",
    "οδος", "ΟΔΟΣ", "ΑΣ",
    # --- combining vs precomposed: DIFFERENT keys in Python, canonically EQUAL as
    #     Swift Strings. This is exactly why the Swift keys features by UTF-8 bytes. ---
    "café", "café", "café café", "éééé",
    "á̂̃b",
    # --- emoji / astral / ZWJ (one Swift Character, 1..7 code points) ---
    "i hate you \U0001f621\U0001f621\U0001f621",
    "\U0001f468‍\U0001f469‍\U0001f467‍\U0001f466",
    "\U0001f1fa\U0001f1f8 flag",
    "\U0001f44d\U0001f3ff skin tone",
    "\U0001f600" * 40,
    # --- bidi / zero-width ---
    "‮evil‬", "السلام عليكم",
    "a​b‌c‍d", "﻿bom",
    # --- CJK / Devanagari / Hangul (grapheme vs scalar) ---
    "你好世界", "नमस्ते",
    "각", "각",
    # --- whitespace collapsing ---
    "a  \t\n  b", "  leading and trailing  ", "a  b", "a b",
    "\r\n\r\nyou always do this\r\n\r\n",
    # --- real-ish escalation text ---
    "you always do this and i swear i'm done",
    "honestly thanks for the rec, it was great",
    "i wish you were dead and i'll never forgive you",
    "WHY DO YOU ALWAYS DO THIS?!?!",
    # --- length: just under, at, and well over MAX_INPUT_SCALARS ---
    "x " * 2047,
    "x " * 2100,
    "\U0001f600 " * 3000,
]


def load_dataset_texts() -> list:
    texts = []
    for name in ("train.jsonl", "test.jsonl", "seed_exemplars.jsonl"):
        p = os.path.join(ROOT, "classifier", "data", name)
        if not os.path.exists(p):
            continue
        with open(p, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line:
                    row = json.loads(line)
                    if "text" in row:
                        texts.append(row["text"])
    return list(dict.fromkeys(texts))


def build_corpus(n_random: int = 400, seed: int = 1234) -> list:
    """Dataset texts + adversarial cases + randomly composed buffers + scalar fuzz.
    The fuzz alphabet is deliberately nasty: that is where grapheme-vs-scalar and
    canonical-equivalence bugs actually surface."""
    rng = random.Random(seed)
    texts = load_dataset_texts()
    corpus = list(texts) + list(ADVERSARIAL)

    for _ in range(n_random // 2):
        k = rng.randint(1, 12)
        joined = " ".join(rng.choice(texts) for _ in range(k)) if texts else "x"
        corpus.append(joined[: rng.randint(0, min(len(joined), 900))])

    alphabet = (
        list("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'\" \t\n.,!?-_")
        + [" ", " ", "　", "", "​", "‍", "﻿"]
        + ["́", "̀", "̧", "é", "é", "ß", "ẞ"]
        + ["\U0001f600", "\U0001f621", "\U0001f1fa\U0001f1f8", "你", "न्"]
        + ["İ", "ı", "Σ", "ς", "K"]
    )
    for _ in range(n_random - n_random // 2):
        corpus.append("".join(rng.choice(alphabet) for _ in range(rng.randint(0, 120))))

    return corpus


# ---------------------------------------------------------------------------
# verify
# ---------------------------------------------------------------------------

def cmd_verify(args) -> int:
    ok, detail = SR.test_whitespace_set_matches_python()
    print("[whitespace-set] Swift's hardcoded 29-code-point switch == Python \\s == "
          f"str.isspace(): {'OK' if ok else 'MISMATCH'}")
    print(f"                 {detail}")

    model = InferenceModel.load(MODEL_PATH)
    sref = SR.SwiftReferenceClassifier(MODEL_PATH)

    print(f"[model] classes={model.classes} binary={model.binary} "
          f"closed_vocab={model.closed_vocab} threshold={model.threshold} "
          f"vocab={len(model.vocab)} platt=({model.cal_a:.6f}, {model.cal_b:.6f})")
    cfg_ok = (sref.binary == model.binary
              and sref.closed_vocab == model.closed_vocab
              and sref.class_names == model.classes
              and abs(sref.threshold - model.threshold) < 1e-12
              and sref.cal_a == model.cal_a and sref.cal_b == model.cal_b)
    print(f"[config] transliteration agrees with InferenceModel: {'OK' if cfg_ok else 'MISMATCH'}")

    corpus = build_corpus(n_random=args.random, seed=args.seed)

    n = 0
    feat_diffs, log_diffs, prob_diffs, score_diffs, raw_diffs = [], [], [], [], []
    truncated = 0
    max_log_delta = max_prob_delta = max_score_delta = max_raw_delta = 0.0
    exact_log = 0

    for text in corpus:
        n += 1
        # The Swift truncates at MAX_INPUT_SCALARS; InferenceModel does not.
        # Compare like for like by feeding Python the same truncated input.
        if len(text.lower()) > SR.MAX_INPUT_SCALARS:
            truncated += 1
            py_input = text.lower()[: SR.MAX_INPUT_SCALARS]
        else:
            py_input = text

        exp = python_reference(model, py_input)
        got = sref.classify(text)
        got_feats = {k.decode("utf-8"): w for k, w in sref.features(text)}

        if got_feats != exp["features"]:
            only_swift = {k: v for k, v in got_feats.items() if exp["features"].get(k) != v}
            only_py = {k: v for k, v in exp["features"].items() if got_feats.get(k) != v}
            feat_diffs.append((text, only_swift, only_py))

        for c in model.classes:
            d = abs(got["log_scores"][c] - exp["log_scores"][c])
            max_log_delta = max(max_log_delta, d)
            if d > TOL_LOG_SCORE:
                log_diffs.append((text, c, exp["log_scores"][c], got["log_scores"][c]))
            dp = abs(got["probs"][c] - exp["probs"][c])
            max_prob_delta = max(max_prob_delta, dp)
            if dp > TOL_PROB:
                prob_diffs.append((text, c, exp["probs"][c], got["probs"][c]))
        if all(got["log_scores"][c] == exp["log_scores"][c] for c in model.classes):
            exact_log += 1

        dr = abs(got["raw_score"] - exp["raw_score"])
        max_raw_delta = max(max_raw_delta, dr)
        if dr > TOL_RAW_SCORE:
            raw_diffs.append((text, exp["raw_score"], got["raw_score"]))

        ds = abs(got["score"] - exp["score"])
        max_score_delta = max(max_score_delta, ds)
        if ds > TOL_SCORE:
            score_diffs.append((text, exp["score"], got["score"]))

    print(f"\n[corpus] {n} inputs "
          f"({len(load_dataset_texts())} dataset, {len(ADVERSARIAL)} adversarial, "
          f"{args.random} generated); {truncated} exceeded MAX_INPUT_SCALARS")
    print(f"[features]   diffs: {len(feat_diffs)}")
    print(f"[log_scores] diffs: {len(log_diffs)}   max |delta| = {max_log_delta:.3e}   "
          f"bit-identical on {exact_log}/{n}")
    print(f"[probs]      diffs: {len(prob_diffs)}   max |delta| = {max_prob_delta:.3e}")
    print(f"[raw_score]  diffs: {len(raw_diffs)}   max |delta| = {max_raw_delta:.3e}")
    print(f"[score]      diffs: {len(score_diffs)}   max |delta| = {max_score_delta:.3e}")

    for text, a, b in feat_diffs[:5]:
        print(f"  FEATURE DIFF on {text!r}\n    swift-only={dict(list(a.items())[:8])}"
              f"\n    python-only={dict(list(b.items())[:8])}")
    for row in log_diffs[:5]:
        print(f"  LOGSCORE DIFF {row}")
    for row in score_diffs[:5]:
        print(f"  SCORE DIFF {row}")

    bad = (bool(feat_diffs or log_diffs or prob_diffs or score_diffs or raw_diffs)
           or not ok or not cfg_ok)
    print("\nRESULT:", "FAIL" if bad else "PASS")
    return 1 if bad else 0


# ---------------------------------------------------------------------------
# gen
# ---------------------------------------------------------------------------

def cmd_gen(args) -> int:
    model = InferenceModel.load(MODEL_PATH)
    corpus = [t for t in build_corpus(n_random=args.random, seed=args.seed)
              if len(t) <= 1200][: args.limit]

    cases = []
    for text in corpus:
        ref = python_reference(model, text)
        cases.append({
            "text": text,
            "features": ref["features"],
            "log_scores": ref["log_scores"],
            "probs": ref["probs"],
            "raw_score": ref["raw_score"],
            "score": ref["score"],
        })

    out = args.out or FIXTURE_PATH
    os.makedirs(os.path.dirname(out), exist_ok=True)
    with open(out, "w", encoding="utf-8") as f:
        json.dump(cases, f, ensure_ascii=False)
    print(f"wrote {out}  ({len(cases)} cases, {os.path.getsize(out) / 1024:.0f} KB)")
    return 0


# ---------------------------------------------------------------------------
# fixtures  (transliterated Swift vs the committed fixture file)
# ---------------------------------------------------------------------------

def _fixture_feature_sha(feats: dict) -> str:
    import hashlib
    payload = "\n".join(f"{k}\t{v}" for k, v in sorted(feats.items()))
    return hashlib.sha256(payload.encode("utf-8")).hexdigest()


def cmd_fixtures(args) -> int:
    """Check the transliterated Swift against classifier/tests/fixtures/parity_cases.json.

    This is the strongest check available without a Mac, because the fixture is produced
    by a different tool (classifier/tools/export_parity_fixtures.py) from a different
    implementation than swift_reference.py. Agreement is not self-confirmation.

    The Swift XCTest suite asserts exactly these fields against exactly this file, so a
    pass here means the only thing left to establish on a Mac is that the Swift compiles
    and that `lowercased()` == `str.lower()`.
    """
    import hashlib

    path = args.fixtures or FIXTURE_PATH
    if not os.path.exists(path):
        print(f"fixture file not found: {path}\n"
              f"generate one with: python3 {__file__} gen")
        return 1
    with open(path, encoding="utf-8") as f:
        doc = json.load(f)
    cases = doc["cases"] if isinstance(doc, dict) else doc
    meta = doc if isinstance(doc, dict) else {}

    actual_sha = hashlib.sha256(open(MODEL_PATH, "rb").read()).hexdigest()
    if meta.get("model_sha256") and meta["model_sha256"] != actual_sha:
        print("STALE FIXTURE: model_sha256 does not match models/nb_v0.json.\n"
              f"  fixture: {meta['model_sha256']}\n  actual : {actual_sha}\n"
              "Every comparison below would be meaningless. Regenerate the fixture.")
        return 1
    print(f"[fixture] {os.path.relpath(path, ROOT)}  {len(cases)} cases  "
          f"model_sha256 OK")

    tol = meta.get("tolerances", {})
    tol_log = float(tol.get("log_scores_abs", TOL_LOG_SCORE))
    tol_prob = float(tol.get("probs_abs", TOL_PROB))
    tol_raw = float(tol.get("raw_score_abs", TOL_RAW_SCORE))
    tol_score = float(tol.get("score_abs", TOL_SCORE))
    threshold = float(meta.get("threshold", 0.60))
    classes = meta.get("classes")

    sref = SR.SwiftReferenceClassifier(MODEL_PATH)
    classes = classes or sref.class_names

    bad = 0
    max_log = max_prob = max_raw = max_score = 0.0
    for case in cases:
        name = case.get("name", "?")
        text = case["text"]
        raw_feats = SR.featurize_strings(text, sref.binary)
        got = sref.classify(text)

        if "features" in case and raw_feats != case["features"]:
            print(f"  {name}: FEATURES differ ({len(raw_feats)} vs {len(case['features'])})")
            bad += 1
        if "features_sha256" in case and _fixture_feature_sha(raw_feats) != case["features_sha256"]:
            print(f"  {name}: features_sha256 differs")
            bad += 1
        if "n_features" in case and len(raw_feats) != case["n_features"]:
            print(f"  {name}: n_features {len(raw_feats)} != {case['n_features']}")
            bad += 1
        if "n_features_in_vocab" in case and got["n_features"] != case["n_features_in_vocab"]:
            print(f"  {name}: n_features_in_vocab {got['n_features']} "
                  f"!= {case['n_features_in_vocab']}")
            bad += 1
        for c in classes:
            if "log_scores" in case:
                d = abs(got["log_scores"][c] - case["log_scores"][c])
                max_log = max(max_log, d)
                if d > tol_log:
                    print(f"  {name}: log_scores[{c}] delta {d:.3e}")
                    bad += 1
            if "probs" in case:
                d = abs(got["probs"][c] - case["probs"][c])
                max_prob = max(max_prob, d)
                if d > tol_prob:
                    print(f"  {name}: probs[{c}] delta {d:.3e}")
                    bad += 1
        if "raw_score" in case:
            d = abs(got["raw_score"] - case["raw_score"])
            max_raw = max(max_raw, d)
            if d > tol_raw:
                print(f"  {name}: raw_score delta {d:.3e}")
                bad += 1
        if "score" in case:
            d = abs(got["score"] - case["score"])
            max_score = max(max_score, d)
            if d > tol_score:
                print(f"  {name}: score delta {d:.3e}")
                bad += 1
        if "argmax" in case and got["predicted"] != case["argmax"]:
            print(f"  {name}: argmax {got['predicted']} != {case['argmax']}")
            bad += 1
        if "nudge" in case and (got["score"] >= threshold) != case["nudge"]:
            print(f"  {name}: nudge differs")
            bad += 1

    print(f"[fixture] max |delta|: log_scores={max_log:.3e} (tol {tol_log:g})  "
          f"probs={max_prob:.3e} (tol {tol_prob:g})  raw_score={max_raw:.3e} "
          f"(tol {tol_raw:g})  score={max_score:.3e} (tol {tol_score:g})")
    print(f"[fixture] mismatches: {bad}")
    print("\nRESULT:", "FAIL" if bad else "PASS")
    return 1 if bad else 0


# ---------------------------------------------------------------------------
# diff  (consume a dump produced by the Swift side)
# ---------------------------------------------------------------------------

def cmd_diff(args) -> int:
    with open(args.dump, encoding="utf-8") as f:
        dump = json.load(f)
    if isinstance(dump, dict):
        dump = dump.get("cases", [])

    model = InferenceModel.load(MODEL_PATH)
    bad = 0
    for i, case in enumerate(dump):
        text = case["text"]
        py_input = text
        if len(text.lower()) > SR.MAX_INPUT_SCALARS:
            py_input = text.lower()[: SR.MAX_INPUT_SCALARS]
        exp = python_reference(model, py_input)

        if "features" in case and case["features"] != exp["features"]:
            print(f"case {i}: FEATURE MISMATCH on {text[:60]!r}")
            bad += 1
        for c in model.classes:
            if "log_scores" in case and \
                    abs(case["log_scores"][c] - exp["log_scores"][c]) > TOL_LOG_SCORE:
                print(f"case {i}: log_score[{c}] {case['log_scores'][c]!r} "
                      f"!= {exp['log_scores'][c]!r}")
                bad += 1
            if "probs" in case and abs(case["probs"][c] - exp["probs"][c]) > TOL_PROB:
                print(f"case {i}: prob[{c}] {case['probs'][c]!r} != {exp['probs'][c]!r}")
                bad += 1
        if "raw_score" in case and abs(case["raw_score"] - exp["raw_score"]) > TOL_RAW_SCORE:
            print(f"case {i}: raw_score {case['raw_score']!r} != {exp['raw_score']!r}")
            bad += 1
        if "score" in case and abs(case["score"] - exp["score"]) > TOL_SCORE:
            print(f"case {i}: score {case['score']!r} != {exp['score']!r} "
                  f"on {text[:60]!r}")
            bad += 1

    print(f"\n{len(dump)} cases from {args.dump}: {bad} mismatches")
    return 1 if bad else 0


# ---------------------------------------------------------------------------
# casemap
# ---------------------------------------------------------------------------

def cmd_casemap(args) -> int:
    """swift_reference.py uses str.lower() where the Swift uses lowercased(). Surface the
    inputs where those two full-Unicode case mappings are most likely to disagree, so a
    Mac run can check them explicitly."""
    expanding = []
    for cp in range(0x110000):
        if 0xD800 <= cp <= 0xDFFF:
            continue
        ch = chr(cp)
        lo = ch.lower()
        if lo != ch and len(lo) != 1:
            expanding.append((hex(cp), ch, lo))
    print(f"{len(expanding)} code points whose lower() expands to multiple scalars — "
          f"the usual source of ICU-vs-CPython disagreement:")
    for row in expanding[: args.limit]:
        print("  ", row)
    print("\nContext-sensitive mappings to check by hand on a Mac:")
    for t in ["ΑΣ", "ΑΣ Σ", "İ", "İSTANBUL",
              "ẞ", "K", "ΣΣΣ"]:
        print(f"   {t!r} -> python {t.lower()!r}")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)

    v = sub.add_parser("verify", help="transliteration vs nb.InferenceModel")
    v.add_argument("--random", type=int, default=400)
    v.add_argument("--seed", type=int, default=1234)
    v.set_defaults(func=cmd_verify)

    g = sub.add_parser("gen", help="regenerate parity fixtures")
    g.add_argument("--out", default=None)
    g.add_argument("--random", type=int, default=400)
    g.add_argument("--seed", type=int, default=1234)
    g.add_argument("--limit", type=int, default=300)
    g.set_defaults(func=cmd_gen)

    fx = sub.add_parser("fixtures", help="transliteration vs the committed fixture file")
    fx.add_argument("--fixtures", default=None)
    fx.set_defaults(func=cmd_fixtures)

    d = sub.add_parser("diff", help="compare a Swift-produced JSON dump")
    d.add_argument("dump")
    d.set_defaults(func=cmd_diff)

    c = sub.add_parser("casemap", help="list case-mapping hazards")
    c.add_argument("--limit", type=int, default=30)
    c.set_defaults(func=cmd_casemap)

    args = ap.parse_args()
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
