# Autocorrect master plan — "the best autocorrect in 2026" for Aura (2026-08-11)

The synthesis of the deep autocorrect research for #206. Combines four research
streams (all in `docs/research/`): `autocorrect-foundations.md` (classical noisy-channel),
`autocorrect-frontier-2026.md`/this doc's neural section (on-device neural SOTA + FUTO
blueprint), the academic-frontier findings (decoding/eval/spatial 2023–2026), and the
production/iOS-extension-limits + lexicon-sources findings. Tags: VERIFIED / REPORTED /
INFERENCE as in the source reports.

> **BUILD-VS-BUY RESOLVED (2026-08-11, `autocorrect-build-vs-buy.md`):** no drop-in SDK
> fits Aura (KeyboardKit Pro's affordable tiers require Full Access → fatal; the good OSS
> neural engines are GPL/non-commercial → disqualified; Apple gives only a single-word
> spell-checker). The open-source-first path: **adopt open-source dictionary DATA** (MIT
> SymSpell dict or SCOWL+AOSP+Ngram) to replace the 300-word stub, **keep the spatial +
> context + policy + privacy re-ranking layer Aura already built** (the un-buyable
> differentiator — SpatialWordScorer / ContextLanguageModel / WordCorrectionDecider /
> TapAwareCorrector), and **layer Apple's free UITextChecker + UILexicon** as backstops. So
> the architecture below stands, but "source a from-scratch corpus" becomes "adopt an
> open-source dictionary + n-gram." No purchase. See that doc for the full ruling.

## The one-paragraph answer

The best on-device autocorrect is a **noisy-channel decoder that scores *where you
tapped* against a lexicon and a language model, then optionally lets a tiny neural model
rescore the finalists at word-commit** — never argmin-the-nearest-key, never regenerate
from scratch. Aura already has the hardest-won pieces (a Bayesian touch model, a lexicon,
edit distance) but they're wired up naively. The highest-ROI work is *fusing* them, in a
specific order, guarded by an offline evaluation harness. The neural transformer (FUTO's
proven design) is a real but *later* upgrade, not the starting point — the classical
fusion clears every one of Aura's constraints today and delivers most of the gain.

## What Aura CAN'T use (settle this first)

- **Apple's system transformer autocorrect** (iOS 17+): no API for third-party keyboards.
  VERIFIED — Aura owns its own stack.
- **`inlinePredictionType`** (iOS 17+): app-side trait for the *system* keyboard's
  predictions; a keyboard extension is on the other side of it. VERIFIED.
- **Capacitive touch heatmaps** (the biggest 2024 decoding win, 21.4% rel. CER — UIST 2024
  arXiv:2410.02264, VERIFIED): needs raw sensor access iOS keyboards don't get. This is
  the ceiling privileged OEM keyboards have and we can't reach — accept it.
- **Apple Foundation Models** (iOS 26): usable only as a deliberate "proofread this
  message" button on A17 Pro+/iOS 26, ~30 tok/s — a premium enhancement, never per-key,
  never the baseline (below our iOS 17 floor).
- `UITextChecker`/`UILexicon` are available but classical/weak; `UITextChecker` costs
  +10–20MB. Use `UILexicon` (contacts + text-replacements, Full-Access-OFF) as a signal;
  keep avoiding `UITextChecker` as the engine.

## iOS keyboard-extension limits that constrain the design (VERIFIED)

- **`documentContextBeforeInput` is paragraph-limited** — never past the caret's line;
  exactly "\n" at a line start. `documentContextAfterInput` is nil at end-of-line. So
  "context" is the current line/paragraph, not the whole document.
- `selectedText` exists (iOS 11+), but there is **no cursor index / UTF-16 offset** and
  `adjustTextPosition` calls can coalesce — so previous-word editing is fiddly and must be
  defensive (this is why sentence-level correction is gated hard and ships last).
- **~50MB jetsam ceiling** (device-dependent 30–60MB) holds the UI + engine + any model.
- Third-party keyboards are **never shown for secure fields** (system falls back) — so
  password handling is partly free, but still never retain taps when `isSecureTextEntry`.

## Recommended architecture

1. **Spatial model** — per-key **bivariate Gaussian** (Bi & Zhai Bayesian Touch, the
   `TouchDecoder` Aura already has), upgraded with: key-specific + **edge-aware
   (truncated/asymmetric) covariance + a dedicated space-bar model** (the "flat Gaussian
   is wrong at edges / space bar" problem the literature flags as a recurring pain), and
   **heavy tails** so one wild tap can't force a confident wrong correction.
2. **Uncertainty propagation, not argmin** (TouchInsight UIST 2024, VERIFIED principle,
   portable from centroid x/y): carry each tap's full distribution into the search.
3. **Search** — bounded **top-K beam per keystroke** over a trie/FST lexicon interpolated
   with an n-gram LM (Gboard/Ouyang 2017 WFST cascade, trimmed to the hot path) to hit
   <16ms; a **heavier bounded lattice + LM rescoring pass at word-commit** (looser budget)
   to catch space-omission/cross-word errors. Sentence-level lattices only at commit.
4. **Context** — word bigram/trigram with Kneser-Ney backoff + class-based handling
   (numbers/names/dates) + subword/char OOV fallback + a **personal-dictionary FST union**;
   use `documentContextBeforeInput` as LM history. Optional **neural n-best rescoring at
   commit** later.
5. **Policy** — score fused cost; auto-apply iff `cost(literal) − cost(best) > θ` with a
   `literalGuard` δ that makes overriding an already-valid typed word expensive (Gboard
   §4.1). Precision over recall — a false correction hurts trust far more than a missed
   one. Always keep the literal escapable; **backspace reverts an auto-correction**.

   **Context disambiguates typos; it does NOT enforce grammar (founder, 2026-08-11).**
   The language model's job is to pick the right correction when the input is a *typo*
   ("hiw are" → choose "how" over "his" for the non-word "hiw"). It must NOT rewrite a
   validly-spelled word just because a different phrase is more probable: "his are" — where
   "his" is a real word the user actually typed — must be left alone, even though "his are"
   is ungrammatical and "how are" is common. Sloppy grammar, fragments, slang, and
   deliberate phrasing all survive. Implementation: (a) a **strong literalGuard** so a
   real, in-vocabulary typed word is very rarely overridden; (b) context's primary role is
   ranking candidates for **non-word** inputs; (c) real-word→different-real-word
   "corrections" (their/there) are a separate, conservative, very-high-confidence-only path
   — never aggressive grammar correction. This is [[feedback-aura-keyboard-ux-scope]]'s
   "trust the user types what they want," applied to autocorrect.
6. **Commit/undo as decoder state** — commit on space/terminal punctuation with an undo
   window; treat autocapitalization jointly, not as a post-filter.
7. **Personalization (local only)** — online per-user spatial offset/covariance; personal
   lexicon; **promote a reverted or twice-retyped OOV word to the lexicon** (kills the
   "keeps changing it back" bug). No federation/DP needed — nothing leaves the device.

## The neural upgrade (later, Tier A but not first) — FUTO is the blueprint

FUTO Keyboard (VERIFIED from source, futo-org/android-keyboard) ships exactly what Aura
would build: a **bundled, offline, quantized subword transformer** (GGUF, Q6_K; ggml/
llama.cpp runtime; SentencePiece; 2048-token context) used as a **hybrid rescorer** of a
classical dictionary engine — not a replacement. Its tricks that make per-keystroke
transformer use tractable: **KV-cache fast-forward** (only new tokens evaluated per key),
**constrained token-level decoding with logit surgery** (ban separators, mass onto SPACE,
capitalization masks), **candidate "mixing"** (fuse typed keystrokes with the LM at the
embedding level — this is how touch evidence enters), a **dedicated autocorrect token**, a
real-time **timeout safety valve** (disable transformer, fall back to classical), and
**on-device LoRA fine-tuning** on the user's own history. Bonus: swipe rides the same
model via a linear gesture→embedding encoder.

For Aura: a **~5–20M-param int4/Q4 subword transformer (<20MB) used as a rescorer at
word-commit** (with KV-cache incremental context) is the one neural design that clears the
~50MB extension ceiling and the <16ms bar. Runtime: **ggml/GGUF** (portable, iOS-17-safe,
FUTO-proven) or **Core ML on ANE** (better battery/latency, needs conversion). Full
per-keystroke neural decoding is possible but fragile within the memory cap — rescoring at
commit is the honest fit.

## Lexicon / dictionary sources (VERIFIED sizes + licenses)

The current 10k bundled list is small; a world-class corrector wants ~150k+ with good
frequencies. Real options:
- **AOSP/OpenBoard `en_US_wordlist.combined`** — 160,815 entries (VERIFIED by
  download+count; ~2014 vintage). Format `FormatSpec.java`; build via
  `remi0s/aosp-dictionary-tools`; data on `codeberg.org/Helium314/aosp-dictionaries`.
  Profanity handling: words kept but flagged (`f=0`/`possibly_offensive`) — typeable,
  never suggested-to.
- **FlorisBoard `florisboard/nlp`** — `.fldic` store built by FlorisBoard nlp's build_dictionary.py
  from **Wiktextract/kaikki.org + Google Books Ngram** with offensive/exclude filters.
- **SCOWL** (permissive MIT-like, VERIFIED), **wordfreq** (Apache code + CC-BY-SA-4.0
  data, frozen ~2021), **Hermit Dave FrequencyWords** (MIT + CC-BY-SA-4.0), **Google
  Ngram** (permissive), **Hunspell** (mixed per-language). Caution: **Leipzig** is often
  CC-BY-NC (avoid for a shipping product); SUBTLEX verify per list.
- **Norvig ngrams** (`count_1w`/`count_2w`/`spell-errors.txt`) for the bigram LM and the
  eval harness's error injection.
- **Licensing decision needed:** CC-BY-SA-4.0 data (Wiktextract, wordfreq, FrequencyWords)
  is share-alike — fine to ship if attributed, but it's a founder call whether SA data in
  the app is acceptable vs sticking to permissive (SCOWL/Google Ngram/AOSP). Flagged as a
  decision.

## Evaluation harness (build FIRST — non-negotiable)

Corpora: **Enron Mobile** (Vertanen & Kristensson, real mobile email) + **Vertanen/
MacKenzie phrase sets**. Inject two error types into clean sentences: (a) **synthesized
taps** sampled from the spatial-model Gaussian at several noise levels (+ fat-finger
tail); (b) real misspellings from `spell-errors.txt`. Metrics: CER, WER, KSPC, correction
precision/recall, and **false-correction rate weighted heavily**. Tune λ / insertion-
deletion penalties / δ / θ on a dev split, lock on held-out. Keep robustness fixtures
(edges, space bar, numbers/emoji, code-switch, fat-finger, proper nouns) as regression
tests so a change can't silently raise false-corrections. You cannot safely tune the
fusion without this, and it's the guard against the most-hated failure (auto-corrupting a
valid word).

## Build order (ranked by quality-gain × feasibility)

0. **Eval harness** (offline; enables tuning + regression guard). Low-med.
1. **Fuse `TouchDecoder` into word correction** — buffer per-tap coords; score candidates
   by ΣBayesianTouchDistance + del/ins penalties + freq + `literalGuard`; margin-θ policy.
   ~0MB, few ms at commit; targets the ~4× CER gap between nearest-key and spatial
   decoding (VERIFIED VelociTap 20.2%→4.7%). **Highest ROI.** Medium.
2. **Word bigram LM** (~2–4MB pruned+quantized) for context + homophones (their/there).
   O(1) lookup. Medium.
3. **Edge-aware/heavy-tail spatial model + online per-user spatial personalization**
   (offset/covariance) — the biggest portable 2024-era win given no heatmaps. Med.
4. **Adjacency/channel-weighted edit costs + unify the length/rank constants into margin
   θ** (recovers safe 3-char fixes like "teh"→"the"). Low.
5. **Local personalization** (personal lexicon + promote-on-revert + UILexicon). Low-med.
6. **Bigger/better lexicon** (~150k AOSP or Wiktextract-derived, licensing decision). Low
   code / data work.
7. **Neural rescorer at commit** (FUTO-style ~<20MB int4 subword transformer, ggml or
   CoreML) — the neural leap, once 1–5 are solid and the harness can prove it doesn't raise
   false-corrections. Med-high.
8. **Bounded previous-word correction** (gate hard, ship last; fiddly given no cursor
   index). Med-high.
9. *(Future/premium)* FoundationModels "proofread message" button on iOS 26 + A17 Pro+.
   *(Future)* neural swipe on the same transformer.

## Founder decisions (2026-08-11)

1. **Invest in the neural path sooner** (not classical-only-first). The roadmap is
   re-sequenced below accordingly: still build the prerequisites the neural rescorer
   *requires* (they are unavoidable and fast), but prioritize the FUTO-style transformer
   rescorer earlier than the incremental classical polish. Honest constraint: the neural
   rescorer *rescopes classical candidates* and *cannot be tuned without the eval
   harness*, so steps 0 (harness) and 1 (touch-fusion candidate generation) remain
   prerequisites even on the neural-first path — they are what the transformer sits on and
   is measured against. "Neural sooner" moves the transformer ahead of steps 3–6, not
   ahead of 0–1.
2. **Lexicon licensing: research the exact obligations first.** Dispatched — determine per
   source what shipping the data in a commercial closed-source App Store app requires
   (esp. the CC-BY-SA-4.0 ShareAlike scope and the CC-BY-SA-vs-App-Store-DRM question),
   then recommend the richest SAFE word list. Word-list selection (step 6) is gated on
   that result.

## Re-sequenced build order (neural-sooner)

Prerequisites (fast, unavoidable, serve the neural path directly):
- **0. Eval harness** — offline; the tuning + regression guard for everything, neural
  included. Pure Swift, Linux-testable. **Starting first.**
- **1. Touch-model fusion / candidate generation** — buffer per-tap coords; produce a
  scored n-best per word from ΣBayesianTouchDistance + edit penalties + freq. This n-best
  is exactly what the neural rescorer consumes, and alone it targets the ~4× CER gap.

Then the neural leap, brought forward:
- **2. Neural rescorer at word-commit** (FUTO-style ~<20MB int4 subword transformer; ggml/
  GGUF portable-iOS-17 or Core ML/ANE). Rescopes the step-1 n-best; KV-cache incremental
  context; real-time timeout safety valve → classical fallback. Needs: source/adapt a
  small model, integrate a runtime into the extension (the big new infra), gate behind the
  harness proving no false-correction regression. Prototype the model+runtime in the
  container app first, then move into the extension under the memory cap.
- **3. Word context signal for the rescorer** — bigram LM or the transformer's own
  next-word distribution; homophones (their/there).

Then the classical polish that still matters (parallelizable, lower risk):
- **4. Edge-aware/heavy-tail spatial model + online per-user spatial personalization.**
- **5. Policy unification** (margin θ + literalGuard; drop the brittle length/rank
  constants) and **local personalization** (personal lexicon + promote-on-revert +
  UILexicon).
- **6. Bigger/better lexicon** — gated on the license research.
- **7. Bounded previous-word correction** (gate hard, ship last).
- *(Future/premium)* FoundationModels "proofread message" button (iOS 26 + A17 Pro+);
  neural swipe on the same transformer.

**Ambition:** the founder wants research-grade-best (neural sooner) — so steps 2/4/7 are
in scope, sequenced behind the harness+fusion foundation and validated at each step by the
harness's false-correction metric.

## Honest caveats
WebSearch was exhausted across the research session; much market/frontier detail is
REPORTED from established knowledge (flagged in the source reports), while the load-bearing
technical facts (FUTO source, iOS API limits, lexicon sizes/licenses, the two VERIFIED
2024 papers, the Gboard WFST architecture) rest on primary sources. Re-verify frontier
citations with live search before hard-coding any specific number.
