#!/usr/bin/env python3
"""
extend_lexicon_american.py — close two systematic holes in `lexicon-en.txt`.

WHY
---
The shipped lexicon is SymSpell's frequency_dictionary_en_82_765, which is
British-leaning, and the keyboard's user is American. A word that is missing
from the lexicon is not merely unknown — it is treated as a TYPO, and the
corrector then has the British spelling sitting right there to "fix" it to.
Measured 2026-08-15 against the real shipped tables:

    ok        -> on            theater   -> "the after"
    tv        -> to            catalog   -> "cat log"
    uk        -> up            offense   -> "off else"
    oh        -> of            airplane  -> "air lane"
    mr / ms   -> me            traveled  -> "tray led"
    dr        -> de            centered  -> "cent red"
    ha        -> he            counseling-> "count selling"
    mom       -> more          favorites -> favourite
    math      -> main          rumor     -> ruler

Two distinct causes, so two distinct fixes:

  A. FREQUENCY GAP. Words in the top 10k of `unigram-en.txt` — the frequency
     table this same keyboard ships — that are absent from the lexicon. If a
     word is common enough to rank in the top 10k, "not a word" is wrong by
     construction. This is what kills ok / tv / uk / oh / mr / dr / mom / math.

  B. SPELLING GAP. American spellings whose British counterpart IS in the
     lexicon. Rather than GENERATING American spellings from rules (which
     over-generates), this only ever ADDS a word SCOWL already attests as
     English, and only when a British source form is present. A rule that
     misfires produces a string that is not in the lexicon, so nothing is
     added. This is what kills favorite / theater / catalog / traveled.

SOURCE + LICENCE
----------------
/usr/share/dict/american-english, Debian package `wamerican`, which is SCOWL
(Spell Checker Oriented Word Lists) by Kevin Atkinson. Permissive BSD-style:
"Permission to use, copy, modify, distribute and sell these word lists ... is
hereby granted without fee, provided that the above copyright notice appears in
all copies". docs/research/lexicon-licensing.md names SCOWL as the recommended
zero-copyleft default for exactly this. Obligation: reproduce the notice in the
in-app acknowledgements screen — tracked in docs/research/lexicon-licensing.md.

Only WORDS are taken from SCOWL, and only as a membership test ("is this real
English"). No frequencies, no ordering, no file content is copied.

USAGE
    scripts/extend_lexicon_american.py --dry-run     # print what would change
    scripts/extend_lexicon_american.py --apply       # rewrite lexicon-en.txt
"""

import argparse
import os
import re
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KBD = os.path.join(REPO, "app-host", "keyboards", "ios")
LEXICON = os.path.join(KBD, "lexicon-en.txt")
UNIGRAM = os.path.join(KBD, "unigram-en.txt")
SCOWL = "/usr/share/dict/american-english"
BLOCKLIST = os.path.join(REPO, "scripts", "data", "lexicon-blocklist.txt")

# American -> British rewrites, applied to a candidate American word to look for
# a British source form already in the lexicon. Deliberately generous: a rule
# that misfires yields a non-word, which is not in the lexicon, so nothing is
# added. `(pattern, replacement, anchored_at_end)`.
AMERICAN_TO_BRITISH = [
    (r"or", "our", False),        # color/colour, favorite/favourite, humor/humour
    (r"iz", "is", False),         # organize/organise, realization/realisation
    (r"yz", "ys", False),         # analyze/analyse
    (r"er$", "re", True),         # center/centre, theater/theatre
    (r"ers$", "res", True),       # centers/centres
    (r"log$", "logue", True),     # catalog/catalogue, dialog/dialogue
    (r"logs$", "logues", True),   # catalogs/catalogues
    (r"se$", "ce", True),         # offense/offence, defense/defence
    (r"ses$", "ces", True),       # offenses/offences
    (r"um$", "ium", True),        # aluminum/aluminium
    (r"ll", "l", False),          # fulfillment/fulfilment, skillful/skilful
    (r"e", "ae", False),          # anesthesia/anaesthesia, estrogen/oestrogen
    (r"e", "oe", False),          # esophagus/oesophagus
]

# The single-l -> double-l family (traveled/travelled, canceling/cancelling,
# modeling/modelling, labeled/labelled). Handled separately because the doubling
# happens before a specific suffix, not anywhere in the word.
DOUBLING_SUFFIXES = ["ed", "ing", "er", "ers", "or", "ors"]

# TWO-LETTER TOKENS ARE ALMOST ALL TRAPS.
#
# The first run of this script added about ninety of them, and nearly every one
# is a single edit from a very common word — so each one silently switched OFF
# the correction of a real typo, because a word in the lexicon is protected by
# the absolute rule. `ti` blocked `to`, `ot` blocked `of`, `ta` blocked `to`,
# `ne` blocked `be`/`he`/`we`. The founder hit it within a day: "it's crazy ti
# code" would not correct, and `ti` was in the lexicon because SCOWL attests the
# musical note.
#
# The test that separates the keepers is not "is it a word" — SCOWL already said
# yes to all of them. It is: IS THIS STRING MORE OFTEN INTENDED AS ITSELF THAN AS
# A MISTYPING OF SOMETHING COMMON? "ok" and "tv" pass easily. "ti", "ec" and "xv"
# do not, whatever the dictionary says.
#
# Units (kg, cm, ml, ft) are real and are still dropped: they are rare in
# ordinary messages and `ft` blocking `it` costs more than `ft` earns.
#
# Same shape of judgement as TITLE_CASE_ABBREVIATIONS below — a short hand-checked
# list, because no property of the data distinguishes these.
TWO_LETTER_KEEP = {"ok", "tv", "uk", "oh", "ha", "um", "mr", "ms", "dr", "vs"}

# The one place a curated list is unavoidable, so it is small and it says why.
#
# The case filter in `read_scowl` rejects title-case-only entries, because those
# are surnames and places ("Beyer", "Le", "Di") and adding a surname to the
# lexicon makes it a correction TARGET — a real typo can then be "corrected"
# into somebody's name. Honorifics are title-case for the same reason but are
# not names, and Debian's SCOWL carries them WITHOUT the trailing period ("Mr",
# not "Mr."), so nothing in the data distinguishes the two. Without this, `mr`
# and `dr` stayed out of the lexicon and kept autocorrecting to "me" and "de".
#
# Closed set, hand-checked. Anything else title-case stays out.
TITLE_CASE_ABBREVIATIONS = {"mr", "mrs", "ms", "dr", "st", "jr", "sr", "prof"}


def read_lexicon(path):
    header, words = [], []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            stripped = line.rstrip("\n")
            if not words and (stripped.startswith("#") or not stripped.strip()):
                header.append(stripped)
            elif stripped.strip():
                words.append(stripped.strip())
    return header, words


def read_unigram(path):
    """Words in descending frequency, header and comments dropped."""
    out = []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            stripped = line.strip()
            if not stripped or stripped.startswith("#"):
                continue
            out.append(stripped.split("\t")[0].lower())
    return out


def read_scowl(path):
    """SCOWL, normalised for membership testing.

    CASE IS THE FILTER, and it is the whole reason this returns a useful set
    rather than a pile of surnames. SCOWL is case-bearing, so an entry tells you
    what KIND of token it is:

        armor / favorite / theater   all-lowercase  -> an English word
        OK / TV / UK / DC            all-uppercase  -> an initialism people type
        Beyer / Le / Di / Si / Na    title-case     -> a surname, a place, or a
                                                       chemical symbol

    Accepting title-case-only entries put `beyer` in the first run of this
    script. Adding a surname to the lexicon is not harmless: it becomes a
    correction TARGET, so a real typo can be "corrected" into somebody's name.
    Rejecting them costs nothing, because every genuine word is attested in
    lower case anyway.

    Possessives and trailing periods are stripped so "Mr." reaches `mr`.
    """
    words = set()
    with open(path, encoding="utf-8", errors="ignore") as handle:
        for line in handle:
            word = line.strip()
            if not word:
                continue
            word = word.rstrip(".")
            if word.endswith("'s"):
                word = word[:-2]
            if not word:
                continue
            if word.islower() or word.isupper() or word.lower() in TITLE_CASE_ABBREVIATIONS:
                words.add(word.lower())
    return words


def british_candidates(american):
    """British spellings this American word could have come from."""
    out = set()
    for pattern, replacement, _ in AMERICAN_TO_BRITISH:
        for match in re.finditer(pattern, american):
            candidate = american[:match.start()] + replacement + american[match.end():]
            if candidate != american:
                out.add(candidate)
    for suffix in DOUBLING_SUFFIXES:
        if american.endswith(suffix):
            stem = american[:-len(suffix)]
            if stem and stem[-1].isalpha() and stem[-1] not in "aeiou":
                out.add(stem + stem[-1] + suffix)
    return out


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--limit-preview", type=int, default=60)
    args = parser.parse_args()
    if not args.apply and not args.dry_run:
        parser.error("pass --dry-run or --apply")

    if not os.path.exists(SCOWL):
        sys.exit(f"missing {SCOWL} — install the Debian package `wamerican`")

    header, words = read_lexicon(LEXICON)

    # REMOVALS FIRST, so nothing below can re-add one and so the counts printed
    # describe the finished list. See scripts/data/lexicon-blocklist.txt for why
    # these do damage in both directions — protected from correction AND
    # reachable as a correction target.
    blocked = set()
    if os.path.exists(BLOCKLIST):
        with open(BLOCKLIST, encoding="utf-8") as handle:
            for line in handle:
                line = line.strip()
                if line and not line.startswith("#"):
                    blocked.add(line.lower())
    removed = [w for w in words if w in blocked]
    if removed:
        words = [w for w in words if w not in blocked]
        print(f"removed {len(removed)} blocked words: {', '.join(removed[:8])}"
              + (" ..." if len(removed) > 8 else ""))

    known = set(words)

    # RESERVED: the apostrophe-stripped form of every contraction in the
    # lexicon. `Lexicon.apostropheRestorations` maps "hes" -> "he's" and "shes"
    # -> "she's", but ONLY while the stripped spelling is not itself a word —
    # `TapAwareCorrector` gates restoration on `!literalIsKnownWord`, so that
    # dropped apostrophes are fixed while genuine words like "its" and "cant"
    # are left exactly as typed. SCOWL happily attests "hes" and "shes" as
    # plurals of "he" and "she", and adding them silently broke both
    # restorations — caught by FounderReportedCasesTests, which is why that file
    # exists. A rare plural is worth far less than a working contraction.
    reserved = {word.replace("'", "") for word in words if "'" in word}
    unigram = read_unigram(UNIGRAM)
    scowl = read_scowl(SCOWL)

    # A: frequency gap. SCOWL-attested so the table's own noise ("ot", "th",
    # "ing") does not become an unfixable "word" — a two-letter non-word added
    # here would make a real typo permanently uncorrectable.
    frequency_gap = []
    for rank, word in enumerate(unigram):
        if word in known or word in dict(frequency_gap):
            continue
        if not word.isalpha() or len(word) < 2:
            continue
        if len(word) == 2 and word not in TWO_LETTER_KEEP:
            continue
        if word not in scowl or word in reserved or word in blocked:
            continue
        frequency_gap.append((word, rank))

    # B: spelling gap.
    added_b = {w for w, _ in frequency_gap}
    spelling_gap = []
    for american in sorted(scowl):
        if american in known or american in added_b or american in reserved:
            continue
        if american in blocked:
            continue
        if not american.isalpha() or len(american) < 3:
            continue
        for british in british_candidates(american):
            if british in known:
                spelling_gap.append((american, words.index(british)))
                added_b.add(american)
                break

    print(f"lexicon: {len(words)} words")
    print(f"A. frequency gap (top-10k unigram, SCOWL-attested): {len(frequency_gap)}")
    for word, rank in frequency_gap[:args.limit_preview]:
        print(f"     {word}  (unigram rank {rank})")
    if len(frequency_gap) > args.limit_preview:
        print(f"     ... and {len(frequency_gap) - args.limit_preview} more")
    print(f"B. American spellings with a British source in the lexicon: {len(spelling_gap)}")
    for word, position in spelling_gap[:args.limit_preview]:
        print(f"     {word}  (beside lexicon position {position})")
    if len(spelling_gap) > args.limit_preview:
        print(f"     ... and {len(spelling_gap) - args.limit_preview} more")

    if not args.apply:
        return

    # Insert each word at its target position. Descending so earlier insertions
    # do not shift the positions of later ones.
    additions = sorted(frequency_gap + spelling_gap, key=lambda pair: -pair[1])
    for word, position in additions:
        words.insert(min(position, len(words)), word)

    with open(LEXICON, "w", encoding="utf-8") as handle:
        for line in header:
            handle.write(line + "\n")
        for word in words:
            handle.write(word + "\n")
    print(f"\nwrote {LEXICON}: {len(words)} words (+{len(additions)})")


if __name__ == "__main__":
    main()
