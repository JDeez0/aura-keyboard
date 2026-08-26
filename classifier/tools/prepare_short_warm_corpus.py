#!/usr/bin/env python3
"""
prepare_short_warm_corpus.py — derivation of data/external_short_warm.jsonl
from GoEmotions (Demszky et al., ACL 2020; Apache-2.0 per Google's HuggingFace
dataset card).

WHY THIS EXISTS
---------------
external_warm.jsonl already derives 400 warm Reddit comments from GoEmotions
with the discipline documented in prepare_warm_corpus.py — MIN_RATERS=3,
MIN_AGREE=2, second-person, length 12-300 chars. That length floor excluded
exactly the messages the founder actually sends to friends: "miss you",
"love you", "thank you", "you up?". The shipped model scores these messages
near the 0.78 nudge threshold because the warm corpus was unable to teach
the model that short warm messages should score below the bar.

The original 400-row corpus ALSO contains 54 short messages (≤5 words), but
those are a side-effect of the longer-message filter, not an intentional
short-message corpus. The model continues to over-fire on short warm text
because the long-message filter selected from a distribution that is mostly
longer than what people actually send to friends.

MEASURED, NOT ASSUMED (same discipline as prepare_warm_corpus.py and
prepare_external_corpus.py). Three candidates inspected empirically:

  * miss you (warm, 2 words): shipped score 0.781  (just over 0.78 nudge thr)
  * love you (warm, 2 words): shipped score 0.000  (already good)
  * you up? (warm, 2 words): shipped score 0.931  (genuine ambiguity)
  * thank you so much (warm, 4 words): shipped score 0.000  (already good)

The "miss you" case is the founder-reported bug. "love you" and "thank you
so much" already work because they are present in the 400-row corpus in
sufficient quantity. "miss you" is a specific token pattern ("iss" bigram)
that the model has not seen enough warm examples of.

The prepare script below applies the SAME MIN_RATERS=3, MIN_AGREE=2,
second-person, no-hostile-vote filtering as prepare_warm_corpus.py, but
drops the 12-char floor and the 300-char ceiling to include short messages.
Cap is 200 — picked to roughly triple the existing short-warm representation
(54 -> ~250) without overwhelming the longer warm corpus. The cap is
ablation-tested; see ABLATION.md.

WHY A SEPARATE FILE
-------------------
Different length distribution = different text selection from the same source.
Keeping the existing external_warm.jsonl untouched preserves the docstring's
measured 400-row ablation; adding a sibling short corpus keeps the change
reversible and the lineage clear.

WHY dialect="unlabeled"
-----------------------
Same reason as prepare_external_corpus.py and prepare_warm_corpus.py:
`sae`/`aave`/`internet-casual` are authorial register tags this project's own
bias_audit.py says are not validated sociolinguistic labels. Anonymous Reddit
authors have no register annotation; assigning one would be fabricating a
label.

DETERMINISM
-----------
sha256-seeded selection, sorted iteration. Re-running against the same input
is byte-reproducible.

USAGE
  python3 classifier/tools/prepare_short_warm_corpus.py <goemotions-raw.parquet> [--cap N]
"""
import argparse
import collections
import hashlib
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.abspath(os.path.join(HERE, "..", "data"))
OUT = os.path.join(DATA, "external_short_warm.jsonl")

WARM = ("love", "caring", "gratitude", "admiration")
HOSTILE = ("anger", "disgust", "annoyance", "disapproval")
SECOND_PERSON = re.compile(r"\b(you|your|you're|youre|ur|u|yours|yourself|yall|y'all)\b", re.I)
MIN_RATERS = 3
MIN_AGREE = 2
MIN_CHARS = 4
MAX_CHARS = 60
MAX_WORDS = 6
DEFAULT_CAP = 200

PROVENANCE = (
    "Demszky, D., Movshovitz-Attias, D., Ko, J., Cowen, A., Nemade, G., Ravi, S. "
    "(2020). GoEmotions: A Dataset of Fine-Grained Emotions. ACL 2020. Licensed "
    "apache-2.0 per Google's HuggingFace dataset card; underlying comments are "
    "Reddit content subject to Reddit's own platform terms. Used here as "
    "neutral-class training text, never redistributed verbatim by the app - only "
    "a derived statistical model ships."
)


def rank(s):
    return int(hashlib.sha256(("short_warm:" + s).encode()).hexdigest()[:16], 16)


def select(candidates, cap):
    return sorted(candidates, key=rank)[:cap]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("parquet", help="GoEmotions raw rater parquet (one row per rater)")
    ap.add_argument("--cap", type=int, default=DEFAULT_CAP)
    ap.add_argument("--seed-exemplars", default=os.path.join(DATA, "seed_exemplars.jsonl"),
                    help="path to seed_exemplars.jsonl (for dedup)")
    ap.add_argument("--seed-exemplars-cfa", default=os.path.join(DATA, "seed_exemplars_cfa.jsonl"),
                    help="path to seed_exemplars_cfa.jsonl (for dedup, optional)")
    ap.add_argument("--external-neutral", default=os.path.join(DATA, "external_neutral.jsonl"),
                    help="path to external_neutral.jsonl (for dedup)")
    ap.add_argument("--external-warm", default=os.path.join(DATA, "external_warm.jsonl"),
                    help="path to external_warm.jsonl (for dedup)")
    ap.add_argument("--external-hostile", default=os.path.join(DATA, "external_hostile.jsonl"),
                    help="path to external_hostile.jsonl (for dedup)")
    a = ap.parse_args()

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
        if not (MIN_CHARS <= len(s) <= MAX_CHARS):
            continue
        if len(s.split()) > MAX_WORDS:
            continue
        if not SECOND_PERSON.search(s):
            continue
        cands.append(s)

    cands = list(dict.fromkeys(cands))

    # DEDUP against the existing seeds + other external corpora so the
    # sha256-seeded selection does not silently include texts that already
    # train the model. load_seeds() in generate_dataset.py also checks
    # uniqueness across all rows, so this step is not just hygiene — without
    # it, generate_dataset.py fails on a duplicate-text error.
    existing = set()
    for path in (a.seed_exemplars, a.seed_exemplars_cfa, a.external_neutral,
                 a.external_warm, a.external_hostile):
        if path and os.path.exists(path):
            with open(path, encoding="utf-8") as f:
                for line in f:
                    line = line.strip()
                    if line:
                        existing.add(json.loads(line)["text"].lower().strip())
    before_overlap = len(cands)
    cands = [c for c in cands if c.lower().strip() not in existing]
    print(f"candidates after rater/length/second-person filter: {before_overlap}", file=sys.stderr)
    print(f"candidates after dedup against existing corpus:     {len(cands)}", file=sys.stderr)

    chosen = select(cands, a.cap)
    print(f"selected {len(chosen)} (cap={a.cap})", file=sys.stderr)

    with open(OUT, "w") as f:
        for i, s in enumerate(sorted(chosen, key=rank)):
            f.write(json.dumps({
                "dialect": "unlabeled",
                "id": f"ext_short_warm_{i:04d}",
                "label": "neutral",
                "provenance": PROVENANCE,
                "source": "external-corpus-short-warm",
                "text": s,
            }, sort_keys=True) + "\n")
    print(f"wrote {OUT}", file=sys.stderr)


if __name__ == "__main__":
    main()
