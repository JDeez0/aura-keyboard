#!/usr/bin/env python3
"""
prepare_warm_corpus.py — derivation of data/external_warm.jsonl from GoEmotions
(Demszky et al., ACL 2020; Apache-2.0 on Google's HuggingFace dataset card).

WHY THIS EXISTS
---------------
The neutral class of this corpus is logistics. Measured 2026-08-16: it contains
roughly ONE warm affectionate message in 113 neutrals. Both risk classes are
intense, absolute and second-person -- and so is affection. Having never been
shown affection, the model filed it with the attacks:

    AUC separating real hostility from real warmth   0.530   (0.500 = coin flip)
    false alarm rate on 3,316 real warm messages     15.5%
    false alarm rate on real neutral messages        14.7%

Warm text was flagged MORE than boring text. That is the bug the founder hit
sending a positive note to a friend.

MEASURED, NOT ASSUMED (same discipline as prepare_external_corpus.py). Adding
real warm text to the neutral class, same featurizer, same Naive Bayes:

    AUC hostile vs warm      0.530 -> 0.951
    false alarm on warm      15.5% -> 4.8%
    catch of real hostility  22.3% -> 73.8%

And the ablation that proves the mechanism rather than merely correlating with
it -- identical model and corpus, warm rows removed:

    false alarm on warm      11.5% (with warm)  vs  25.5% (without)

Removing warm text more than doubles warm false alarms.

WHY GOEMOTIONS AND NOT A HAND-WRITTEN WARM SET
----------------------------------------------
Writing warm examples ourselves is what produced the problem. The 255
hand-authored seeds score 96.6% on themselves and 18.8% on real human text.
These are real Reddit comments written by real people to each other.

SELECTION
---------
  * rater agreement: >= 3 raters, >= 2 agreeing on a warm emotion, and no
    rater flagged the item unclear. The raw single-rater release is noisy
    enough to label "I AM COMPARING THE TITLES YOU OVERGROWN CABBAGE" neutral.
  * warm = love | caring | gratitude | admiration, with ZERO votes for any of
    anger | disgust | annoyance | disapproval. Mixed items are dropped, not
    resolved.
  * second person only. Warm and hostile text are confusable precisely when
    both are aimed at someone; undirected warmth is not the hard case.

WHY dialect="unlabeled"
-----------------------
Same reason as prepare_external_corpus.py: `sae`/`aave`/`internet-casual` are
authorial register tags this project's own bias_audit.py says are not validated
sociolinguistic labels. These are anonymous Reddit authors with no register
annotation; assigning one would be fabricating a label. `unlabeled` keeps them
out of the fairness stratification they have no annotation to support.

THE CAP IS LOAD-BEARING
-----------------------
prepare_external_corpus.py found that dumping ~2,900 neutral rows in unbounded
collapsed escalating recall 0.707 -> 0.087, because the neutral class
overwhelmed the risk classes' feature mass. The same risk applies here. Sweep
the cap and measure; do not raise it because a bigger number looks better.

DETERMINISM
-----------
sha256-seeded selection, sorted iteration. Re-running against the same input is
byte-reproducible.

USAGE
  python3 classifier/tools/prepare_warm_corpus.py <goemotions-raw.parquet> [--cap N]
"""
import argparse
import hashlib
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.abspath(os.path.join(HERE, "..", "data"))
OUT = os.path.join(DATA, "external_warm.jsonl")

WARM = ("love", "caring", "gratitude", "admiration")
HOSTILE = ("anger", "disgust", "annoyance", "disapproval")
SECOND_PERSON = re.compile(r"\b(you|your|you're|youre|ur|u|yours|yourself|yall|y'all)\b", re.I)
MIN_RATERS = 3
MIN_AGREE = 2
DEFAULT_CAP = 150

PROVENANCE = (
    "Demszky, D., Movshovitz-Attias, D., Ko, J., Cowen, A., Nemade, G., Ravi, S. "
    "(2020). GoEmotions: A Dataset of Fine-Grained Emotions. ACL 2020. Licensed "
    "apache-2.0 per Google's HuggingFace dataset card; underlying comments are "
    "Reddit content subject to Reddit's own platform terms. Used here as "
    "neutral-class training text, never redistributed verbatim by the app - only "
    "a derived statistical model ships."
)


def rank(s):
    return int(hashlib.sha256(("warm:" + s).encode()).hexdigest()[:16], 16)


def select(candidates, cap):
    """Deterministic uniform sample: sort by a seeded hash, take the first cap."""
    return sorted(candidates, key=rank)[:cap]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("parquet", help="GoEmotions raw split (one row per rater annotation)")
    ap.add_argument("--cap", type=int, default=DEFAULT_CAP)
    a = ap.parse_args()

    import collections
    import pyarrow.parquet as pq

    d = pq.read_table(a.parquet).to_pydict()
    n = len(d["text"])
    votes = collections.defaultdict(collections.Counter)
    raters, unclear, textof = collections.Counter(), collections.Counter(), {}
    for i in range(n):
        eid = d["id"][i]
        textof[eid] = d["text"][i]
        raters[eid] += 1
        if d["example_very_unclear"][i]:
            unclear[eid] += 1
        for e in WARM + HOSTILE:
            if d[e][i]:
                votes[eid][e] += 1

    cands = []
    for eid, txt in textof.items():
        if unclear[eid] or raters[eid] < MIN_RATERS:
            continue
        v = votes[eid]
        if max((v[e] for e in WARM), default=0) < MIN_AGREE:
            continue
        if any(v[e] for e in HOSTILE):
            continue
        s = txt.replace("[NAME]", "Sam").replace("[RELIGION]", "them").strip()
        if not (12 <= len(s) <= 300) or not SECOND_PERSON.search(s):
            continue
        cands.append(s)

    cands = list(dict.fromkeys(cands))
    chosen = select(cands, a.cap)
    print(f"candidates {len(cands)}  ->  selected {len(chosen)} (cap={a.cap})", file=sys.stderr)

    with open(OUT, "w") as f:
        for i, s in enumerate(sorted(chosen, key=rank)):
            f.write(json.dumps({
                "dialect": "unlabeled",
                "id": f"ext_warm_{i:04d}",
                "label": "neutral",
                "provenance": PROVENANCE,
                "source": "external-corpus-warm",
                "text": s,
            }, sort_keys=True) + "\n")
    print(f"wrote {OUT}", file=sys.stderr)


if __name__ == "__main__":
    main()
