"""
featurize.py — word + char-ngram featurizer. SINGLE SOURCE OF TRUTH.

Every consumer (train.py, predict.py, bias_audit.py, threshold_sweep.py,
tools/export_parity_fixtures.py, and the Swift port) must go through this
function. Do not inline a copy — predict.py used to, and that is exactly the
kind of drift that silently breaks Python/Swift parity.

Feature space
-------------
  w:<tok>          word unigram
  wb:<a>_<b>       word bigram
  c3:/c4:/c5:<s>   character n-grams over the whitespace-normalized,
                   lowercased string, padded with a single leading and
                   trailing space so word boundaries are visible.

Counts vs presence
------------------
`binary=True` (the v1 default, recorded in the model's `feature_config`)
emits presence (1) rather than raw counts. Rationale, measured on this corpus:
multinomial NB over *counts* makes the total log-likelihood scale with document
length, and because each class has a different `default_ll`, long documents made
of unseen n-grams drift monotonically toward whichever class has the largest
`default_ll`. See README "Defect 3". Presence features remove the length term.

IMPORTANT (Swift parity): the token pattern is applied to the ALREADY-LOWERCASED
string, so `[a-z0-9']` is sufficient and no case folding happens inside the
character class. Uppercase input is folded first. Non-ASCII letters are NOT
matched by the word tokenizer (by design — they still appear in char-grams).
"""
import re

FEATURE_SCHEMA_VERSION = 2

TOKEN_PATTERN = r"[a-z0-9']+"
CHAR_NGRAMS = (3, 4, 5)
WORD_NGRAMS = (1, 2)

_TOKEN_RE = re.compile(TOKEN_PATTERN)
_WS_RE = re.compile(r"\s+")


def feature_config(binary: bool = True, closed_vocab: bool = True) -> dict:
    """The exact featurizer contract, embedded in the model JSON so the Swift
    port reads its parameters instead of hardcoding them."""
    return {
        "schema_version": FEATURE_SCHEMA_VERSION,
        "token_pattern": TOKEN_PATTERN,
        "lowercase": True,
        "char_ngrams": list(CHAR_NGRAMS),
        "word_ngrams": list(WORD_NGRAMS),
        "pad_char": " ",
        "binary": binary,
        "closed_vocab": closed_vocab,
    }


def normalize(text: str) -> str:
    """Lowercase, collapse internal whitespace, strip, pad with one space each
    side. This padded string is what char n-grams slide over."""
    return " " + _WS_RE.sub(" ", text.lower()).strip() + " "


def tokenize_words(text: str) -> list:
    return _TOKEN_RE.findall(text.lower())


def featurize(text: str, binary: bool = True) -> dict:
    """Return {feature: weight}. weight is 1 when binary else the raw count."""
    feats = {}

    def bump(k):
        feats[k] = feats.get(k, 0) + 1

    words = tokenize_words(text)
    for w in words:
        bump(f"w:{w}")
    for a, b in zip(words, words[1:]):
        bump(f"wb:{a}_{b}")

    s = normalize(text)
    for n in CHAR_NGRAMS:
        for i in range(len(s) - n + 1):
            bump(f"c{n}:{s[i:i + n]}")

    if binary:
        return {k: 1 for k in feats}
    return feats


def feature_type_mass(texts, binary: bool = True) -> dict:
    """Diagnostic: how much of the feature space is word vs char n-grams.
    Used by the README audit — the v0 README claimed a 'word signal' while
    86% of feature types were char n-grams."""
    from collections import Counter
    types, mass, seen = Counter(), Counter(), set()
    for t in texts:
        for f, c in featurize(t, binary=binary).items():
            kind = f.split(":", 1)[0]
            mass[kind] += c
            if f not in seen:
                seen.add(f)
                types[kind] += 1
    return {"types": dict(types), "mass": dict(mass)}
