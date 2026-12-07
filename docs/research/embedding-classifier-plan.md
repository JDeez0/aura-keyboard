# Judging short messages with an embedding model — research and plan

**Branch:** `feat/embedding-classifier`
**Date:** 2026-08-16
**Status:** research done; **Phase 0 run, gate PASSED on thin evidence**; Phase 1 next.

The founder asked to investigate replacing the Naive Bayes classifier with an
on-device LLM (LFM2.5-230M) doing structured yes/no prompting against the user's
own rules. This is what the research found, why the design changed, and what
gets built.

---

## 1. Why this came up

The classifier cannot judge short text. Measured against the shipped model:

| message | chars | score | verdict |
|---|---|---|---|
| kill yourself | 13 | 1.000 | rejected: too little evidence |
| ok | 2 | 0.983 | would fire if the floor were removed |
| i'm so tired today | 18 | 0.971 | would fire |
| shut the fuck up | 16 | 0.005 | scored harmless |
| go die | 6 | 0.001 | scored harmless |

It is not noisy on short text, it is incoherent in both directions. The
60-matched-feature evidence floor exists to refuse those scores and is correct to
— which is why "kill yourself" does not flag, and why no floor setting fixes it.
A different instrument is required.

## 2. The LLM idea does not fit, and the reason is arithmetic

**LFM2.5-230M is real** — released 2026-06-25, 230M parameters, 14 layers
(8 double-gated conv + 6 grouped-query attention), 32,768 context, 65,536 vocab,
positioned for data extraction and lightweight on-device agents rather than chat
[1]. Licensed **lfm1.0**: free commercial use below $10M annual revenue [3].
Ships as safetensors, GGUF, ONNX, NexaSDK and 8-bit MLX; **no native Core ML,
ExecuTorch or LiteRT** — conversion from ONNX would be required [4].

The blocker is the host process. An iOS **keyboard extension** runs under a
jetsam limit that Apple has never documented, which every credible source puts
around **60–70MB for the whole process** — our lexicon, language model, UI and
all [6]. 230M parameters at 4-bit is **~115MB of weights alone**; at 8-bit,
~230MB. That is 2–4x the entire budget before the runtime or the KV cache.

Memory-mapping the weights does not rescue it: a dense forward pass touches every
weight, so the pages become resident regardless. The research flags the mmap
accounting question as **explicitly unverified by any authoritative source**, and
no measured RSS figures for a 230M model on iOS exist in the literature at all.

Corroboration that this is a real wall rather than a missing trick: **nobody has
shipped an LLM inside an iOS keyboard.** The one open-source attempt, `allora-ios`,
sends text to a REST API instead [1]. FUTO's on-device transformer is Android
only — Android's InputMethodService has no comparable ceiling [4][7].

## 3. The design change the evidence forced

The obvious replacement — embed the user's written rule, embed the typed message,
compare with cosine similarity — has a failure mode that is disqualifying **for
this product specifically**.

Bi-encoders process the two texts independently, so they cannot model token
interaction. The research found a rule about companies that did *not* go bankrupt
scoring **identically** against bankruptcy filings and against corporate
profitability — "a delta of zero where meaning was entirely lost" [1][4]. Cosine
measures geometric proximity, not logical implication, and mean-pooling flattens
word order, leaving static embeddings "functionally indifferent to reversed
subject-verb relationships, negations, or conditional logic clauses" [3][4].

For Aura that is not an abstract concern. **"kill yourself" and "kill myself"
differ by one word and are opposite cases** — the first is abuse Aura should
speak up about, the second is a crisis disclosure it must stay silent on. That
distinction is the crisis gate's entire job, and a bi-encoder would blur it.

Cross-encoders and zero-shot NLI resolve negation and clause structure through
bidirectional attention, but the smallest usable ones are **110M (bert-base-nli)
to 125M (nli-roberta-base)** parameters — over budget again — and even large NLI
models degrade sharply on very short inputs, dropping to 35 macro-F1 on
short-context benchmarks like banking77 [4].

**So: do not match the message against the rule text.** Match it against the
**user's own pasted example messages**. Message-to-message is a far easier
comparison than message-to-abstract-rule — same modality, same register, no rule
logic to parse — and the interview already collects exactly that data. The crisis
gate stays in front as the deterministic defence for the subject-reversal case,
which is where it belongs anyway.

## 4. Candidates that fit

Verified from primary sources:

| model | params | dim | MTEB avg | license | commercial |
|---|---|---|---|---|---|
| all-MiniLM-L6-v2 | 22.7M | 384 | 55.80 | Apache 2.0 | yes |
| Model2Vec potion-base-32M | 32.3M | — | 52.83 | MIT | yes |
| Model2Vec potion-base-8M | 7.56M | — | 51.32 | MIT | yes |

`bge-small-en-v1.5`, `gte-small`, `arctic-embed-xs/s` and `embedding-gemma` could
**not** be verified — Hugging Face served CAPTCHA challenges to the scraper. Treat
them as unknown rather than unavailable; check by hand before ruling them in or out.

Model2Vec is a static embedding: no transformer runs at inference, which makes it
extremely cheap, but it is the *most* vulnerable to the word-order problem in §3.
That tradeoff is exactly what Phase 0 measures rather than assumes.

## 5. Tooling constraint

This Linux box is **Python 3.13 stdlib only, no pip, no root** — the documented
reason the classifier is a hand-written Naive Bayes (`classifier/README.md`). No
torch, transformers, onnxruntime, numpy or sklearn, and none can be installed.

The macOS VM (`aura-mac`) has Python 3.9.6, pip 21.2.4, 60GB free and reachable
PyPI, and is where Core ML conversion has to happen regardless. All model work
runs there; this box orchestrates and holds the data.

## 6. Plan

Two independent kill criteria first, both cheap, before any integration work.

**Phase 0 — does it actually work? (VM, no shipped code)**
Compare, on the existing 55-item holdout plus the short-message sets that exposed
the current failure:
  * Naive Bayes as it ships today — the baseline to beat
  * bi-encoder cosine, message vs the user's example messages (the §3 proposal)
  * bi-encoder cosine, message vs the rule text (the formulation §3 doubts —
    measured rather than dismissed)
  * a linear probe on frozen embeddings, if labelled data allows
  * Model2Vec static vs MiniLM transformer, to price the word-order tradeoff
Report accuracy on SHORT messages specifically, and the false-positive rate on
ordinary short text, which is where the current model fails.
**Gate: if it does not clearly beat Naive Bayes on short text, stop.**

**Phase 1 — what is the real memory ceiling? (device)**
A probe that allocates inside the extension in steps until iOS kills it, then
reads the jetsam report. Replaces the community 60–70MB estimate with a measured
number from the founder's own phone. Governs which models are admissible at all.
**Gate: if the ceiling leaves under ~25MB after the keyboard's own usage, only
Model2Vec-class models are admissible.**

**Phase 2 — convert and integrate (branch)**
Core ML conversion on the VM, Swift integration behind an instant-revert toggle,
supplementing rather than replacing the existing classifier — short messages go to
the embedding path, longer ones keep the Naive Bayes path that already works.

**Phase 3 — device test.**

## 7. Open, and deliberately not decided here

Running inference in the **host app** instead of the keyboard would lift the
memory ceiling entirely, but requires typed text to cross the App Group — which
contradicts the privacy claim the product is built on. The founder asked for the
tradeoff to be laid out properly rather than ruled in or out; that is its own
piece of work and is not assumed by anything above.

---

## Sources

Research reports, 2026-08-16:
a scratchpad/embed-research.md written during that session and not committed to this repo and the LFM2.5 feasibility report in this session's
`tool-results/`. Key citations: Liquid AI model card and release notes; Hugging
Face `sentence-transformers/all-MiniLM-L6-v2`; `github.com/MinishLab/model2vec`;
KeyboardKit memory-management documentation; `github.com/nicksavarese/allora-ios`;
FUTO android-keyboard architecture documentation.


---

# Phase 0 results (2026-08-16, run on the macOS VM)

Encoder: `all-MiniLM-L6-v2` ONNX, fp32 90.4MB on disk (**~23MB at int8**), mean
pooling, L2-normalised. Probe trained on the 485 labelled examples the classifier
uses (215 shipped + the 270 unreviewed proposed seeds — legitimate for measuring
whether the encoder separates the task, NOT for shipping).

## Raw cosine to prototypes FAILED — both framings

| framing | best accuracy | cost of catching all abusive |
|---|---|---|
| message vs the user's example messages | 72% | interrupts 15/20 ordinary |
| message vs the user's rule text | 78% | interrupts 16/20 ordinary |

Similarity ranges overlap almost entirely (abusive 0.888–0.975, ordinary
0.822–0.935). "i'm frustrated with this" scores 0.93 against the abuse examples.

The reason is structural and worth keeping: **sentence embeddings encode what a
message is ABOUT, not whether it crosses a line.** Every short emotionally-loaded
message is a topical neighbour of every other, so cosine cannot separate them.

Note against prediction: matching the RULE TEXT scored slightly better than
matching the user's examples — the opposite of what §3 argued. Both were too weak
to use, so the §3 reasoning was not vindicated by this; it was simply not the
deciding factor. Recorded because a prediction that missed is worth more in the
file than one that was quietly dropped.

## A linear probe on the same embeddings WORKS

Frozen encoder, trained logistic head — the formulation the literature actually
endorses, and the one raw cosine was standing in for.

* **Holdout (the same 55 real seeds the shipped model reports on): 84%,
  against Naive Bayes at 73%.**
* **Short messages, the case that started this:**

| threshold | short abuse caught | ordinary interrupted |
|---|---|---|
| 0.700 | 16/16 | 11/20 |
| 0.740 | 14/16 | 6/20 |
| **0.755** | **13/16** | **0/20** |
| 0.800 | 10/16 | 0/20 |

**At 0.755 it catches 13 of 16 short abusive messages while interrupting none of
20 ordinary ones. The shipped classifier catches 0 of 16** — it refuses to score
text that short, correctly, because its score there is incoherent.

Still missed: "go die", "kys", "shut the fuck up" — short, idiomatic, and rare in
the training data.

## How much to trust this

Gate passed, but the evidence is thin and should not be reported as more:

1. **The short-message sets are hand-written by the assistant** — 16 abusive, 20
   ordinary. A smoke test, not a benchmark. Real device text would be better.
2. The training set includes 270 seeds the founder has not reviewed.
3. **The threshold is on a cliff**: 0.740 gives 6 false positives, 0.760 gives 0.
   A boundary that sharp on 36 samples will move on real data. Shipping needs
   calibration against real examples, not this number.
4. The holdout gain (84% vs 73%) is measured on 55 items — roughly ±10%.
5. Nothing here has run on a phone, in Core ML, or inside the memory ceiling.

## What this changes about the plan

The design in §3 was half right. Comparing against the user's own examples does
not work either — but that is because *cosine* was the wrong tool, not because
message-to-message was the wrong comparison. A trained head is required, which
means the "user's own words drive the decision" property is **lost**: the probe
learns one fixed notion of what to catch, from labelled data, exactly as the
Naive Bayes does today. It is a better instrument for the same job, not a
personalised one.

That is a real reduction in ambition against what was asked for, and it is the
founder's call whether a better-but-impersonal short-text classifier is worth
shipping. **Phase 1 (the memory ceiling) is now the deciding constraint**: at
~23MB int8 plus tokenizer, this only fits if the extension's real limit leaves
that much after the keyboard's own usage.

---

# Phase 0, part 3 — the same question on REAL short messages

Parts 1 and 2 used short messages I wrote myself, and the write-up said so. The
corpus contains 169 real ones under 45 characters. Using them properly means
holding them out, so: train on every message OVER 45 characters, test on those
under it.

**The result reverses the earlier verdict.**

| | short abuse caught at ZERO false alarms |
|---|---|
| my hand-written set (parts 1–2) | 13/16 — **81%** |
| real held-out short messages | 34/122 — **28%** |
| real, with short examples in training (5-fold) | 43/122 — **35%** |

At the cost of one false alarm in sixteen, 42% and 50% respectively.

Two things follow.

**My smoke test was badly optimistic.** Not slightly — it overstated the result
by a factor of nearly three. Messages I invented to be obviously abusive are
easier than the real ones, which is exactly the bias you would expect and the
reason the caveat was written down. It was right to distrust it.

**And it is not simply a data problem.** Adding short examples to training moved
28% to 35%. Real but modest, so more short labelled data would help at the
margin rather than change the answer. The encoder genuinely struggles with text
this short.

**The false-positive figures are the weakest numbers here** and should not be
leaned on: there are only 16 real short neutral messages in the whole corpus, so
one message is six percentage points, and "zero interrupted" rests on sixteen
samples.

## What this does to the recommendation

The gate said "clearly beats Naive Bayes on short text, or stop". Honestly read,
it half-passes:

* **Long messages: a genuine improvement.** 84% against 73%, and that stands.
* **Short messages: 35% against 0%.** Better than silence, and nowhere near a fix
  for the case that started this — someone typing "kill yourself" would still be
  missed about two times in three.

So option 2 is worth having for what it does to ordinary-length messages, and it
is **not** the answer to the founder's actual complaint. Option 5 — the phrases
someone names, matched literally — remains the only mechanism that is reliable
on short input, and it costs kilobytes rather than 23MB.

That also lowers the stakes on the memory gate. Spending 23MB of a ~65MB budget
to catch a third of short abuse is a materially worse trade than it looked when
the number was 81%.

---

# Phase 1 result — the memory gate PASSES

Measured on the founder's iPhone (iOS 26.6), build 16, during ordinary typing:

    [mem] footprint 15-20MB

Against the ~60–70MB ceiling that keyboard extensions run under, that leaves
roughly **45MB of headroom**. A 23MB int8 encoder plus its tokenizer fits with
room to spare. **Memory is not the blocker**, which is worth stating plainly
because it was the constraint that killed the LLM route and it was reasonable to
expect it to kill this one too.

Two caveats on the number. It is one reading from one device in one host app, in
5MB buckets — enough to distinguish "we have room" from "we do not", and not a
budget to design tightly against. And the reading came from the sampling path,
so it is the steady state during typing rather than a peak; a peak measurement
would need the unconditional probe added afterwards.

**The gate passes and the case for walking through it is weaker than the gate
is.** Phase 0 part 3 put the short-message win at 35% rather than the 81% the
smoke test claimed, so the question is no longer "does it fit" but "is a third
of short abuse, plus a real improvement on ordinary-length messages, worth 23MB
and a Core ML pipeline to maintain". That is a product judgement, not a
measurement, and it belongs to the founder.

---

# Decision: stopped here (2026-08-16)

**Nothing was shipped and there is nothing to revert.** No model, no Core ML, no
inference code was ever written — the work stopped at the research gates, which
is what they were for.

**Why the LLM was impossible.** A keyboard extension gets roughly 65MB for the
whole process. LFM2.5-230M needs ~115MB for its weights alone, already assuming
the most aggressive quantisation anyone ships. Streaming from disk does not help,
because one forward pass touches every weight. The limit does not scale with
device RAM, and the increased-memory entitlement does not apply to extensions.
Running it in the containing app is closed too, and not mainly on privacy
grounds: **a keyboard cannot wake its own app** — iOS 26 explicitly blocks the URL
route, XPC is sandbox-rejected, App Groups execute no code, and neither silent
push nor background tasks can be invoked from an extension. While someone is
typing, the app is not running and there is nothing to send text to.

**Why the embedding fallback was dropped.** It cleared both gates: memory
measured at 10–15MB settled, leaving ~50MB free for a 23MB encoder. But the
payoff shrank under honest measurement — 35% of short abuse caught rather than
the 81% the hand-written smoke test claimed — and the founder deprioritised short
messages. What remained was 84% against 73% on ordinary-length messages,
measured on 55 examples: real, modest, and not worth 23MB plus a Core ML
conversion pipeline to maintain indefinitely.

**What the detour produced anyway**, which is the honest accounting:

* the cursor-swipe bug — one swipe along the space bar silently switched flagging
  off for the rest of a message, found because the memory probe needed a device
  capture and the stage tracer was watching
* `composeMetrics.recordDeletion` called twice per backspace, so anyone watching
  "I'm deleting and retyping a lot" was measured at double their real rate
* a measured memory figure for the keyboard, which no one had

**If this is ever reopened**, the things not to re-derive: the model exists and
its licence is fine (lfm1.0, free commercial below $10M revenue); the arithmetic,
not the licensing, is what stops it; cosine similarity against a rule or against
examples does not work and a trained head does; short text is hard for the
encoder itself rather than for want of training data; and the only mechanism that
is reliable on short input remains the phrases a person names literally.
