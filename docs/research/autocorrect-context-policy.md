# Context-aware, all-length autocorrect — the decision policy (2026-08-11)

The VERIFIED implementation spec for #206's core (founder: "all lengths correctable via
context; don't enforce grammar"). Primary sources read directly. Tags VERIFIED / REPORTED
/ INFERENCE. Supersedes the length-floor approach entirely.

## Headline (VERIFIED, Gboard: Ouyang et al. 2017, arXiv:1704.03987)

**The best keyboards use NO length floor.** Gboard replaces the literal only when a
correction's fused (spatial + language-model) score beats the literal's **by a margin**,
plus an **explicit extra cost for correcting away from a valid word**. Short words are
handled by the language model, not a length ban. This is exactly the founder's formula.

## The fused cost + decision (port verbatim)

```
cost(w) = spatial(w)  +  λ·(−log P(w | leftContext))  +  literalGuard(w)
literalGuard(w) = γ(len)   if  w ≠ literal AND literal ∈ dictionary,  else ~0
                  (OOV literal → a small character-model cost instead of γ)
Δ = cost(literal) − min_w cost(w)
  Δ > θ_correct(len)            → autocorrect
  θ_suggest < Δ ≤ θ_correct     → revertable suggestion, do NOT replace
  Δ ≤ θ_suggest                 → leave the literal
```
- `spatial(w)` = `SpatialWordScorer` cost (already built).
- `−log P(w|context)` = the n-gram `ContextLanguageModel` (interface built).
- `literalGuard` = VERIFIED Gboard verbatim: "an additional cost for correcting away from
  an already valid word, like the 'far' to 'fat' example… higher user annoyance whenever
  the keyboard auto-corrupts an already correctly-typed word."

## Why this satisfies the founder exactly

- **All lengths corrected when context is decisive:** "hiw are" — "hiw" is a non-word, the
  LM strongly prefers "how", Δ > θ → corrects. Short words ARE fixed. The 4-char floor was
  a crude proxy for "LM can't disambiguate"; the LM confidence + margin is the real thing,
  strictly better because it keeps the unambiguous short fixes the floor was killing.
- **"his are" is left alone (don't enforce grammar):** "his" is a valid typed word, so
  correcting to "how" pays `γ`, Δ stays ≤ θ → leave it. Sloppy grammar/fragments/slang
  survive. VERIFIED that iOS itself does this — "Their going"/"Your welcome" pass
  uncorrected on iOS 17 (9to5Mac hands-on) — deliberate conservatism, not a bug.
- **Conservatism is a smooth dial, not a cliff:** scale `γ` and `θ_correct` UP for shorter
  and higher-frequency literals. No discrete length ban.
- The data backs the caution (VERIFIED, Hirst arXiv:1408.3153): at a realistic ~1/200
  error density, ~5% of correctly-typed words rank below a spelling neighbor under an LM —
  an under-guarded policy yields **>4 false corrections per real fix**. Tune for high
  precision (F0.5), never recall.

## Two-regime policy — branch on `literal ∈ dictionary` (the clean implementation)

The single most important refinement (founder's grammar constraint, VERIFIED-supported):

- **Regime A — literal is a NON-WORD typo** (hiw, yku, teh, od): there is no valid intent
  to protect, so `literalGuard ≈ 0` and context does its full job — the LM freely picks the
  best real-word candidate at ALL lengths (2–3 chars included). θ can be permissive here
  because any in-dictionary result beats a non-word.
- **Regime B — literal is a VALID REAL WORD** (his, far, well): near-inviolable. Set
  `literalGuard = γ_real` **large enough that no achievable LM probability gap can flip a
  valid word by score alone** (γ_real > the max plausible `λ·Δ(−logP)` between two real
  words). This is what keeps "his are" as "his are" even though "how are" is far more
  common. An n-gram preference for a different real word is NOT evidence of a typo — it's
  usually just unusual-but-intended phrasing.

```
literalGuard(w) = 0 (or tiny χ)   if literal is OOV       [Regime A]
                = γ_real (large)   if literal ∈ dictionary [Regime B], and w ≠ literal
```
Real-word→different-real-word changes live ONLY in the scoped homophone module (below),
never in the general policy, and prefer a revertable suggestion over silent replacement.
Grammar/agreement errors ("he play", "the childs") are explicitly OUT of scope — not typos,
never touched. Tuning objective: optimize F0.5 with a hard constraint that **valid-word
false-correction rate must not rise** (per length bucket); `γ_real` is the primary safety
knob, tuned up until valid-word FCR is ≈0. Success test is asymmetric: "hiw are"→"how are"
is a win; "his are"→"how are" is a *disqualifying* failure.

## The n-gram LM (VERIFIED sizing)

- Gboard (Ouyang 2017): keyboard LMs "should not exceed **5 to 10 Mb**", fixed ~64K vocab,
  low-order n-grams. A neural context LM does NOT fit the extension (Apple's own is 34M
  params ≈ 34MB+ int8; KeySense's is 77M — vs a ~45–60MB extension wall shared with the
  UI). **n-gram is the feasible path.**
- Data (permissive): **Google Books Ngram v3 (CC BY 3.0)** 2-/3-grams, years 2000–2019
  (filter hard — book register + OCR noise), blended with **AOSP LatinIME bigrams**
  (Apache/CC-BY, 160,715 words w/ next-word data) and/or **SymSpell** (82,765 words +
  243,342 bigrams) for conversational register. Keep contractions ("I'm","you're","we'll")
  as first-class tokens.
- Pipeline: curate ~50–64K vocab (SCOWL/AOSP) → filter n-grams to in-vocab → count-
  threshold + Stolcke/entropy prune + top-K successors → modified Kneser-Ney (or Stupid
  Backoff) → 8→4-bit quantized log-probs+backoff → LOUDS trie / sorted arrays, **mmap'd,
  never heap-loaded**. Target 5–15MB, ~1–3M bigrams + ~1–2M trigrams.
- Existence proof it fits: Gboard's on-device grammar model is 20MB, <22ms/60 chars
  (Pixel 6, 2021, VERIFIED).

## Right context / after-the-fact (VERIFIED gain)

Gboard "post-correction" fixes the previous word once the next word disambiguates ("a
while lot" → "a whole lot"). WER: tap 5.78%→5.07%, gesture 11.51%→9.20%. Gated: only the
most-recently-typed word, only on very high decoder confidence. iOS mechanics: read
`documentContextBeforeInput`/`AfterInput` (Full-Access-OFF ok; paragraph-limited; can be
nil), tokenize with `CFStringTokenizer` (not space-split), `deleteBackward`×n +
`insertText` + `adjustTextPosition` to restore caret; re-derive capitalization yourself
(no autocap API); grapheme/emoji make `.count` unreliable.

## Homophones / real-word errors (separate, tightly gated)

~25–33% of misspellings are real-word errors (VERIFIED, Pedler & Mitton 2010). Ship a
**tiny high-value core of ~15–30 confusion sets** (their/there/they're, your/you're,
its/it's, to/too/two, then/than, of/off, well/we'll, lose/loose, whose/who's, are/our…) —
covers the bulk cheaply; ~6,000 sets → ~70% detection (diminishing returns). LM-score each
alternative in left+right context; replace ONLY on a large margin; **prefer a revertable
suggestion over silent replacement.** This is the highest false-correction-risk feature —
gate hardest. (Detector-first gating à la Soft-Masked BERT is the idea; full BERT too big.)

## Evaluation (build the harness this way)

Per-**word-length-bucket** (1/2/3/4+): correction precision, recall, and
**false-correction rate = P(changed | was already correct)**. Guardrails: FCR must not
rise, WER/WMR must not rise. Optimize **F0.5** (precision-weighted). Online proxy: revert
rate ("bad autocorrect rate"). Short-word stress set (valid short words in
neighbor-adjacent contexts — measure breakage) + confusion-set recall. Corpora: Aalto
typing37k, Vertanen mobile text, GitHub Typo Corpus, confusion-set substitutions; collect
with "type fast, don't fix" protocol, retaining left+right context.

## 2024–26 bridge to neural (for later, founder's neural-sooner direction)

Gboard "Neural Search Space" (2024, arXiv:2410.15575): neural LM outputs converted to a
language-FST at runtime — long-range context inside the existing decoder under device
limits. The realistic path from n-gram → neural context without shipping a full model.
KeySense (CHI 2026): **statistical/n-gram beats the neural decoder on SHORT words** (91.9%
vs 66.4% ≤7 chars); neural wins on long words → a length/uncertainty-routed hybrid is the
frontier (prototype-and-measure; not yet peer-validated).

## Aura build order (updated)

1. **Fused decision policy** (this doc's formula) as a pure, testable `WordCorrectionDecider`
   — spatial + LM + literalGuard + margin, no length floor. Building now.
2. Real vocab + pruned/quantized n-gram data (permissive pipeline above).
3. Wire into the live keyboard (candidate gen + tap buffer + apply-on-space + post-
   correction), device-verify.
4. Bounded previous-word post-correction.
5. Tightly-gated ~15–30-set homophone module.
6. Per-length-bucket eval harness + guardrails.
