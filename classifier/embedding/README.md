# The embedding hostility model

A fine-tuned MiniLM-L6 that produces `FlagRule.SignalKind.hostility` — the one
scalar the rule language needs from machine learning.

**Status: measured end-to-end in PyTorch, exports to Core ML, NOT yet verified
on a device.** See "What is not done" below before believing any of it.

## Numbers (held-out 20%, deterministic sha256 split)

| | shipped Naive Bayes | this model |
|---|---|---|
| AUC hostility vs affection | 0.530 | **0.976** |
| AUC our regret-risk seeds vs affection | — | **0.935** |
| catch of real hostility @5% budget | 22.3% | **86.9%** |
| false alarm on real warm messages | 15.5% | **3.7%** |

Artefact: **16.38 MB** int8 Core ML package, 64-token fixed shape, 14,288-token
vocabulary. The keyboard sits at 10–15MB settled against a ~70MB ceiling
(`MemoryFootprint.swift`), so this fits with room to spare.

## Pipeline

```
build_benchmark.py   real held-out eval sets (rater-agreement filtered,
                     second-person only) -- the thing the repo's own eval
                     sets could not do: see 0 warm messages in 50
build_corpus.py      18,197-message training corpus, warm text as a
                     first-class negative
train_hostility.py   fine-tune MiniLM-L6 -> one scalar
prune_vocab.py       30,522 -> 14,288 tokens. 22.7M -> 16.5M params at NO
                     quality cost (AUC on our concept went 0.928 -> 0.935)
export_coreml.py     -> Hostility_int8.mlpackage (16.38 MB)
check_parity.py      hand-written forward vs transformers: max diff 5.4e-07
emit_artifacts.py    vocabulary + calibration table for the Swift side
report.py curve.py   matched-operating-point comparison against every
                     alternative that was tried
```

## Why the forward pass is written out by hand in export_coreml.py

Two reasons, both learned the hard way. `transformers`' own forward does shape
arithmetic the Core ML tracer cannot fold into constants — it emits an
`aten::Int` on a tensor and the converter dies. And its layer signatures change
between library versions, so a working export silently breaks on upgrade.

Writing the six layers out explicitly means the exported graph is exactly what
we think it is, and it doubles as the specification a Swift port would follow.
`check_parity.py` proves it matches the reference to 5.4e-07 over 2,142
held-out messages.

## What is not done

1. **No WordPiece tokenizer exists in Swift.** This is the real integration
   blocker, not memory. `hostility_vocab.json` ships the pruned vocabulary and
   the flags a port must honour (lowercase, strip accents, greedy longest-match
   subwording, 100-char word cap). Roughly 200 lines, fully specified, and it
   must be byte-exact or the model sees different tokens than it was trained
   on — the same class of drift that produced KNOWN-1.
2. **Nothing has run on a device.** Numerical parity of the *Core ML* graph,
   real peak footprint, and whether the graph stays resident on the ANE all
   need a Mac and an iPhone.
3. **The concept is still a proxy.** This model is trained on toxicity and
   Reddit affect, which is 31–37% profanity, while real regret-risk is 1.7%.
   It is much better than what ships today and it is not the target concept.
   See issues #240, #243, #245.
4. **`sms_ordinary` is 2011 Singaporean/UK SMS**, so every "% of ordinary
   messages flagged" figure is against the wrong population (#239).

## Licensing

`all-MiniLM-L6-v2` apache-2.0 · GoEmotions apache-2.0 · Civil Comments CC0.
All clear for commercial use. Full audit in issue #239.
