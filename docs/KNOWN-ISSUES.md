# Known Issues

Active bugs and gaps. Each should become a ticket. Strike through when fixed.

---

## KNOWN-1 — Classifier model won't load in Swift (SILENT FALLBACK TO STUB) 🔴

**The trained `nb_v0.json` does not load in `AuraClassifier.swift`.** The keyboard silently falls back to `StubClassifier` (rule-based patterns) at runtime. The `os_log` line `"Using StubClassifier (model not found in bundle)"` is the tell — but it's misleading: the file *is* in the bundle, it's just the wrong schema.

### Root cause: Python↔Swift schema + feature mismatch

| Aspect | Python `train.py` emits | Swift `AuraClassifier` expects |
|---|---|---|
| Priors | `log_prior` (log-probs, keyed by class) | `class_priors` (raw probs → Swift `log()`s them) |
| Features | `fll` (sparse per-class log-likelihoods) | `feature_log_probs` |
| Smoothing | `default_ll` (per class) | `feature_counts` (single int) |
| Top-level keys | `classes`, `vocab_size` | (none expected) |
| **Feature names** | `w:`, `wb:`, `c3:`/`c4:`/`c5:` | `w_`, (no `wb_`), `c_` |
| **Char n-grams** | 3,4,5-grams over the **whole string** | 2,3-grams **within words** |

Even if the JSON schema aligned, the features wouldn't match — the model would score noise.

### Fix (part of Phase-1 ticket C4)

**Recommended: align Swift to Python** (Python is the training source of truth).
1. Rewrite `AuraClassifier.init(json:)` to read `log_prior` / `fll` / `default_ll` (drop the `log()` on priors — they're already log-probs).
2. Rewrite `extractFeatures` to match `classifier/src/featurize.py` exactly:
   - word unigrams `w:<word>`, bigrams `wb:<a>_<b>`
   - char 3/4/5-grams `c3:`/`c4:`/`c5:` over the whole lowercased string (with word-boundary spaces), not within-word 2/3-grams.
3. Add a **round-trip parity test**: for a fixed set of inputs, `python3 src/predict.py` and the Swift `score(text:)` produce the same score (within float tolerance). This is the only way to be sure they agree.

Alternative (worse): align Python to the Swift schema. Python is the training side — making it emit Swift's schema couples training to a specific inference impl.

### Until fixed
- The keyboard runs `StubClassifier` (keyword patterns + length bonus). It's a reasonable fallback but is NOT the trained NB model.
- Do not report NB metrics as if they reflect production behavior — the production keyboard isn't using NB yet.

---

## KNOWN-2 — No `pip` / no root in the Linux dev environment

Python is 3.13 stdlib only. No numpy, sklearn, fasttext, torch. The classifier v0 is pure-stdlib NB *by necessity*, not choice. FastText/char-CNN training (C2) and ONNX conversion (C4) must run on the Mac. No fix possible in this env — it's a constraint.

---

## KNOWN-3 — `textDidChange` delta tracking is naive

`AuraKeyboardController.textDidChange` appends only the *last* character of `documentContextBeforeInput`. Correct behavior: track last-seen buffer length and append only the genuine delta. Part of Phase-1 ticket K2. Low impact on correctness (sampling is on a 3s timer), but it wastes the ring buffer's capacity.

---

## KNOWN-4 — Bias audit is a harness, not a verdict

`classifier/src/bias_audit.py` stratifies by the `dialect` field, but every example is currently tagged `dialect=mixed`. A real subgroup audit (the C3 ship-blocker) requires per-example labels (SAE / AAVE / etc.) before the disparity gate means anything. Part of C1 (dataset assembly).
