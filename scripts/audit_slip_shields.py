#!/usr/bin/env python3
"""
audit_slip_shields.py — find deep-tail lexicon words that shield common
words' fat-finger slips.

THE DINT CLASS (founder report 2026-08-26, "dint knoq" -> "don't know"):
"dint" sat at rank ~47k, its only genuine use is "by dint of", and its one
practical effect was that the i->o slip for "don't" hit the real-word rule
and stayed. Removing it let the corrector fix the slip instantly, and the
learned-words store re-protects anyone who actually types it.

This audit finds every word with the same shape: rank worse than THRESHOLD,
one ADJACENT-KEY substitution from a top-COMMON word or a contraction. The
output is a REVIEW LIST, not a removal list — the fable principle governs:
a real word a person might genuinely type stays, whatever its rank. Reviewed
entries land in SLIP_SHIELD_REMOVALS in extend_lexicon_texting.py.

USAGE
    scripts/audit_slip_shields.py            # print the review list
"""

import os

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LEXICON = os.path.join(REPO, "app-host", "keyboards", "ios", "lexicon-en.txt")

TAIL_THRESHOLD = 30_000     # only words this rare are candidates
COMMON_THRESHOLD = 300      # ...shielding words this common

ROWS = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
OFFSETS = (0.0, 0.5, 1.5)
POS = {ch: (r, c + OFFSETS[r]) for r, row in enumerate(ROWS)
       for c, ch in enumerate(row)}


def adjacent(a, b):
    if a == b or a not in POS or b not in POS:
        return False
    (r1, c1), (r2, c2) = POS[a], POS[b]
    return abs(r1 - r2) <= 1 and abs(c1 - c2) <= 1.5


def main():
    lex = [w.strip() for w in open(LEXICON, encoding="utf-8")
           if w.strip() and not w.startswith("#")]
    rank = {w: i for i, w in enumerate(lex)}
    common = set(lex[:COMMON_THRESHOLD])
    contractions = {w.replace("'", ""): w for w in lex if "'" in w}

    hits = {}
    for w in lex:
        if rank[w] < TAIL_THRESHOLD or len(w) < 3 or "'" in w:
            continue
        for i, ch in enumerate(w):
            for sub in "abcdefghijklmnopqrstuvwxyz":
                if not adjacent(ch, sub):
                    continue
                cand = w[:i] + sub + w[i + 1:]
                if cand in common:
                    hits.setdefault(w, set()).add(cand)
                elif cand in contractions:
                    hits.setdefault(w, set()).add(contractions[cand])

    for w in sorted(hits, key=lambda w: rank[w]):
        shields = ", ".join(sorted(hits[w]))
        print(f"{w:14} r{rank[w]:6}  shields: {shields}")
    print(f"\n{len(hits)} candidates (tail>{TAIL_THRESHOLD}, common<{COMMON_THRESHOLD})")


if __name__ == "__main__":
    main()
