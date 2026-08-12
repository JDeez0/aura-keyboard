# Lexicon licensing for a commercial closed-source App Store keyboard (2026-08-11)

Resolves the word-list licensing question gating autocorrect step 6 (`autocorrect-master-
plan.md`). Founder asked for exact obligations before choosing sources. Tags VERIFIED
(read the actual license file) / REPORTED / INFERENCE.

## Bottom line

A rich, commercial-safe English word+frequency list is buildable from **permissive sources
only — SCOWL + AOSP + Google Ngram — with zero copyleft and zero App Store DRM tension.**
That is the recommended default. CC-BY-SA sources (wordfreq, wiktextract, hermitdave) are
*usable* for more coverage but add ShareAlike + a real-but-low-risk App Store DRM tension;
their ShareAlike reaches only the **data file**, never Aura's app code, provided the
dictionary stays a separate bundled resource (which it is anyway).

## Recommended default stack (zero copyleft, zero DRM question, code untouched)

- **SCOWL** (permissive MIT/BSD-like, VERIFIED `en-wl/wordlist` Copyright) — the valid-word
  vocabulary. Obligation: reproduce the copyright/permission notice in an in-app
  acknowledgements screen. (For a word list ≤ size 80, non-AU, one notice suffices.)
- **AOSP `en_US_wordlist.combined`** (Apache-2.0, VERIFIED NOTICE) — words + frequencies +
  the exact keyboard binary-dictionary format, permissively licensed, patent grant
  included. Obligation: ship the Apache-2.0 NOTICE + "The Android Open Source Project"
  attribution. (The decompressed file is pure data — add the NOTICE yourself.)
- **Google Books Ngram** (permissive, REPORTED via wordfreq NOTICE.md) — extra frequency
  signal; attribution optional courtesy.

This gives words + real frequencies with no ShareAlike, no LGPL/GPL, no App-Store DRM
issue, and Aura's proprietary code untouched.

## Optional coverage layer (only with mitigations)

For maximum coverage (rare words, inflections, subtitle/conversational frequency,
multilingual), layer in **wordfreq** and/or **wiktextract** (+ **hermitdave** subtitle
counts) — all **DATA CC-BY-SA-4.0** (code MIT/Apache; VERIFIED). Requires three mitigations:
1. Keep the derived dictionary as a **separate resource file** (not transpiled into
   source) — then ShareAlike binds only the data blob, never the app code (CC-BY-SA §3(b)
   "Adapted Material"; the engine merely *reads* the file at runtime → not derivative).
   VERIFIED against the legalcode.
2. **Republish the exact derived word list separately** under CC-BY-SA-4.0 (public repo/
   download) with full attribution — satisfies ShareAlike distribution AND defuses the
   App-Store anti-DRM tension (CC-BY-SA §2(a)(5) bars applying DRM that restricts
   recipients' rights; FairPlay is such a measure — the same clause family that got GPL
   apps pulled, REPORTED; materially weaker for CC-BY-SA *data* than GPL *code*, and this
   external channel removes the substance of it).
3. **Full in-app attribution** in an Acknowledgements/Open-Source-Licenses screen:
   creator (wordfreq → **"Robyn Speer"**, exact name mandatory; wiktextract → "Wiktionary
   contributors"; hermitdave → "Hermit Dave" + OpenSubtitles), copyright notice,
   CC-BY-SA-4.0 license + URI, warranty disclaimer, source URI, and an indication the data
   was modified (pruned/compiled).

## Avoid outright

- **Leipzig Corpora** — CC-BY-NC (non-commercial): hard blocker for a paid/commercial app
  (REPORTED — page bot-walled, verify before relying, but NC is disqualifying if true).
- **Raw SUBTLEX** — no clean commercial license; wordfreq's Brysbaert grant is specific to
  wordfreq, not general.
- **Hunspell en_US OpenOffice.org lineage** (LGPL) and **Lightproof** files (GPL-v2) —
  copyleft, unsafe for a FairPlay-wrapped closed binary. NOTE the trap: the *SCOWL-derived*
  Hunspell `.dic`/`.aff` in the same LibreOffice tree IS safe (permissive) — but don't grab
  "the Hunspell en_US dictionary" generically; take the SCOWL-derived files or generate
  from SCOWL directly. Non-English Hunspell dicts need per-language license checks (many
  are GPL/LGPL/MPL tri-licensed).

## Decision

Recommended: **ship the permissive default stack (SCOWL + AOSP + Google Ngram)** — richest
coverage with zero legal housekeeping beyond short attribution notices. Revisit the
CC-BY-SA coverage layer only if the permissive list proves insufficient in the eval
harness; the mitigations are known and modest if so. This unblocks autocorrect step 6.

Verification: license files read directly via `gh api`/WebFetch (SCOWL Copyright, wordfreq
LICENSE/NOTICE, wiktextract LICENSE, hermitdave README, AOSP NOTICE, LibreOffice
dictionaries/en READMEs, CC-BY-SA-4.0 legalcode §2(a)(5)/§3(a)(1)/§3(b), CC DRM FAQ). GPL/
VLC App-Store precedent and Leipzig/SUBTLEX terms are REPORTED (verify before relying).
