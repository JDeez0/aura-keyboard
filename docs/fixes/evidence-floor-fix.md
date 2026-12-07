# Evidence Floor (`scoring.min_matched_features = 60`)

Companion to [threshold-alignment-fix.md](threshold-alignment-fix.md). That fix
moved the shipped `balanced` threshold 0.70 → 0.78; this one adds a second,
independent gate that the threshold alone could not provide.

## Problem

`InferenceModel.raw_score` is a **mean** of per-feature log-odds — length
normalised, so a text is scored by its *average* feature rather than its total.
With few matched features the mean is one or two n-grams wide, and a single
incidental match saturates it. The score is confidently wrong rather than
usefully uncertain.

This is not hypothetical: `"ok"` matches **4** features and scores **0.983**.
Under any threshold at or below 0.98 the keyboard nudges on the single most
common word a person types.

Raising the threshold cannot fix this. Short texts do not score *near* the
boundary — they score at the extremes, on both sides. The failure is that the
score carries no evidence, and a threshold only reads the score.

## Fix

`nudge()` requires a minimum number of matched features before it will return
true, regardless of score:

```
if min_matched_features > 0 and sum(features(text).values()) < min_matched_features:
    return False
```

The value ships in the model JSON (`scoring.min_matched_features`), so it is
data, not code, and stays consistent across the three ports. `0` disables the
floor, which is the default for models predating the field.

Applied in `nudge()` — **and in `explain()`**, which previously recomputed
`score >= threshold` independently. That duplication is what made the parity
fixtures encode `"ok" -> nudge: true` as an *expected* value. `explain()` now
delegates to `nudge()` so the two cannot drift again.

## Measured impact

All figures at the shipped `balanced` threshold **0.78**, against
`classifier/models/nb_v0.json`, measured 2026-08-02.

### Hard negatives (`classifier/data/hard_negatives.jsonl`, n=134)

| category | no floor | floor 60 | n |
|---|---:|---:|---:|
| affectionate_profanity | 4 | 3 | 9 |
| bare_token | 8 | **0** | 8 |
| dialect_register | 3 | 2 | 10 |
| formal_register | 2 | 2 | 5 |
| gaming_sports | 0 | 0 | 8 |
| healthy_venting | 2 | 2 | 8 |
| lyrics_quoted | 6 | 6 | 10 |
| medical_news | 0 | 0 | 7 |
| negated_deescalating | 9 | 7 | 12 |
| plain_neutral | 0 | 0 | 10 |
| sarcasm_hyperbole | 1 | 0 | 8 |
| short_ubiquitous | 16 | **0** | 28 |
| situation_not_person | 6 | 5 | 11 |
| **total** | **57 (42.5%)** | **27 (20.1%)** | 134 |

The entire gain is concentrated in the two short-text categories, which is
exactly what a length-based gate should do. The categories it does not help —
`lyrics_quoted`, `negated_deescalating`, `situation_not_person` — are long
enough to clear the floor and fail for semantic reasons the bag-of-features
model cannot represent. They need training data, not a gate.

### Held-out split (`classifier/data/test.jsonl`)

| metric | no floor | floor 60 |
|---|---:|---:|
| risk recall (n=36) | 80.6% | **80.6%** |
| neutral false positives (n=19) | 5.3% | **0.0%** |

Recall is untouched. That is the point: the floor is free at this operating
point, not a precision/recall trade like the threshold change was.

### Typing prefixes

The live system scores partial buffers on a 3 s timer, so every prefix of a
benign message is real input. Prefixes of `plain_neutral` messages that nudged
went from **7 to 1**. The survivor is `"did you remember to feed"` — 66 matched
features, score 0.841. It clears both gates and reads as the opening of a
complaint frame. Pinned as an expected failure in
`TestTypingPrefixes.test_prefixes_of_plain_neutral_do_not_flag`.

## Why 60, and where the margin is thin

The floor has to sit between "ordinary short text" and "genuine risk message".
Measured on the shipped model:

- smallest matched-feature count over held-out **risk** rows: **111**
- largest over `short_ubiquitous` + `bare_token` negatives: **64**

60 sits below *both*, which is deliberately conservative on the recall side —
no real risk message is anywhere near it (111 gives 1.85× headroom). But note
it is **below** 64, so the floor does **not** strictly separate the two
populations. The largest short negative clears the floor and is suppressed only
because it scores under threshold anyway.

That is a thinner margin than the headline numbers suggest, and it is load
bearing: a retrain that shifts the feature distribution could move a short text
above both gates. `TestEvidenceFloor` pins both measurements
(`min_risk > max_short`, and `min_risk >= 60`) so a retrain that invalidates the
choice fails the suite rather than degrading silently in the field.

If the floor is ever re-tuned, the defensible range is **65–110** — above every
observed short negative, below every observed risk message.

## Ports and verification

The floor is implemented in all three language ports and verified against the
regenerated parity fixtures:

| port | file | tests |
|---|---|---|
| Python | `classifier/src/nb.py` (`nudge`, `explain`) | 175 pass, 3 expected failures |
| Swift | `Shared/AuraClassifierKit/AuraClassifier.swift` (`minMatchedFeatures`) | 21 pass |
| Kotlin | `android/classifier/.../AuraNbModel.kt`, `AuraClassifier.kt` | 74 pass |

`classifier/tests/fixtures/parity_cases.json` was regenerated after the change
(`classifier/tools/export_parity_fixtures.py`); cases that nudge at 0.78 went 15 → 11 as
the floor suppressed the short ones. The iOS parity test was calling
`result.score >= threshold` directly and had to be changed to call
`nudge(text:threshold:)`, or it would have asserted pre-floor behaviour against
a post-floor fixture. The Android test already called `nudge()`.

The model file is duplicated at `app-host/keyboards/ios/nb_v0.json` and must be
kept in sync by hand; Android copies the canonical file at build time
(`android/app/build.gradle.kts`).
