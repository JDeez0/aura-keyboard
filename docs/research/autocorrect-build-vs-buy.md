# Autocorrect build-vs-buy (2026-08-11)

Founder directive: prefer open-source, buy only if necessary; on-device only. This
resolves the "should we build autocorrect ourselves?" question. Tags VERIFIED / REPORTED /
INFERENCE.

## Bottom line

**There is no off-the-shelf, drop-in, world-class autocorrect that fits Aura** (on-device,
Full-Access-OFF, closed App Store app, solo dev). The market can't serve this product. But
the honest split is favorable and matches what's already built:
- **Candidate generation + dictionary = commodity → adopt open-source data + a standard
  algorithm.** Don't hand-maintain the 300-word stub.
- **Spatial + context re-ranking + the "don't grammar-police" policy + the privacy gate =
  the differentiator → Aura owns it** (already built: SpatialWordScorer,
  ContextLanguageModel, WordCorrectionDecider, TapAwareCorrector — these are the RIGHT
  things to have built).

## Options, ruled out

- **KeyboardKit Pro** — the affordable tiers ($50–500/mo) **validate the license over a
  network call → require Full Access** (VERIFIED, keyboardkit.com/pricing + /business),
  which is fatal to Aura's Full-Access-OFF promise. Only the **business tier (~$10k/yr,
  gated to $10M-company / $1M-app revenue)** validates on-device. Integration is invasive
  (subclass their controller, adopt their services). → rejected for Aura (privacy + cost +
  open-source-first).
- **Fleksy** — dead (site gone ~2026). **Typewise / SwiftKey / Nuance-Cerence / Xploree** —
  enterprise/OEM only, not indie-licensable, abandonment risk, some cloud. **Grammarly** —
  server-side (privacy-disqualified).
- **FUTO / HeliBoard / OpenBoard** — the good open-source neural engines are
  **license-disqualified** (FUTO non-commercial; HeliBoard/OpenBoard GPL-3.0). **KenLM /
  LanguageTool** — LGPL/Java, disqualified.
- **Apple UITextChecker** — single-word spell only, no context, no real-word correction;
  guesses come back near-alphabetical (must re-rank). The free floor, not the engine.
- **Apple system autocorrect transformer** — no API for third-party keyboards
  (`inlinePredictionType` is receiver-only). Confirmed absent.
- **Apple Foundation Models** — future optional "rewrite this sentence" side-feature for the
  iOS-26 + Apple-Intelligence slice only; rate-limited in background/extensions → never the
  baseline; also excludes non-Pro devices.

## Correction to the eval's own recommendation (verified)

The whole-stack agent recommended "adopt SymSpellSwift (MIT)" — but **no such Swift repo
exists** (Sitin/Nsfalerno SymSpellSwift → 404; a search for a maintained Swift SymSpell
returns nothing). What DOES exist and is VERIFIED: **wolfgarbe/SymSpell** (C#, MIT, 3.4k★,
maintained) — the reference algorithm — and its **MIT frequency dictionaries** (en-80k.txt
1.28MB; the classic `frequency_dictionary_en_82_765.txt` + a bigram file). So the
open-source path is: **take the MIT dictionary DATA and port the small, well-defined
SymSpell algorithm to Swift (~a few hundred lines), or keep Aura's existing edit-distance
candidate generator** (it already works via `Lexicon.neighbours` + Damerau-Levenshtein) and
just feed it a real dictionary. SymSpell's advantage is speed on large dictionaries (a
precomputed delete-index), not quality — adopt it only if the existing generator is too
slow at commit; benchmark memory first (its delete-index trades RAM for speed, against the
~60MB extension ceiling).

## The resolved plan (open-source-first)

1. **Dictionary DATA (the real unblock): replace the 300-word stub** with a real permissive
   frequency list — SymSpell's MIT `en-80k`/`82_765` dict, or SCOWL+AOSP+Google-Ngram per
   `lexicon-licensing.md` (permissive default). ~10–80k words + frequencies.
2. **Candidate generation:** keep Aura's existing edit-distance generator; port SymSpell's
   symmetric-delete algorithm to Swift (MIT-attributed) only if commit-time speed on the
   full dictionary demands it (benchmark).
3. **Re-ranking + policy (KEEP — already built, this is the product):** SpatialWordScorer
   (spatial), ContextLanguageModel (context), WordCorrectionDecider (two-regime, no length
   floor, "don't grammar-police"), TapAwareCorrector (pipeline). Plus the privacy gate.
4. **Apple backstops (free, on-device, Full-Access-OFF):** UITextChecker for a spelling
   second opinion; **UILexicon to protect the user's contact names + text-replacement
   shortcuts** from being "corrected away."
5. **Context LM data:** own a small MIT-clean n-gram (SymSpell's bigram file, or a pruned
   permissive n-gram per the context-policy doc) — plugs into the ContextLanguageModel
   interface already built.
6. Wire into the live keyboard (tap buffer + apply-on-space + post-correction), device-test
   with the per-length eval harness.

## Net

Aura should **stop hand-rolling the dictionary/candidate commodity** (adopt open-source
data), **keep the spatial+context+policy+privacy layer it already built** (no vendor
provides it), and **layer Apple's free primitives** underneath. No purchase necessary —
fully open-source + Apple-framework path. The pieces already built are exactly the
un-buyable differentiator, so they were the right thing to build; only the dictionary/
n-gram DATA sourcing (which I had paused) resumes — via open-source data, not a
from-scratch corpus pipeline.
