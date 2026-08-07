#!/usr/bin/env python3
"""
prepare_external_corpus.py — one-shot derivation of data/external_neutral.jsonl
from the UCI SMS Spam Collection (Almeida, Hidalgo & Yamakami, ACM DOCENG'11),
"free or free for research" per the corpus's own README, ham-only, English-only.

WHY THIS EXISTS
---------------
The 270 hand-authored seeds are all one author's voice. Real out-of-domain
neutral text (ordinary SMS chatter, not written by the classifier's own author
to be a training example) is the input the on-device model actually sees, and
it's the input the seed corpus cannot represent no matter how many more seeds
that author writes. `bias_audit.py`'s own header says as much for register.

MEASURED, NOT ASSUMED (matches this project's own discipline — see README
"Ablations"): dumping all ~2,900 ham messages in unbounded, evaluated 5-fold
out-of-fold, collapsed escalating recall 0.707 -> 0.087 — the neutral class
overwhelmed the risk classes' feature weights. Capped at ~100 (this script's
default), the same out-of-fold protocol showed macro-F1 0.697 -> 0.727 with
no comparable recall collapse. The cap number is therefore load-bearing, not
a arbitrary round number — do not raise it without re-measuring exactly the
way `README.md`'s ablation table already insists on for every other knob.

WHY dialect="unlabeled" AND NOT ONE OF THE THREE REGISTER TAGS
----------------------------------------------------------------
`sae` / `aave` / `internet-casual` in seed_exemplars.jsonl are AUTHORIAL
register tags — this project's own bias_audit.py docstring is explicit that
they are not validated sociolinguistic labels. These SMS messages have no
register annotation at all (real, anonymous senders, collected for spam
research, not dialect research); calling them any one of the three tags would
be a fabricated label, not a recovered one. `dialect="unlabeled"` keeps them
out of bias_audit.py's REGISTERS stratification (Part 1) entirely — they
still train the model and enter cross-validation folds like any other row,
they just never enter a fairness comparison they have no annotation to
support.

DETERMINISM
-----------
Same discipline as generate_dataset.py: sha256-seeded RNG, sorted-order
iteration, no dependence on set iteration order or file line order.

USAGE
-----
  python3 tools/prepare_external_corpus.py <path-to-ham-lines.txt>

`<path-to-ham-lines.txt>` is one message per line, ham-only, English-only —
exactly the filtering already applied upstream when this was run (the raw
SMSSpamCollection file was split by its own `ham\t`/`spam\t` label column and
non-English lines dropped; that upstream step is not reproduced here because
it depends on a third-party langid tool, not on anything this project ships).
Re-running this script against the same input file is byte-reproducible.
"""
import hashlib
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DATA = os.path.abspath(os.path.join(HERE, "..", "data"))
OUT = os.path.join(DATA, "external_neutral.jsonl")

GLOBAL_SEED = 42
CAP = 100
MIN_WORDS = 4
MIN_CHARS = 20
MAX_CHARS = 200

SOURCE_CITATION = (
    "Almeida, T.A., Gomez Hidalgo, J.M., Yamakami, A. (2011). "
    "Contributions to the Study of SMS Spam Filtering: New Collection and "
    "Results. Proc. ACM DOCENG'11. Corpus: UCI SMS Spam Collection v.1, "
    "\"free or free for research\" per the corpus's own distribution terms. "
    "Ham subset only; used here as neutral-class training text, never "
    "redistributed verbatim — only a derived statistical model ships."
)


def _rng_key(text: str) -> bytes:
    return hashlib.sha256(f"{GLOBAL_SEED}:external-neutral:{text}".encode("utf-8")).digest()


def load_candidates(path):
    seen = set()
    out = []
    with open(path, encoding="utf-8") as f:
        for line in f:
            t = line.strip()
            if not t:
                continue
            key = t.lower()
            if key in seen:
                continue
            seen.add(key)
            n_words = len(t.split())
            if n_words < MIN_WORDS:
                continue
            if not (MIN_CHARS <= len(t) <= MAX_CHARS):
                continue
            out.append(t)
    return out


def select(candidates, cap=CAP):
    # deterministic order independent of input file's line order: sort by the
    # seeded digest of the text itself, not by position.
    ranked = sorted(candidates, key=_rng_key)
    return ranked[:cap]


def build(input_path, cap=CAP):
    candidates = load_candidates(input_path)
    chosen = select(candidates, cap)
    rows = []
    for i, text in enumerate(sorted(chosen), start=1):
        rows.append({
            "id": f"ext_neutral_{i:04d}",
            "text": text,
            "label": "neutral",
            "dialect": "unlabeled",
            "source": "external-corpus",
            "provenance": SOURCE_CITATION,
        })
    with open(OUT, "w", encoding="utf-8") as f:
        for r in rows:
            f.write(json.dumps(r, sort_keys=True))
            f.write("\n")
    print(f"candidates after filtering: {len(candidates)}")
    print(f"selected: {len(rows)} (cap={cap})")
    print(f"wrote {OUT}")
    return rows


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print(f"usage: {sys.argv[0]} <path-to-ham-lines.txt>", file=sys.stderr)
        sys.exit(64)
    build(sys.argv[1])
