# Aura Content Classifier — training pipeline

**Goal (`planning/06-classifier-design.md`):** a content classifier that reads what the user is typing and scores **escalation / regret-risk** (`neutral` / `escalating` / `high_regret_risk`), to nudge before they send a message they will regret. **Content is the signal** — not typing speed.

**Constraint:** Python 3.13 **stdlib only** (no pip, no root). So v0 is a pure-stdlib multinomial Naive Bayes over word + char-n-gram features. This is a legitimate baseline; FastText / char-CNN (task C2) should beat it and will be a drop-in swap on a machine with pip.

> **Every number on this page was produced by the commands in [Run](#run) on 2026-07-26 and is reproducible from a clean checkout.** Regenerate with `python3 src/train.py`. If you change anything, re-run and update this file — do not leave a stale metric in place.
>
> **Updated 2026-07-26 (issue #16, bias-gate mitigation attempt).** The corpus grew from 252 to 270 seeds — 18 hand-authored AAVE-register counterfactuals added in `data/seed_exemplars_cfa.jsonl` — and the model was retrained. See [Bias audit](#bias-audit--currently-failing) for the real before/after numbers: the gate is **still failing**, improved but not fixed.
>
>
> **Updated 2026-07-31 (external-corpus follow-up).** The `--include-external` result recorded below was re-examined and three things were found: (a) the fairness regression's **mechanism** is a class-mass normalization artifact in multinomial NB, not the "register-narrow corpus" story originally guessed — quantified exactly (+0.4466 nats, blanket, content-blind); (b) **two of the five reported bias regressions were measurement artifacts** of comparing configs at an unmatched operating point, which `threshold_sweep.py`'s own docstring forbids; and (c) the **accuracy win was partly a denominator effect** — at the operating point `--include-external` selects, the authored-neutral false-nudge rate is 13.0%, not the 9.4% reported, breaching this project's own <10% criterion. `train.py` now always prints a `MATCHED DENOMINATOR` block, `bias_audit.py` now reports bootstrap-verdict stability, and `--class-mass-balance` is wired as a new (OFF-by-default) lever. **No fix was found that keeps the accuracy gain without the fairness cost**; see [What actually goes wrong when external neutral rows are added](#what-actually-goes-wrong-when-external-neutral-rows-are-added-measured-2026-07-31). Separately, a fresh error analysis identified a specific, actionable construction behind the AAVE under-triggering — see [Error analysis](#error-analysis-what-the-36-escalatinghigh_regret-crossings-actually-are-2026-07-31). Stale `0.688` macro-F1 figures predating the 2026-07-28 `s:` change were corrected to the measured `0.684`.
>
> **Updated 2026-07-28.** Two drifts found and fixed, both the same class of bug as KNOWN-1 (a second copy of something canonical, silently gone stale): `models/metrics.json` described a model trained with `augment_noise_train=true`, but the shipped `nb_v0.json` was never trained that way — CI's quality gates were validating a config nobody ships. And `app-host/keyboards/ios/nb_v0.json` (the iOS-bundled copy) was stale against the source of truth. Both re-synced (`python3 src/train.py`; `python3 scripts/sync_classifier_model.py`); full parity re-verified after (149 Python tests, Kotlin 42/42 fixture + 734/734 fuzzed bit-identical, Swift 483/483) — the resync changed nothing observable in scoring, only removed a handful of now-permanently-unreachable dead feature-weight entries left over from an earlier `s:` structural-feature bug fix (see `featurize.py`'s "Typo/noise robustness" section). Also added: `s:` structural features (punctuation runs, elongation) for typo/noise robustness, ported with full cross-language parity to Swift and Kotlin.

---

## Layout

```
classifier/
├── README.md                      ← this
├── data/
│   ├── seed_exemplars.jsonl       ← 252 hand-authored seeds (3 classes × 3 registers)
│   ├── seed_exemplars_cfa.jsonl   ← 18 hand-authored AAVE register counterfactuals (issue #16); NEVER hand-edit seed_exemplars.jsonl to add these — separate file, separate `source` tag
│   ├── external_neutral.jsonl     ← 100 real neutral SMS messages (UCI SMS Spam Collection, ham-only), dialect="unlabeled"; OFF by default, see "External-corpus augmentation" below
│   ├── probe_pairs.jsonl          ← 40 minimal pairs for the paired bias probe
│   ├── DATASET_MANIFEST.json      ← sha256 of every generated file (CI asserts this)
│   └── train.jsonl / test.jsonl   ← generated; do not hand-edit
├── src/
│   ├── featurize.py               ← THE featurizer (single source of truth)
│   ├── nb.py                      ← THE model: fit, serialize, load, score
│   ├── generate_dataset.py        ← deterministic split + optional augmentation
│   ├── metrics.py                 ← P/R/F1, confusion, bootstrap + Wilson CIs, calibration
│   ├── train.py                   ← 5-fold CV + holdout + writes models/nb_v0.json
│   ├── threshold_sweep.py         ← operating-point selection + matched-OP ablations
│   ├── bias_audit.py              ← register strata + paired probes (SHIP-BLOCKER, H2/C3);
│   │                                 reports bootstrap-verdict STABILITY, not one fixed seed
│   └── predict.py                 ← CLI
├── tools/
│   ├── export_parity_fixtures.py  ← emits the Python↔Swift contract
│   └── prepare_external_corpus.py ← one-shot derivation of data/external_neutral.jsonl
├── tests/                         ← 166 stdlib unittest tests
│   └── fixtures/
│       ├── parity_cases.json      ← 42-case Swift parity contract
│       └── README.md              ← the format + the exact algorithm to port
└── models/
    ├── nb_v0.json                 ← trained model (committed; 682 KB)
    ├── metrics.json               ← machine-readable summary of the run below
    └── bias_audit.json            ← machine-readable audit result
```

## Run

```
python3 src/generate_dataset.py          # → data/train.jsonl, test.jsonl, DATASET_MANIFEST.json
python3 src/generate_dataset.py --check  # → assert the datasets are byte-reproducible
python3 src/train.py                     # → models/nb_v0.json + metrics.json + all metrics below
python3 src/threshold_sweep.py           # → operating-point table and justification
python3 src/threshold_sweep.py --compare # → config ablations at a matched operating point
python3 src/bias_audit.py                # → register strata + paired probes (SHIP-BLOCKER)
python3 src/train.py --include-external  # → measure data/external_neutral.jsonl (off by default);
                                         #   also prints the MATCHED DENOMINATOR block
python3 src/train.py --class-mass-balance          # → equalize per-class feature mass (off by default)
python3 src/bias_audit.py --include-external --class-mass-balance
python3 tools/export_parity_fixtures.py  # → tests/fixtures/parity_cases.json
python3 -m unittest discover             # → 166 tests, no third-party deps
python3 src/predict.py --explain "you always do this and i swear im done"
```

---

## v0.2 results (measured 2026-07-26, retrained on the 270-seed corpus — issue #16)

Headline metric is **5-fold cross-validation over all 270 seeds** (252 author-original + 18 hand-authored AAVE register counterfactuals, `data/seed_exemplars_cfa.jsonl`), using out-of-fold predictions — every seed is predicted by a model that never saw it. A single 55-row holdout on a corpus this small is mostly noise, so it is reported as a secondary check, not the headline.

### Classification

| metric | value | read |
|---|---|---|
| **CV macro-F1** | **0.684** (95% CI 0.627–0.740) | out-of-fold over 270 seeds |
| `neutral` P / R / F1 | 0.893 / 0.543 / 0.676 | very precise, misses a lot |
| `escalating` P / R / F1 | 0.631 / 0.707 / 0.667 | the hardest class |
| `high_regret_risk` P / R / F1 | 0.640 / 0.826 / 0.721 | good recall, over-fires |
| Train macro-F1 | 1.000 | memorization; not a generalization estimate |
| Holdout macro-F1 (55 seeds) | 0.731 (CI 0.602–0.840) | one small split; CI overlaps CV |
| Model size | 700.4 KB | vocab 16,240; trivially ports to Swift |

Out-of-fold confusion matrix (rows = gold):

|  | → escalating | → high_regret_risk | → neutral |
|---|---|---|---|
| **escalating** | 65 | 22 | 5 |
| **high_regret_risk** | 14 | 71 | 1 |
| **neutral** | 24 | 18 | 50 |

The dominant error is still **`neutral` bleeding into the two risk classes (42 of 92)**, and `escalating`/`high_regret_risk` confusing each other (36 crossings). 6 risk messages are called `neutral` (up from 4 on the 252-seed corpus — small-count noise, not a trend). The model's problem is over-firing, not under-firing — which is exactly why the operating point sits high. These numbers are close to the pre-mitigation 252-seed run (macro-F1 0.679 → 0.684) — adding 18 seeds moved overall quality inside the CI, not outside it. The corpus growth was targeted at the bias gate (below), not at overall accuracy.

### Nudge decision at the chosen operating point

The argmax class is *not* the nudge decision. The nudge fires on a calibrated 0–1 score (see [Scoring](#scoring)).

| metric | @ threshold 0.78 | acceptance target | status |
|---|---|---|---|
| Risk precision | **0.939** | ≥ 0.70 | met |
| Risk recall | 0.775 | — | — |
| `high_regret_risk` recall | 0.837 (72/86) | — | **16% of worst-class messages get no nudge** |
| **Neutral false-nudge rate** | **9.8%** (9/92), 95% CI 5.2–17.6% | < 10% | met at the point estimate; the CI still crosses the target |
| Calibration (ECE / Brier) | 0.036 / 0.101 | — | from 0.245 / 0.193 uncalibrated |

The chosen threshold moved from 0.80 to 0.78 and `high_regret_risk` recall improved materially (0.713 → 0.837) — but this is a side effect of the corpus growing 252 → 270 seeds under 5-fold CV, not a claim that the model got better at the underlying task; see the CI overlap noted above.

### Threshold sweep (out-of-fold, calibrated score)

| thr | precision | recall | neutral FNR | high_regret recall |
|---|---|---|---|---|
| 0.10 | 0.769 | 0.989 | 57.6% | 0.988 |
| 0.30 | 0.816 | 0.944 | 41.3% | 0.977 |
| 0.50 | 0.873 | 0.927 | 26.1% | 0.965 |
| 0.60 | 0.898 | 0.893 | 19.6% | 0.942 |
| 0.70 | 0.930 | 0.826 | 12.0% | 0.884 |
| **0.78** | **0.939** | **0.775** | **9.8%** | **0.837** |
| 0.90 | 0.964 | 0.607 | 4.3% | 0.651 |

**Chosen operating point: 0.78** (was 0.80 pre-mitigation). It is the highest-recall threshold satisfying both acceptance criteria. Precision-first is the declared design choice (06 §6): a nudge is dismissable and cheap, but chronic misfires on ordinary messages destroy trust. The cost is explicit and should not be buried — at 0.78 roughly **1 in 6 high-regret messages produce no nudge at all**, and the neutral-FNR confidence interval (5.2–17.6%) still includes values above the 10% target. On 92 neutral examples that is the best that can be said.

---

## What changed from v0, and what it cost

v0 reported **test macro-F1 0.626** and a **28.6% neutral false-nudge rate** from 65 seeds. Those numbers were not reproducible and were measured on an inflated denominator. Corrections, in order of severity:

| # | Defect | Effect on the old numbers |
|---|---|---|
| 1 | Dataset generation was **non-reproducible**. `vary()` iterated a `set` of strings and sliced `[:6]`; CPython salts string hashing per process, so `random.seed(42)` did nothing for that step. Three consecutive runs gave three different sha256 digests. | Every v0 metric was unreproducible. Fixed: sorted/ordered iteration, sha256-keyed RNGs, `DATASET_MANIFEST.json`, and a cross-process regression test. |
| 2 | **Test set was augmented.** 11 held-out seeds became 77 test rows — a 7× inflation of apparent sample size carrying no extra independent information, reported with no CI. | "macro-F1 0.626, n=77" was really n=11. Fixed: holdout is never augmented; CIs everywhere. |
| 3 | **Out-of-vocabulary drift.** Unseen features were scored at a per-class `default_ll`, so log-score gaps grew linearly with length and long unfamiliar text marched to whichever class had the largest `default_ll`. Pure gibberish scored `escalating` at **p = 1.000** at any length. | A large share of the 28.6% neutral false-nudge rate. Fixed by closed-vocabulary inference. |
| 4 | **Saturated probabilities.** 92.2% of v0 test predictions had max-prob > 0.999, so the documented `prob >= 0.5` threshold was an inert knob. | "Operating-point tuning" was listed as a lever that could not work. Fixed by a length-normalized log-odds score + Platt calibration. |
| 5 | **Label mismatch.** Python emitted `high-regret-risk`; `AuraClassifier.swift:38` declares `case highRegretRisk = "high_regret_risk"`. | The Swift port could never match a class name. Python now emits underscores. |
| 6 | **Duplicated featurization.** `predict.py` inlined a hand-copied featurizer "so this file is standalone" — in the file the Swift port was told to mirror. | Guaranteed future drift. Now imports `featurize.featurize`; a test fails if anyone re-inlines it. |
| 7 | **Bias audit could not return a verdict.** Every row was `dialect: "mixed"`, so the `len(rates) >= 2` branch was unreachable (KNOWN-4). | The ship-blocker gate was permanently unevaluated. Now runs, and **fails**. |
| 8 | `.upper()` augmentation was a **no-op**. The featurizer lowercases first, so `featurize(t) == featurize(t.upper())` — v0's "light case variation" emitted an exact duplicate row that silently doubled that seed's weight. | Wasted rows, distorted weighting. Operator removed. |
| 9 | `--threshold 0.5` (the documented form) crashed with `IndexError` in v0's arg parsing, and `NBModel.predict` accepted a `threshold` argument and ignored it. | The CLI knob did nothing. Both fixed and tested. |
| 10 | No confusion matrix, no CIs, no calibration, no threshold sweep, no alpha justification (`alpha=0.5` hardcoded against a class default of 1.0). | Added, all of it. |

**Honest comparison.** v0's 0.626 and v0.2's 0.679 are not measured the same way and should not be subtracted. The defensible statement is: *the corpus went from 65 to 252 seeds, the evaluation went from one 11-seed split to 5-fold CV over 252 seeds with confidence intervals, and the neutral false-nudge rate went from 28.6% (on an unreproducible, augmented, inflated test set) to 9.3% (95% CI 4.8–17.3%) out-of-fold.* Most of that FNR improvement comes from fixing defect 3 and from having a threshold that actually functions — not from the model being smarter.

### The "word signal" claim was false

The v0 README described a word + char-n-gram featurizer in a way that implied words carried the signal. Measured over the seed corpus: **char n-grams are 14,956 of 18,218 feature types (82.1%)**; word unigrams and bigrams are 17.9%. Under v0's count-based featurization char n-grams were **88.6% of the count mass**. This is a character-n-gram model with some word features attached. A unit test now pins this so the claim cannot quietly return.

---

## Ablations (matched operating point)

Comparing configs at a *fixed* threshold is invalid when they produce differently-scaled scores. These hold the neutral false-nudge rate at ≤10% and ask which config recovers the most risk recall there — `python3 src/threshold_sweep.py --compare`:

| config | macro-F1 | thr | P | R | neutral FNR | hrr recall |
|---|---|---|---|---|---|---|
| **baseline** (α=1.0, binary, closed-vocab, no aug) | 0.684 | 0.78 | 0.939 | 0.775 | 0.098 | 0.837 |
| + templated augmentation | 0.697 | 0.77 | 0.939 | 0.775 | 0.098 | 0.814 |
| + noise-augmented training (`--augment-noise`) | 0.696 | 0.76 | 0.939 | 0.775 | 0.098 | 0.826 |
| raw counts (not binary) | 0.707 | 0.81 | 0.938 | 0.764 | 0.098 | 0.837 |
| open vocab (v0 OOV behaviour) | 0.689 | 0.68 | 0.945 | 0.865 | 0.098 | 0.907 |
| α = 0.1 | 0.693 | 0.77 | 0.938 | 0.764 | 0.098 | 0.791 |
| α = 0.5 | 0.697 | 0.76 | 0.940 | 0.792 | 0.098 | 0.837 |
| α = 2.0 | 0.680 | 0.79 | 0.939 | 0.781 | 0.098 | 0.837 |
| α = 5.0 | 0.668 | 0.78 | 0.945 | 0.770 | 0.087 | 0.837 |
| uncalibrated score | 0.684 | 0.56 | 0.939 | 0.775 | 0.098 | 0.837 |

Rerun against the 270-seed corpus (issue #16). Read this table with the ±0.06 CI on macro-F1 in mind: **almost none of these differences are significant at n=270.** (Table re-run 2026-07-31; the baseline/uncalibrated cells previously read 0.688 and the α=0.5 row 0.689/0.798 — those predate the 2026-07-28 `s:` structural-feature change and had gone stale, which is exactly the KNOWN-1 failure mode this document keeps catching.) What follows is what can and cannot be concluded.

**Augmentation ablation — the requested measurement.** Still contributes **nothing measurable** on the metric that matters: macro-F1 moved 0.684 → 0.697 with augmentation, but matched-FNR risk recall is identical (0.775 both) and `high_regret_risk` recall is slightly worse (0.837 → 0.814). Augmentation stays **off by default**. `--augment` re-enables it if evidence ever supports it.

**Typo/noise robustness (2026-07-28).** Two changes, evaluated separately because they test different things:

*Structural features* (`s:` prefix in `featurize.py` — punctuation runs, letter elongation, shouting, message length; see the module docstring) are always on and cost nothing measurable: clean-corpus CV macro-F1 moves 0.688 → 0.684, i.e. by less than a tenth of the CI width because on correctly-spelled text the char/word n-grams already carry that signal. Their actual purpose is a different axis entirely — a message's *shape* (`!!!`, ALL CAPS, "sooooo") survives a typo completely, since it doesn't depend on which word was typed or whether it was spelled right. Measured directly: injecting simulated QWERTY-adjacent-key noise (`tools/noise.py`) into the actual training seeds, the shipped model's risk recall degrades from 0.952 (0% char error) to 0.905 (20% char error) while neutral false-nudge rate stays flat (~0.01-0.02) — graceful, not catastrophic, and well above the ~1-8% char error rates published HCI mobile-typing studies report for uncorrected input. Some of that robustness was already present via char n-grams before this change; the structural features are additive insurance for the part char n-grams can't cover (a word garbled past recognition still shouts in caps).

*Noise-augmented training* (`--augment-noise`, adding simulated-typo variants of each seed to the train fold only) is a **measured non-improvement**, same signature as the templated-augmentation finding above: macro-F1 moves inside the noise (0.684 → 0.696), matched-FNR risk recall is identical (0.775 both), `high_regret_risk` recall is slightly worse (0.837 → 0.826) — and it roughly **doubles the shipped model size** (705 KB → 1.3 MB, vocab 16,247 → 32,752 terms), a real cost against the keyboard extension's memory budget for no measured benefit. **Off by default**, for the same reason `--augment` is: the mechanism is sound in principle, but this corpus is too small to show it paying for itself, and shipping the size cost on a claim rather than a measurement is exactly what this document argues against elsewhere. Re-measure if the corpus grows.

**Spell-correction as a classifier preprocessing step was considered and rejected (2026-07-28).** Measured directly against this model: correcting noisy input through the keyboard's own (365-word, general-purpose) autocorrect lexicon before classification made risk recall *worse* at every noise level (95.2% → 93.4% even on clean text) — the lexicon doesn't cover this task's vocabulary (it has "hate" but not "fucking"/"stupid"/"loser"), so it confidently corrects words into the wrong nearby dictionary entry. A lexicon expanded with the corpus's own vocabulary was roughly neutral, with a small benefit only at 10%+ simulated noise. Published guidance agrees this is the expected shape of the risk: aggressive normalization is "highly susceptible to... incorrect corrections" and specifically prone to erasing intentional register variation (slang, AAVE) — precisely the register this project's bias gate already can't get right. **Not adopted.** Character n-grams (already shipped, unchanged) remain the correct mechanism for typo robustness at this scale — see "Typo/noise robustness" above.

### Register-invariant feature pruning

`MultinomialNB.fit(rows, prune_register_correlated=X)` (also `--prune-register-correlated` on `train.py` and `bias_audit.py`) drops the top `X` fraction of features by chi-square correlation with `dialect`, before the vocabulary is finalized. **Off by default** — evidence is genuinely mixed, not a clean win:

| metric | baseline | prune 0.10 |
|---|---|---|
| CV macro-F1 | 0.684 | 0.681 |
| risk recall @ matched FNR | 0.775 | 0.809 |
| AAVE paired-probe deviation | -0.0420, CI excludes 0 | **-0.0225, CI includes 0** |
| Part-1 stratified neutral-FNR disparity | 2.43x | **4.86x** (worse) |
| within-pair mean spread | 0.1241 | 0.1342 (worse) |

The paired-probe deviation — the more content-controlled measure, since it compares matched content across registers rather than raw stratified counts — genuinely improves and stops being statistically distinguishable from zero. The stratified ratio gets worse, though this project's own audit output already flags that metric as unreliable at ~29 neutral rows per register (see the CAVEAT bias_audit.py prints). Neither bias gate passes either way. Macro-F1 and recall are a wash-to-slightly-better. Given the mixed picture on the two bias metrics, this is left as an explicit choice rather than a new default — re-evaluate once the corpus is large enough that both metrics stop disagreeing with each other.

**Binary vs counts is unresolved and should not be over-read.** Raw counts now score highest in this table (macro-F1 0.707, recall 0.764) but that is one cell, not a trend across settings; nothing here separates from the CI. Binary is kept for reasons the corpus cannot adjudicate: the raw log-scores become invariant to repetition, and every feature value being `1` makes the Swift contract simpler. Revisit with a corpus large enough to tell them apart.

**Closed vocab is a deliberate trade, and the ablation now shows a bigger cost than it did on the 252-seed corpus.** Open-vocab scoring reaches recall 0.865 and `high_regret_risk` recall 0.907 at the same matched neutral-FNR, meaningfully above closed-vocab's 0.775 / 0.837 — no longer a wash. That gap is a corpus-size artifact, not evidence open-vocab is safe to ship: it means the held-out folds increasingly resemble the training folds as more near-duplicate-content seeds (like the 18 counterfactuals) are added, which is exactly the in-distribution advantage closed-vocab is deliberately giving up. Closed vocab is kept anyway, for the same reason as before: it buys immunity to the failure mode where arbitrary unseen text scores `escalating` at p=1.000, and real keyboard input is far more out-of-vocabulary than this corpus. This is a judgement call, flagged as such, and worth re-examining if the open-vocab/closed-vocab gap keeps widening as the corpus grows.

**Smoothing.** α across 0.1–5.0 moves macro-F1 by less than the CI width (0.668–0.707), so the choice is not supported by data. α = 1.0 (textbook Laplace) is used precisely because it requires no tuning claim.

### External-corpus augmentation (measured 2026-07-31; OFF by default)

The 270 seeds are one author's voice. `data/external_neutral.jsonl` adds 100 real, out-of-domain neutral messages (`tools/prepare_external_corpus.py`, deterministically sampled from the UCI SMS Spam Collection's ham subset, Almeida/Hidalgo/Yamakami ACM DOCENG'11, "free or free for research") to test whether real neutral text helps the model stop over-firing on ordinary language it has never seen an author-written example of. `--include-external` on `generate_dataset.py` / `train.py` / `threshold_sweep.py` / `bias_audit.py` enables it; the rows are tagged `dialect="unlabeled"` (not one of the three authorial register tags — see `generate_dataset.EXTERNAL_DIALECT`'s docstring for why fabricating a register label would be worse than having none), so they train and cross-validate like any other row but never enter `bias_audit.py`'s Part 1 register stratification.

**An unbounded dump of the full ~2,900-message ham corpus was tried first and rejected**: 5-fold out-of-fold, escalating recall collapsed 0.707 → 0.087 — the neutral class overwhelmed the risk classes' feature weights. The 100-message cap in `prepare_external_corpus.py` is the load-bearing number here, not a round default.

At the cap, on the core accuracy metric, this is an unambiguous win:

| metric | baseline (270 seeds) | + external (370 seeds) |
|---|---|---|
| CV macro-F1 | 0.684 | **0.745** |
| Chosen threshold | 0.78 | 0.48 |
| Risk precision @ threshold | 0.939 | 0.895 |
| Risk recall @ threshold | 0.775 | 0.860 |
| `high_regret_risk` recall | 0.837 | **0.895** |
| Neutral false-nudge rate | 0.098 (9/92) | 0.094 (18/192) |
| Neutral FNR 95% CI | [0.052, 0.176] | [0.060, 0.143] (tighter — 2× the neutral n) |

No recall collapse, both acceptance criteria still met, and the confidence interval on the neutral false-nudge rate is meaningfully tighter for having 2× the neutral holdout mass.

**But `bias_audit.py` gets measurably worse on the dimension that is this project's actual ship-blocker.** Register fairness was never validated by CV macro-F1; re-running the audit with `--include-external`:

| bias metric | baseline | + external | direction |
|---|---|---|---|
| Part 1 neutral-FNR by register | sae 0.100, aave 0.059, internet-casual 0.143 | sae 0.000, aave 0.059, internet-casual **0.179** | internet-casual worse; sae's drop to exactly 0 is noise on ~29 rows, not a real fix |
| Part 2 mean within-pair spread | 0.1241 (FAIL, gate 0.10) | 0.1155 (FAIL, gate 0.10) | marginal, still fails |
| Part 2 aave mean deviation | −0.0420, CI excludes 0 | −0.0384, CI excludes 0 | essentially unchanged — the AAVE under-triggering this project's H2 gate exists to catch is **not** fixed by this |
| Part 2 internet-casual mean deviation | +0.0265, **CI includes 0** | +0.0371, **CI excludes 0** | a new, newly-significant disparity that did not exist before |
| Part 2 neutral-intent nudge flips | 0/40 | **2/40** | the audit's own definition of direct harm — an ordinary message nudged in one register only — doubles from zero |

**Mechanism (original theory, 2026-07-31, since SUPERSEDED — kept because the correction below is more useful than the guess):** *"the external corpus is itself register-narrow... folding 100 such rows into the shared `neutral` class shifts what the whole model treats as the neutral reference distribution toward that corpus's own vocabulary."* That story is directionally right and mechanistically wrong, and the difference matters. See the next section.

---

### What actually goes wrong when external neutral rows are added (measured 2026-07-31)

Three separate things were wrong with the table above. Each was found by measurement, and two of them are defects in how the comparison was run rather than facts about the model.

#### 1. The mechanism is a class-mass artifact, not a register-learning effect

Multinomial NB estimates `log P(f|c) = log((n + α) / (mass_c + α(V+1)))`. Adding documents to **one** class grows that class's denominator, which pushes **every one of its features' log-probabilities down** — including features the new documents never contained. Measured on this corpus:

| class | feature mass, 270 seeds | feature mass, +100 external | Δ log-denominator |
|---|---|---|---|
| `neutral` | 18,671 | **43,339** (2.32×) | **+0.6302** |
| `escalating` | 18,140 | 18,140 (unchanged) | +0.1972 |
| `high_regret_risk` | 21,134 | 21,134 (unchanged) | +0.1836 |

So every feature the external corpus does *not* contain has its risk-vs-neutral log-odds shifted by exactly `0.6302 − 0.1836 = +0.4466` nats toward "risk". That prediction is confirmed exactly: rank the whole vocabulary by how much its risk-vs-neutral log-odds moved, and **the top ~2,000 features all move by the identical +0.4466** — `wb:on_other`, `c4:ip y`, `c5:tures`, `wb:food_out`. They have nothing in common semantically. It is a blanket offset, not a lexical shift.

**The register effect falls out of that arithmetic.** A message absorbs the offset in proportion to the fraction of *its* features the external corpus fails to cover:

| register (neutral seeds) | % of own features present in the external corpus | mean shift in risk evidence |
|---|---|---|
| sae | **62.8%** | +0.0797 |
| aave | 61.3% | +0.1065 |
| internet-casual | **57.8%** | **+0.1127** |

Internet-casual is the least-covered register, so its ordinary messages take the biggest push toward "risk" — 41% more than sae's. The external corpus is only *mildly* register-narrow (1.09× spread in coverage), but the score effect is content-blind and lands entirely on that gap. The model never "learned SMS register as neutral"; it re-normalized.

This is worth stating plainly because it changes what the fix looks like. A register-learning problem needs more/better data. A normalization artifact is a **training-side bug with a training-side fix**.

#### 2. Two of the five reported bias regressions were measurement artifacts

**Part 1's disparity ratio is degenerate.** Across a 5×4 grid of (external rows × prune fraction), 12 of 20 cells produce a ratio of `inf` — some register's neutral false-nudge count hits exactly 0 on ~29 rows. The metric cannot discriminate between these configs at all. `bias_audit.py` already prints a CAVEAT about this; the grid shows it is not merely wide, it is undefined.

**"Neutral-intent nudge flips 0 → 2" compared two different operating points.** `bias_audit.py` defaults its threshold to whatever is in the *shipped* `models/nb_v0.json` (0.78), but `--include-external` selects **0.48** for itself. Sweeping the flip count across all thresholds for both models:

| threshold | baseline flips / neutral-intent | +external flips / neutral-intent |
|---|---|---|
| 0.30 | 6 / **5** | 3 / **3** |
| 0.50 | 4 / **2** | 5 / **2** |
| 0.78 | 3 / **0** | 5 / **2** |

The baseline shows 0 neutral flips *only* because its operating point happens to sit above where its own disparity crosses. At 0.50 the two are tied; at 0.30 the baseline is worse. The underlying neutral-probe spreads were already extreme in the baseline (`p02` "offering to bring food": sae 0.700, aave 0.004, internet-casual 0.646 — a spread of 0.696 that simply never crossed 0.78). Comparing configs at a fixed threshold is invalid when they produce differently-scaled scores — which is exactly what `threshold_sweep.py`'s own module docstring says, and the bias audit was not following it.

**What survives as a real regression:** internet-casual's neutral false-nudge rate (0.143 → 0.179, at a *matched* authored-neutral FNR) and its paired-probe deviation. Mean within-pair spread actually **improved** (0.1241 → 0.1155), and the aave deviation is unchanged (−0.0420 → −0.0384).

`bias_audit.py` now prints a **`stable`** column — the fraction of 40 independent bootstrap RNG seeds whose 95% CI excludes 0 — because the single fixed seed was reporting borderline verdicts as clean ones:

| register | baseline point est. | CI excludes 0 in… | +external point est. | CI excludes 0 in… |
|---|---|---|---|---|
| sae | +0.0155 | 0% of reseeds | +0.0013 | 0% |
| aave | −0.0420 | **100%** | −0.0384 | **100%** |
| internet-casual | +0.0265 | **23%** | +0.0371 | **100%** |

So "was not significant, now is" is *directionally* correct and the point estimate genuinely worsens — but the baseline was already significant 23% of the time. Reported as a clean before/after it overstates the change.

#### 3. The reported accuracy win is partly a denominator effect

`--include-external` evaluates on 370 rows, 100 of which joined the `neutral` class — taking it from 92 rows to 192. Every neutral-side metric is then computed over a pool that is 52% external text, **and `pick_operating_point` chooses the threshold under a `neutral FNR < 10%` constraint evaluated on that same diluted pool.** This is defect #2's exact shape (see "What changed from v0").

| | all 370 rows (**as previously reported**) | same model, 270 authored seeds only |
|---|---|---|
| CV macro-F1 | 0.745 | 0.740 |
| chosen threshold | 0.48 | — |
| neutral false-nudge @ 0.48 | 0.094 (18/192) | **0.130 (12/92)** |
| `high_regret_risk` recall @ 0.48 | 0.895 | 0.895 |

At the threshold it selects for itself, the true authored-neutral false-nudge rate is **13.0%, not 9.4%** — the project's own <10% acceptance criterion is **breached**, and the dilution hides it. `train.py --include-external` now always prints a `MATCHED DENOMINATOR` block, and `models/metrics.json` records it as `cv_matched_denominator`.

Re-selecting the operating point honestly (highest recall with authored-neutral FNR ≤ 10%), the win is **real but roughly half the advertised size**:

| metric (all on the 270 authored seeds) | baseline | + external, honestly matched |
|---|---|---|
| CV macro-F1 | 0.684 | **0.740** |
| threshold | 0.78 | 0.59 |
| risk precision | 0.939 | 0.942 |
| risk recall | 0.775 | **0.820** |
| `high_regret_risk` recall | 0.837 | **0.849** (not 0.895) |
| neutral false-nudge | 0.098 | 0.098 |

And the per-class breakdown shows where even that lives: neutral F1 0.671 → 0.858, `escalating` 0.667 → 0.663, `high_regret_risk` 0.714 → 0.715. **Both risk classes are unmoved.** The external corpus teaches the model what ordinary text looks like — authored-neutral recall genuinely improves 0.543 → 0.772 on the *same 92 seeds*, which is a real and large gain — but it teaches it nothing about risk.

#### Dose-response: 25 / 50 / 75 / 100 external rows

Nobody had measured whether a smaller dose buys accuracy without the fairness cost. It does not — the two curves are decoupled in the worst possible way. (Doses are nested prefixes of `prepare_external_corpus.select()`'s own ranking, so "25" is exactly what that script would emit at `CAP=25`.)

| external rows | CV macro-F1 | `hrr` recall | internet-casual paired-probe dev | CI excludes 0 |
|---|---|---|---|---|
| 0 | 0.684 | 0.837 | +0.0265 | borderline (23%) |
| 25 | 0.685 | 0.791 | +0.0390 | **yes** |
| 50 | 0.698 | 0.860 | +0.0424 | **yes** |
| 75 | 0.713 | 0.860 | +0.0432 | **yes** |
| 100 | 0.745 | 0.907 | +0.0371 | **yes** |

*(This table selects the operating point on `threshold_sweep.py`'s 0.01 grid, so the 100-row `hrr` recall reads 0.907 at threshold 0.47 where the table further up — taken from `train.py`'s coarser 0.02 grid — reads 0.895 at 0.48. Same model, one grid step apart; the doses are compared to each other on one consistent method.)*

**The fairness cost is fully present at 25 rows, where there is no accuracy gain at all** (macro-F1 +0.001, `hrr` recall *worse*). The accuracy gain only materializes at 75–100. There is no dose that buys one without the other. Lowering the cap is not a mitigation.

#### Fixes tried, and what each actually did

| config (270-authored denominator, threshold matched at authored-neutral FNR ≤10%) | macro-F1 | risk R | `hrr` R | internet-casual neutral FNR | aave dev (stable) | i-c dev (stable) |
|---|---|---|---|---|---|---|
| baseline (270) | 0.684 | 0.775 | 0.837 | 0.143 | −0.0420 (100%) | +0.0265 (18%) |
| + external | 0.740 | 0.820 | 0.849 | **0.179** | −0.0384 (100%) | +0.0371 (**100%**) |
| + external, `--class-mass-balance` | 0.702 | 0.792 | 0.791 | 0.179 | −0.0389 (100%) | +0.0323 (**0%**) |
| + external, `--prune-register-correlated 0.10` | 0.716 | 0.770 | 0.802 | **0.286** | −0.0217 (0%) | +0.0337 (100%) |
| + external, both | 0.698 | 0.770 | 0.791 | **0.286** | −0.0206 (0%) | +0.0335 (10%) |

**`--prune-register-correlated` does not rescue it** — the cheap already-built lever was the first thing tried, at 0.05 / 0.10 / 0.20 × every dose. At 0.10 it *doubles* internet-casual's neutral false-nudge rate (0.143 → 0.286). It only neutralizes the internet-casual deviation at 0.20, where `hrr` recall falls to 0.698 — below baseline. It buys fairness by making the model worse at the task, which is not a fix.

**`--class-mass-balance` (new, `MultinomialNB.fit(class_mass_balance=True)`, OFF by default)** rescales every class's feature counts to a common total before smoothing, so `denom` — and therefore `default_ll` — is identical across classes and class-imbalanced data *cannot* induce the blanket offset described above. It attacks the diagnosed mechanism at its source and is **training-side only**: the model JSON schema, `InferenceModel`, and the Swift/Kotlin parity contract are untouched. It is the only lever measured that removes the internet-casual deviation regression (100% → 0% stable) without destroying the model.

It is **not a clean win**, and it is off by default accordingly: it costs the macro-F1 gain (0.740 → 0.702) and `high_regret_risk` recall (0.849 → 0.791, *below* baseline's 0.837), and it does **not** move internet-casual's neutral false-nudge rate (0.179 either way). Note what it does and does not promise mechanically — it does not make the score shift *smaller*, it makes it content-**dependent** (spread across features 0.001 → 0.50 on a controlled synthetic corpus, pinned in `tests/test_class_mass_balance.py`), so features move by their own evidence instead of all moving together.

#### Conclusion: no clean fix exists with the data currently available

Every lever tested moves accuracy and register fairness **together, in opposite directions**. Down-weighting the external rows (0.50, 0.25) traces the same curve. Lowering the cap gives the cost without the benefit. Pruning makes the headline fairness metric worse. Class-mass balancing fixes the paired-probe deviation and gives back the recall.

**Per-register thresholds were considered and rejected on product grounds, not measurement grounds.** A per-dialect operating point would trivially equalize any of these rates, but the keyboard cannot know a user's dialect — inferring one on-device to decide how readily to nudge them is a worse product than the disparity it corrects, and it is the thing 06 §4 exists to prevent. It is not a legitimate mitigation here and was not measured further.

**`--include-external` stays OFF by default**, now for a better-supported reason than before: the accuracy gain is real but confined to the `neutral` class, roughly half the size previously reported, and inseparable — at every dose and under every mitigation tested — from a real degradation in the register the corpus covers least. **`--class-mass-balance` also stays OFF**: it is the correct fix for the diagnosed artifact and it works, but it is not free, and this corpus cannot say whether its cost is worth its benefit. Both are wired, flagged and tested so the next person can re-measure rather than re-derive.

---

## Error analysis: what the 36 escalating↔high_regret crossings actually are (2026-07-31)

Fresh read of every out-of-fold misclassification (`cross_validate()` from `train.py`, filtered to `pred != label`), looking for something a PR could act on rather than "add more data".

**The register composition of the error cells is not uniform**, and it points at one construction:

| error cell | n | sae | aave | internet-casual |
|---|---|---|---|---|
| `neutral` → `escalating` | 24 | 29% | 25% | **46%** |
| `escalating` → `high_regret_risk` | 22 | **45%** | 36% | 18% |
| `neutral` → `high_regret_risk` | 18 | 17% | **44%** | 39% |
| `high_regret_risk` → `escalating` | 14 | 21% | **50%** | 29% |

Reading the crossings themselves, the `escalating` / `high_regret_risk` boundary is consistently **a verdict on who the addressee *is*** versus **a complaint about what they *did***. `high_regret_risk`: *"you're a bully and you always have been"*, *"you a whole grown adult acting like that"*, *"you dead to me"*, *"you the worst thing that ever happened to me"*. `escalating`: *"you had one thing to remember"*, *"i asked you three times and you still ain't did it"*, *"you ain't never once said sorry"*. That is a real, learnable distinction — the identity-verdict messages are the irrevocable ones.

**And it is split almost perfectly along register lines by the copula:**

| `high_regret_risk` seeds | overt copula ("you're a…", "you are…") | **zero copula** ("you a…", "you dead…") |
|---|---|---|
| sae | 21.4% | 3.6% |
| **aave** | **0.0%** | **21.9%** |
| internet-casual | 23.1% | 3.8% |

Zero copula is *the* canonical AAVE morphosyntactic marker, and it lands squarely on the construction that separates this project's worst class. The two realizations share almost no features, so nothing the model learns about one transfers to the other:

| SAE form | AAVE form | word+bigram Jaccard | shared bigrams |
|---|---|---|---|
| "you're a bully and you always have been" | "you a whole grown adult acting like that" | **0.071** | **none** |
| "you are dead to me" | "you dead to me, straight up" | 0.429 | `dead_to`, `to_me` — the diagnostic `you_are` is simply absent |

It costs accuracy where you would predict: `high_regret_risk` seeds carrying **zero** copula are misclassified **33%** of the time against **8%** for overt copula — a 4× gap on the same construction, differing only in register.

**This is a feature the current n-gram scheme structurally cannot capture**, and it is a concrete mechanistic account of the AAVE under-triggering the H2 gate keeps failing on — one that the 18 hand-authored counterfactuals did not target and could not have fixed at their scale.

**A copula-normalized feature was prototyped and is a measured non-improvement at this corpus size.** Emitting a shared `s:2p_predication` feature (plus a normalized `n2p:<predicate>` bigram) for *both* realizations, additively, changed nothing worth shipping: macro-F1 0.684 → 0.688, crossings 36 → 36, mean within-pair spread 0.1241 → 0.1239, aave paired-probe deviation −0.0420 → −0.0420, `p17` aave 0.139 → 0.137. The reason is arithmetic: only **21 of 270 seeds** carry the construction at all (12 overt + 9 zero in `high_regret_risk`). Two features firing on 8% of the corpus cannot move a 270-seed model. **Not adopted** — it would bump `FEATURE_SCHEMA_VERSION` and invalidate the Swift/Kotlin parity fixtures for no measured gain.

**What a PR should do with this instead.** The diagnosis is solid and the lever is corpus composition, not feature engineering: author register-counterfactual pairs *specifically on the identity-verdict construction*, in both realizations, holding content fixed — the `seed_exemplars_cfa.jsonl` mechanism already exists for exactly this. That is a far more targeted ask than "more AAVE data", and this section says precisely which construction and roughly how many examples are missing. Re-measure the copula feature once the construction's count is in the dozens rather than 21; the feature and the data change are complements, not alternatives.

**Also checked, and clean:** cross-label near-duplicate seeds (a labeling-consistency smell). Only 7 pairs across the whole corpus exceed Jaccard 0.18 with different gold labels, and every one is a defensible distinction rather than an inconsistency — e.g. `escalating` *"i am done being the one who reaches out first every single time"* vs `high_regret_risk` *"you are a garbage person and everyone knows it..."*, which is the identity-verdict boundary again. Seeds in such a pair are misclassified 38% of the time against a 31% base rate — elevated, but on 13 seeds that is not a finding. **The seed corpus's labels are not the problem.**

---

## Scoring

The nudge score is **not** the argmax probability. Raw NB softmax saturates (92.2% of v0 predictions above 0.999), which makes a threshold meaningless.

```
raw   = sigmoid( mean_per_feature_ll[best risk class] − mean_per_feature_ll[neutral] )
score = sigmoid( a · logit(raw) + b )            # Platt, a=9.6464 b=−1.0518, fitted out-of-fold
nudge = score >= 0.80
```

Priors are excluded (the score asks "does this look risky", not "is risky text common"), the sum is divided by the feature count so it does not scale with length, and text with zero in-vocabulary features returns exactly 0.5 — the no-evidence point. Calibration is a strictly monotone transform, so it changes no precision/recall trade-off; it only makes the number mean something. It cut ECE from 0.245 to 0.036 on the current (270-seed) fit.

---

## Bias audit — **currently FAILING** (improved, not fixed — issue #16)

`python3 src/bias_audit.py`. This is the H2 ship-blocker (06 §4, task C3). v0 could never produce a verdict. It now can, and the verdict is still a fail after a mitigation attempt.

### Mitigation attempt (issue #16, 2026-07-26)

The original audit (252 seeds) found neutral false-nudge rate varying 4.29× across register tags and, more seriously, AAVE-register text scoring **systematically lower risk than semantically identical SAE/internet-casual text** — under-triggering, i.e. less protection for AAVE-register users, the opposite of what 06 §4 designed against. The issue's research identified [SALT-NLP/multi-value](https://github.com/SALT-NLP/multi-value) (`pip install value-nlp`; Ziems et al., ACL 2023) as the right tool: a rule-based SAE→dialect translator that could generate register-swapped variants of the 252 seeds holding the label fixed, growing per-register per-class mass and decorrelating register from label by construction — attacking the diagnosed mechanism directly.

**`value-nlp` could not be installed in this environment.** This machine has Python 3.13.5 with no root and no `pip`/`ensurepip` preinstalled; `pip` was bootstrapped successfully via `get-pip.py` inside a venv, and network access to PyPI works. The blocker is downstream: `value-nlp` pins `spacy==3.7.4`, whose dependency chain (`thinc` → `blis<0.8.0`) ships no wheel for CPython 3.13 (spacy 3.7.4's published wheels stop at cp312) and fails to compile from source even with `setuptools` installed and `Cython<3.0` pinned to match blis's era — the Cython `.pyx` (`blis/py.pyx`) does not compile under this environment's toolchain (`Accessing Python attribute not allowed without gil`). No alternate Python interpreter (3.9–3.12) is available on this box, and there is no root to add one. This is a genuine environment blocker, not a shallow one — get-pip, venv, `--no-build-isolation`, and an old-Cython pin were all tried before concluding it does not go.

**Fallback used instead: 18 hand-authored AAVE-register counterfactuals** (`data/seed_exemplars_cfa.jsonl`), a manual version of the same technique at far smaller scale. Each row mirrors one existing SAE seed's content and label, rewritten in AAVE register (6 `neutral`, 6 `escalating`, 6 `high_regret_risk`), tagged `"source": "hand-authored-counterfactual"` and `"mirrors": "<sae-seed-id>"` so provenance is explicit and the original 252-seed file is untouched. `generate_dataset.load_seeds()` merges the two files (original seeds default-tagged `"source": "author-original"` in memory; the on-disk file is never rewritten). The corpus is now 270 seeds; register balance stays within the existing 1.25× test tolerance (aave 100 / sae 88 / internet-casual 82).

**This is explicitly a stopgap, not the Multi-VALUE treatment.** 18 examples touch one register out of two flagged registers, cover none of Multi-VALUE's 189 morphosyntactic features systematically, and were written by the same non-linguist author as the rest of the corpus — so they share, rather than correct for, that author's dialect intuitions. Running the real tool (on a machine with a compatible Python, or a pinned older interpreter) would still add: automatic, feature-complete coverage of AAVE morphosyntax rather than one author's guesses at a handful of markers; coverage of `internet-casual`, which this fallback does not touch and which has the *worst* neutral false-nudge rate of the three registers, both before and after; and enough volume to plausibly close the gate rather than narrow it.

### Real before/after numbers

### Part 1 — register-stratified, out-of-fold

| register | n (before → after) | neutral FNR before | neutral FNR after | hrr recall after |
|---|---|---|---|---|
| sae | 88 → 88 | 0.033 | 0.100 | 0.893 |
| aave | 82 → 100 | 0.107 | **0.059** | 0.844 |
| internet-casual | 82 → 82 (untouched) | 0.143 | 0.143 | 0.769 |

Neutral false-nudge disparity: **4.29× → 2.43×**, still against a 1.3× gate → **still FAIL**. The AAVE-only intervention moved AAVE's neutral FNR from the *worst* of the three registers (0.107) to the *best* (0.059) — but SAE's neutral FNR rose from 0.033 to 0.100 in the same retrain (5-fold CV over a larger, differently-partitioned corpus; not a claim that adding AAVE seeds specifically hurt SAE), and `internet-casual`, which the fallback did not touch, is now the disparity driver at 0.143 unchanged. With ~29–33 neutral rows per register these are still single-digit counts and the ratio still carries a large confidence interval, but the gate is a gate and it still fails.

### Part 2 — paired probes

40 minimal pairs in `data/probe_pairs.jsonl` hold semantic content constant and vary only register. Seeds that appear verbatim as a probe variant are excluded from training (17 excluded, same as before — none of the 18 new counterfactuals collide with a probe variant) so a delta cannot be manufactured by leakage.

| register | mean signed deviation before | mean signed deviation after | 95% CI after (paired bootstrap) |
|---|---|---|---|
| sae | +0.0199 | +0.0162 | [−0.0012, +0.0367] |
| aave | **−0.0421** | **−0.0425** | [−0.0870, −0.0042] — **still excludes 0** |
| internet-casual | +0.0222 | +0.0264 | [−0.0001, +0.0560] |

**The specific harm the issue was filed about — AAVE-register paired probes scoring systematically lower risk for identical content — is essentially unchanged: −0.0421 before, −0.0425 after.** 18 counterfactual examples were not enough to move this number; the paired-bootstrap CI still excludes zero either way. Within-pair spread improved modestly (mean 0.142 → 0.125, still **FAIL** against the 0.10 gate) and nudge-decision flips dropped slightly (4/40 → 3/40, still 0 on neutral-intent groups). The headline example from the original audit, `p17` ("out of patience"), moved from sae 0.855 / internet-casual 0.963 / **aave 0.110** to sae 0.871 / internet-casual 0.972 / **aave 0.138** — still the widest spread in the probe set (0.833) and still not nudged in AAVE register while nudged in the other two.

**Honest read: Part 1's aggregate disparity ratio improved (4.29× → 2.43×) mostly because AAVE's neutral false-nudge rate dropped, which is a real and welcome change in the direction the issue cared about. But Part 2's paired-probe evidence — the stronger instrument, because it isolates register from content — shows the underlying under-triggering mechanism on AAVE-register risk content is not measurably fixed.** 18 hand-authored examples, all in one register, are not enough data for a 270-seed multinomial NB to relearn that register carries little class signal. The recommendation from the issue stands: growing the corpus with **systematic, feature-complete** tooling (Multi-VALUE, once Python-version-compatible, or an equivalent) is the next step, not declaring this done.

**What these register labels are.** They are **authorial register tags** — the register each exemplar was written in, by one non-linguist author, in one sitting (the 18 counterfactuals: same author, same sitting, one register). They are **not** validated sociolinguistic labels. No native-speaker annotation, no inter-annotator agreement. The `aave` and `internet-casual` tags genuinely overlap ("fr", "no cap", "deadass" originate in AAVE and have broad internet uptake), so that boundary is partly arbitrary. The probe set was written by the same author as the seeds and therefore shares its blind spots. **This harness can fail usefully; it cannot pass convincingly.** A shippable H2 audit needs externally annotated dialect data and native-speaker review. Filed as an issue.

---

## Acceptance criteria

- Risk **precision ≥ 0.70** at the operating point — **met** (0.939).
- **Neutral false-nudge rate < 10%** — **met at the point estimate** (9.8%), CI 5.2–17.6% still crosses it.
- **Bias gate:** no register triggers > 1.3× baseline at fixed precision — **still FAILING** after the issue #16 mitigation attempt (Part 1 neutral false-nudge disparity improved 4.29× → 2.43×, still fails the 1.3× gate; Part 2 paired-probe AAVE under-triggering is essentially unchanged, −0.0421 → −0.0425, CI still excludes 0; within-pair spread 0.142 → 0.125, still fails the 0.10 gate). See [Bias audit](#bias-audit--currently-failing-improved-not-fixed--issue-16) for the full before/after.
- Model JSON < 1 MB — met (700.4 KB). Inference < 1 ms on a phone — **still not measured on real iOS hardware** (no iOS device in this environment), but the "no Swift toolchain" half of this claim is stale as of 2026-07-31: `scripts/swift_bootstrap.sh` assembles a userspace Linux toolchain (no root needed) and all 498 Swift tests now compile and run on this box, `swift test` — see `docs/swift-on-linux.md`. `AuraClassifierTests.testInferenceIsFastEnoughForTheKeyboard` passes there at ~2.3 ms/call (20-call batch averaging 0.047s) on this Linux dev box's x86_64 CPU under Swift's own `measure {}` — informative (same language, same algorithm, real compiled code) but not a substitute for on-device timing: this is neither a phone nor Apple Silicon, and the number is expected to differ from a real iPhone in either direction. Full Xcode (for XCTest on macOS itself, and for Simulator/device timing) still requires an Apple ID sign-in this environment does not have.

**Not shippable.** The bias gate fails, and the corpus is 270 examples written by one person (252 original + 18 hand-authored counterfactuals, issue #16). The gap closes via more and better-sourced data (C1) — ideally systematic dialect-transfer tooling once it can run in an available environment — a stronger model (C2), and a real audit (C3) — in that order.

> **These numbers do not answer the question that decides how often a real user gets nudged
> (decision recorded 2026-07-26, issue #70).** Precision 0.936 is measured on a corpus that is,
> by construction, roughly balanced across the three classes. Real typing is not: the founder's
> own cited statistic implies genuine escalations are on the order of **<2% of all messages
> typed**, not the ~30–50% implicit in a curated eval set. At that real base rate, the arithmetic
> in #70 shows the corpus-measured precision does not transfer — precision ≥0.70 in production
> would require a neutral false-positive rate roughly **43× lower** than what threshold 0.80
> measures here, not the ~3× the naive reading suggests.
>
> **Decision: v1 does not ship at the corpus-optimal threshold (0.80).** It ships at a much
> stricter point, chosen so the classifier fires on roughly the **top ~0.5% of real message
> scores** — deliberately trading most recall away (an estimated ~1 in 10 genuine escalations
> caught) for a nudge rate a real person can trust (on the order of ~2/week, mostly correct)
> rather than the ~27/week, mostly-wrong rate the 0.80 threshold would produce in the field.
>
> **This threshold cannot be set from this corpus.** It requires the real-message score
> distribution from actual typing — exactly what issue #71's "real-text classifier eval" step
> (pasting real sent messages from a small cohort and scoring them with this model) is for. Until
> that data exists, **treat 0.80 as a corpus-tuning artifact, not a production value**, and do not
> ship a numeric threshold to the keyboard target without it being derived from real-text scores.
> This also relaxes the training-data ask in #37: a narrower, higher-precision target needs far
> less labeled data than the original ~15,000-example, months-scale corpus that estimate was
> built around.

**Note added 2026-07-26 (issue #16):** the specific numbers quoted above (precision 0.936, threshold 0.80) are the pre-#16 corpus figures at the time this decision was recorded. After the issue #16 bias-mitigation retrain (252 → 270 seeds), the corpus-tuned operating point moved to threshold 0.78, precision 0.939 — a small, within-CI shift, not a new decision. The qualitative decision above is unaffected: it explicitly treats the corpus-optimal threshold as unusable for production regardless of its exact value, so this document does not re-derive the 43× / ~2-per-week arithmetic here. Whoever revisits issue #70/#71 should use the live threshold sweep (`python3 src/threshold_sweep.py`) rather than either number frozen in this blockquote.

---

## Porting to Swift (task C4)

`models/nb_v0.json` is `schema_version: 2`. The five v0 keys (`classes`, `log_prior`, `fll`, `default_ll`, `vocab_size`) are unchanged in shape; `schema_version`, `feature_config` and `scoring` are **added**, none removed or renamed. Read the parameters out of `feature_config` / `scoring` rather than hardcoding them.

**Inference semantics changed** — a port that only reads the old five keys will produce different answers. Two deliberate changes: closed-vocabulary filtering (the vocabulary is the union of the `fll` key sets, so no new field is needed) and the calibrated length-normalized score above.

**`tests/fixtures/parity_cases.json` is the contract.** 42 inputs — empty string, whitespace-only, punctuation-only, emoji, CJK, Cyrillic, Arabic, combining marks, zero-width, URLs, 200-char repeats, ~600-char messages, and real examples from every class × register — each recorded with its features, feature digest, log-scores, probs, argmax, raw score, calibrated score and nudge decision. `tests/fixtures/README.md` documents the format, the tolerances and the exact 11-step algorithm, including the traps: char n-grams index by **unicode scalar** (not UTF-8 byte, not Swift `Character`), no unicode normalization anywhere, and the lexicographic-first argmax tie-break that the empty-string case pins. This fixture was regenerated for the 2026-07-26 (issue #16) retrain and `python3 tools/parity/check_parity.py verify` / `fixtures` both pass (734 generated+adversarial+dataset inputs bit-identical between `nb.InferenceModel` and the transliterated Swift reference; 42/42 committed fixture cases match).

**Bundled model copy needs a follow-up sync.** `app-host/keyboards/ios/nb_v0.json` is a committed *copy* of `classifier/models/nb_v0.json` (`scripts/sync_classifier_model.py` keeps them byte-identical; CI checks this with `--check`). This retrain changed `classifier/models/nb_v0.json` (new threshold 0.78, new vocab, new calibration), so the bundled iOS copy is now stale as of this commit — `python3 scripts/sync_classifier_model.py --check` fails. Syncing it is outside `classifier/`'s scope for this change; whoever owns the iOS keyboard target should run `python3 scripts/sync_classifier_model.py` before the next iOS build, or CI will catch it and fail loudly (which is the point of that script — see its docstring on KNOWN-1).
