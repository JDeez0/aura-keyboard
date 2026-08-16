# Judging short messages with an embedding model — research and plan

**Branch:** `feat/embedding-classifier`
**Date:** 2026-08-16
**Status:** research done, plan agreed in outline, Phase 0 not yet run.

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
`scratchpad/embed-research.md` and the LFM2.5 feasibility report in this session's
`tool-results/`. Key citations: Liquid AI model card and release notes; Hugging
Face `sentence-transformers/all-MiniLM-L6-v2`; `github.com/MinishLab/model2vec`;
KeyboardKit memory-management documentation; `github.com/nicksavarese/allora-ios`;
FUTO android-keyboard architecture documentation.
