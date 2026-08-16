# Granite + ONNX Runtime on-device embeddings — design

**Branch:** `feat/granite-embeddings`
**Date:** 2026-08-16
**Status:** design, researched. No code yet.

Founder chose IBM Granite via ONNX Runtime, and chose to do personal rules
**through how the embedding model is used** rather than by training on the
device. That second decision is the load-bearing one and it is correct: fitting
a per-person decision boundary over a frozen encoder is linear algebra at
inference time, not training, and it needs no ExecuTorch and no gradients.

---

## 1. The memory arithmetic, with real numbers

The keyboard's measured footprint is the thing that makes this decidable, and we
now have it from the device rather than from a guess.

| | MB |
|---|---|
| keyboard today, settled (measured 2026-08-16, founder's iPhone) | 10–15 |
| granite-embedding-30m-english, int8 | ~30 |
| ONNX Runtime, **minimal custom build** (~4MB/arch, vs 16MB prebuilt) | ~4 |
| tokenizer + vocab (memory-mapped) | ~1–2 |
| inference arena / activations | a few |
| **total** | **~51–55** |

Against a ceiling near 60–70MB. **It fits, and it is not comfortable.** Two
consequences: the minimal ORT build is not an optimisation, it is a
precondition — the prebuilt library alone would eat 16MB of a 50MB budget; and
the fallback if this proves too tight is a Model2Vec/potion-class static
embedding at ~2–8MB, which trades quality for certainty.

## 2. Runtime configuration

* **Minimal custom build.** Prebuilt Android AAR is 24.4MB and iOS
  `libonnxruntime.so` is 16.3MB; a build restricted to the operators this
  encoder actually uses drops those to ~7.5MB and ~4.0MB. Add
  `--disable_exceptions --disable_ml_ops --disable_rtti
  --enable_reduced_operator_type_support`, and convert the model to `.ort`
  offline so graph optimisation is baked in rather than run at load.
* **One or two threads.** More reserves stack and fragments the mobile
  allocator for no gain on a 30M encoder.
* **Arena shrinkage after every run** (`memory.enable_memory_arena_shrinkage`).
  Without it activation buffers linger in the pool, which is exactly how a
  process under a hard cap dies slowly.
* **Execution provider: start on CPU/XNNPACK, do not assume CoreML helps.**
  Extended graph optimisations fuse operators that CoreML and NNAPI do not
  recognise, and the graph then partitions into sub-graphs separated by
  device-copy overhead. For short inputs the fixed context-switch cost can
  exceed the compute saved. This must be measured per device, not assumed.

## 3. Quantization

**int8 dynamic, QDQ, S8S8.** Dynamic rather than static because attention is
sensitive to fixed activation ranges, and dynamic needs no calibration set.

int4 is tempting and not worth it here: block-wise int4 keeps cosine geometry
well (RMSE ~0.01–0.02 at block size 32, and normalisation cancels much of the
magnitude error), but mainstream mobile execution providers have no sub-int8
matmul kernels, so the size win comes with no speed win and real accuracy risk.

## 4. Tokenizer

HuggingFace's Rust tokenizers pull in protobuf and a regex engine — too heavy
for an extension. A hand-rolled WordPiece over a memory-mapped vocab is the
right shape here: the vocabulary is a static table, mmap defers the RAM until
tokens are actually looked up, and the keyboard already ships and parses large
static word lists, so this is a known quantity in this codebase.

## 5. Embedding text that is still being typed

This is the part with no equivalent in a server system, and it is where the
latency budget is won or lost.

* **Inference is cheap: 5–20ms** for a 30M int8 encoder on A17/A18 and on
  mid-range Android. A single forward pass, no autoregressive decode.
* **Do not embed on every keystroke.** Debounce 200–500ms, which is long enough
  to capture a finished thought and short enough to feel immediate; cap the
  invocation rate during fast typing so a burst cannot queue work.
* **Cache by normalised prefix.** Tracking a hash of the normalised string
  across keystrokes resolves a large share of repeats without touching the
  model — reported around 70%.
* Aura already has the right cadence for this: it samples every 3 seconds
  rather than per keystroke, so the existing sampler is the natural trigger and
  the debounce question is mostly already answered.

## 6. Personal rules without training — the founder's design

Three techniques that fit a frozen encoder and a handful of examples:

* **Tip-Adapter (cache model).** The user's examples become key/value matrices;
  a new message scores by exponentiated affinity against those keys, blended
  with the generic prediction by two constants. **No gradients at all**, scales
  smoothly to ~16 examples per class. This is the closest match to "personal
  rules through how we use the model".
* **LDA / Fisher projection.** Builds a personal decision surface maximising
  between-class separation over within-class spread. Reported as *especially*
  effective when samples are under fifteen words — which is precisely the short
  messages this product keeps failing on.
* **A bundled bank of generic negatives** is required, not optional: a personal
  boundary fitted only against a person's positives has nothing to push away
  from. Ratios matter and over-injecting negatives drags predictions toward
  tangential distractors, with degradation of 10–15% reported when the pool is
  uncurated.

Measured here already (2026-08-16, MiniLM, three synthetic personas): a personal
boundary from 3 examples stayed silent on 20/20 ordinary messages and caught the
person's own examples — but flagged about half of *other* people's problems, and
managed only 1/4 on passive aggression. So it is real for loud problems and does
not reach tone. Re-measure with Granite before believing any of it.

## 7. Calibration and thresholds

**Platt scaling overfits below ~100 calibration points**, and a user will have
three to ten. So:

* **Isotonic regression** for short-text score→probability mapping, which is
  non-parametric and drives mean bias to near zero.
* **Conformal prediction** where there is essentially no labelled data — it
  gives a coverage guarantee rather than a point estimate, which is the honest
  shape for "how sure are we, on three examples".
* Per-user thresholds set from conservative quantiles over verified-similar
  pairs, rather than a constant.

## 8. Pitfalls that specifically bite an extension

* **A keyboard extension cannot keep a warm inference context across
  suspensions.** Every appearance is potentially cold, so model load must be
  off the critical path and behind whatever the keyboard shows first. Aura
  already learned this for its lexicon and language model.
* **Extension↔host IPC has kilobyte-scale payload caps.** Only compact
  embeddings or scalars may cross; feature matrices may not.
* **Bundle size drives uninstalls** under low-storage pressure. A ~30MB model
  is a real product cost, not only an engineering one, and argues for
  differential updates (80–95% smaller than a full re-download) if the model
  ever ships more than once.
* **Embedding coordinates move when the model changes.** Any cached vector or
  stored prototype must be versioned against the model and invalidated on
  upgrade, or a user's personal rule silently starts meaning something else.

## 9. Measuring quality without collecting text

The privacy boundary forbids the usual feedback loop, and the classifier work of
2026-08-16 showed what happens without an honest evaluation: every internal
metric improved while real performance degraded. Available locally:

* confidence histograms in coarse buckets, compared across versions by KL
  divergence
* calibration agreement — claimed confidence versus observed outcomes
* latency percentiles, which surface a thermal or accelerator fault long before
  accuracy visibly moves

And the same discipline that just fixed the classifier applies: keep a held-out
set of **real** messages that never enters training, and gate on it.

## 10. Order of work

1. Export `granite-embedding-30m-english` to ONNX, quantize int8 dynamic,
   convert to `.ort`. Measure size and cosine agreement against the fp32 model.
2. **Re-run the Phase 0 measurements with Granite instead of MiniLM.** The
   earlier numbers — 84% vs 73% on ordinary-length text, 35% of short abuse —
   were MiniLM's. Nothing should be built on the assumption that Granite
   inherits them.
3. Minimal ONNX Runtime build; measure the actual binary and RSS on device
   using the memory probe already shipped.
4. Only then: Swift integration behind an instant-revert toggle.

Steps 1–3 are all measurement, and any of them can still kill this cheaply.

---

# Measurements (2026-08-16, macOS VM, CPU)

## Three corrections to the research, found by reading the model itself

The research summary was wrong on three points that would each have caused a
silent, wrong result:

* **Pooling is CLS, not mean** (`1_Pooling/config.json`:
  `pooling_mode_cls_token: true`). Reusing the MiniLM mean-pooling path would
  have measured a crippled Granite and concluded it was worse than it is.
* **384 dimensions, not 1024.**
* **512 max positions, not a 32K context.** `max_position_embeddings: 514`.
* Tokenizer is **RoBERTa BPE** (`vocab.json` + `merges.txt`), not WordPiece —
  §4 of this document assumed WordPiece and is wrong.

`model.onnx` ships in the repo, so no export step is needed.

## Granite beats MiniLM on the metric that matters

Same protocol as Phase 0: probe trained on messages over 45 characters, tested
on real short messages it never saw.

| encoder | short abuse caught at ZERO false alarms |
|---|---|
| MiniLM (mean pooled) | 34/122 — 28% |
| **Granite fp32 (CLS pooled)** | **55/122 — 45%** |

A 60% relative improvement at the same 384 dimensions. The founder's instinct
was right.

## Quantization is the blocker

| build | size | short abuse caught |
|---|---|---|
| fp32 | 121.3MB | **45%** |
| int8 dynamic | 30.6MB | 22% |
| int8 dynamic, per-channel | 30.7MB | 29% |
| uint8 dynamic, per-channel | 30.7MB | 33% |

Cosine agreement between fp32 and basic int8 is mean 0.895 / min 0.828, with all
200 sampled messages below 0.99 — and unlike a proxy metric this one was
confirmed downstream: **int8 halves the useful performance.** Per-channel and
unsigned weights recover part of it, and none of them reach fp32.

Single-message inference is **5.8ms** for 18 tokens on the VM's CPU, so latency
is not a concern at any of these sizes.

## The remaining lever: vocabulary pruning

The parameters are not where the size argument assumed:

    embeddings.word_embeddings.weight   19.3M   63.7% of the model
    entire transformer body             ~11M    36%

A 50,265-token multilingual-capable BPE vocabulary in a keyboard that handles
English. Pruning to roughly 12k tokens removes ~15M parameters, and the pruned
table can then stay in **fp16 while only the body is int8-quantized** — the
embedding table is looked up directly, so quantization error there goes straight
into the input representation, which is the likely cause of the collapse above.

Estimated: ~9MB embeddings (fp16) + ~11MB body (int8) = **~20MB, at close to
fp32 quality**. Smaller *and* better than the 30.7MB/33% measured. Not yet
attempted; it needs tokenizer remapping and ONNX initializer surgery.

## Where this leaves the case

Honest accounting, because the justification has moved since the branch opened:

* This buys **short messages**, which the founder has deprioritised.
* The classifier fix the same day already covers messages of ~40 characters and
  up at 5.7% false alarms and 83% recall.
* Best case here is catching under half of short abuse, for ~20-30MB, a new
  runtime, a tokenizer, a model conversion pipeline and its maintenance.

The engineering is tractable and the measurements are encouraging on their own
terms. Whether that payoff is worth the permanent cost is a product judgement,
and it belongs to the founder rather than to the momentum of the branch.

---

# Head to head against the FIXED classifier — and the verdict

The question that actually decides this branch: does a Granite probe beat the
Naive Bayes we now have, on ordinary-length messages? The 84%-vs-73% figure that
started the whole embedding line was MiniLM against the classifier BEFORE its
data was fixed, and the classifier has moved a long way since.

Fair comparison: the probe trains on exactly the rows Naive Bayes trains on
(train.jsonl, 255), both judged on the same holdouts at >= 40 characters, and
the probe's threshold chosen to MATCH Naive Bayes's real-message false-alarm
count — so this is recall at equal interruption cost.

| | risky caught | authored-neutral FP | REAL ordinary FP |
|---|---|---|---|
| **Naive Bayes (shipped)** | **83.3%** | **4.3%** | 5.7% |
| Granite fp32 (121MB) | 83.3% | 8.7% | 5.7% |
| Granite uint8 per-channel (30.7MB) | 72.2% | 4.3% | 5.7% |

**Granite does not beat it.** At fp32 — a size that cannot ship — it ties on
recall and is worse on authored neutrals. At the only size that could ship it is
eleven points worse on recall.

## Verdict: park it

On the main case it buys nothing. What it uniquely offers is:

* **short messages** — 45% at fp32, 33% quantized, against 0% today. Real, and
  deprioritised by the founder.
* **personalisation** — a per-user boundary over a frozen encoder is something
  Naive Bayes cannot do at all. Measured here on 2026-08-16 it was weak: from
  three examples it stayed silent on ordinary text and caught the person's own
  problem, but also flagged half of *other* people's problems and managed 1/4
  on passive aggression.

Neither justifies ~20-30MB plus an ONNX runtime, a BPE tokenizer, a vocabulary
pruning step and a conversion pipeline to maintain indefinitely.

## The lesson worth more than the branch

Fixing the training data moved real false alarms 20.0% -> 5.7%. Swapping in a
substantially better encoder on top of that gained **nothing**. The diet
mattered and the architecture did not — which is the same finding, twice in one
day, from opposite directions.

## What would reopen this

* Substantially more REAL training data, which would raise the ceiling for both
  and might favour the encoder differently.
* Personalisation becoming a priority, since it is the one capability Naive
  Bayes structurally cannot provide.
* Vocabulary pruning, if the ~20MB near-fp32 estimate holds — but that only
  matters once one of the two above is true, because fp32 Granite does not beat
  the incumbent on the main case anyway.

Caveats on the numbers: 36 risky and 35 real ordinary messages is small, the two
83.3% figures are both 30/36, and threshold matching on 2 false alarms out of 35
is coarse. The direction is clear; the decimal places are not.

---

# Does the encoder make PERSONALISATION better? No — it makes it worse.

The one capability Naive Bayes structurally cannot provide, so it is the last
reason to keep this alive. Measured properly this time: four personas with
distinct problems, a boundary fitted from each person's four examples against
the ordinary-text bank, then scored by AUC of **their** held-out messages
against **other people's problems**. 0.5 means not personal at all.

| persona | MiniLM | Granite |
|---|---|---|
| contempt at a partner | 0.92 | 0.98 |
| spiralling about work | 0.79 | 0.67 |
| passive aggression at family | 0.75 | 0.62 |
| drunk oversharing | 0.73 | 0.52 |
| **mean** | **0.80** | **0.70** |

Against ordinary text both score ~1.00, which is the easy half and not the
question.

**Two findings, and the second is the surprising one.**

1. **Personalisation is real.** 0.70–0.80 is well clear of chance. A boundary
   built from someone's own examples genuinely prefers their problem over other
   people's, which is something the shipped classifier cannot do at all — it has
   exactly one notion of what is worth catching, the same for everybody.

2. **The better encoder is worse at it.** MiniLM beats Granite 0.80 to 0.70,
   and on drunk oversharing Granite lands on 0.52 — chance. The model that wins
   the classification benchmark loses the personalisation one. Plausibly because
   Granite is retrieval-tuned with CLS pooling and collapses semantically
   adjacent emotional content that MiniLM's mean-pooled space keeps apart, but
   that is a hypothesis and not measured.

So "pick the best embedding model" is the wrong frame. **Classification quality
and persona discrimination are different properties and they do not move
together.** If personalisation is ever the goal, the encoder must be chosen by
measuring THAT, and on this evidence Granite would be the wrong pick despite
being the better classifier.

Passive aggression is the weakest persona for both (0.75 / 0.62), consistent
with every earlier measurement: subtle tone is out of reach regardless of model.

Caveats, which are serious: four personas, written by me, four examples each,
AUC over 48 pairs. This is a direction, not a number. The MiniLM-over-Granite
ordering held on three of four personas, which is what makes it worth recording.

---

# Personalisation under a real constraint: one example

Founder: "we cant expect the user to provide 8, or even 3". That constraint
turns out to select the best design rather than a degraded one.

## The matrix (4 personas, Tip-Adapter unless stated, MiniLM)

More examples do **not** help and actively hurt. Discrimination is flat from
k=2 to k=8 (0.79 → 0.79) while wrong-firing on other people's problems climbs
39% → 60%: more positives widen the boundary until it catches everyone's
troubles, not this person's.

**MiniLM survives int8 for this task** — 0.77–0.81 quantized against 0.77–0.80
at fp32. That is the gate Granite failed on classification, and it matters
because 23MB is shippable and 90MB is not.

**MiniLM beats Granite at every method and every k** (0.77–0.81 vs 0.71–0.78),
confirming that the better classifier is the worse personaliser.

**Method barely moves discrimination** (0.77–0.80 across logistic, centroid,
Tip-Adapter, LDA) but changes wrong-fire a lot; Tip-Adapter is best at low k and
uses no gradients at all, which is also the cheapest thing to run on a phone.

## The low-example regime, which is the one that matters

| what the user gave | DISCRIM | wrong-fire | catches their own |
|---|---|---|---|
| description only (k=0) | 0.66 | 17% | 29% |
| description + 1 example | 0.75 | 38% | 67% |
| description + 2 examples | 0.75 | 47% | 67% |
| **1 example, no description** | **0.81** | **21%** | 62% |
| 2 examples, no description | 0.78 | 38% | 79% |

**One example is the best configuration measured — better than eight.**

**And the description HURTS.** Adding it to one example costs 0.81 → 0.75 and
nearly doubles wrong-firing. It is meta-text: "when i get contemptuous with my
partner" is a different register from an actual message, and averaging it into
the prototype drags the boundary toward talking-about-the-problem rather than
having-the-problem. This is the same effect that made rule-text matching fail as
a classifier, showing up again in a different place. The description keeps its
other jobs — the nudge copy, the interview's signal suggestions — but it must
not be a prototype.

Description-only is not viable on its own: 0.66 discrimination, catching 29%.
So a user who pastes nothing cannot have a personal rule, and should fall back
to the generic detector.

## What this trades

The generic classifier catches ~83% of risky messages — of every kind, so a
person who only cares about contempt is also interrupted for their anxious
self-talk. A one-example personal boundary catches 62% of *their* problem and
21% of other people's. Less recall on their own, far fewer interruptions about
things they never asked to be watched for. That is the trade personalisation
exists to make.

## Design that follows

* **MiniLM int8, ~23MB**, not Granite.
* **Tip-Adapter**, no gradients, cheap.
* **Ask for ONE example**, and mean it — asking for more makes it worse.
* **Do not put the description in the prototype.**
* Fall back to the generic detector for anyone who pastes nothing.

## Caveats, unchanged and serious

Four personas, written by me, six held-out messages each. Every synthetic result
today has been optimistic when checked against real data — the short-message
result went 81% → 28% that way. These numbers say which design to build, not
how well it will work.

---

# Several rules at once — the unit is the RULE, not the user

Founder: a person should be able to watch for angry texting AND horny texting at
the same time, conjoined or disjoint, with an example for each. So "one example"
is a per-rule budget; a user with three concerns supplies three examples, one per
boundary, and never a pooled one. This also matches what the app already does —
`KeyboardConfig.derive` ORs every enabled rule together.

Four personas, one example each, thresholds set per rule at the strictest value
that fires on no ordinary message:

| rules | ordinary false alarms | their own caught | right rule quoted |
|---|---|---|---|
| 1 | 0% | 58% | 100% |
| 2 | 0% | 72% | 79% |
| 3 | 0% | 83% | 64% |
| 4 | 0% | 92% | **54%** |

**Stacking rules does not leak.** The obvious worry — N boundaries is N chances
to fire on an innocent message — did not happen: four rules unioned still fire on
zero ordinary messages. The boundaries are tight, and separate per-rule caches
avoid the widening that pooling examples caused.

**Recall is what multiple rules buy**: 58% → 92%. This is the strongest argument
for the whole feature.

## Attribution is the part that does not work

At four rules the top-scoring rule is the right one only 54% of the time. That
matters because the nudge speaks in the user's own words about the rule it
matched — a correct flag with the wrong reason reads as Aura misunderstanding
them, which is worse than saying less.

**Two attempted fixes, both measured, both failed:**

* **Require a margin over the runner-up.** Only lifts accuracy 52% → 64%, and
  collapses beyond that. The score gap does not indicate correctness, so
  "speak only when sure" has nothing to key on.
* **Warn when two rules are too similar.** Similarity does not predict
  confusion. The least similar pair scored 100%, the most similar pair 83%, and
  another equally similar pair 58%. Every example sits at 0.87–0.95 from every
  other — short emotional messages are crowded together — so which is nearest is
  noisy in a way we cannot detect in advance.

**So: do not claim which rule matched.** The firing decision is good and the
attribution is not, and the honest design says only what it knows. The nudge copy
must be true whichever rule fired. Convenient: `derive` already takes the FIRST
enabled rule's `botMessage` rather than a matched one, so today's behaviour is
accidentally correct and should be made deliberate.

Worth revisiting if a user ever gives more than one example per rule, since
attribution is the one place where more examples per rule would plausibly help —
the opposite of the firing decision, where more examples hurt.

---

# Measured against the founder's OWN messages — and it changes the verdict

He supplied 42 of his real, current, ordinary messages. Median 129 characters,
and emotionally substantial: health, family friction, apologies, boundaries,
genuine conflict. Nothing like the 2011 SMS corpus every earlier number leaned
on.

## The shipped classifier passes

**0 of 41 false alarms** at the shipped 0.78 threshold, against 5.7% on the SMS
corpus. First validation the classifier fix has had on representative data, and
it is the one that counts. Caveat: his highest-scoring message reached 0.757
against a 0.78 threshold, so it is 0% without much margin.

## Personalisation, honestly measured, does not currently earn its place

| rules | personal boundary alone | personal AND generic | risky caught |
|---|---|---|---|
| 1 | interrupts **17%** of his messages | 0% | 74% → 65% |
| 2 | interrupts **21%** | 0% | 84% → 72% |
| 3 | interrupts **30%** | 0% | 90% → 76% |
| *generic classifier alone* | — | **0%** | **83%** |

Read plainly:

* **Alone it is unusable.** One rule interrupts 17% of his normal texting. The
  cause is visible in the data — his ordinary messages ARE emotionally intense,
  so a boundary tuned to emotional charge fires on his ordinary life. No
  synthetic corpus could have shown this.
* **ANDed with the generic classifier it is safe but pointless.** False alarms
  drop to 0%, matching the generic classifier, and recall drops BELOW it: 76%
  against 83%. The personal rule only ever subtracts.

So on the evidence available, personalisation costs recall and buys nothing. It
does not reduce false alarms, because the generic classifier already sits at 0%
on this user.

## Why this is not yet a final answer

The benefit personalisation is supposed to deliver is invisible to this test.
Its value is in NOT interrupting for heated messages the user does not care
about — and every "risky" message here comes from the corpus, which does not
know which kinds this person cares about. To show a benefit we need the one set
nobody has: **messages that are genuinely heated but that he would NOT want
flagged.**

Without that, the honest position is:

* the generic classifier is the better product today, on his own data
* personalisation is unproven and currently negative
* the missing measurement is cheap and specific, and until it exists this
  should not be built

## The methodological point, now demonstrated four times

| claimed on data we wrote | measured on genuine data |
|---|---|
| 81% of short abuse caught | 28% |
| 0% ordinary messages interrupted | 48% |
| 270 authored seeds improve the model | false alarms got worse |
| personalisation is clearly valuable | costs recall, buys nothing |

Every time. Authored data flatters whatever it is asked to evaluate.
