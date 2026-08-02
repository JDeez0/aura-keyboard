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
  s:<name>         structural features — bucketed counts of punctuation runs,
                   letter elongation, and shouting, independent of which exact
                   words were typed. See "Typo/noise robustness" below.

Typo/noise robustness
----------------------
Word features (`w:`, `wb:`) are exact-string matches: a single mistyped
character drops that token from the vocabulary entirely. Measured against the
252-seed corpus with simulated QWERTY-adjacent-key noise
(`classifier/tools/noise.py`), recall on risk-class text degrades gracefully
(95% at 0% char error to 90% at 20% char error — well above realistic
uncorrected mobile typing error rates, which published HCI studies put at
roughly 1-8%) because char n-grams still partially overlap a misspelled word.
But that overlap is incidental, not engineered, and it depends on the training
corpus already containing similar char-grams — which it does not test for
noisy input at all (`data/seed_exemplars.jsonl` is 100% correctly-spelled).

The `s:` features exist because a message's *shape* — repeated punctuation,
ALL CAPS, elongated letters ("sooooo") — carries escalation signal that
survives typos completely, since it never depends on which word was typed or
whether it was spelled correctly. This is deliberately weighted toward
structure over exact lexical identity, per the same reasoning that already
motivated char n-grams over word-only features.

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

FEATURE_SCHEMA_VERSION = 3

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


_LETTER_RUN_RE = re.compile(r"([a-zA-Z])\1{2,}")  # a LETTER repeated 3+ times — not whitespace/punct
_EXCL_RUN_RE = re.compile(r"!+")
_QUEST_RUN_RE = re.compile(r"\?+")


def _bucket(n: int, edges: tuple) -> str:
    """First edge label n is strictly less than; last label if n exceeds all edges."""
    for edge, label in edges:
        if n < edge:
            return label
    return edges[-1][1]


def structural_features(text: str) -> dict:
    """Punctuation/repetition/shouting features — see the module docstring's
    "Typo/noise robustness" section for why these exist. All bucketed rather
    than raw-valued so they fit the same binary-presence feature space as
    everything else; a raw count feature would reintroduce the length-scaling
    problem `binary=True` exists to avoid (see the class docstring above).

    STRICTLY EVIDENCE-BASED: a feature is only emitted when something notable
    is actually present (a punctuation run, elongation, shouting). There is no
    "nothing notable" / "0" bucket for any of these, and deliberately no
    message-length feature at all — either would fire on every input including
    empty strings and pure gibberish, which breaks two load-bearing invariants
    `nb.InferenceModel` and its tests are built around: "zero in-vocab features
    means exactly no opinion" (`raw_score("") == 0.5`) and "closed-vocab
    scoring must not drift with length" (`test_out_of_vocabulary_text_does_not
    _drift_with_length` — the actual v0 defect this whole model exists to
    fix). An always-on structural feature would silently reintroduce a version
    of that defect through a different door.
    """
    feats = {}

    excl_max = max((len(m.group(0)) for m in _EXCL_RUN_RE.finditer(text)), default=0)
    if excl_max >= 1:
        feats[f"s:excl_run_{_bucket(excl_max, ((2, '1'), (3, '2'), (10**9, '3plus')))}"] = 1

    quest_max = max((len(m.group(0)) for m in _QUEST_RUN_RE.finditer(text)), default=0)
    if quest_max >= 1:
        feats[f"s:quest_run_{_bucket(quest_max, ((2, '1'), (3, '2'), (10**9, '3plus')))}"] = 1

    if re.search(r"[!?]\s*[!?]", text) and len({c for c in text if c in "!?"}) > 1:
        feats["s:mixed_punct"] = 1

    if _LETTER_RUN_RE.search(text):
        feats["s:elongated"] = 1

    # NOT implemented: an ALL-CAPS/"shouting" feature. It would inherently need to read case
    # before folding, which conflicts with `test_case_folding_is_an_invariant` — a deliberate,
    # tested guarantee (Swift parity: "the token pattern is applied to the ALREADY-LOWERCASED
    # string"). Shouting is a real, likely-valuable signal for this task; adding it requires
    # deciding to carve out an explicit case-sensitive exception to that invariant, not silently
    # breaking it. Left as a flagged decision rather than resolved here.

    return feats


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

    for k in structural_features(text):
        bump(k)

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
