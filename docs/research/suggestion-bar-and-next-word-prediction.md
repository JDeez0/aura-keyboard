# Suggestion bar + next-word prediction — architecture & UX

Primary-source research (2026-08-12) on building a best-in-class suggestion bar
and next-word prediction for Aura, matching iOS QuickType / Gboard. **[V]** =
verified against a cited source; **[I]** = inferred synthesis for Aura.

## One-paragraph answer
Build the bar as a **3-slot ranked candidate list from a single decoder** in one
of two modes, chosen by whether the cursor is mid-token or at a word boundary.
Mid-token → **CORRECTION mode** (spelling/completion candidates, raw literal
always kept as one slot). Boundary → **PREDICTION mode** (next-word from the
bigram LM). This is exactly the iOS QuickType / Gboard model, codified by
KeyboardKit's `isAutocorrect` / `isUnknown` suggestion flags. Aura already has the
unigram+bigram tables — Phase 1 is a UX/ranking layer, not new ML.

## 1. The 3-slot bar UX
- **iOS QuickType [V]:** 3 next-word predictions; one tap inserts the whole word.
  The **far-left slot preserves the literal in quotation marks** when the typed
  token is unknown ("tap to confirm that's what you meant") — the anti-autocorrect
  escape hatch. Personalized per user, adapts by app.
- **Gboard [V]:** center = highest-probability candidate (now **bold-highlighted**
  to signal confidence); left/right = 2nd/3rd. One decoder emits literal decoding,
  autocorrections, completions, AND next-word predictions
  (research.google "Machine Intelligence Behind Gboard"; arXiv:1704.03987).
- **KeyboardKit [V/I]:** models the bar as `Autocomplete.Suggestion` with flags
  `isAutocorrect` (highlighted; applied on space) and `isUnknown` (rendered in
  quotes = the literal). `AutocompleteSettings.isToolbarEnabled`; autolearns
  unknown words. (Its production `AutocompleteService` is Pro/commercial — use as
  architecture reference only.)

### Recommended slot allocation for Aura [I]
**CORRECTION mode (cursor mid-word):**
| Slot | Content | Flag |
|---|---|---|
| Left | raw literal in quotes: `"teh"` | isUnknown |
| Center (highlighted) | best correction/completion, auto-applied on space | isAutocorrect |
| Right | 2nd-best alternative | plain |

If the typed token is already a valid known word, flag NOTHING `isAutocorrect`
(nothing silently replaced): show `literal | completion | alt`.

**PREDICTION mode (boundary / field start / post-`.`):**
`left = 2nd next word · center (highlighted) = top next word · right = 3rd`.
None is auto-applied on space.

### Insert vs replace [V for primitives]
iOS gives keyboards only `insertText:`, `deleteBackward`,
`adjustTextPositionByCharacterOffset:` — no inline-correction affordance.
- PREDICTION tap → `insertText(word + " ")`.
- CORRECTION tap → delete back to last boundary (via `documentContextBeforeInput`
  + `deleteBackward()`), then `insertText(chosen + " ")`.
- SPACE in CORRECTION mode commits the `isAutocorrect` slot (unless the literal
  was chosen), then transitions to PREDICTION.

## 2. Next-word ranking from the n-gram LM [V for method]
1. **Bigram-first with unigram backoff**: score `w₂` by `P(w₂|w₁)`; back off to
   `P(w₂)` when `w₁` unseen / few continuations.
2. **Kneser-Ney smoothing** — lower-order term uses **continuation counts**
   (how many distinct contexts a word follows), not raw frequency. Chen & Goodman
   gold standard is interpolated modified KN (arXiv:cs/0108005).
3. **Interpolation**: `score = λ·P_KN(w₂|w₁) + (1−λ)·P_KN(w₂)`.
- Bigram captures the bulk; trigram is a meaningful step; classical models hit
  sparsity beyond that. Aura's 60k bigrams → bigram+unigram is the right immediate
  target.
- **Seeding**: empty field → sentence-initial unigram priors (`P(w|<s>)`, keep a
  small start-of-sentence table rather than global unigrams). After `.!?` → reset
  to `<s>` + auto-cap. After `,;:` → keep bigram context. Blend personal recency.

## 3. Neural prediction on device [V]
- **Gboard**: CIFG-LSTM, 1 layer, **670 units, ~1.4M params, embed 96, vocab 10k,
  ~1.4 MB** compressed; federated-trained; later ships with formal differential
  privacy (DP-FTRL). (arXiv:1811.03604, arXiv:2305.18465)
- **Apple QuickType (iOS 17+)**: on-device **transformer, ~GPT-2 style, 6 blocks,
  hidden 512, ~34M params, 15k vocab**, via Core ML Espresso on CPU + ANE; 4-bit
  quant ≈98% accuracy at ~63% less bandwidth. Conditions on the whole sentence.
  (Jack Cook teardown; MacRumors)
- **Realistic Aura envelope [I]**: ~1–5M params (CIFG-LSTM or 2-block tiny
  transformer), vocab 8–16k, int8/4-bit, 1–3 MB, Core ML + ANE, inference off the
  main thread, cache hidden state per keystroke. Keyboard ext memory budget ≈60 MB
  — keep model + runtime well under.

## 4. Blending prediction + autocorrect — state machine [I on V behavior]
Recompute on every proxy change. Mode decided by whether the last char is a
boundary. Score each candidate:
```
score(w) = w_lm·P_KN(w|ctx) + w_usr·P_user(w|ctx) + w_rec·recency(w)
         + w_lex·lexiconBonus(w) − penalties(profanity, alreadyTyped, dup)
```
- **UILexicon** (`requestSupplementaryLexicon`): free read-only signal — contact
  names, user text shortcuts, common words.
- **Personalization**: local on-device user-frequency table, autolearn accepted/
  typed words; store in app-group container, never transmit.
- **De-dup**: never show two identical strings.

## 5. Data & privacy [V]
- Static base = shipped unigram+bigram (coverage backbone). Dynamic = per-user
  on-device table. Local-only learning is the default and needs no open access.
- If ever aggregating to improve the base model: **federated learning + DP is
  mandatory, not optional** (naive FL for next-word can leak — arXiv:2210.16947).
- Licensing: UILexicon free. For bigger n-gram data with clean licenses —
  Leipzig Corpora, SCOWL, Wikipedia/OpenSubtitles-derived, fastText frequency —
  verify each license at integration.

## 6. Concrete plan for Aura
**Phase 1 (ship now, no new ML):** wire `SuggestionBarView` to one
`SuggestionEngine` returning 3 ranked `Suggestion{text, isAutocorrect, isUnknown}`;
mode switch from `documentContextBeforeInput`; PREDICTION ranking = `P_KN(w|prev)`
with unigram backoff + `<s>` priors; CORRECTION reuses the existing autocorrect
scorer (center isAutocorrect, left literal isUnknown quoted, right 2nd); center
slot highlighted; tap handling + space-commit as §1; add local user table +
UILexicon bonus, autolearn.
**Phase 2:** trigram where dense; tune KN λ; recency + contacts.
**Phase 3:** CIFG-LSTM (~1.4M, vocab 10k, int8, ~1.5 MB) → Core ML/ANE, cache
hidden state; blend neural + n-gram log-linearly (n-gram keeps the rare-word tail,
neural sharpens common contexts — Gboard's neural+FST pattern); on-device only.

Key sources: research.google Machine-Intelligence-Behind-Gboard; arXiv:1704.03987
(FST decoding), 1811.03604 (federated CIFG), cs/0108005 (Chen & Goodman KN);
Jack Cook Apple teardown (jackcook.com/2023/09/08/predictive-text.html); Apple
Custom Keyboard guide + UITextDocumentProxy + UILexicon; KeyboardKit autocomplete.
