#!/usr/bin/env python3
"""
embedding_probe.py — reusable harness for the "does an embedding model beat
the shipped Naive Bayes classifier" question (issues #227, #236, #245).

WHY THIS FILE EXISTS
---------------------
Three times now (#246, #247, #248) an issue has described real measurements —
a Granite fp32/int8 head-to-head, a difference-vector score that "nearly
doubled the catch rate", a whitening test — with no corresponding script ever
committed. The numbers are real (they're specific, they cite exact figures and
sometimes get corrected in a follow-up comment), the code that produced them
just never made it into git. Whoever ran it, it lived in a working tree that
didn't survive the session.

This is that script, committed, so the next measurement is reproducible rather
than re-described from memory. It implements the ONE piece of the prior
research that's independently confirmed on real data (#236's JDeez0 comment):
difference-vector scoring — score a message by its cosine similarity to
(mean(class_a) - mean(class_b)) in embedding space, rather than raw distance
to a class centroid. Whitening was tested and refuted in the same comment
(the STS-benchmark number it was justified by doesn't transfer to valence
separation) — deliberately NOT implemented here to avoid re-committing a
technique already measured not to work.

WHAT THIS SCRIPT CANNOT DO
---------------------------
Every labeled corpus committed to this repo (classifier/data/*.jsonl) has
NO "warm"/affectionate register — the whole point of #224/#236/#237's
research. That register only exists in Jasper's own real, private messages,
which were tested by hand (#227's latest comment, e71a78d) and were never and
should never be committed here. So this script can replicate the escalating/
high_regret_risk-vs-neutral comparison on committed data, but it CANNOT
reproduce the warm-false-alarm numbers quoted in #227/#236 — there is nothing
to reproduce them against.

To actually re-run that comparison: drop a local, gitignored JSONL of
register-labeled real messages (schema below) next to this file's --external
argument and run it there. Never commit that file.

CORPUS SCHEMA
-------------
One JSON object per line: {"text": str, "label": one of nb.ALL_CLASSES,
"register": optional str, e.g. "warm"}. `register` overrides `label` as the
grouping key when --group-by register is passed.

USAGE
-----
  python3 tools/embedding_probe.py                 # committed data only
  python3 tools/embedding_probe.py --external /path/to/private_warm.jsonl \
      --group-by register --axis warm:hostile
  python3 tools/embedding_probe.py --model ibm-granite/granite-embedding-30m-english

Requires sentence-transformers (not a repo dependency — this script is the
one place that needs it): `python3 -m venv .venv && .venv/bin/pip install
sentence-transformers` from classifier/, matching the .venv convention
scripts/vm_build.sh already excludes from rsync.
"""
import argparse
import json
import os
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.abspath(os.path.join(HERE, "..", "src"))
DATA = os.path.abspath(os.path.join(HERE, "..", "data"))
sys.path.insert(0, SRC)
from nb import read_jsonl  # noqa: E402

DEFAULT_MODEL = "ibm-granite/granite-embedding-30m-english"
DEFAULT_CORPORA = ["seed_exemplars.jsonl"]


def load_rows(paths, group_by):
    rows = []
    for p in paths:
        full = p if os.path.isabs(p) else os.path.join(DATA, p)
        for r in read_jsonl(full):
            key = r.get(group_by) or r.get("label")
            if not key or "text" not in r:
                continue
            rows.append({"text": r["text"], "group": key})
    return rows


def difference_axis(embeddings, groups, pos, neg):
    import numpy as np

    pos_vecs = np.array([e for e, g in zip(embeddings, groups) if g == pos])
    neg_vecs = np.array([e for e, g in zip(embeddings, groups) if g == neg])
    if len(pos_vecs) == 0 or len(neg_vecs) == 0:
        sys.exit(f"axis groups not found in data: {pos!r} has {len(pos_vecs)} rows, "
                  f"{neg!r} has {len(neg_vecs)} rows")
    axis = pos_vecs.mean(axis=0) - neg_vecs.mean(axis=0)
    return axis / np.linalg.norm(axis)


def evaluate(rows, model_name, pos_group, neg_group, other_groups):
    import numpy as np
    from sentence_transformers import SentenceTransformer

    print(f"loading {model_name} ...", file=sys.stderr)
    model = SentenceTransformer(model_name)
    texts = [r["text"] for r in rows]
    groups = [r["group"] for r in rows]
    embeddings = model.encode(texts, normalize_embeddings=True, show_progress_bar=False)

    axis = difference_axis(embeddings, groups, pos_group, neg_group)
    scores = embeddings @ axis

    by_group = defaultdict(list)
    for s, g in zip(scores, groups):
        by_group[g].append(s)

    print(f"\ndifference-vector axis: {pos_group} - {neg_group}, n={len(rows)}")
    print(f"{'group':<20}{'n':>6}{'mean':>10}{'min':>10}{'max':>10}")
    for g in sorted(by_group):
        v = np.array(by_group[g])
        print(f"{g:<20}{len(v):>6}{v.mean():>10.4f}{v.min():>10.4f}{v.max():>10.4f}")

    # Threshold sweep: report catch rate on pos_group at each false-alarm rate
    # on neg_group, so this is comparable to the budget-matched tables quoted
    # in #227/#236 without hardcoding a single operating point.
    neg_scores = np.array(sorted(by_group[neg_group]))
    pos_scores = np.array(by_group[pos_group])
    print(f"\ncatch rate on {pos_group!r} at matched false-alarm rate on {neg_group!r}:")
    for fa_rate in (0.02, 0.05, 0.10):
        idx = int(round((1 - fa_rate) * (len(neg_scores) - 1)))
        thresh = neg_scores[idx]
        catch = (pos_scores >= thresh).mean()
        print(f"  fa={fa_rate:.0%}  threshold={thresh:.4f}  catch={catch:.1%}")


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                  formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--model", default=DEFAULT_MODEL)
    ap.add_argument("--corpus", action="append", default=None,
                     help="JSONL file(s) under classifier/data/, or absolute paths "
                          "for private/gitignored files. Repeatable. "
                          f"Default: {DEFAULT_CORPORA}")
    ap.add_argument("--external", default=None,
                     help="shortcut for one extra --corpus, meant for a local, "
                          "gitignored, register-labeled file (see module docstring)")
    ap.add_argument("--group-by", default="label", choices=["label", "register"])
    ap.add_argument("--axis", default="high_regret_risk:neutral",
                     help="pos:neg group names for the difference vector")
    args = ap.parse_args()

    corpora = list(args.corpus) if args.corpus else list(DEFAULT_CORPORA)
    if args.external:
        corpora.append(args.external)

    rows = load_rows(corpora, args.group_by)
    if not rows:
        sys.exit("no rows loaded — check --corpus/--group-by")

    pos, neg = args.axis.split(":", 1)
    evaluate(rows, args.model, pos, neg, other_groups=None)


if __name__ == "__main__":
    main()
