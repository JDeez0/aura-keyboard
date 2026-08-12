# Autocorrect foundations + implementation roadmap (2026-08-11)

First research pass for #206 (autocorrect quality). Establishes the classical/proven
foundation — noisy-channel decoding, spatial+LM fusion, edit-distance craft, policy,
personalization, evaluation. A second pass (`autocorrect-frontier-2026.md`) covers the
newest neural/on-device-LLM techniques. Tags: VERIFIED = primary source read · REPORTED
= established secondary · INFERENCE.

## The core model (the big lever)

Every serious keyboard decodes with the noisy-channel decomposition (VERIFIED across
Goodman IUI'02, Bi & Zhai UIST'13, VelociTap CHI'15, Gboard arXiv:1704.03987):

```
w* = argmax_w  P(w|context) · P(taps|w)
   = argmin_w  [ −log P(taps|w)  +  λ·(−log P(w|context)) ]
```

The spatial term is a sum of per-tap Gaussian log-likelihoods; the LM term is an n-gram
log-prob. No ML runtime needed. **Aura's word corrector currently ignores the spatial
term** — it decides on the resulting letters, throwing away where the finger landed,
even though `TouchDecoder` already computes exactly that evidence. This is the #1 gap.

**Per-tap Gaussian — Bi & Zhai Bayesian Touch Distance (UIST 2013, VERIFIED):**
```
BTD₂(s,t) = ½[ (sx−cx)²/(αx·d² + σax²) + (sy−cy)²/(αy·d² + σay²) ]
          + ½ ln(αx·d² + σax²) + ½ ln(αy·d² + σay²)
```
Variance grows with key size²: `σ² = α·W² + σ_a²` (size-relative precision + a
size-independent finger-noise floor that dominates for small keys). Measured constants
(mm): αx=0.0075, σax²=1.68, αy=0.0108, σay²=1.33. Bayesian-touch cut error 70% vs
nearest-visual-key. The ½ln normalization term makes it a proper likelihood — keep it.

**Fusion recipe (INFERENCE from the four papers):** buffer raw `(x,y)` per keystroke for
the current word; at commit, for each candidate `w` within a coarse edit bound:
```
spatial(w) = Σ BTD₂(tap_i, key(letter_i)) + delPenalty·(missing) + insPenalty·(extra) + transpCost
cost(w)    = spatial(w) + λ·(−log P(w|context)) + literalGuard(w)
```
Pick argmin. VelociTap's algorithm at small scale — no OpenFst needed; deletion = skip a
trie edge for a penalty, insertion = consume a tap without advancing. Whole-sentence
decoding barely beats a **5-character window** (VERIFIED VelociTap), so correcting the
current word captures most value.

**The decisive number (VERIFIED VelociTap):** spatial+LM decoder 4.7% CER vs nearest-key
20.2% CER — a ~4× gap. That gap is the entire prize.

**Don't-corrupt-a-valid-word cost (VERIFIED Gboard §4.1):** score the literal with a
char model so an OOV literal competes, and add an extra cost for correcting away from an
already-valid word ("you're far" ⇏ "you're fat"). This `literalGuard` δ is the in-model
way to be conservative — aligns with the founder's "the keyboard must actually work"
stance: don't bail, just make overriding a valid typed word expensive.

## Context / language model

- Word bigram/trigram table with quantized log-probs is the pragmatic on-device choice
  (Gboard keeps its word LM to ~5–10MB over ~64K vocab — VERIFIED). Neural LM only if you
  accept a CoreML/GGUF runtime (see the frontier doc).
- Ready assets (VERIFIED norvig.com/ngrams): `count_1w.txt` (4.9MB unigrams),
  `count_2w.txt` (5.6MB bigrams — drop-in after prune/quantize), `count_1edit.txt`
  (edit counts = channel model), `spell-errors.txt` (0.5MB right:wrong pairs).
- Homophones (their/there, its/it's, wont/won't) are valid words — only `P(w|context)`
  distinguishes them. Cheap path: a curated confusable-set table + the bigram LM; switch
  only on a strong margin.
- FlorisBoard (VERIFIED, Apache-2.0) stores everything as one `fldic`: `[words]` section
  (word\tscore) + `[ngrams]` section as tuples of word-IDs with scores — the most
  directly liftable compact design; built from Wiktextract + Google Ngram.
- KenLM-style modified Kneser-Ney + quantized probs + trie is the standard compact n-gram
  format. Succinct trie (marisa/LOUDS) for the vocab.

## Edit-distance craft (VERIFIED florisboard costs)

| op | cost |
|---|---|
| equal | 0.0 |
| equal ignoring case | 0.25 |
| insert/delete/substitute | 0.5 |
| at start of string | 1.0 (2× — first-letter errors penalized) |
| substitute to adjacent key | 0.25 |
| transpose | 0.0 (free — "teh"→"the") |
| prune bound `maxCostSum` | 1.5 |

Ranking: `confidence = (1.0·similarity + 0.1·frequency)/1.1`, `similarity = 1 −
editCost/maxLen`. Personalization: `usageBonus = 128` on acceptance. **Best for a touch
keyboard (INFERENCE):** derive substitution cost from the same key Gaussians as the
spatial decoder — the Mahalanobis distance between key centers IS a zero-hand-tuning
adjacency cost, identical code path. Discrete adjacency is the fallback for tapless input
(prediction-bar picks, paste). Channel-model alternative (VERIFIED Kernighan COLING'90):
edit cost = −log(channel prob) from four confusion matrices; 87% agreement with humans.
Use Optimal String Alignment + early termination (abandon a DP row once its min exceeds
the current best) for the latency budget.

## Correction policy

- Replace the flat `rankAdvantageRequired = 200` with a **log-prob margin θ** on the
  fused cost: auto-apply iff `cost(literal) − cost(best) > θ`; positive-but-below-θ →
  suggest; else nothing. `literalGuard` δ + margin θ are the two dials — not a global
  aggressiveness slider.
- Escapability (canonical iOS): literal always in the bar; **backspace reverts an
  auto-correction** to the typed string; session memory of rejections. Aura has the first
  and third; ensure revert-on-backspace.
- **Never correct** when `autocorrectionType == .no`, `isSecureTextEntry`, email/URL/
  number fields, or tokens with `@`/`#`/digits/all-caps/`/`/`.`/camelCase/underscore/
  single repeated-letter runs.
- Precision over recall: a wrong forced correction destroys trust more than a missed fix.

## Personalization (local only — privacy-first)

- Personal lexicon in the extension sandbox; boost frequency on acceptance; **promote a
  reverted or twice-retyped OOV word to the lexicon** — this kills the "autocorrect keeps
  changing it back" bug (which is having only session rejection memory, not promotion).
- `requestSupplementaryLexicon` gives contacts + text-replacements, available Full-Access-
  OFF (REPORTED — confirm before relying). Feed as high-priority known words/expansions.
- No federated/cloud learning (privacy posture) — purely local, which is simpler and
  sufficient.

## Sentence-level / after-the-fact (ship last, gate hard)

Gboard-style post-correction (VERIFIED §4.5): revise an already-committed previous word
when the next word disambiguates ("food luck"→"good luck"), bounded to **1 word** and a
high margin. Uses `documentContextBeforeInput` + `deleteBackward`/`insertText`/
`adjustTextPosition`. Highest escapability risk — last.

## Evaluation (build FIRST)

CER/WER + correction precision/recall + **false-correction rate** (weight heavily) + net
benefit. Harness: inject (a) Gaussian touch noise sampled from each key's model and (b)
real misspellings from `spell-errors.txt` into clean sentences (Enron-mobile / Vertanen–
Kristensson corpora); sweep params (variance scales, λ, penalties, δ, θ) on a dev split,
lock on held-out. You cannot safely tune spatial/LM fusion without this, and it's the
regression guard against auto-corrupt.

## Known failure modes (avoid)

Auto-corrupting valid words (most-hated — `literalGuard`+LM); "ducking" over-aggression;
changing-it-back (promote to personal lexicon); proper nouns/handles/code (no-correct
classes + contacts); short-word overrides (require margin, not a flat length ban);
mid-word fights / cursor jumps (correct only at commit, reach ≤1 previous word);
capitalization surprises (cheap case edit + respect `autocapitalizationType`).

## Prioritized roadmap for Aura

0. **Eval harness** (build first — enables tuning + regression guard). Low-med complexity,
   0 runtime cost. Uses `spell-errors.txt`.
1. **Fuse `TouchDecoder` into word correction** (highest ROI). Buffer per-tap coords;
   score candidates by ΣBTD₂ + del/ins penalties + freq + literalGuard; margin θ policy.
   ~0 MB, few ms at commit, targets the 4× CER gap. Medium complexity.
2. **Word bigram LM** (~2–4MB pruned+quantized from `count_2w`) for context + a confusable
   path. O(1) lookup. Medium complexity.
3. **Adjacency/channel-weighted edit costs + unify the length/rank constants into margin
   θ** (recovers 3-char fixes like "teh"→"the" safely once evidence is trustworthy). Low.
4. **Local personalization** (personal lexicon + promote-on-revert + UILexicon). Low-med.
5. **Bounded previous-word correction** (gate hard, ship last). Med-high.

Cross-cutting invariants: precision over recall; escapability (literal always offered,
backspace-reverts, promote-on-revert); never-correct classes; commit-time only, reach ≤1
previous word.

Provenance caveat: angles on the spatial model and edit distance are backed by full PDF
reads (Bi & Zhai, Goodman, VelociTap, Gboard, Kernighan); LM/personalization/eval mix
primary sources (florisboard source, Norvig datasets, Apple UITextDocumentProxy docs)
with established knowledge marked REPORTED — confirm asset sizes / UILexicon Full-Access
behavior before hard-coding.
