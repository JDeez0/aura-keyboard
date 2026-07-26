"""Featurizer invariants. These are the properties the Swift port must also hold."""
import unittest

import _ctx  # noqa: F401  (path setup)
from featurize import (featurize, normalize, tokenize_words, feature_type_mass,
                       CHAR_NGRAMS, FEATURE_SCHEMA_VERSION, feature_config)


class TestNormalize(unittest.TestCase):
    def test_pads_with_single_space(self):
        self.assertEqual(normalize("hi"), " hi ")

    def test_collapses_internal_whitespace(self):
        self.assertEqual(normalize("a   b\t\tc\n\nd"), " a b c d ")

    def test_strips_before_padding(self):
        self.assertEqual(normalize("   hi   "), " hi ")

    def test_lowercases(self):
        self.assertEqual(normalize("HeLLo"), " hello ")

    def test_empty_and_whitespace_only_are_identical(self):
        # both pads survive with an empty middle -> "  ", which is too short
        # for any 3-gram, so featurize() returns {}. Swift must match exactly.
        self.assertEqual(normalize(""), "  ")
        self.assertEqual(normalize("   \t\n "), "  ")
        self.assertEqual(normalize(""), normalize("   \t\n "))


class TestTokenize(unittest.TestCase):
    def test_keeps_apostrophes(self):
        self.assertEqual(tokenize_words("don't y'all"), ["don't", "y'all"])

    def test_splits_on_punctuation(self):
        self.assertEqual(tokenize_words("hey, there! ok?"), ["hey", "there", "ok"])

    def test_keeps_digits(self):
        self.assertEqual(tokenize_words("meet at 730pm"), ["meet", "at", "730pm"])

    def test_ignores_non_ascii_letters_by_design(self):
        # documented contract, not an accident: the pattern is [a-z0-9']+
        self.assertEqual(tokenize_words("café 你好"), ["caf"])


class TestFeaturize(unittest.TestCase):
    def test_case_folding_is_an_invariant(self):
        t = "I Swear If You Do That One More Time"
        self.assertEqual(featurize(t), featurize(t.lower()))
        self.assertEqual(featurize(t), featurize(t.upper()))

    def test_upper_augmentation_is_a_no_op(self):
        # v0 emitted text.upper() as "light case variation"; it is a duplicate row
        for t in ["fine. whatever.", "i'm done", "AYE you outside"]:
            self.assertEqual(featurize(t), featurize(t.upper()), t)

    def test_whitespace_collapsing_is_an_invariant(self):
        self.assertEqual(featurize("hey there"), featurize("hey     there"))
        self.assertEqual(featurize("hey there"), featurize("  hey \t there \n "))

    def test_empty_text_has_no_features(self):
        self.assertEqual(featurize(""), {})
        self.assertEqual(featurize("   "), {})

    def test_binary_values_are_all_one(self):
        f = featurize("the the the the the", binary=True)
        self.assertTrue(all(v == 1 for v in f.values()), f)

    def test_count_mode_actually_counts(self):
        f = featurize("the the", binary=False)
        self.assertEqual(f["w:the"], 2)
        self.assertEqual(f["wb:the_the"], 1)

    def test_prefixes_are_wellformed(self):
        f = featurize("hey there friend")
        kinds = {k.split(":", 1)[0] for k in f}
        self.assertEqual(kinds, {"w", "wb", "c3", "c4", "c5"})

    def test_word_unigrams_and_bigrams(self):
        f = featurize("a b c")
        self.assertIn("w:a", f)
        self.assertIn("wb:a_b", f)
        self.assertIn("wb:b_c", f)
        self.assertNotIn("wb:a_c", f)

    def test_bigram_count_is_one_less_than_unigram_count(self):
        words = "one two three four five".split()
        f = featurize(" ".join(words), binary=False)
        n_uni = sum(v for k, v in f.items() if k.startswith("w:"))
        n_bi = sum(v for k, v in f.items() if k.startswith("wb:"))
        self.assertEqual(n_uni, len(words))
        self.assertEqual(n_bi, len(words) - 1)

    def test_char_ngram_count_matches_window_arithmetic(self):
        t = "hey there"
        s = normalize(t)
        f = featurize(t, binary=False)
        for n in CHAR_NGRAMS:
            got = sum(v for k, v in f.items() if k.startswith(f"c{n}:"))
            self.assertEqual(got, len(s) - n + 1, f"n={n}")

    def test_char_ngrams_see_word_boundaries(self):
        # the leading pad makes a word-initial trigram distinguishable
        self.assertIn("c3: he", featurize("hey"))

    def test_monotone_in_length(self):
        short = featurize("hey")
        longer = featurize("hey there friend how are you doing today")
        self.assertLess(len(short), len(longer))

    def test_unicode_survives_into_char_ngrams(self):
        f = featurize("你好")
        self.assertTrue(any(k.startswith("c3:") for k in f))
        # indexed by code point, not by byte: 2 CJK chars + 2 pads = 4 scalars
        self.assertEqual(sum(1 for k in f if k.startswith("c3:")), 2)

    def test_emoji_produces_features_but_no_words(self):
        f = featurize("🔥🔥🔥")
        self.assertFalse(any(k.startswith("w:") for k in f))
        self.assertTrue(any(k.startswith("c3:") for k in f))

    def test_deterministic_across_calls(self):
        t = "you know what, i've had it with this"
        self.assertEqual(featurize(t), featurize(t))

    def test_no_unicode_normalization_applied(self):
        # precomposed vs decomposed must NOT be equal — Swift must not normalize
        self.assertNotEqual(featurize("é"), featurize("é"))


class TestFeatureConfig(unittest.TestCase):
    def test_config_reports_current_schema(self):
        c = feature_config()
        self.assertEqual(c["schema_version"], FEATURE_SCHEMA_VERSION)
        self.assertTrue(c["binary"])
        self.assertTrue(c["closed_vocab"])
        self.assertEqual(c["char_ngrams"], [3, 4, 5])

    def test_char_ngrams_dominate_the_feature_space(self):
        """The v0 README sold this as a 'word signal'. It is not: char n-grams
        are the overwhelming majority of feature types. This test pins that
        fact so the claim cannot quietly reappear."""
        texts = ["hey are we still on for friday?",
                 "i am honestly so tired of you doing this",
                 "burn in hell, you do not get to play the victim"]
        m = feature_type_mass(texts)
        total = sum(m["types"].values())
        char = sum(v for k, v in m["types"].items() if k.startswith("c"))
        self.assertGreater(char / total, 0.75)


if __name__ == "__main__":
    unittest.main()
