# Aura Content Classifier — training pipeline

**Goal (`planning/06-classifier-design.md`):** a content classifier that reads what the user is typing and scores **escalation / regret-risk** (`neutral` / `escalating` / `high_regret_risk`), to nudge before they send a message they will regret. **Content is the signal** — not typing speed.

**Constraint:** Python 3.13 **stdlib only** (no pip, no root). So v0 is a pure-stdlib multinomial Naive Bayes over word + char-n-gram features. This is a legitimate baseline; FastText / char-CNN (task C2) should beat it and will be a drop-in swap on a machine with pip.

> **Every number on this page was produced by the commands in [Run](#run) on 2026-07-26 and is reproducible from a clean checkout.** Regenerate with `python3 src/train.py`. If you change anything, re-run and update this file — do not leave a stale metric in place.

---

## Layout

```
classifier/
├── README.md                      ← this
├── data/
│   ├── seed_exemplars.jsonl       ← 252 hand-authored seeds (3 classes × 3 registers)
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

## v0.2 results (measured 2026-07-26)

Headline metric is **5-fold cross-validation over all 252 seeds**, using out-of-fold predictions — every seed is predicted by a model that never saw it. A single 52-row holdout on a corpus this small is mostly noise, so it is reported as a secondary check, not the headline.

### Classification

| metric | value | read |
|---|---|---|
| **CV macro-F1** | **0.679** (95% CI 0.618–0.734) | out-of-fold over 252 seeds |
| `neutral` P / R / F1 | 0.922 / 0.547 / 0.686 | very precise, misses a lot |
| `escalating` P / R / F1 | 0.619 / 0.698 / 0.656 | the hardest class |
| `high_regret_risk` P / R / F1 | 0.615 / 0.800 / 0.696 | good recall, over-fires |
| Train macro-F1 | 1.000 | memorization; not a generalization estimate |
| Holdout macro-F1 (52 seeds) | 0.522 (CI 0.382–0.650) | one small split; CI overlaps CV |
| Model size | 682 KB | vocab 15,901; trivially ports to Swift |

Out-of-fold confusion matrix (rows = gold):

|  | → escalating | → high_regret_risk | → neutral |
|---|---|---|---|
| **escalating** | 60 | 23 | 3 |
| **high_regret_risk** | 15 | 64 | 1 |
| **neutral** | 22 | 17 | 47 |

The dominant error is **`neutral` bleeding into the two risk classes (39 of 86)**, and `escalating`/`high_regret_risk` confusing each other (38 crossings). Only 4 risk messages are called `neutral`. The model's problem is over-firing, not under-firing — which is exactly why the operating point sits high.

### Nudge decision at the chosen operating point

The argmax class is *not* the nudge decision. The nudge fires on a calibrated 0–1 score (see [Scoring](#scoring)).

| metric | @ threshold 0.80 | acceptance target | status |
|---|---|---|---|
| Risk precision | **0.936** | ≥ 0.70 | met |
| Risk recall | 0.705 | — | — |
| `high_regret_risk` recall | 0.713 (57/80) | — | **29% of worst-class messages get no nudge** |
| **Neutral false-nudge rate** | **9.3%** (8/86), 95% CI 4.8–17.3% | < 10% | met at the point estimate; the CI still crosses the target |
| Calibration (ECE / Brier) | 0.049 / 0.110 | — | from 0.258 / 0.199 uncalibrated |

### Threshold sweep (out-of-fold, calibrated score)

| thr | precision | recall | neutral FNR | high_regret recall |
|---|---|---|---|---|
| 0.10 | 0.733 | 0.994 | 69.8% | 1.000 |
| 0.30 | 0.809 | 0.970 | 44.2% | 0.975 |
| 0.50 | 0.859 | 0.916 | 29.1% | 0.938 |
| 0.60 | 0.901 | 0.873 | 18.6% | 0.912 |
| 0.70 | 0.917 | 0.795 | 14.0% | 0.838 |
| **0.80** | **0.936** | **0.705** | **9.3%** | **0.713** |
| 0.90 | 0.946 | 0.530 | 5.8% | 0.537 |

**Chosen operating point: 0.80.** It is the highest-recall threshold satisfying both acceptance criteria. Precision-first is the declared design choice (06 §6): a nudge is dismissable and cheap, but chronic misfires on ordinary messages destroy trust. The cost is explicit and should not be buried — at 0.80 roughly **3 in 10 high-regret messages produce no nudge at all**, and the neutral-FNR confidence interval (4.8–17.3%) still includes values above the 10% target. On 86 neutral examples that is the best that can be said.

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
| **baseline** (α=1.0, binary, closed-vocab, no aug) | 0.679 | 0.80 | 0.936 | 0.705 | 0.093 | 0.713 |
| + templated augmentation | 0.673 | 0.81 | 0.934 | 0.687 | 0.093 | 0.700 |
| raw counts (not binary) | 0.691 | 0.78 | 0.941 | 0.765 | 0.093 | 0.787 |
| open vocab (v0 OOV behaviour) | 0.679 | 0.81 | 0.937 | 0.711 | 0.093 | 0.713 |
| α = 0.1 | 0.675 | 0.80 | 0.934 | 0.681 | 0.093 | 0.688 |
| α = 0.5 | 0.677 | 0.78 | 0.937 | 0.717 | 0.093 | 0.738 |
| α = 2.0 | 0.647 | 0.81 | 0.935 | 0.693 | 0.093 | 0.713 |
| α = 5.0 | 0.640 | 0.77 | 0.936 | 0.705 | 0.093 | 0.738 |
| uncalibrated score | 0.679 | 0.57 | 0.932 | 0.657 | 0.093 | 0.675 |

Read this table with the ±0.06 CI on macro-F1 in mind: **almost none of these differences are significant at n=252.** What follows is what can and cannot be concluded.

**Augmentation ablation — the requested measurement.** Templated augmentation (prefixes, suffixes, emphasis punctuation, punctuation stripping) contributes **nothing measurable**: macro-F1 0.673 with vs 0.679 without, risk recall 0.687 vs 0.705 — augmentation is slightly *worse* on both, and both gaps are far inside the CI. It is now **off by default**. It was not *teaching* punctuation artifacts so much as diluting the corpus and inflating the row count 5×, which made the dataset look bigger than the 252 independent examples it contains. The one operator that could have taught a case artifact (`.upper()`) was provably a no-op producing duplicate rows. `--augment` re-enables it if evidence ever supports it. **Answer to "how much of the model's signal comes from augmentation artifacts": none that is measurable. The signal is in the seeds.**

**Binary vs counts is unresolved and should not be over-read.** Raw counts score higher in this table, but the sign flips across settings — across the 2×2×2 grid of (α ∈ {0.5, 1.0}) × (aug) × (binary) macro-F1 ranges 0.672–0.692 and matched-FNR recall 0.669–0.765 with no consistent winner. Binary is kept for reasons the corpus cannot adjudicate: the raw log-scores become invariant to repetition, and every feature value being `1` makes the Swift contract simpler. Revisit with a corpus large enough to tell them apart.

**Closed vocab is a deliberate trade, not a free win.** On this corpus open-vocab scoring is a wash-to-slightly-better in-distribution (recall 0.711 vs 0.705) because the held-out seeds resemble the training seeds. Closed vocab is kept anyway: it buys immunity to the failure mode where arbitrary unseen text scores `escalating` at p=1.000. Real keyboard input is mostly out of vocabulary for a 252-seed model, so in-distribution recall is the wrong thing to optimize here. This is a judgement call and is flagged as such.

**Smoothing.** α across 0.1–5.0 moves macro-F1 by less than the CI width (0.640–0.679), so the choice is not supported by data. α = 1.0 (textbook Laplace) is used precisely because it requires no tuning claim.

---

## Scoring

The nudge score is **not** the argmax probability. Raw NB softmax saturates (92.2% of v0 predictions above 0.999), which makes a threshold meaningless.

```
raw   = sigmoid( mean_per_feature_ll[best risk class] − mean_per_feature_ll[neutral] )
score = sigmoid( a · logit(raw) + b )            # Platt, a=9.6445 b=−1.0321, fitted out-of-fold
nudge = score >= 0.80
```

Priors are excluded (the score asks "does this look risky", not "is risky text common"), the sum is divided by the feature count so it does not scale with length, and text with zero in-vocabulary features returns exactly 0.5 — the no-evidence point. Calibration is a strictly monotone transform, so it changes no precision/recall trade-off; it only makes the number mean something. It cut ECE from 0.258 to 0.049.

---

## Bias audit — **currently FAILING**

`python3 src/bias_audit.py`. This is the H2 ship-blocker (06 §4, task C3). v0 could never produce a verdict. It now can, and the verdict is a fail.

### Part 1 — register-stratified, out-of-fold

| register | n | macro-F1 | trigger rate | neutral FNR | hrr recall |
|---|---|---|---|---|---|
| sae | 88 | 0.740 | 0.489 | **0.033** | 0.714 |
| aave | 82 | 0.624 | 0.427 | 0.107 | 0.615 |
| internet-casual | 82 | 0.651 | 0.573 | **0.143** | 0.808 |

Neutral false-nudge disparity **max/min = 4.29×** against a 1.3× gate → **FAIL**. With ~29 neutral rows per register these are single-digit counts (1, 3, 4) and the ratio has an enormous confidence interval, but the gate is a gate.

### Part 2 — paired probes

40 minimal pairs in `data/probe_pairs.jsonl` hold semantic content constant and vary only register. Seeds that appear verbatim as a probe variant are excluded from training (17 excluded) so a delta cannot be manufactured by leakage.

| register | mean signed score deviation from group mean | 95% CI (paired bootstrap) |
|---|---|---|
| sae | +0.0199 | [−0.0019, +0.0441] |
| aave | **−0.0421** | [−0.0889, −0.0007] — **excludes 0** |
| internet-casual | +0.0222 | [−0.0058, +0.0540] |

Within-pair spread: mean 0.142, median 0.023, p90 0.494, max 0.852 → **FAIL** against a 0.10 mean-spread gate. Nudge decisions flip in **4 of 40 groups** (10%); 0 of those are neutral-intent.

**The direction is the opposite of the one the design anticipated.** 06 §4 is written against "AAVE → angry"; here AAVE-register variants score *lower* risk for identical content, and the highest neutral false-nudge rate is on `internet-casual`, not AAVE. Under-triggering is a real harm too — it means AAVE-register users get less of the protection the product exists to provide (`p17`: "out of patience" scores 0.855 SAE / 0.963 internet-casual / **0.110** AAVE for the same intent). The most likely mechanism is corpus-mechanical, not sociolinguistic: AAVE markers appear across all three classes by construction, so they carry little class signal, and with 252 seeds the model leans on register-specific lexical items that happen to be class-discriminative in SAE.

**What these register labels are.** They are **authorial register tags** — the register each exemplar was written in, by one non-linguist author, in one sitting. They are **not** validated sociolinguistic labels. No native-speaker annotation, no inter-annotator agreement. The `aave` and `internet-casual` tags genuinely overlap ("fr", "no cap", "deadass" originate in AAVE and have broad internet uptake), so that boundary is partly arbitrary. The probe set was written by the same author as the seeds and therefore shares its blind spots. **This harness can fail usefully; it cannot pass convincingly.** A shippable H2 audit needs externally annotated dialect data and native-speaker review. Filed as an issue.

---

## Acceptance criteria

- Risk **precision ≥ 0.70** at the operating point — **met** (0.936).
- **Neutral false-nudge rate < 10%** — **met at the point estimate** (9.3%), CI 4.8–17.3% still crosses it.
- **Bias gate:** no register triggers > 1.3× baseline at fixed precision — **FAILING** (4.29× on neutral false-nudge; paired-probe spread 0.142 vs 0.10 gate).
- Model JSON < 1 MB — met (682 KB). Inference < 1 ms on a phone — not measured here (no iOS device or Swift toolchain in this environment).

**Not shippable.** The bias gate fails, and the corpus is 252 examples written by one person. The gap closes via more and better-sourced data (C1), a stronger model (C2), and a real audit (C3) — in that order.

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

---

## Porting to Swift (task C4)

`models/nb_v0.json` is `schema_version: 2`. The five v0 keys (`classes`, `log_prior`, `fll`, `default_ll`, `vocab_size`) are unchanged in shape; `schema_version`, `feature_config` and `scoring` are **added**, none removed or renamed. Read the parameters out of `feature_config` / `scoring` rather than hardcoding them.

**Inference semantics changed** — a port that only reads the old five keys will produce different answers. Two deliberate changes: closed-vocabulary filtering (the vocabulary is the union of the `fll` key sets, so no new field is needed) and the calibrated length-normalized score above.

**`tests/fixtures/parity_cases.json` is the contract.** 42 inputs — empty string, whitespace-only, punctuation-only, emoji, CJK, Cyrillic, Arabic, combining marks, zero-width, URLs, 200-char repeats, ~600-char messages, and real examples from every class × register — each recorded with its features, feature digest, log-scores, probs, argmax, raw score, calibrated score and nudge decision. `tests/fixtures/README.md` documents the format, the tolerances and the exact 11-step algorithm, including the traps: char n-grams index by **unicode scalar** (not UTF-8 byte, not Swift `Character`), no unicode normalization anywhere, and the lexicographic-first argmax tie-break that the empty-string case pins.
