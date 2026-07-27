# Aura Content Classifier — training pipeline

**Goal (`planning/06-classifier-design.md`):** a content classifier that reads what the user is typing and scores **escalation / regret-risk** (`neutral` / `escalating` / `high_regret_risk`), to nudge before they send a message they will regret. **Content is the signal** — not typing speed.

**Constraint:** Python 3.13 **stdlib only** (no pip, no root). So v0 is a pure-stdlib multinomial Naive Bayes over word + char-n-gram features. This is a legitimate baseline; FastText / char-CNN (task C2) should beat it and will be a drop-in swap on a machine with pip.

> **Every number on this page was produced by the commands in [Run](#run) on 2026-07-26 and is reproducible from a clean checkout.** Regenerate with `python3 src/train.py`. If you change anything, re-run and update this file — do not leave a stale metric in place.
>
> **Updated 2026-07-26 (issue #16, bias-gate mitigation attempt).** The corpus grew from 252 to 270 seeds — 18 hand-authored AAVE-register counterfactuals added in `data/seed_exemplars_cfa.jsonl` — and the model was retrained. See [Bias audit](#bias-audit--currently-failing) for the real before/after numbers: the gate is **still failing**, improved but not fixed.

---

## Layout

```
classifier/
├── README.md                      ← this
├── data/
│   ├── seed_exemplars.jsonl       ← 252 hand-authored seeds (3 classes × 3 registers)
│   ├── seed_exemplars_cfa.jsonl   ← 18 hand-authored AAVE register counterfactuals (issue #16); NEVER hand-edit seed_exemplars.jsonl to add these — separate file, separate `source` tag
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
│   ├── bias_audit.py              ← register strata + paired probes (SHIP-BLOCKER, H2/C3)
│   └── predict.py                 ← CLI
├── tools/
│   └── export_parity_fixtures.py  ← emits the Python↔Swift contract
├── tests/                         ← 149 stdlib unittest tests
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
python3 tools/export_parity_fixtures.py  # → tests/fixtures/parity_cases.json
python3 -m unittest discover             # → 149 tests, no third-party deps
python3 src/predict.py --explain "you always do this and i swear im done"
```

---

## v0.2 results (measured 2026-07-26, retrained on the 270-seed corpus — issue #16)

Headline metric is **5-fold cross-validation over all 270 seeds** (252 author-original + 18 hand-authored AAVE register counterfactuals, `data/seed_exemplars_cfa.jsonl`), using out-of-fold predictions — every seed is predicted by a model that never saw it. A single 55-row holdout on a corpus this small is mostly noise, so it is reported as a secondary check, not the headline.

### Classification

| metric | value | read |
|---|---|---|
| **CV macro-F1** | **0.688** (95% CI 0.631–0.745) | out-of-fold over 270 seeds |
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

The dominant error is still **`neutral` bleeding into the two risk classes (42 of 92)**, and `escalating`/`high_regret_risk` confusing each other (36 crossings). 6 risk messages are called `neutral` (up from 4 on the 252-seed corpus — small-count noise, not a trend). The model's problem is over-firing, not under-firing — which is exactly why the operating point sits high. These numbers are close to the pre-mitigation 252-seed run (macro-F1 0.679 → 0.688) — adding 18 seeds moved overall quality inside the CI, not outside it. The corpus growth was targeted at the bias gate (below), not at overall accuracy.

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
| **baseline** (α=1.0, binary, closed-vocab, no aug) | 0.688 | 0.78 | 0.939 | 0.775 | 0.098 | 0.837 |
| + templated augmentation | 0.697 | 0.77 | 0.939 | 0.775 | 0.098 | 0.814 |
| raw counts (not binary) | 0.707 | 0.81 | 0.938 | 0.764 | 0.098 | 0.837 |
| open vocab (v0 OOV behaviour) | 0.689 | 0.68 | 0.945 | 0.865 | 0.098 | 0.907 |
| α = 0.1 | 0.693 | 0.77 | 0.938 | 0.764 | 0.098 | 0.791 |
| α = 0.5 | 0.689 | 0.75 | 0.940 | 0.798 | 0.098 | 0.849 |
| α = 2.0 | 0.680 | 0.79 | 0.939 | 0.781 | 0.098 | 0.837 |
| α = 5.0 | 0.668 | 0.78 | 0.945 | 0.770 | 0.087 | 0.837 |
| uncalibrated score | 0.688 | 0.56 | 0.939 | 0.775 | 0.098 | 0.837 |

Rerun against the 270-seed corpus (issue #16). Read this table with the ±0.06 CI on macro-F1 in mind: **almost none of these differences are significant at n=270.** What follows is what can and cannot be concluded.

**Augmentation ablation — the requested measurement.** Still contributes **nothing measurable** on the metric that matters: macro-F1 moved 0.688 → 0.697 with augmentation, but matched-FNR risk recall is identical (0.775 both) and `high_regret_risk` recall is slightly worse (0.837 → 0.814). Augmentation stays **off by default**. `--augment` re-enables it if evidence ever supports it.

**Binary vs counts is unresolved and should not be over-read.** Raw counts now score highest in this table (macro-F1 0.707, recall 0.764) but that is one cell, not a trend across settings; nothing here separates from the CI. Binary is kept for reasons the corpus cannot adjudicate: the raw log-scores become invariant to repetition, and every feature value being `1` makes the Swift contract simpler. Revisit with a corpus large enough to tell them apart.

**Closed vocab is a deliberate trade, and the ablation now shows a bigger cost than it did on the 252-seed corpus.** Open-vocab scoring reaches recall 0.865 and `high_regret_risk` recall 0.907 at the same matched neutral-FNR, meaningfully above closed-vocab's 0.775 / 0.837 — no longer a wash. That gap is a corpus-size artifact, not evidence open-vocab is safe to ship: it means the held-out folds increasingly resemble the training folds as more near-duplicate-content seeds (like the 18 counterfactuals) are added, which is exactly the in-distribution advantage closed-vocab is deliberately giving up. Closed vocab is kept anyway, for the same reason as before: it buys immunity to the failure mode where arbitrary unseen text scores `escalating` at p=1.000, and real keyboard input is far more out-of-vocabulary than this corpus. This is a judgement call, flagged as such, and worth re-examining if the open-vocab/closed-vocab gap keeps widening as the corpus grows.

**Smoothing.** α across 0.1–5.0 moves macro-F1 by less than the CI width (0.668–0.707), so the choice is not supported by data. α = 1.0 (textbook Laplace) is used precisely because it requires no tuning claim.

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
- Model JSON < 1 MB — met (700.4 KB). Inference < 1 ms on a phone — not measured here (no iOS device or Swift toolchain in this environment).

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
