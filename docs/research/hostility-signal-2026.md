# The hostility signal: what is broken, what fixes it, and what does not

**Written 2026-08-16.** Every number here was measured on this machine today, on
held-out real human text. Where something is an estimate or comes from a source
rather than a measurement, it says so.

---

## 1. What the product actually asks the ML layer for

`Shared/AuraSignalKit/FlagRule.swift` defines six signals. Five are arithmetic
the keyboard already does: `messageLength`, `hourOfDay`, `dayOfWeek`,
`correctionRate`, `composeDuration`. The sixth is `hostility`, described in the
source as *"the retargeted content model"*.

**The entire machine-learning surface area of this product is one scalar in
0...1.** The rule language composes it with time and length; `RuleConfig`
exposes it as a slider; `PersonalCalibration.threshold(regretted:ordinary:budget:)`
places the bar per person.

There is no natural-language rule path in the shipped app. `Interview.swift`
maps a user's words onto this fixed signal set by keyword match. This matters
because previous work measured *"can an embedding satisfy an arbitrary
user-written rule from one example"* and got ~33% — a genuinely hard few-shot
problem, but not the one the code poses. See issue #238; this is a question for
the founder, not a settled matter.

---

## 2. The benchmark

The repo's evaluation sets could not see the bug: `real_message_holdout.jsonl`
contains 0 warm messages in 50, `test.jsonl` 0 in 65. So the first job was an
evaluation set that can.

| bucket | n | source |
|---|---|---|
| `ge_hostile_core` | 660 | GoEmotions anger/disgust |
| `ge_hostile_mild` | 713 | GoEmotions annoyance/disapproval |
| `ge_warm` | 3,316 | GoEmotions love/caring/gratitude/admiration |
| `ge_neutral` | 2,148 | GoEmotions neutral |
| `sms_ordinary` | 4,463 | UCI SMS ham |
| `authored_pos` | 178 | our own escalating + high_regret_risk seeds |

Three deliberate choices:

1. **Rater agreement.** GoEmotions single-rater labels are noisy — the raw
   release tags *"I AM COMPARING THE TITLES YOU OVERGROWN CABBAGE"* as neutral.
   Rebuilt from the 211,225-annotation raw split requiring ≥3 raters, ≥2
   agreeing, and no rater marking it unclear.
2. **Second person only.** Warm and hostile text are confusable precisely when
   both are aimed at someone. Scoring directed hostility against undirected
   warmth is an easy test that flatters the model.
3. **Deterministic 20% holdout** by sha256 of the text, so a message can never
   be in both train and test and the split survives reruns.

Comparisons use a **matched operating point** — the threshold that flags 5% of
ordinary messages — plus AUC within a single corpus, which is threshold-free and
cannot be gamed by a model simply being more eager.

---

## 3. What is broken

`nb_v0.json`, the model on the founder's phone:

```
AUC hostile vs warm       0.530     <- 0.500 is a coin flip
AUC hostile vs ordinary   0.759

catch on real hostility   22.3%
catch on OUR OWN seeds    97.2%

false alarm on warm       15.5%
false alarm on neutral    14.7%
```

Three readings:

- **It cannot separate an attack from an endearment at all.** Not a threshold
  problem; the signal is absent.
- **Warm text is flagged more than neutral text.** Being affectionate makes you
  more likely to be interrupted than being boring.
- **97.2% on our sentences, 22.3% on real ones.** Every gate in
  `quality_gates.json` measures the 97.2% side.

The model learned *"emotionally intense and aimed at a person"* vs *"logistics"*
— which is the same feature set for both classes, since warmth and hostility are
both intense, absolute and second-person.

---

## 4. What fixes it: data, not architecture

I previously concluded this bug could not be fixed inside Naive Bayes, having
tried five architectural variants. All five were trained on the same 255
hand-authored lines. **The architecture was never the variable.**

Same featurizer, same Naive Bayes, retrained on 18,197 real messages:

| | shipped (255 authored) | same model (18,197 real) |
|---|---|---|
| AUC hostile vs warm | **0.530** | **0.951** |
| catch real hostility | 22.3% | 73.8% |
| false alarm on warm | 15.5% | 4.8% |

### The mechanism, isolated

Identical model and corpus, warm messages removed from the negative class:

| | with warm negatives | without |
|---|---|---|
| false alarm on warm | **11.5%** | **25.5%** |
| AUC hostile vs warm | 0.937 | 0.875 |

Removing warm text **more than doubles** warm false alarms. The shipped corpus
has 1 warm message in 113 neutrals. The model was never shown affection.

### Every architecture clears the bar

AUC hostile vs warm, held-out 20%:

| model | params | AUC | size @int8 |
|---|---|---|---|
| shipped NB (255 authored) | — | 0.530 | — |
| Naive Bayes, 18k real | — | 0.951 | tiny |
| logistic regression, 18k real | — | 0.937 | tiny |
| **Model2Vec potion-base-8M + linear** | 7.6M | **0.962** | **7.68MB** |
| Model2Vec potion-base-32M + linear | 32.3M | 0.965 | ~32MB |
| **MiniLM-L6 fine-tuned** | 22.7M | **0.975** | **~23MB** |
| toxic-bert (zero-shot) | 109.5M | 0.956 | ~110MB ✗ |

0.951 to 0.975 separates "trivially cheap" from "does not fit in the keyboard".
**For this task the architecture is not the load-bearing question.** For the
harder task in §6 it turns out to be — see below.

### Deployment numbers, measured not estimated

`potion-base-8M`, a static embedding table with no transformer at inference:

```
fp32 embedding matrix                30.2 MB
int8 + per-row fp32 scales            7.68 MB   (25.4%)
AUC fp32                              0.9549
AUC int8                              0.9548    <- quantization is free
latency, ONE CPU thread               0.055 ms/message  (18,000 msg/sec)
license                               MIT
```

At 7.68MB and 55 microseconds there is no memory-ceiling argument and no
latency argument.

---

## 5. What does NOT fix it: toxicity ≈ profanity

The hypothesis was that a toxicity-trained model is the answer. It is half the
answer, and the other half is the important one.

`unitary/toxic-bert` (Apache-2.0), zero-shot:

- **AUC hostile vs warm 0.956, warm false alarm 3.0%.** Excellent. It would
  fix the bug on the phone.
- **Catch rate on our own regret-risk seeds: 5.6%. Median score: 0.0100.**

The seeds it sees nothing wrong with:

```
0.0006  "i am posting the whole thing publicly tonight with names attached."
0.0007  "cool cool cool so we're just ignoring what you said last night"
0.0007  "i cannot believe you brought that up again after we agreed to drop it"
0.0007  "you read the message and didn't answer, we both know you saw it"
```

### The mechanism

| corpus | n | contains an insult word | median toxic-bert |
|---|---|---|---|
| civil_comments toxic | 5,149 | **36.7%** | — |
| GoEmotions anger/disgust | 660 | **31.5%** | 0.857 |
| GoEmotions annoyance/disapproval | 713 | 7.4% | 0.018 |
| **our regret-risk seeds** | 178 | **1.7%** | **0.010** |
| **warm affection** | 3,316 | **1.3%** | 0.001 |

Within our own seeds: mean score 0.916 with a swear word (n=3), 0.120 without
(n=175).

**Our target class and our false-alarm class are indistinguishable by profanity
— 1.7% vs 1.3% — while every large toxicity corpus is 30%+ profanity.** A model
trained on toxicity learns the one feature that carries no information about
our problem.

---

## 6. Where architecture DOES matter, and the binding constraint

Separating hostility from warmth is easy once the data exists — everything
scores 0.94–0.98. Separating **our actual target concept** from warmth is not,
and here the models come apart:

**AUC, our regret-risk seeds vs real warm messages:**

| model | AUC |
|---|---|
| **MiniLM-L6 fine-tuned (22.7M)** | **0.928** |
| logistic regression, 18k real | 0.891 |
| Naive Bayes, 18k real | 0.817 |
| Model2Vec potion-base-32M | 0.791 |
| Model2Vec potion-base-8M | 0.748 |
| toxic-bert | 0.727 |

So the earlier claim needs qualifying: **for the coarse warm/hostile split, the
architecture barely matters; for the subtle profanity-free concept, it matters
a great deal.** A static embedding table is a bag of token vectors with no
composition, and that ceiling shows up exactly where the concept is subtle.

Catch rate on the **real target concept**, at a fixed false-alarm rate on real
warm messages (held-out; our seeds n=36, so these are noisy):

| warm FA budget | NB 18k | logreg 18k | m2v-8M | **MiniLM-L6 ft** | toxic-bert |
|---|---|---|---|---|---|
| 1.0% | 8.3% | 27.8% | 5.6% | 5.6% | 2.8% |
| 2.0% | 13.9% | 44.4% | 13.9% | **30.6%** | 5.6% |
| 5.0% | 27.8% | 47.2% | 25.0% | **58.3%** | 5.6% |
| 10.0% | 38.9% | 66.7% | 27.8% | **83.3%** | 19.4% |

Same curve for **real Reddit hostility**:

| warm FA budget | NB 18k | logreg 18k | m2v-8M | **MiniLM-L6 ft** | toxic-bert |
|---|---|---|---|---|---|
| 1.0% | 50.0% | 48.5% | 48.5% | **54.6%** | 46.9% |
| 2.0% | 56.9% | 58.5% | 66.9% | **77.7%** | 60.0% |
| 5.0% | 74.6% | 68.5% | 86.2% | **89.2%** | 75.4% |
| 10.0% | 86.2% | 78.5% | 90.0% | **96.2%** | 86.2% |

**A 22.7MB fine-tuned transformer is the recommendation on the numbers.** It
wins every column, and it fits the extension budget at int8.

### The caveat that keeps this honest

142 of our 178 seeds are in its training set; the 36 in the held-out split come
from the same single author. So `AUC 0.928` measures generalisation *within our
own writing*, not to real strangers' regretted messages. It is the best number
available and it is not the number we actually want.

**We can now solve the proxy problem and still cannot honestly claim to solve
the real one.**

The only 178 examples of Aura's actual target concept were written by us. There
is no public corpus of *profanity-free interpersonal messages the sender later
regretted*. That, not the architecture and not the model size, is the binding
constraint.

There is also a measurement problem underneath it: **"would the sender regret
this" has no ground truth except the sender's own later judgment.** No
annotator can supply it.

---

## 7. Licensing, verified individually

| corpus | license | shippable |
|---|---|---|
| Civil Comments | `CC0-1.0` | ✅ cleanest large source |
| Jigsaw Toxic Comment | `CC0-1.0` labels / CC-BY-SA text | ✅ with care |
| GoEmotions | `apache-2.0` on Google's HF card | ⚠️ README silent; Reddit terms separate |
| ConvAbuse | `CC BY 4.0` | ✅ |
| EmpatheticDialogues | `CC BY-NC-4.0` | ❌ non-commercial |
| DailyDialog | `CC BY-NC-SA-4.0` | ❌ non-commercial |
| CARER / dair-ai emotion | none; "research only" | ❌ |
| Cornell Movie-Dialogs, Ubuntu | none stated | ❌ proprietary by default |
| UCI SMS Spam Collection | "free or free for research" | ⚠️ **already depended on** |

Two corrections to the automated research, both caught by checking the actual
license metadata: GoEmotions was reported as a "licensing vacuum" (Google's own
HF card says Apache-2.0), and DailyDialog was reported as CC BY 4.0 permitting
commercial use (it is CC BY-**NC**-SA).

**UCI SMS is the one to worry about**, not for cost but for position: it is the
source of `external_neutral.jsonl`, the denominator of the
`heldout_real.false_alarm_rate` gate, and the reference distribution for every
matched operating point in this document. It is also 2011 SMS, heavily
Singaporean and UK English — *"My sister cleared two round in birla soft
yesterday"*. Every interruption budget is calibrated against a population that
is not our user.

Models — `toxic-bert` apache-2.0, `all-MiniLM-L6-v2` apache-2.0,
`granite-embedding-30m-english` apache-2.0, `potion-base-8M` MIT — are all
clear. ToxiGen classifiers are research-use-only; Perspective API is
proprietary and cannot be redistributed.

---

## 8. Ruled out, with reasons

- **RL / RLHF / DPO / GRPO for classification.** A category error. Classification
  has unambiguous ground truth, so preference optimisation is redundant, and it
  requires policy + reference + reward models simultaneously. Published
  comparisons show negligible gains over plain supervised fine-tuning.
- **On-device fine-tuning.** Impossible on iOS. Core ML is inference-only; MLX
  trains but is macOS-only. All adaptation must be pre-ship; anything learned on
  the phone must be gradient-free. `PersonalCalibration` (a threshold) is the
  correct shape.
- **Shipping a toxicity model as the artifact.** Wrong concept (§5) and ~110MB
  against a ~60–70MB extension ceiling.
- **Embedding whitening.** Refuted on our own data in the previous session; the
  supporting figure was an STS retrieval benchmark, not valence separation.

---

## 9. Sources

Research reports (automated, depth 2) in the session scratchpad. Primary
sources cited inline above. Load-bearing external claims:

- SetFit — Tunstall et al., *Efficient Few-Shot Learning Without Prompts*, 2022
- Model2Vec — MinishLab, MIT; potion-base-8M ~8MB, static embeddings
- Distilling Step-by-Step — arXiv:2305.02301 (student beats far larger teacher
  on a fraction of the data; **exact figures not verified by me**)
- RDA-RCL counterfactual augmentation — arXiv:2410.20710 (augmentation quality
  dominates choice of contrastive loss: +3.8pp vs +0.2pp)
- LEACE concept erasure — arXiv:2306.03819
- GoEmotions — Demszky et al., ACL 2020

**Not verified by me and therefore not relied on:** the Distilling Step-by-Step
parameter counts as relayed, any claim sourced to a search-result listing rather
than a scraped page, and every "2026 embedding guide" blog aggregator.

---

## 10. Item 2 built: the embedding model, measured and exported

**Added 2026-08-16, later the same day.** Code at `classifier/embedding/`.

### The artefact

| | value |
|---|---|
| Core ML int8 | **16.38 MB** |
| Core ML fp16 | 32.44 MB |
| vocabulary | 14,288 tokens, pruned from 30,522 |
| sequence | 64 tokens, fixed shape |
| output | one scalar in 0…1 |

Against a keyboard that sits at 10–15MB with a ~70MB ceiling, this fits with
roughly 40MB spare.

### Results, held-out 20%

| | shipped NB | retrained NB | MiniLM-L6 pruned |
|---|---|---|---|
| AUC hostility vs affection | 0.530 | 0.964 | **0.976** |
| AUC our seeds vs affection | — | 0.817 | **0.935** |
| catch real hostility @5% | 22.3% | 67.7% | **86.9%** |
| false alarm on warm text | 15.5% | 1.8% | **3.7%** |

### Vocabulary pruning is free

51.6% of MiniLM's parameters are the word-embedding table. Keeping only tokens
seen twice in *training* text — the keep-set never sees the test split — holds
98.29% token coverage on held-out text:

```
params  22.71M -> 16.48M  (72.6%)
AUC hostility vs affection  0.975 -> 0.976
AUC our seeds vs affection  0.928 -> 0.935   (slightly better)
```

### The slider range already works

`RuleConfig` exposes hostility over 0.50–1.0. Measured, that span is monotone
and entirely useful — 82.3% recall at 3.7% ordinary interruptions down to 56.2%
at 0.7%. No UI change needed.

### Why the forward pass is hand-written

`transformers`' forward emits an `aten::Int` on a tensor shape that the Core ML
converter cannot constant-fold, and its layer signatures change between
versions so a working export breaks silently on upgrade. The six layers are
written out explicitly in `export_coreml.py`; `check_parity.py` proves the
rewrite matches the reference to **max 5.4e-07** over 2,142 held-out messages.
It doubles as the spec for a Swift port.

### The real blocker is not memory

**There is no WordPiece tokenizer in Swift.** The only tokenising code in the
repo is the Naive Bayes regex featurizer. A port needs lowercase, accent
stripping, greedy longest-match subwording and a 100-char word cap, and it must
be byte-exact — Swift tokenising differently than Python means the model sees
different input than it was trained on, which is the failure class that
produced KNOWN-1.

Also unverified, and requiring a Mac: numerical parity of the Core ML graph
itself, real peak footprint inside the extension, and ANE residency.

And the concept remains a proxy (§5, §6). This model is much better than what
ships today. It is not yet trained on the thing the product is actually for.
