"""
noise.py — simulates realistic mobile-keyboard typing errors.

Used two ways:
  1. Training-side data augmentation (`generate_dataset.py --augment-noise`) —
     so the model's own n-gram vocabulary has been exposed to typo'd text,
     not only correctly-spelled seeds.
  2. Evaluation — measuring recall/false-nudge-rate degradation under
     increasing simulated error rates, the way `bias_audit.py` measures
     degradation across dialect registers. Same idea, different axis.

The QWERTY adjacency table mirrors `Autocorrect.swift`'s `QWERTYAdjacency` and
the Kotlin port in `android/app/core/.../Lexicon.kt` — the physical layout is
the same table for a reason: it should generate the same *kind* of errors
those modules are built to correct, not an arbitrary noise model unrelated to
what a real keyboard actually produces.
"""
import random

QWERTY_ADJACENCY = {
    "q": "wa", "w": "qeas", "e": "wrsd", "r": "etdf", "t": "ryfg",
    "y": "tugh", "u": "yihj", "i": "uojk", "o": "ipkl", "p": "ol",
    "a": "qwsz", "s": "awedxz", "d": "serfcx", "f": "drtgvc", "g": "ftyhbv",
    "h": "gyujnb", "j": "huikmn", "k": "jiolm", "l": "kop",
    "z": "asx", "x": "zsdc", "c": "xdfv", "v": "cfgb", "b": "vghn",
    "n": "bhjm", "m": "njk",
}

# Relative frequency of error types among real mobile-typing mistakes, per the
# HCI literature on soft-keyboard input: substitution (fat-finger, adjacent
# key) dominates; omission (missed key) and insertion (double-tap) are rarer.
# Transposition (swapped adjacent letters) is rarer still. Kept as relative
# weights, not absolute probabilities — `rate` scales all of them together.
_SUBSTITUTION_SHARE = 0.70
_OMISSION_SHARE = 0.20
_INSERTION_SHARE = 0.10


def inject(text: str, rate: float, rng: random.Random) -> str:
    """Return `text` with simulated per-character keyboard noise at `rate`
    (roughly the fraction of alphabetic characters affected). `rate=0` returns
    `text` unchanged. Deterministic for a given `rng`."""
    if rate <= 0:
        return text

    out = []
    for ch in text:
        lower = ch.lower()
        if lower not in QWERTY_ADJACENCY or rng.random() >= rate:
            out.append(ch)
            continue

        roll = rng.random()
        if roll < _OMISSION_SHARE:
            continue  # missed keystroke
        if roll < _OMISSION_SHARE + _INSERTION_SHARE:
            out.append(ch)
            out.append(rng.choice(QWERTY_ADJACENCY[lower]))
            continue
        # substitution — adjacent key, same case as the original
        replacement = rng.choice(QWERTY_ADJACENCY[lower])
        out.append(replacement.upper() if ch.isupper() else replacement)

    return "".join(out)
