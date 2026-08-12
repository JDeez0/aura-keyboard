# SOTA autocorrect — how Gboard/iOS/SwiftKey/FUTO do it, and Aura's roadmap

Primary-source research (2026-08-12). Sources read in full: Ouyang et al. 2017
(Gboard FST decoder, arXiv:1704.03987), Sivek & Riley 2022 (Gboard spatial model,
arXiv:2209.11311), Gboard 2024 neural-search-space (arXiv:2410.15575), Vertanen
2015 VelociTap, Apple iOS 17 transformer (jackcook.com teardown), FUTO llama.cpp
keyboard. **[V]** = verified in a primary source; **[I]** = inferred synthesis.

## 0. THE #1 FIX — replace the two-regime guard with a frequency-scaled additive penalty

**Gboard does NOT use a two-regime guard.** It scores every candidate on
`SM + LM` (spatial + language log-probs) with NO "is-it-a-real-word" gate in the
objective, then adds — additively — "**an additional cost for correcting away
from an already valid word**" (Ouyang 2017 §4.1, verbatim [V]). That cost is
*finite and tunable*, not a hard block. It also scores the literal with a
**character-level model** so OOV literals get a real probability and can be
*ranked* against corrections rather than gated.

Consequence: a rare valid word ("mire", rank ~38k) gets a *small* guard, so a
common neighbor one adjacent key away ("more", rank 34; `LM(more)−LM(mire) ≈
log(freq ratio) ≈ +6–7 nats`) wins and the correction fires. A common word
("the") gets a *huge* guard and is never flipped. **Aura's near-inviolable
real-word guard is the wrong SHAPE — it must become a frequency-scaled additive
term.** Highest impact-for-effort item.

### Reformulation for Aura [I]
Lower cost = better. Literal `L`, best correction `c`. **Autocorrect to `c` iff:**
```
cost(c) + M + G(L) < cost(L)
G(L) = γ · max(0, logP_uni(L) − logP_floor)
```
- `M` = fixed autocorrect margin (global aggressiveness; Gboard's "some margin").
- `G(L)` = valid-word guard scaled by the literal's unigram commonness. OOV literal
  → `logP_uni(L) ≈ logP_floor` → `G≈0` → corrects freely (= old regime A). "mire"
  → small G. "the" → huge G → protected. Two tunables (`γ`, `logP_floor`) replace
  the binary switch.
- Score OOV literals with a **character LM** so `cost(L)` is finite/comparable
  even when `L ∉ lexicon` (Ouyang §4.1). A 4–6-gram char LM over the corpus.
- This also makes distance-2 corrections ("wirb"→"with") *eligible to fire*: the
  decision is now a uniform margin test and `G(wirb)≈0`.
- SOTA avoids over-correcting common words with the *same* term — monotonic in
  frequency, does both jobs. Tune under a HARD "valid-word breakage ≤ ~0.5–1%"
  constraint (this is why an unconstrained F-score optimizer over-corrects —
  encode it as a constraint).

## 1. Decoding architecture (FST lattice) [V]
Gboard composes `C ∘ L ∘ G`: C = bi-key context transducer; L = key→word lexicon
with OPTIONAL space arcs (→ fixes missing/extra spaces + multi-word), optional
apostrophe/repeat arcs; G = low-order n-gram over a HAND-CURATED ~64k–200k vocab
(curation quality > raw size; strip misspellings so it never suggests "gogle").
Decoding = beam search pruned on `LM + spatial` combined. Edits are **FST arcs
with their own penalty weights** (substitution = spatial dist; deletion = skip a
lexicon arc; insertion = consume a tap in a self-loop) — NOT a fixed
edit-distance cap. Aura's maxDistance 1/2 bucketing is a shortcut a weighted-edit
beam search subsumes. Budget: visible feedback ≤20ms, LM ≤5–10MB, on-device.
Post-correction gave the big win: tap WER 6.31%→5.78% (FST) →5.07% (+post-corr).

## 2. Spatial model — drop-in upgrade [V, Sivek & Riley 2022 eqs 2–3]
```
per-tap cost = min( (Δx² + Δy²) / (2σ²) , substitution_cost )
Δx = (x − x̂)/key_width      Δy = (y − ŷ)/key_height   # normalized to KEY units
```
σ layout-independent; Gboard baseline **σ=0.55**, per-language tuned **0.40–0.50**.
Insert/delete/transpose = fixed empirical costs. Replaces Aura's edit-distance
proxy. Per-user touch-offset personalization (7 clusters, 250–800 recent taps,
decay ~0.15) is a real gain — most users don't center taps on key centers.

## 3. Neural rescoring on device [V]
- **Apple iOS 17**: GPT-2-style transformer, ~34M params, hidden 512, 6 blocks,
  ~15k BPE vocab (79 contractions, cap token, 100 emoji), Core ML on CPU+ANE,
  sentence-level, per-user. (jackcook.com/2023/09/08/predictive-text.html)
- **FUTO**: GGUF transformer via llama.cpp + Patricia-trie n-gram, merged. Wraps
  the literal in `<XBU>/<XBC>/<XEC>` tokens, emits correction via top-k.
  KV-cache fast-forward reuses context between keystrokes (the latency trick).
  Two knobs: Transformer-LM strength + Autocorrect threshold.
- **Gboard 2024**: replaces the n-gram G with a 1-layer LSTM (30k vocab, 96 embed,
  670 hidden, **6.4M params**, FL+DP) converted to FST arcs at runtime; OOV→unigram
  fallback. Arc pruning e^-12..e^-15 cuts 30k→1–5k candidates. Cost: WMR −0.26–1.19%
  for +17–28% latency.
- **Realistic Aura recipe [I]**: n-best rescorer first — keep beam candidate gen,
  rescore top ~20–50 with a ~6–35M int8 model (Core ML/ANE or GGML) **at commit
  time** (space/punct — tens of ms available), KV-cache across keystrokes. Build-
  vs-buy decision point: evaluate Core ML + a small distilled LM before hand-roll.

## 4. Parameters that matter + tuning [V]
`λ` (LM weight — dominant knob), `σ` (0.40–0.55), substitution-cost cap, ins/del
penalties, **separate smaller space-insertion penalty**, autocorrect margin `M`,
valid-word guard `γ`, OOV penalty, beam width. Tune with derivative-free optimizer
(Nelder-Mead/coordinate descent, VelociTap-style) or small grid on a labeled dev
set of (literal/taps, intended word, context), maximizing correction F-score
**subject to valid-word breakage ≤0.5–1%**. Production metric = **WMR** (Words-
Modified Ratio) + WPM via online A/B. Lexicon ~64k–200k curated; 82k is fine —
curation quality matters more. OOV/names/morphology handled by dynamic models +
char LM, not a bigger static list.

## 5. What else separates SOTA [V]
1. **Post-correction** — revise an already-committed word within a short temporal
   window at high confidence ("food luck"→"good luck"). Biggest FST-paper win.
   Aura commits hard today.
2. **Personalization** — user n-gram + contacts via on-the-fly rescoring/biasing.
3. **Spatial personalization** — per-user key-center offsets, on-device.
4. **Context beyond previous word** — ≥4-gram or neural full-left-context.
5. **Space inference** — optional-space arcs + separate space penalty.
6. **Capitalization/punctuation** as learned vocab features.
7. **Curated, domain-matched corpus** (cross-entropy-difference selection).

## RANKED ROADMAP FOR AURA
**Tier 1 (now, days):**
1. Replace two-regime guard with additive frequency-scaled `G(L)` + margin `M`.
   Fixes mire→more and distance-2 firing.
2. Add a 4–6-gram character LM to score OOV literals + define `logP_floor`.
3. Make distance-2 candidates eligible to autocorrect (falls out of #1).
4. Labeled dev set + tune {λ, σ, M, γ} under hard valid-word-breakage constraint;
   instrument a WMR-like metric.

**Tier 2 (weeks):** normalized-Gaussian spatial (eqs 2–3, §2); trigram+ context;
personalization (user n-gram + contacts, decay); space inference.

**Tier 3 (months, SOTA frontier):** post-correction (temporal-window revise);
neural n-best rescorer (~6–35M int8, Core ML/ANE or GGML, commit-time, KV-cache) —
the build-vs-buy point; full FST lattice only if going all-in (rescorer captures
most of the quality for a fraction of the effort).

Sources: arXiv:1704.03987, 2209.11311, 2410.15575; VelociTap
(keithv.com/pub/velocitap/velocitap.pdf); jackcook.com iOS-17 teardown;
FUTO DeepWiki (deepwiki.com/futo-org/android-keyboard); research.google
Machine-Intelligence-Behind-Gboard.
