# Autocorrect master plan — "the best autocorrect in 2026" for Aura (2026-08-11)

The synthesis of the deep autocorrect research for #206. Combines four research
streams (all in `docs/research/`): `autocorrect-foundations.md` (classical noisy-channel),
`autocorrect-frontier-2026.md`/this doc's neural section (on-device neural SOTA + FUTO
blueprint), the academic-frontier findings (decoding/eval/spatial 2023–2026), and the
production/iOS-extension-limits + lexicon-sources findings. Tags: VERIFIED / REPORTED /
INFERENCE as in the source reports.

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
- **FlorisBoard `florisboard/nlp`** — `.fldic` store built by `utils/build_dictionary.py`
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

## Decisions for the founder (plain language)
1. **How far now vs later:** recommend building the classical world-class decoder
   (steps 0–6) first — it clears every constraint, works on every iPhone, and delivers
   most of the gain — then the neural rescorer (step 7) as a later leap. (vs. investing in
   the neural transformer sooner.)
2. **Lexicon licensing:** permissive-only (SCOWL/Google Ngram/AOSP) vs. allowing
   share-alike CC-BY-SA data (Wiktextract/wordfreq) for a richer word list.
3. **Ambition dial:** ship-good-fast vs. research-grade-best (affects how much of steps
   3/7/8 we take on).

## Honest caveats
WebSearch was exhausted across the research session; much market/frontier detail is
REPORTED from established knowledge (flagged in the source reports), while the load-bearing
technical facts (FUTO source, iOS API limits, lexicon sizes/licenses, the two VERIFIED
2024 papers, the Gboard WFST architecture) rest on primary sources. Re-verify frontier
citations with live search before hard-coding any specific number.
