"""
featurize.py — word + char-ngram featurizer.

Pure stdlib. Tokenizes into lowercase word unigrams + bigrams, plus character
3–5 grams (char-ngrams capture misspellings/slang that a word vocab misses —
useful for informal text and dialect). Returns a dict {feature: count}.
"""
import re

_TOKEN_RE = re.compile(r"[a-z0-9']+")

def tokenize_words(text: str) -> list:
    return _TOKEN_RE.findall(text.lower())

def featurize(text: str) -> dict:
    feats = {}
    words = tokenize_words(text)
    # word unigrams
    for w in words:
        feats[f"w:{w}"] = feats.get(f"w:{w}", 0) + 1
    # word bigrams
    for a, b in zip(words, words[1:]):
        k = f"wb:{a}_{b}"
        feats[k] = feats.get(k, 0) + 1
    # char n-grams (3,4,5) over the lowercased whole string with word boundaries
    s = " " + re.sub(r"\s+", " ", text.lower()).strip() + " "
    for n in (3, 4, 5):
        for i in range(len(s) - n + 1):
            k = f"c{n}:{s[i:i+n]}"
            feats[k] = feats.get(k, 0) + 1
    return feats
