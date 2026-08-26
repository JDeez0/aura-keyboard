#!/usr/bin/env python3
"""
extend_lexicon_texting.py — close the texting-register hole in `lexicon-en.txt`.

WHY
---
The shipped lexicon is a formal-English frequency list. Words missing from it
are not merely unknown — they are treated as TYPOS and "fixed" into nonsense.
Measured 2026-08-25 against the real shipped tables (founder's error report):

    gmail  -> goal        ai     -> air / a
    tryna  -> trans       rly    -> ray / role
    yo     -> to          hella  -> hell / held
    dyk    -> day         mustve -> muscle / must
    finna  -> final

One earlier 64-acronym insert (rank 400 block) proved the mechanism; this
script makes the coverage systematic across four curated categories:

  A. CONTRACTIONS the lexicon lacks (must've, would've, it'll ...). These do
     double duty: the apostrophe-restoration path can only restore contractions
     that exist in the lexicon, so adding "must've" is what turns "mustve" into
     "must've" instead of "muscle".
  B. TEXTING ACRONYMS/INITIALISMS (dyk, rly, ofc, wdym ...), joining the
     existing rank-400 block.
  C. SLANG/INTERJECTIONS (tryna, finna, hella, yo, welp ...).
  D. BRAND/TECH NAMES people type lowercase (gmail, ai, venmo ...).

Every entry below was hand-reviewed. Deliberate EXCLUSIONS, with reasons, so
nobody re-adds them:

  - "wat", "tht", "hav", "gurl"  — common deliberate spellings, but they sit on
    top of high-frequency typo paths (what/that/have/girl); protecting them
    would shield real typos. The cost outweighs the register win.
  - "im"  — must stay OUT of the lexicon: apostrophe restoration ("im"->"I'm")
    only fires for non-words.
  - "kys", "kms" — self-harm phrases; a wellness keyboard must not enshrine
    them as protected vocabulary (kms also loses its kilometres reading, an
    accepted cost).
  - "thot" — derogatory; same reasoning as the slur blocklist.
  - elongations (lmaooo, heyy, hmmm) — an unbounded family; the corrector's
    letters-only + no-close-neighbour behaviour already leaves most alone.
  - "nite" — dated register, and it sits one edit from "note"/"nice" slips.

Three keeps are deliberately RISKY and each ships with a companion rule that
gives the shielded typo back its fix (see ConfusionSetCorrector/RetroCorrector):
  - "sm" (so much) shields "i am" -> "i sm" (a/s adjacent) — confusion entry.
  - "gpt" shields "got" -> "gpt" (o/p adjacent) — confusion entry.
  - "ig" (i guess) shields "if" -> "ig" (f/g adjacent) — retro if-rule.
  - UK-register items (bruv, innit) — the user base is American (see
    extend_lexicon_american.py).
  - digit-bearing forms (b4, 2day, g2g) — the corrector never touches tokens
    with digits, so they need no protection.

RANK PLACEMENT
--------------
Rank = line index, and rank is load-bearing in three places: the guard against
correcting away from a valid word scales with it (moot here — the absolute
never-flip rule protects every lexicon word), SplitWordCorrector caps split
halves at rank 10k (2-letter halves at 300), and the completion bar is sorted
by it. Completions are why slang does NOT join the acronyms at rank 400:
"hella" at 400 would outrank "help" for the prefix "hel". Acronyms have odd
prefixes so high rank is harmless; words go at a mid rank instead.

    contractions -> after rank 700 (near the existing contraction cluster)
    acronyms     -> after rank 470 (adjacent to the existing 400-block)
    slang        -> after rank 3000
    brands/tech  -> after rank 3500

LICENSING: the lists below are original curation — single words and
initialisms are uncopyrightable facts (Feist v. Rural, US Copyright Office
Circular 33). Nothing is copied from any compiled source.

USAGE
    scripts/extend_lexicon_texting.py --dry-run   # report, incl. typo-shield audit
    scripts/extend_lexicon_texting.py --apply     # rewrite lexicon-en.txt
"""

import argparse
import os
import sys

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
KBD = os.path.join(REPO, "app-host", "keyboards", "ios")
LEXICON = os.path.join(KBD, "lexicon-en.txt")
BLOCKLIST = os.path.join(REPO, "scripts", "data", "lexicon-blocklist.txt")

# --- Category A: contractions -------------------------------------------------
# Adding a contraction whose apostrophe-stripped spelling is NOT a word arms
# automatic restoration (mustve -> must've). Ones whose stripped form IS a word
# (she'd/shed, he'll/hell, we'd/wed) gain only completions — included for
# completeness, restoration correctly stays off for them.
CONTRACTIONS = [
    "must've", "would've", "should've", "could've", "might've",
    "that'd", "that'll", "it'd", "it'll", "there'd", "there'll",
    "he'd", "they'd", "who'd", "who'll", "what'd", "what'll",
    "how'd", "where'd", "when's", "why's",
    "she'd", "we'd", "he'll", "she'll",
    "needn't", "ma'am", "o'clock", "y'all",
]

# --- Category B: acronyms/initialisms ----------------------------------------
ACRONYMS = [
    "dyk", "rly", "srsly", "ikr", "ilysm", "imy", "wdym", "wym",
    "ofc", "obv", "obvi", "omfg", "lmfao", "stfu", "ffs", "smfh",
    "idgaf", "atp", "pov", "npc", "gm", "gn", "hbd", "icymi",
    "nsfw", "smth", "dw", "gl", "tbf", "hru", "wtv", "yw",
    "ig", "sm", "rq", "pmo", "bffr", "ong", "frfr", "mhm",
]

# --- Category C: slang / casual words / interjections ------------------------
SLANG = [
    "tryna", "finna", "hella", "ima", "imma", "yall", "dunno", "outta",
    "boutta", "welp", "yikes", "oof", "oop", "whoops", "sis", "fam",
    "homie", "homies", "dawg", "yo", "yep", "yup", "nope", "nah", "naw",
    "meh", "ugh", "hmm", "umm", "uh", "uhh", "eh", "ew", "eww", "ick",
    "aww", "ooh", "yay", "woo", "woohoo", "whew", "phew", "dang", "darn",
    "heck", "gosh", "geez", "jeez", "hehe", "duh", "pfft", "bleh",
    "smol", "doggo", "kiddo", "hubby", "wifey", "bae", "cutie", "bud",
    "xoxo", "xo", "okie", "kay", "kk", "ight", "aight", "sup", "wassup",
    "hiya", "deets", "totes", "legit", "slay", "vibe", "vibes", "vibing",
    "sus", "highkey", "periodt", "stan", "simp", "ghosted",
    "situationship", "delulu", "rizz", "bussin", "sheesh", "yeet",
    "clout", "boujee", "bougie", "prolly", "probs", "thru", "tmrw",
    "tmr", "tonite", "msg", "txt", "abt", "sumn", "luv",
    "lil", "ppl", "convo", "fave", "faves", "pic", "pics", "vid",
    "vids", "finsta", "bestie", "besties", "gotcha", "gonna", "whatnot",
]

# --- Category D: brand / tech names typed lowercase --------------------------
BRANDS = [
    "gmail", "ai", "youtube", "insta", "tiktok", "snapchat", "venmo",
    "zelle", "paypal", "uber", "lyft", "doordash", "grubhub", "airbnb",
    "spotify", "netflix", "hulu", "discord", "reddit", "twitter",
    "twitch", "slack", "skype", "facetime", "imessage", "whatsapp",
    "instagram", "facebook", "fb", "etsy", "ebay", "roblox", "minecraft",
    "fortnite", "xbox", "playstation", "nintendo", "android", "wifi",
    "bluetooth", "airdrop", "chatgpt", "gpt", "copilot", "crypto",
    "bitcoin", "nft", "emoji", "emojis", "gif", "gifs", "memes",
    "selfie", "selfies", "hashtag", "vlog", "hotmail", "icloud",
]

# Conversational words whose formal-corpus rank wildly understates how this
# keyboard's users type. Rank is load-bearing: SplitWordCorrector only accepts
# a 2-letter split half at rank <= 300 ("ok see" typed as "oknsee" needs "ok"
# believable), and the completion bar sorts by rank. Promoted to the head of
# the texting-acronym region.
PROMOTIONS = {  # word -> new rank (must already exist in the lexicon)
    "ok": 290,
    "yeah": 291,
    "hey": 292,
}

# Junk-tail spellings that BLOCK apostrophe restoration: restoration only
# fires when the stripped spelling is not a word, and the SymSpell tail
# contains these as words. whats/heres/hows/wheres were removed the same way
# in commit 6ff923d; whens/whys were missed then. "the whys" survives via the
# pluralised-noun guard (ConfusionSetCorrector.isPluralisedNoun).
#
# "dint" (rank ~47k): shields the i->o slip for "don't" behind the real-word
# rule (founder report 2026-08-26, "dint knoq"). Measured on the harness:
# without it, "dint" autocorrects straight to "don't" with or without
# context. The literary "by dint of" loses protection — accepted: one revert
# (or two kept uses) teaches the learned-words store to protect it again for
# that user, and the revert chip makes the first fix one tap to undo.
REMOVALS = ["whens", "whys", "dint"]

# The rest of the dint class, found by a systematic audit (2026-08-26): every
# lexicon word at rank > 30k sitting ONE ADJACENT-KEY substitution from a
# top-300 word or a contraction — i.e. deep-tail entries whose main effect is
# shielding a common word's fat-finger slip behind the real-word rule
# ("thad" shields "that", "fou" shields "you", "spacial" is literally a
# misspelling of "spatial" living in the dictionary). Hand-reviewed against
# the founder's fable principle: every word a person might genuinely type
# stays (mow, jot, whet, yelp, mire, croup, maim, terns, hake, dud, lats,
# derails...); what goes is archaic, dialectal, or residue. Each removal is
# one-tap revertible on device, and the learned-words store re-protects any
# word a user actually uses. Audit: scripts/audit_slip_shields.py.
SLIP_SHIELD_REMOVALS = [
    "pard", "hus", "gere", "gree", "sita", "shr", "bey", "shew", "idem",
    "moet", "hoke", "hae", "hie", "internat", "thad", "lune", "mong",
    "eben", "aby", "twi", "alk", "nama", "vireo", "bast", "doss", "kine",
    "thar", "rood", "mads", "aet", "gest", "dree", "fou", "blok", "oke",
    "inti", "oud", "yous", "ivs", "yow", "jere", "stater", "kame", "jame",
    "sone", "hames", "waw", "shat", "thess", "leys", "lade", "mors",
    "kist", "leta", "homs", "wyo", "spacial", "oast", "hest", "ghats",
    "ghat", "sere", "wite", "dags", "frae", "botel", "sheol", "meed",
    "mede", "soke", "kail", "lur", "hews", "hoad", "shoa", "jook", "dahs",
    "hods", "hod", "yean", "phons", "dight", "sene", "feal", "dhow",
]

# NOTE the acronym anchor: the existing 64-acronym block sits at rank ~400,
# but rank buys these words nothing they need (protection is lexicon
# MEMBERSHIP; the absolute rule ignores rank) while a high rank makes them
# strong correction TARGETS — at rank 470 "pov" stole the "por"->"pot"
# fat-finger fix (FounderReportedCasesTests). Mid-rank keeps every protection
# and stays out of typo races.
INSERT_AFTER = {  # category -> rank AFTER which the block is inserted
    "contractions": 700,
    "acronyms": 2900,
    "slang": 3000,
    "brands": 3500,
}


def load_lexicon():
    with open(LEXICON, encoding="utf-8") as f:
        lines = f.read().splitlines()
    header, words = [], []
    for line in lines:
        (header if line.startswith("#") and not words else words).append(line)
    return header, [w for w in words if w]


def damerau1_neighbours(word, vocab_by_len):
    """Existing words within one Damerau-Levenshtein edit of `word`."""
    out = []
    for cand in vocab_by_len.get(len(word), []) + \
            vocab_by_len.get(len(word) - 1, []) + vocab_by_len.get(len(word) + 1, []):
        if cand == word:
            continue
        if damerau_leq1(word, cand):
            out.append(cand)
    return out


def damerau_leq1(a, b):
    la, lb = len(a), len(b)
    if abs(la - lb) > 1:
        return False
    if la == lb:
        diffs = [i for i in range(la) if a[i] != b[i]]
        if len(diffs) == 1:
            return True
        if len(diffs) == 2 and diffs[1] == diffs[0] + 1:
            i = diffs[0]
            return a[i] == b[i + 1] and a[i + 1] == b[i]
        return False
    if la > lb:
        a, b, la, lb = b, a, lb, la
    # one insertion into a
    for i in range(lb):
        if a[:i] == b[:i] and a[i:] == b[i + 1:]:
            return True
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--apply", action="store_true")
    ap.add_argument("--dry-run", action="store_true")
    args = ap.parse_args()
    if not (args.apply or args.dry_run):
        ap.error("pass --dry-run or --apply")

    header, words = load_lexicon()
    existing = set(words)

    with open(BLOCKLIST, encoding="utf-8") as f:
        blocked = {l.strip().lower() for l in f
                   if l.strip() and not l.startswith("#")}

    categories = [
        ("contractions", CONTRACTIONS),
        ("acronyms", ACRONYMS),
        ("slang", SLANG),
        ("brands", BRANDS),
    ]

    all_new, problems = {}, []
    seen_pack = set()
    for name, pack in categories:
        fresh = []
        for w in pack:
            wl = w.lower()
            if wl != w or not all(c.isalpha() or c == "'" for c in w):
                problems.append(f"{name}: '{w}' is not lowercase pure-alpha(+')")
                continue
            if wl in seen_pack:
                problems.append(f"{name}: '{w}' duplicated inside the pack")
                continue
            seen_pack.add(wl)
            if wl in blocked:
                problems.append(f"{name}: '{w}' is on the blocklist")
                continue
            if wl in existing:
                continue  # already covered — skip silently
            fresh.append(wl)
        all_new[name] = fresh

    if problems:
        for p in problems:
            print("PROBLEM:", p, file=sys.stderr)
        sys.exit(1)

    # Typo-shield audit: a new word one edit from a very common word could
    # shield that word's typos. Reported for human review, not auto-blocked —
    # "yo" neighbours "to"/"go" and is still correct to add.
    top = words[:2000]
    vocab_by_len = {}
    for w in top:
        vocab_by_len.setdefault(len(w), []).append(w)
    print("== typo-shield audit (new word ~ top-2000 neighbours) ==")
    for name, fresh in all_new.items():
        for w in fresh:
            close = damerau1_neighbours(w, vocab_by_len)
            if close:
                print(f"  {name}: {w}  ~  {', '.join(sorted(close)[:8])}")

    print("\n== additions ==")
    for name, fresh in all_new.items():
        print(f"  {name}: {len(fresh)} new  ({', '.join(fresh)})")
    removals = [w for w in REMOVALS + SLIP_SHIELD_REMOVALS if w in existing]
    print(f"== removals (restoration blockers) ==\n  {', '.join(removals) or '(none)'}")

    if not args.apply:
        print("\ndry run — lexicon untouched")
        return

    words = [w for w in words if w not in set(removals)]
    # Promotions: remove from the old position, insert at the new rank
    # (ascending so earlier insertions don't shift later targets).
    promoted = [(w, r) for w, r in sorted(PROMOTIONS.items(), key=lambda kv: kv[1])
                if w in set(words)]
    words = [w for w in words if w not in {p for p, _ in promoted}]
    for word, rank in promoted:
        words.insert(rank, word)
    # Insert each block after its anchor rank, deepest anchor first so earlier
    # insertions don't shift later anchors.
    for name, fresh in sorted(all_new.items(),
                              key=lambda kv: -INSERT_AFTER[kv[0]]):
        anchor = INSERT_AFTER[name]
        words[anchor:anchor] = fresh

    with open(LEXICON, "w", encoding="utf-8") as f:
        f.write("\n".join(header) + "\n")
        f.write("\n".join(words) + "\n")
    print(f"\napplied — lexicon now {len(words)} words")


if __name__ == "__main__":
    main()
