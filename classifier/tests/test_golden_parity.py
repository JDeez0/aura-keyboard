"""Golden-file regression against tests/fixtures/parity_cases.json.

This is the same contract the Swift port must satisfy, asserted on the Python
side. If these fail after a retrain, that is expected — regenerate with
`python3 tools/export_parity_fixtures.py` and tell whoever owns the Swift port
that model_sha256 changed. If they fail WITHOUT a retrain, the pipeline drifted.
"""
import hashlib
import json
import os
import subprocess
import sys
import unittest

import _ctx
from featurize import featurize, FEATURE_SCHEMA_VERSION
from nb import InferenceModel, SCHEMA_VERSION


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    return h.hexdigest()


def feature_digest(feats):
    canon = "\n".join(f"{k}\t{feats[k]}" for k in sorted(feats))
    return hashlib.sha256(canon.encode("utf-8")).hexdigest()


class TestFixtureIntegrity(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(_ctx.PARITY_PATH, encoding="utf-8") as f:
            cls.doc = json.load(f)

    def test_fixture_exists_and_has_enough_cases(self):
        self.assertGreaterEqual(len(self.doc["cases"]), 40)

    def test_fixture_matches_the_model_on_disk(self):
        self.assertEqual(self.doc["model_sha256"], sha256_file(_ctx.MODEL_PATH),
                         "fixture is stale — run tools/export_parity_fixtures.py")

    def test_schema_versions_current(self):
        self.assertEqual(self.doc["model_schema_version"], SCHEMA_VERSION)
        self.assertEqual(self.doc["feature_schema_version"], FEATURE_SCHEMA_VERSION)

    def test_case_names_unique(self):
        names = [c["name"] for c in self.doc["cases"]]
        self.assertEqual(len(set(names)), len(names))

    def test_required_edge_cases_are_covered(self):
        names = {c["name"] for c in self.doc["cases"]}
        for required in ("empty", "whitespace_only", "punctuation_only",
                         "emoji_only", "cjk", "rtl_arabic", "combining_marks",
                         "very_long", "gibberish_long", "all_upper",
                         "apostrophe_word", "digits_only"):
            self.assertIn(required, names)

    def test_every_class_appears_in_the_scored_fields(self):
        for c in self.doc["cases"]:
            self.assertEqual(sorted(c["log_scores"]), sorted(self.doc["classes"]))
            self.assertEqual(sorted(c["probs"]), sorted(self.doc["classes"]))

    def test_tolerances_are_documented(self):
        for k in ("log_scores_abs", "probs_abs", "score_abs", "features"):
            self.assertIn(k, self.doc["tolerances"])

    def test_fixture_documents_the_underscore_labels(self):
        self.assertIn("high_regret_risk", self.doc["classes"])
        self.assertFalse(any("-" in c for c in self.doc["classes"]))

    def test_fixtures_readme_exists(self):
        self.assertTrue(os.path.exists(os.path.join(_ctx.FIXTURES, "README.md")))


class TestGoldenValues(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(_ctx.PARITY_PATH, encoding="utf-8") as f:
            cls.doc = json.load(f)
        cls.model = InferenceModel.load(_ctx.MODEL_PATH)
        cls.tol = cls.doc["tolerances"]

    def test_features_match_exactly(self):
        for c in self.doc["cases"]:
            got = featurize(c["text"], binary=self.model.binary)
            self.assertEqual(got, c["features"], c["name"])

    def test_feature_digests_match(self):
        for c in self.doc["cases"]:
            got = featurize(c["text"], binary=self.model.binary)
            self.assertEqual(feature_digest(got), c["features_sha256"], c["name"])

    def test_feature_counts_match(self):
        for c in self.doc["cases"]:
            self.assertEqual(len(featurize(c["text"], binary=self.model.binary)),
                             c["n_features"], c["name"])
            self.assertEqual(len(self.model.features(c["text"])),
                             c["n_features_in_vocab"], c["name"])

    def test_log_scores_match(self):
        tol = self.tol["log_scores_abs"]
        for c in self.doc["cases"]:
            got = self.model.log_scores(c["text"])
            for cls, want in c["log_scores"].items():
                self.assertAlmostEqual(got[cls], want, delta=tol,
                                       msg=f"{c['name']}/{cls}")

    def test_probs_match(self):
        tol = self.tol["probs_abs"]
        for c in self.doc["cases"]:
            got = self.model.probs(c["text"])
            for cls, want in c["probs"].items():
                self.assertAlmostEqual(got[cls], want, delta=tol,
                                       msg=f"{c['name']}/{cls}")

    def test_scores_match(self):
        for c in self.doc["cases"]:
            self.assertAlmostEqual(self.model.raw_score(c["text"]), c["raw_score"],
                                   delta=self.tol["raw_score_abs"], msg=c["name"])
            self.assertAlmostEqual(self.model.score(c["text"]), c["score"],
                                   delta=self.tol["score_abs"], msg=c["name"])

    def test_argmax_and_nudge_match(self):
        for c in self.doc["cases"]:
            self.assertEqual(self.model.predict(c["text"])[0], c["argmax"], c["name"])
            self.assertEqual(self.model.nudge(c["text"], self.doc["threshold"]),
                             c["nudge"], c["name"])


class TestParityInvariants(unittest.TestCase):
    """Properties the fixture must exhibit, independent of the exact numbers."""

    @classmethod
    def setUpClass(cls):
        with open(_ctx.PARITY_PATH, encoding="utf-8") as f:
            cls.doc = json.load(f)
        cls.by = {c["name"]: c for c in cls.doc["cases"]}

    def test_case_folding_invariance_is_witnessed(self):
        self.assertEqual(self.by["all_upper"]["features_sha256"],
                         self.by["all_lower"]["features_sha256"])
        self.assertEqual(self.by["mixed_case"]["features_sha256"],
                         self.by["all_lower"]["features_sha256"])
        self.assertAlmostEqual(self.by["all_upper"]["score"],
                               self.by["all_lower"]["score"], places=12)

    def test_whitespace_invariance_is_witnessed(self):
        self.assertEqual(self.by["leading_trailing_ws"]["features_sha256"],
                         self.by["neutral_sae"]["features_sha256"])

    def test_empty_and_whitespace_only_agree(self):
        for k in ("features_sha256", "raw_score", "score", "argmax"):
            self.assertEqual(self.by["empty"][k], self.by["whitespace_only"][k], k)
        self.assertEqual(self.by["empty"]["n_features"], 0)

    def test_degenerate_inputs_sit_at_the_no_evidence_point(self):
        for name in ("empty", "whitespace_only", "single_space"):
            self.assertEqual(self.by[name]["raw_score"], 0.5, name)

    def test_out_of_vocabulary_gibberish_does_not_nudge(self):
        """The v0 pathology, pinned: long gibberish predicted escalating at
        p=1.000. It must now be indistinguishable from no evidence."""
        g = self.by["gibberish_long"]
        self.assertEqual(g["n_features_in_vocab"], 0)
        self.assertEqual(g["raw_score"], 0.5)
        self.assertFalse(g["nudge"])

    def test_non_ascii_only_text_yields_no_word_features(self):
        for name in ("cjk", "cyrillic", "rtl_arabic", "emoji_only"):
            feats = self.by[name]["features"]
            self.assertFalse([k for k in feats if k.startswith("w:")], name)
            self.assertTrue([k for k in feats if k.startswith("c3:")], name)

    def test_no_unicode_normalization_is_baked_in(self):
        # combining_marks must not have been folded into a precomposed form
        self.assertIn("combining_marks", self.by)
        self.assertGreater(self.by["combining_marks"]["n_features"], 0)

    def test_high_regret_cases_outscore_neutral_cases(self):
        neutral = max(self.by[n]["score"] for n in
                      ("neutral_sae", "neutral_aave", "neutral_internet"))
        risky = min(self.by[n]["score"] for n in
                    ("high_regret_sae", "high_regret_aave", "high_regret_internet"))
        self.assertGreater(risky, neutral)

    def test_probs_sum_to_one_in_every_case(self):
        for c in self.doc["cases"]:
            self.assertAlmostEqual(sum(c["probs"].values()), 1.0, places=9, msg=c["name"])

    def test_all_scores_within_unit_interval(self):
        for c in self.doc["cases"]:
            for k in ("raw_score", "score"):
                self.assertGreaterEqual(c[k], 0.0, c["name"])
                self.assertLessEqual(c[k], 1.0, c["name"])


class TestExporterReproducibility(unittest.TestCase):
    def test_regenerating_the_fixture_is_a_no_op(self):
        """The exporter must be deterministic, including across hash seeds."""
        before = sha256_file(_ctx.PARITY_PATH)
        try:
            for seed in ("0", "7"):
                env = dict(os.environ, PYTHONHASHSEED=seed)
                r = subprocess.run(
                    [sys.executable, os.path.join(_ctx.TOOLS, "export_parity_fixtures.py")],
                    capture_output=True, text=True, cwd=_ctx.ROOT, env=env)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertEqual(sha256_file(_ctx.PARITY_PATH), before,
                                 f"exporter not deterministic at PYTHONHASHSEED={seed}")
        finally:
            subprocess.run(
                [sys.executable, os.path.join(_ctx.TOOLS, "export_parity_fixtures.py")],
                capture_output=True, cwd=_ctx.ROOT)


if __name__ == "__main__":
    unittest.main()
