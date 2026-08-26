#!/usr/bin/env python3
"""
prepare_hostile_corpus.py — derivation of data/external_hostile.jsonl from GoEmotions
(Demszky et al., ACL 2020; Apache-2.0 on Google's HuggingFace dataset card).

WHY THIS EXISTS
---------------
The companion to prepare_warm_corpus.py, and it does not work without it.

All 178 of this project's escalating / high_regret_risk seeds were written by
one author. The model has never seen a real angry message from a real person,
which is why it scores 96.6% on our sentences and 18.8% on real hostility.

MEASURED, NOT ASSUMED. Adding real warm text alone only lowers the volume --
it suppresses everything rather than discriminating:

    warm added   hostile added   AUC h-v-warm   FA warm   catch real hostility
             0               0          0.554     10.1%                  18.5%
           400               0          0.800      1.2%                   2.3%   <- quieter, not better
             0             400          0.776     18.5%                  57.7%
           400             400          0.940      1.9%                  50.0%   <- both sides
           800             800          0.948      1.5%                  44.6%
          2000            3000          0.943      0.6%                  40.0%

400/400 is the measured optimum. Past it the real text swamps the authored
seeds and catch on our own concept collapses (83.3% -> 8.3% by 2000/3000) --
the same class-mass effect prepare_external_corpus.py documented when an
unbounded neutral corpus took escalating recall from 0.707 to 0.087.

CAVEAT WORTH KEEPING IN VIEW
----------------------------
GoEmotions anger/disgust and civil_comments toxic are 31-37% profanity, while
this project's actual target is 1.7% profanity and warm text is 1.3%. This
corpus therefore teaches part of the wrong concept, and it is a stopgap that
buys a working keyboard, not the real fix. The real fix is training data for
profanity-free interpersonal regret-risk, which does not exist publicly.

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
  python3 classifier/tools/prepare_hostile_corpus.py <goemotions-raw.parquet> [--cap N]
"""
import argparse
import hashlib
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.abspath(os.path.join(HERE, "..", "data"))
OUT = os.path.join(DATA, "external_hostile.jsonl")

WARM = ("anger", "disgust")
HOSTILE = ("love", "caring", "gratitude", "admiration")
SECOND_PERSON = re.compile(r"\b(you|your|you're|youre|ur|u|yours|yourself|yall|y'all)\b", re.I)
MIN_RATERS = 3
MIN_AGREE = 2
DEFAULT_CAP = 400
# Raters agreeing at this strength or above are treated as the severe class.
SEVERE_AGREE = 3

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
        strength = max((v[e] for e in WARM), default=0)
        if strength < MIN_AGREE:
            continue
        if any(v[e] for e in HOSTILE):
            continue
        s = txt.replace("[NAME]", "Sam").replace("[RELIGION]", "them").strip()
        if not (12 <= len(s) <= 300) or not SECOND_PERSON.search(s):
            continue
        cands.append((s, strength))

    seen, uniq = set(), []
    for s_, st in cands:
        if s_ not in seen:
            seen.add(s_); uniq.append((s_, st))
    cands = uniq
    chosen = sorted(cands, key=lambda p: rank(p[0]))[:a.cap]
    print(f"candidates {len(cands)}  ->  selected {len(chosen)} (cap={a.cap})", file=sys.stderr)

    with open(OUT, "w") as f:
        for i, (s, st) in enumerate(sorted(chosen, key=lambda p: rank(p[0]))):
            f.write(json.dumps({
                "dialect": "unlabeled",
                "id": f"ext_hostile_{i:04d}",
                "label": "high_regret_risk" if st >= SEVERE_AGREE else "escalating",
                "provenance": PROVENANCE,
                "source": "external-corpus-hostile",
                "text": s,
            }, sort_keys=True) + "\n")
    print(f"wrote {OUT}", file=sys.stderr)


if __name__ == "__main__":
    main()
