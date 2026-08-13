# Autocorrect Error Models — Research and Implementation Plan

*Deep-research pass for Aura autocorrect, 2026-08-12. Every claim is tagged
`[verified: source]` (read directly from the primary source during this pass) or
`[reasoned]` (inference/recall, not independently re-verified). Primary sources
read in full: Brill & Moore 2000 (ACL P00-1037), Kernighan/Church/Gale 1990
(COLING C90-2036, incl. the confusion-matrix appendix), Ouyang et al. 2017
(arXiv:1704.03987), AOSP/FUTO LatinIME native decoder source, Norvig's
spell-correct essay + test sets.*

---

## 0. Executive summary

Aura's failure class — `awsome→some`, `gaurd→hard`, `thier→the`, `wierd→word`,
`liason→lion` — is exactly the failure the literature predicts for **uniform
edit costs fused with an uncapped frequency prior**. Three independent
mechanisms fix it in every system we examined, and all three are missing from
Aura today:

1. **Asymmetric, position-dependent edit costs.** In Google's shipped LatinIME
   decoder, a user-typed *extra* character (insertion) costs ~1.55x a *missing*
   character (omission), a **word-initial insertion costs ~2.9x an interior
   omission**, transpositions are cheap, and doubled-letter errors are the
   cheapest edits of all. Under those costs, every one of Aura's five exemplars
   scores correctly *on spatial cost alone* (worked through in §7.1).
2. **Bounded language-model influence.** In LatinIME the entire frequency range
   of the lexicon can move a candidate by at most ~1.12 cost units — about two
   edits' worth. Aura's `2.5 * (−log P)` lets a frequency gap outvote three or
   four edits, which is how "some"/"lion"/"the" keep winning. The LM should
   break ties between plausible channels, not overrule the channel.
3. **Length-relative confidence.** LatinIME's autocorrect trigger multiplies the
   candidate score by `1 − editDistance/len(candidate)`, so a 2-edit path into a
   4-letter word is halved while a 1-edit path into a 7-letter word keeps 86%.
   Short candidates reached by mangling a longer typed string get crushed.

§7 gives a concrete starting cost table on Aura's existing 6.0-per-edit scale,
integration notes for the existing Damerau DP (a few hundred lines, no new data
structures), the LM-fusion change, and a tuning protocol against ~5,000 public
misspelling pairs so we never tune against our own 30 exemplars again.

---

## 1. The noisy-channel lineage: what the papers actually established

### 1.1 Kernighan, Church & Gale 1990 — the original confusion matrices

`correct` (Bell Labs) scores candidates by `P(c) · P(t|c)` where the channel
model is four confusion matrices over single edits: `del[x,y]` (y deleted after
x), `add[x,y]` (y inserted after x), `sub[x,y]` (x typed for y), `rev[x,y]`
(xy typed as yx), each normalized by character/bigram counts (`del[c_{p−1},c_p] /
chars[c_{p−1},c_p]` etc.). Candidates are single-edit only. Matrices were
bootstrapped EM-style from the 1988 AP newswire (~44M words, ~2,000 typos/month)
starting from uniform, smoothed with Good-Turing. Prior: `(freq(c)+0.5)/N`.
[verified: C90-2036, §2–3]

- Accuracy: 87% agreement with human-judge majority on 329 two-candidate cases;
  ablations: no-prior 80%, no-channel 75%, neither 52%. **Channel and prior
  each contribute; the channel term is worth more than the prior** (dropping
  the channel hurt more). Human judges: 96–99%. [verified: C90-2036, §4]
- The full matrices are printed in the paper's appendix and are public — we
  can transcribe them and derive starting weights (see §6.1). [verified:
  C90-2036 appendix]
- The famous `acress` worked example: prior beats channel and picks `acres`
  (45%) over the contextually-correct `actress` (37%) — the 1990 version of
  `awsome→some`. Their own conclusion: "The program would need a much better
  prior model in order to handle this case." [verified: C90-2036, §3]

What the matrices say about error structure (reading the appendix tables):

- **Doubled-letter errors dominate their rows.** Insertion after the same
  letter (`add[X,X]`: s→ss 205, t→tt 183, e→ee 147, r→rr 132, l→ll 128,
  m→mm 102, n→nn 99) and deletion of a doubled letter (`del[X,X]`: r 277,
  s 265, l 211, m 180, n 144, t 137) are among the largest counts anywhere
  in the tables. `acommodate`/`untill`-class errors are the cheapest real
  edits. [verified: C90-2036 appendix]
- **Vowel↔vowel substitutions dominate the substitution matrix**: sub[e,a]=388,
  sub[a,e]=342, sub[i,e]=146, sub[a,i]=118, sub[o,e]=116, sub[i,a]=103,
  sub[o,a]=91, sub[e,i]=89 — far above typical consonant confusions (mostly
  0–40). [verified: C90-2036 appendix]
- **`ie↔ei` is the single biggest transposition** (rev[i,e]=66, rev[e,i]=60,
  plus rev[c,i]=85 in `-cie-` contexts) — precisely the `thier`, `wierd`
  class. [verified: C90-2036 appendix]

Church & Gale's companion journal paper (Statistics and Computing 1, 1991)
additionally conditions insertion/deletion probability on the letter to the
left and iteratively re-estimates. [verified: as described in Brill & Moore
2000 §1, which we read in full; journal paper itself not fetched]

### 1.2 Brill & Moore 2000 — string-to-string edits, position-conditioned

The state-of-the-art classical error model, and the model we should graduate to
after the hand-weighted table. All facts below [verified: P00-1037, read in
full].

- **Model**: generic edits `α→β` with `α,β ∈ Σ*` (multi-character on both
  sides), `P(s|w) = max over partitions R of w: Π P(Tᵢ|Rᵢ)`. Subsumes all
  single-edit models. Example: `physical→fisikle` decomposes as
  P(f|ph)·P(i|y)·P(s|s)·P(i|i)·P(k|c)·P(le|al) — errors people actually make
  (`confidant`: model P(ant|ent), not P(a|e)).
- **Position conditioning**: `P(α→β | PSN)`, PSN ∈ {start of word, middle,
  end}. Their motivating example: "People rarely mistype *antler* as *entler*,
  but often mistype *reluctant* as *reluctent*" — i.e. **word-initial edits are
  much rarer than interior edits**, and the model exploits it. They do not
  print per-position magnitudes; the effect size is captured in accuracy:
  position-conditioning alone gives a 13% relative 1-best error reduction with
  single-char edits and 22% with the rich edit set.
- **Training**: 10,000 misspelling/correction pairs (80/20 split), 200k-word
  dictionary. Align pair by minimum edit distance, expand each non-match edit
  with up to N adjacent characters of context (fractional counts),
  `P(α→β) = count(α→β)/count(α)` — effectively one EM iteration.
  Re-estimating iteratively *hurt* slightly on their clean data.
- **Results** (1-best, uniform LM): single-char weighted edits 87.0%;
  Church-Gale-equivalent edit set 89.5%; window-2 92.9%; window-3 93.6%;
  +position: 95.0–95.1%. Full model = **52% relative error reduction over the
  weighted-Damerau/Church-Gale model**. With a trigram LM rescoring the 5-best:
  **73.6% error reduction vs CG+LM**. A good LM does *not* obviate a good
  channel model — CG+trigram rescoring 20-best instead of 5-best moved 1-best
  only 90.9→91.0%.
- **Decoding**: dictionary precompiled to a trie, per-node weight vectors
  (DP columns); edit parameters stored as a trie-of-tries over reversed α/β.
  50 ms per query word on a 500 MHz Pentium III with a 200k dictionary —
  i.e. trivially fast on a phone in 2026.

### 1.3 Successors [reasoned unless noted]

- **Toutanova & Moore 2002** (ACL): adds a pronunciation channel — the same
  Brill-Moore machinery run over phone sequences (letter-to-phone model from a
  pronouncing dictionary), log-linearly combined with the letter model. Roughly
  a quarter error reduction over Brill-Moore letters alone on cognitive
  misspellings; useful for `liason`-class phonetic errors. [reasoned — paper
  not re-fetched this pass]
- **Ristad & Yianilos 1997**: EM-learned single-edit string distance; using the
  learned distance gave ~1/4 the error of unweighted edits on their word task.
  [verified: as cited in P00-1037 §1]
- **Duan & Hsu 2011** (WWW, query spelling): online discriminative training of
  weighted-edit models for search queries; mainly evidence that per-edit
  weights remain the workhorse at web scale. [reasoned]
- **Norvig's essay**: his uniform-cost toy corrector hits 75% on the dev set
  (270 cases) and 68% on the test set (400 cases), and he names the fix
  himself: "a better error model... a smaller cost for doubling letters and
  changing a vowel to another vowel", plus limited edit-distance-3 and word
  context. His own wrong-common-word failures: `adres→acres` (wanted
  *address*), `thear→their` (wanted *there*). [verified: norvig.com/spell-correct.html]

---

## 2. Production systems

### 2.1 Google LatinIME / FUTO Keyboard — the actual shipped cost table

The AOSP LatinIME native decoder (which FUTO Keyboard's tap-typing path
inherits — same `native/jni/src/suggest/policyimpl/typing/` files, verified
from `futo-org/android-keyboard@master`) prices edits during a lexicon-trie
beam search. FUTO keeps the upstream scoring constants unchanged and layers a
transformer LM alongside the n-gram dictionaries via a `LanguageModelFacilitator`
dual path — i.e. even the "modern LM" fork trusts this cost table for the
channel. [verified: constants identical in fetched source; dual-path
architecture per FUTO project docs (secondary)] The constants below are the shipped values from
`scoring_params.cpp`, semantics from `typing_weighting.h`. [verified: source
fetched and read this pass]

Terminology: **omission** = the user *failed to type* a letter of the word
(candidate longer than input there); **insertion** = the user typed an *extra*
key (candidate shorter there); **proximity** = typed key is adjacent to the
intended key.

| Constant | Value | Meaning |
|---|---|---|
| `PROXIMITY_COST` | 0.0694 | substitution by an adjacent key (interior) — nearly free |
| `FIRST_CHAR_PROXIMITY_COST` | 0.0720 | same, on the first char (~4% surcharge) |
| `FIRST_PROXIMITY_COST` | 0.0779 | extra one-time cost for the word's first proximity error |
| `SUBSTITUTION_COST` | 0.3806 | non-proximity substitution... |
| `ADDITIONAL_PROXIMITY_COST` | 0.3797 | ...plus this when the char isn't even adjacent → ~0.76 total |
| `OMISSION_COST` | 0.4670 | user skipped a letter (interior) |
| `OMISSION_COST_SAME_CHAR` | 0.3450 | user skipped one of a doubled letter (`acommodate`) |
| `OMISSION_COST_FIRST_CHAR` | 0.5256 | user skipped the FIRST letter (+13% vs interior) |
| `INSERTION_COST` | 0.7248 | user typed an extra key (interior) |
| `INSERTION_COST_SAME_CHAR` | 0.5508 | extra key doubles a letter (`untill`) — 24% cheaper |
| `INSERTION_COST_PROXIMITY_CHAR` | 0.6740 | extra key adjacent to previous (fat-finger double-hit) |
| `INSERTION_COST_FIRST_CHAR` | 0.6390 | **surcharge added on top** when the extra key is word-initial → ~1.36 total |
| `TERMINAL_INSERTION_COST` | 0.8128 | per leftover input char the candidate doesn't consume |
| `TRANSPOSITION_COST` | 0.5608 | adjacent-pair swap (+ spatial distance of the crossed taps) |
| `SPACE_OMISSION_COST` | 0.66 | missing space (two-word candidates) |
| `SPACE_SUBSTITUTION_COST` | 0.10 | ×distance-to-space-key (hit a letter instead of space) |
| `INTENTIONAL_OMISSION_COST` | 0.10 | apostrophe-class omissions (`Ive`→`I've`) — nearly free |
| `DISTANCE_WEIGHT_LENGTH` | 0.1524 | weight on normalized tap-to-key distance per matched char |
| `DISTANCE_WEIGHT_LANGUAGE` | 1.1214 | weight on the LM "improbability" term |
| `HAS_EDIT_CORRECTION_TERMINAL_COST` | 0.0362 | flat once-per-word cost if any edit was used |
| `HAS_PROXIMITY_TERMINAL_COST` | 0.0683 | flat once-per-word cost if any proximity error used |
| `AUTOCORRECT_OUTPUT_THRESHOLD` | 1.0 | autocorrect fires when suggestion's normalized score beats the typed literal's |

The load-bearing structure:

- **Insertion ≈ 1.55× omission** (0.7248 vs 0.4670): explaining away typed
  characters is the most expensive thing you can do; hypothesizing the user
  skipped a letter is cheap. Uniform costs (Aura's 6.0/edit) miss this
  entirely — it is the single direct cause of `awsome→some`.
- **Word-initial errors are surcharged everywhere**: omission +13%, insertion
  +88% (0.639 surcharge on 0.7248), proximity +4% plus the one-time 0.0779.
  This is the principled version of Aura's stopgap first-char preservation
  penalty. Users essentially never get the first letter wrong (cf. Brill &
  Moore's antler/entler point, §1.2).
- **Doubled letters are discounted** in both directions (0.345 / 0.5508), and
  apostrophes are nearly free (0.10) — matching the KCG matrix structure (§1.1)
  and Gboard's optional-key lexicon arcs (§2.2).
- **Adjacent-key substitution is ~11× cheaper than non-adjacent** (0.0694 vs
  0.7603) — the spatial model is trusted heavily. (LatinIME uses live tap
  coordinates; Aura's Bayesian tap score already covers this when tap data is
  present. The DL-proxy path is where Aura needs an adjacency discount.)
- **LM influence is bounded**: language cost = improbability × 1.1214, where
  improbability is normalized into [0,1]-ish units from the dictionary's
  0–255 log-frequency byte — so the *entire* frequency range of the lexicon
  spans about 2.4 omissions' worth of cost. Frequency tie-breaks; it cannot
  overrule the channel. [verified: `typing_weighting.h`
  `getTerminalLanguageCost` / `getNewWordBigramLanguageCost`; byte-scale
  normalization [reasoned] from dictionary format]
- **Length-normalized autocorrect trigger**: `AutocorrectionThresholdUtils::
  calcNormalizedScore` multiplies the candidate's score by
  `weight = 1 − editDistance(typed, candidate)/len(candidate)`, and hard-zeroes
  it when `editDistance ≥ len(candidate)`. [verified:
  `utils/autocorrection_threshold_utils.cpp`] For `awsome`: `some` gets weight
  1−2/4 = 0.5 while `awesome` gets 1−1/7 = 0.857 — a 1.7× ranking advantage to
  the longer candidate *before* any cost asymmetry. Short candidates reached
  through heavy edits are structurally demoted.
- Whole-word promotions: `EXACT_MATCH_PROMOTION` 1.1, and a flat
  `HAS_EDIT_CORRECTION_TERMINAL_COST` so any edited candidate pays a fixed
  penalty vs an exact match. [verified: scoring_params.cpp]

### 2.2 Gboard's FST decoder (Ouyang, Rybach, Beaufays & Riley 2017, arXiv:1704.03987)

All facts [verified: paper read in full this pass].

- Architecture: speech-style `C∘L∘G` — bi-key context transducer, key→word
  lexicon FST, n-gram word LM (~64k words, 5–10 MB), on-the-fly composition;
  same graph serves tap and gesture. Spatial model for taps: Gaussian centered
  on each key. Per-letter touch error rate on soft keyboards: **8–9%**
  (citing Azenkot & Zhai 2012).
- **Asymmetric edit handling**: substitutions come from the spatial model's
  probability over keys given the touch point (proximity-weighted); *deletions*
  (user omitted a letter) are epsilon "skip one arc per frame" transitions
  whose weight "should represent the probability of omitting the letter in the
  given context"; *insertions* (extraneous taps) are consumed without advancing
  the graph. Numeric weights are not published — but the shipped LatinIME
  values in §2.1 are Google's own concretization of the same structure.
- **Lexicon-level special edits**: apostrophe keys optional (`Ive`→`I've`) and
  repeated keys optional (second "o" in "Google") — doubling and apostrophes
  handled as near-free structural arcs, not generic edits.
- **Autocorrection trigger**: autocorrect fires when the best suggestion's
  combined spatial+LM score exceeds the *literal* (the tapped character
  sequence, scored by a character-level model so OOV words get a real
  probability) by a margin, and the decoder "applies an additional cost for
  correcting away from an already valid word... This reflects the higher user
  annoyance whenever the keyboard 'auto-corrupts' an already correctly-typed
  word" (their example: "you're far"→"you're fat"). Aura's absolute
  never-correct-valid-words rule is a strictly stronger version of the same
  principle; nothing in this research suggests weakening it.
- Curated vocabulary: LM vocabulary is hand-curated to exclude misspellings —
  relevant to Aura's 82k list hygiene (a junk entry that's 1 edit from a
  common typo is an autocorrect landmine).
- Successor work (2024–25) trains Gboard's correction models on synthetic
  typo data — heuristic transposition/omission/repetition/spatial errors
  injected into clean text (arXiv:2505.18488, federated/DP pipeline) — i.e.
  Google now *generates* channel training data from exactly the edit taxonomy
  in §4 rather than mining it. [reasoned: secondary coverage of the paper,
  not read directly]
- Decoder eval: FST decoder + post-correction cut tapping WER 6.31%→5.07% on
  a 3k-word natural typing set.

### 2.3 Apple, SymSpell, others

- Apple does not publish its keyboard scoring. Observed behavior (community
  write-ups, our own device testing) is strong preservation of the typed
  prefix — candidates overwhelmingly share the first 1–2 typed characters —
  consistent with a first-char-surcharged channel and/or prefix-indexed
  candidate generation. Since iOS 17 the ranking LM is an on-device
  transformer (announced at WWDC 2023). [reasoned — no primary source; treat
  as corroboration only]
- SymSpell (Wolf Garbe, MIT license) is a *candidate-generation* speedup
  (symmetric delete-only neighborhoods; defaults maxEditDistance=2,
  prefixLength=7; DamerauOSA distance). Its ranking is exactly the naive
  discipline Aura is outgrowing: `SuggestItem.CompareTo` sorts by edit
  distance ascending, then corpus frequency descending — so among
  equal-distance candidates the most frequent word always wins, which is the
  short-common-word failure by construction. Its compound mode estimates
  unknown-word probability as `P = 10/(N·10^len)` — an explicit
  length-based prior. Mitigations offered are bigram context
  (`LoadBigramDictionary`) and verbosity modes, not a weighted channel —
  SymSpell is a generation library, not an error model. [verified: SymSpell.cs
  source via research pass —
  https://github.com/wolfgarbe/SymSpell/blob/master/SymSpell/SymSpell.cs]
- Damerau 1964 / Peterson 1986: the canonical "~80% of misspellings are a
  single error" claim (Damerau; Peterson measured higher for typos), the
  justification for distance-≤2 candidate scans with distance-1 heavily
  favored. [verified: cited as such in P00-1037; original papers not fetched]

---

## 3. Why short high-frequency words win, and the mechanisms that stop it

Diagnosis of Aura's exemplars under uniform 6.0/edit + 2.5·(−log P):

| Typed | Intended (edits) | Winner (edits) | Why it won |
|---|---|---|---|
| awsome | awesome (1 omission) | some (2 insertions, one word-initial) | 6 vs 12 spatially — but frequency gap + first-char deletion being "free" closed 6 units |
| gaurd | guard (1 transposition) | hard (1 initial sub + 1 insertion) | transposition priced same as any edit; `hard` ~30× more frequent |
| thier | their (1 transposition) | the (1 insertion + 1 trailing insertion) | `the` is the most frequent word in English — uncapped LM outvotes anything |
| wierd | weird (1 transposition) | word (1 adjacent sub + 1 insertion) | i/o adjacent on QWERTY helps `word`; frequency does the rest |
| liason | liaison (1 omission) | lion (2 insertions) | frequency gap ≈ 3+ nats × 2.5 ≈ 8+ units > 1 extra edit |

The four production/literature mechanisms, in order of leverage:

1. **Insertion > omission asymmetry + word-initial insertion surcharge**
   (§2.1). Prefix-eating candidates (`some`, `the`, `lion`) require the most
   expensive edits in the table; suffix/interior-completing candidates
   (`awesome`, `liaison`) use the cheapest. This alone re-ranks awsome, thier,
   liason.
2. **Cheap transpositions** (0.5608 vs 0.76 substitution; Damerau's single-
   error dominance; rev[i,e]/rev[e,i] the top transposition counts in KCG).
   Fixes gaurd, thier, wierd at the channel level.
3. **Bounded LM influence** (§2.1). LatinIME: whole frequency range ≤ ~2.4
   edits. Brill & Moore use the LM only to *rescore the channel's 5-best*.
   KCG's own acress failure is the cautionary tale for letting the prior
   outvote the channel. Aura's 2.5·(−ln P) spans ~30+ units across the
   lexicon — 5 edits — which is why `the` can beat anything. **The literature
   does not length-normalize the fused score; it bounds/flattens the prior
   instead** (and Brill-Moore's channel probabilities are already
   length-appropriate because Π P(Tᵢ|Rᵢ) has one factor per partition segment,
   matched vs unmatched alike).
4. **Length-relative autocorrect confidence** (`1 − d/len(candidate)`, §2.1) as
   a final gate — orthogonal to ranking, directly punishes short candidates at
   high edit distance.

Explicit prefix-match bonuses exist too (LatinIME's Java-side
`FULL_MATCHED_WORDS_PROMOTION_RATE` 1.2 for candidates matching the entire
typed prefix [verified: comment in autocorrection_threshold_utils.cpp]), but
they're a blunter tool than pricing word-initial edits properly; Aura's
just-shipped first-char preservation penalty is subsumed by mechanism 1 and
should be retired when the table lands.

---

## 4. Keystroke-aware special edits — evidence summary

| Edit class | Evidence | Discount vs generic op |
|---|---|---|
| Adjacent-key substitution | Gboard spatial model = Gaussian over keys [verified §2.2]; LatinIME 0.0694 vs 0.7603 (11×) [verified §2.1]; 8–9% per-letter touch error rate [verified §2.2] | very large with live taps; ~2.5× for text-only proxy |
| Doubled-letter omission (`acommodate`) | LatinIME 0.345 vs 0.467 [verified]; KCG del[X,X] row maxima [verified] | ~25–30% |
| Doubling insertion (`untill`) | LatinIME 0.5508 vs 0.7248 [verified]; KCG add[X,X] row maxima [verified]; Gboard optional repeated-key arcs [verified] | ~25–35% |
| Vowel↔vowel substitution | KCG sub matrix: top 8 cells all vowel-vowel [verified]; Norvig's recommended cheap edit [verified] | ~40–50% |
| Transposition | Damerau-80% single-error family [verified: as cited]; LatinIME 0.5608 < substitution 0.7603 [verified]; KCG rev[i,e]/rev[e,i] maxima [verified] | ~25% below non-adjacent sub; consider extra discount for vowel pairs (ie/ei) |
| Adjacent-key insertion (double-hit) | LatinIME 0.674 vs 0.7248 [verified] | ~7% |
| Apostrophe omission | LatinIME INTENTIONAL_OMISSION_COST 0.10 [verified]; Gboard optional apostrophe arcs [verified] | ~80% (nearly free) |
| Space errors | LatinIME SPACE_OMISSION 0.66 / SPACE_SUBSTITUTION 0.10×dist [verified] | out of scope for word-level DP; note for multi-word later |
| Word-initial surcharge | Brill-Moore position conditioning, 13–22% rel. gains [verified]; LatinIME first-char constants [verified] | +13% omission, +88% insertion, small for proximity |

---

## 5. Public data for deriving and testing weights

### 5.1 Confusion/typo data for weights

| Source | Contents | License / status |
|---|---|---|
| KCG 1990 appendix matrices | 4 × 26×27 count matrices (del/add/sub/rev) from AP newswire typos | published in the ACL Anthology paper; transcribe freely [verified] |
| Wikipedia "Lists of common misspellings / For machines" | ~4k+ `misspelling->correction` pairs, one per line | CC BY-SA (Wikipedia text license); vendor with attribution [verified: page fetched; exact count not stated on page] |
| Roger Mitton corpora (Birkbeck 36,133 misspellings; Holbrook 1,791; Aspell 531; Wikipedia 2,455) | classic misspelling corpora, `$correct misspelling` format | **no license stated on the hosting page** — Birkbeck via Oxford Text Archive historically carried research-use terms. Safe for internal eval; get clarity before shipping derived weights [verified: titan.dcs.bbk.ac.uk/~ROGER/corpora.html fetched; license absence verified] |
| Norvig spell-testset1/2 | 270-case dev + 400-case final test (extracted from Birkbeck) | hosted at norvig.com; same Birkbeck provenance caveat [verified: files fetched, counts confirmed by parsing] |
| GitHub Typo Corpus (Hagiwara & Mita 2019) | ~350k real typo edits harvested from GitHub commits, incl. English | large and real-keyboard-flavored; license needs checking before vendoring [reasoned] |
| Twitter typo corpus (Aramaki 2010) | ~39k tweet typo pairs | availability/license unclear today [reasoned] |

### 5.2 Recommended eval suite (vendor now)

1. **Wikipedia machine-readable list** — thousands of pairs, CC BY-SA, real
   common misspellings. Split 50/50 into tune/holdout by hash of the correct
   word (so no word appears in both).
2. **Norvig testset1 (270) as a public dev set, testset2 (400) as untouched
   holdout** — tiny download, standard in the literature, directly comparable
   to Norvig's published 75%/68% uniform-cost baseline.
3. **Aura's 30 exemplars** — regression tests only, never tuned against.
4. Run all three through the existing harness metrics (fixed% / wrong% /
   breakage%). Breakage% additionally needs valid-word inputs: sample a few
   thousand valid words (weighted by frequency) and assert the product rule +
   measure near-miss margins.

Caveat: these corpora are *spelling* errors (cognitive), while taps also give
*fat-finger* errors. The Bayesian tap score path already handles the latter;
the weighted table mainly serves the text-proxy path, where cognitive-error
statistics are the right prior. [reasoned]

---

## 6. Implementation plan for Aura

### 6.1 Starting cost table (drop-in for the 6.0/edit Damerau DP)

Anchor: **interior non-adjacent substitution stays at 6.0** — today's unit —
so the existing LM weight and guard thresholds keep their meaning while we
retune. All other cells are LatinIME's shipped ratios mapped onto that anchor
(scale factor ≈ 8), adjusted where KCG counts argue for more discount.
Costs are per edit; lower = more likely.

| Operation | Interior | Word-initial* |
|---|---|---|
| Substitution — adjacent QWERTY key | 2.5 | 4.0 |
| Substitution — vowel↔vowel (non-adjacent) | 3.5 | 5.0 |
| Substitution — other | 6.0 | 7.5 |
| Transposition (adjacent pair swap) | 4.0 | 5.5 |
| Omission (typed is missing candidate's char) | 3.5 | 4.5 |
| Omission of doubled letter (cand has XX, typed has X) | 2.5 | — |
| Omission of apostrophe | 1.0 | — |
| Insertion (typed has extra char) | 6.0 | **11.0** |
| Insertion doubling previous char (typed XX for X) | 4.0 | — |
| Insertion of key adjacent to neighbor char | 5.5 | 10.5 |
| Trailing insertion (unconsumed typed suffix) | 6.5/char | — |

\* "Word-initial" = the edit consumes/produces position 0 of the candidate or
of the typed string. The 11.0 initial-insertion cell is LatinIME's
0.7248+0.639 surcharge structure [verified ratios: §2.1]; the interior cells
track 0.467→3.5, 0.345→2.5, 0.5508→4.0(nudged), 0.5608→4.0(nudged down for
Damerau/KCG transposition evidence), 0.8128→6.5. Vowel-swap and adjacency
discounts for the text-proxy path are [reasoned] from KCG counts, not LatinIME
(LatinIME gets them from live tap geometry).

Worked exemplars, spatial cost only (LM aside):

| Typed | Intended | New cost | Old wrong winner | New cost |
|---|---|---|---|---|
| awsome | awesome — interior omission `e` | **3.5** | some — initial ins `a` 11 + ins `w` 6 | 17.0 |
| gaurd | guard — transposition `au` | **4.0** | hard — initial adj-sub g→h 4 + ins `u` 6 | 10.0 |
| thier | their — transposition `ie` | **4.0** | the — ins `i` 6 + trailing `r` 6.5 | 12.5 |
| wierd | weird — transposition `ie` | **4.0** | word — adj-sub i→o 2.5 + ins `e` 6 | 8.5 |
| liason | liaison — interior omission `i` | **3.5** | lion — ins `a` 6 + ins `s` 6 | 12.0 |

Every exemplar now has ≥4.5 units of spatial headroom — but `thier→the` and
`wierd→word` still die if the LM can contribute >4.5 units of frequency gap,
which `the` (and `word` vs `weird`) can under 2.5·(−ln P). Hence 6.3.

### 6.2 DP integration (the existing Damerau DP, ~200–300 lines)

Replace the scalar edit cost with cost functions over (i, j, typed, cand):

```
sub_cost(i, j)  : cand[j]==typed[i] → 0
                  adjacent(typed[i], cand[j]) → 2.5   (proxy path only)
                  both vowels → 3.5
                  else → 6.0
                  ; if i==0 or j==0(first char): add initial surcharge (+1.5)
om_cost(j)      : cand[j]=="'" → 1.0
                  j>0 and cand[j]==cand[j-1] → 2.5    (doubled-letter omission)
                  j==0 → 4.5 else 3.5
ins_cost(i)     : i>0 and typed[i]==typed[i-1] → 4.0  (doubling)
                  i>0 and adjacent(typed[i], typed[i-1]) → 5.5
                  i==0 → 11.0 else 6.0
                  ; if i==len(typed)-k trailing beyond candidate → 6.5
trans_cost(i)   : 4.0 (+1.5 if i==0)
```

Notes:

- Recurrence shape is unchanged (`min` over sub/om/ins/trans cells);
  complexity stays O(n·m). Only the cost lookups change.
- The QWERTY adjacency map already exists (Bayesian tap model) — reuse it.
- "Doubled-letter" checks must look at the *candidate* for omissions and the
  *typed string* for insertions (asymmetric by construction).
- Keep candidate generation as-is (distance-≤2 lexicon scan). Weighted costs
  change ranking, not reachability; `some` is still generated, it just loses.
- When real tap data is present, the Bayesian tap score continues to own
  substitution cost for matched positions; the table's substitution rows apply
  only on the DL-proxy path. Omission/insertion/transposition rows apply on
  both paths (taps carry no evidence about characters that were never typed).
- Retire the first-char preservation stopgap in the same change — the initial
  surcharges are its principled replacement; keeping both double-counts.
- Optional (cheap, recommended): LatinIME-style flat `edited-word` penalty
  (~0.3) added once to any candidate ≠ typed string, sharpening the
  exact-match/edited boundary.

### 6.3 LM fusion: bound the prior

Today: `score = spatial + 2.5·(−ln P(w|prev))` — lexicon frequency range spans
~30 units ≈ 5 edits, so `the` outvotes any channel. Production practice (§2.1,
§3) bounds LM influence to ~1–2.5 edits total. Two options, in order of
preference:

1. **Compress**: convert to Zipf-band cost, `lm_cost = λ_z · (z_max − zipf(w |
   prev))` with the whole range scaled to ≤ ~12 units (2 edits): with zipf
   spanning ~[1,7], λ_z ≈ 2.0. Bigram conditioning stays (zipf of the
   conditional), but its dynamic range gets the same cap.
2. **Clamp**: keep 2.5·(−ln P) but clamp per-candidate LM cost into
   [L_min, L_min+12] where L_min is the best candidate's LM cost — i.e. cap
   the *difference*, which is all that matters for ranking.

Re-check `wierd` under option 1: spatial gap weird−word = 4.0−8.5 = −4.5;
allowed LM gap ≤ 12·(zipf(word)−zipf(weird))/6 ≈ 2·(4.9−4.0) ≈ 1.8 → weird
wins by ~2.7. `thier` vs `the`: spatial −8.5, LM gap ≈ 2·(6.7−4.8) ≈ 3.8 →
their wins by ~4.7. [reasoned arithmetic; zipf values approximate]

The frequency-scaled valid-word guard is untouched — the product rule (valid
typed words are never auto-corrected) remains absolute, and Gboard's shipped
design independently endorses pricing corrections away from valid words.

### 6.4 Optional final gate: length-relative confidence

Adopt LatinIME's normalized trigger as the last check before autocorrect
fires: `confidence_weight = 1 − D_weighted/(6.0·len(candidate))`, zero if
`D_weighted ≥ 6.0·len(candidate)` (i.e. edits ≥ candidate length). This is a
second, independent brake on short-candidate takeovers and costs three lines.
[mechanism verified: §2.1; adaptation to weighted units reasoned]

### 6.5 Tuning protocol

1. Vendor the §5.2 corpora. Freeze testset2 + the 30 exemplars as holdout.
2. Reproduce baseline numbers (current uniform costs) on all sets first —
   that's the comparison row for every experiment.
3. Tune only the ~7 free ratios (adjacency discount, vowel discount, doubling
   discounts, transposition, initial surcharges, insertion/omission ratio,
   LM range cap) by coordinate descent on tune-split fixed% subject to
   wrong% and breakage% not regressing. 7 parameters against ~2,500+ tune
   pairs cannot overfit the way 30 exemplars can.
4. Report: fixed%/wrong%/breakage% on Wikipedia-holdout, Norvig-testset2, and
   exemplar regression, per edit-type breakdown (so we can see e.g.
   transposition recall separately).
5. Device-batch the winner per the usual cadence.

### 6.6 Later step: learned Brill-Moore table

When the hand table plateaus: train `P(α→β | position)` with window ≤2 from
the vendored pairs (alignment + context expansion + fractional counts, §1.2 —
one pass, no EM loop needed per their results), keep the top ~10–30k
parameters in a trie-of-tries keyed on reversed α. Expected headroom per their
numbers: uniform→weighted single edits was 75→87-class improvement; weighted
singles→positional string edits was a further 52% relative error cut, and it
stacks with the LM (73.6% total vs weighted-singles+LM). Their decoder did a
200k-word dictionary in 50 ms on 1999 hardware — latency is a non-issue.
Toutanova-Moore pronunciation channel is the step after that, aimed at
`liason`-class phonetic errors. [verified: all numbers §1.2/1.3]

---

## Appendix: source list

- Kernighan, Church & Gale (1990), "A Spelling Correction Program Based on a
  Noisy Channel Model", COLING-90 — https://aclanthology.org/C90-2036/ (read
  in full incl. confusion-matrix appendix)
- Brill & Moore (2000), "An Improved Error Model for Noisy Channel Spelling
  Correction", ACL — https://aclanthology.org/P00-1037/ (read in full)
- Ouyang, Rybach, Beaufays & Riley (2017), "Mobile Keyboard Input Decoding
  with Finite-State Transducers" — https://arxiv.org/abs/1704.03987 (read in
  full)
- AOSP LatinIME via FUTO mirror: `native/jni/src/suggest/policyimpl/typing/
  scoring_params.cpp`, `typing_weighting.h`, `utils/
  autocorrection_threshold_utils.cpp` —
  https://github.com/futo-org/android-keyboard (fetched and read)
- Norvig, "How to Write a Spelling Corrector" — https://norvig.com/spell-correct.html
  (+ spell-testset1.txt 270 cases / spell-testset2.txt 400 cases, downloaded,
  counts verified)
- Roger Mitton's corpora page — https://titan.dcs.bbk.ac.uk/~ROGER/corpora.html
- Wikipedia machine-readable misspelling list —
  https://en.wikipedia.org/wiki/Wikipedia:Lists_of_common_misspellings/For_machines
- SymSpell source —
  https://github.com/wolfgarbe/SymSpell/blob/master/SymSpell/SymSpell.cs
  (ranking discipline verified via research pass)
- Apple iOS 17 autocorrect (secondary only): mjtsai.com/blog/2023/12/22/ios-17-autocorrect/
- Gboard synthetic-typo training (secondary): arXiv:2505.18488
- Church & Gale (1991), Statistics and Computing 1:93–103; Ristad & Yianilos
  (1997); Toutanova & Moore (2002); Damerau (1964); Peterson (1986) — cited
  via the above, not independently fetched this pass.
