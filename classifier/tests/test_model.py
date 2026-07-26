"""Model maths, serialization round-trip, threshold monotonicity, and the
OOV/length pathology that closed-vocab inference exists to prevent."""
import json
import math
import os
import tempfile
import unittest

import _ctx
import metrics as M
from nb import (MultinomialNB, InferenceModel, read_jsonl, SCHEMA_VERSION,
                RISK_CLASSES, ALL_CLASSES, calibrate_platt, _apply_platt,
                _sigmoid, _logit)

TRAIN = os.path.join(_ctx.DATA, "train.jsonl")


def small_corpus():
    return [
        {"text": "hey are we still on for friday", "label": "neutral"},
        {"text": "grabbed coffee want anything", "label": "neutral"},
        {"text": "ok cool see you then", "label": "neutral"},
        {"text": "i am so tired of you doing this", "label": "escalating"},
        {"text": "you never listen to a word i say", "label": "escalating"},
        {"text": "every single time it is the same thing", "label": "escalating"},
        {"text": "i hope you rot you ruined everything", "label": "high_regret_risk"},
        {"text": "burn in hell you do not get to play the victim",
         "label": "high_regret_risk"},
        {"text": "lose my number forever i mean it", "label": "high_regret_risk"},
    ]


class TestTraining(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.model = MultinomialNB(alpha=1.0).fit(small_corpus())
        cls.inf = cls.model.inference()

    def test_classes_sorted(self):
        self.assertEqual(self.model.classes, sorted(self.model.classes))
        self.assertEqual(set(self.model.classes), set(ALL_CLASSES))

    def test_priors_are_log_probabilities_summing_to_one(self):
        total = sum(math.exp(v) for v in self.model.log_prior.values())
        self.assertAlmostEqual(total, 1.0, places=12)

    def test_all_log_likelihoods_are_negative(self):
        for c in self.model.classes:
            self.assertLess(self.model.default_ll[c], 0.0)
            for v in self.model.fll[c].values():
                self.assertLess(v, 0.0)

    def test_seen_features_beat_the_unseen_fallback(self):
        for c in self.model.classes:
            for f, v in self.model.fll[c].items():
                self.assertGreater(v, self.model.default_ll[c], (c, f))

    def test_class_conditional_mass_is_a_proper_distribution(self):
        """Sum over the class's own features plus (V - k) unseen buckets plus the
        one reserved OOV bucket must be 1: that is what denom = total + a*(V+1)
        buys. Pins the smoothing arithmetic."""
        V = len(self.model.vocab)
        for c in self.model.classes:
            seen = sum(math.exp(v) for v in self.model.fll[c].values())
            unseen = (V - len(self.model.fll[c]) + 1) * math.exp(self.model.default_ll[c])
            self.assertAlmostEqual(seen + unseen, 1.0, places=10, msg=c)

    def test_fits_its_own_training_data(self):
        for r in small_corpus():
            self.assertEqual(self.inf.predict(r["text"])[0], r["label"], r["text"])

    def test_higher_alpha_flattens_the_model(self):
        lo = MultinomialNB(alpha=0.1).fit(small_corpus())
        hi = MultinomialNB(alpha=10.0).fit(small_corpus())
        c = "neutral"
        spread_lo = max(lo.fll[c].values()) - min(lo.fll[c].values())
        spread_hi = max(hi.fll[c].values()) - min(hi.fll[c].values())
        self.assertLess(spread_hi, spread_lo)


class TestSerializationRoundTrip(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.model = MultinomialNB(alpha=1.0).fit(small_corpus())
        cls.model.set_calibration(2.5, -0.4)

    def test_schema_has_the_five_stable_core_keys(self):
        d = self.model.to_dict()
        for k in ("classes", "log_prior", "fll", "default_ll", "vocab_size"):
            self.assertIn(k, d)

    def test_schema_version_present(self):
        self.assertEqual(self.model.to_dict()["schema_version"], SCHEMA_VERSION)

    def test_feature_config_and_scoring_present(self):
        d = self.model.to_dict()
        self.assertIn("feature_config", d)
        self.assertIn("scoring", d)
        self.assertIn("calibration", d["scoring"])

    def test_json_round_trip_is_exact(self):
        with tempfile.TemporaryDirectory() as td:
            p = os.path.join(td, "m.json")
            self.model.to_json(p, threshold=0.77)
            loaded = InferenceModel.load(p)
        direct = self.model.inference(0.77)
        for r in small_corpus():
            t = r["text"]
            self.assertEqual(loaded.features(t), direct.features(t))
            for c in loaded.classes:
                self.assertAlmostEqual(loaded.log_scores(t)[c],
                                       direct.log_scores(t)[c], places=12)
            self.assertAlmostEqual(loaded.score(t), direct.score(t), places=12)
            self.assertEqual(loaded.predict(t), direct.predict(t))
            self.assertEqual(loaded.nudge(t), direct.nudge(t))

    def test_threshold_and_calibration_survive_the_round_trip(self):
        with tempfile.TemporaryDirectory() as td:
            p = os.path.join(td, "m.json")
            self.model.to_json(p, threshold=0.77)
            loaded = InferenceModel.load(p)
        self.assertAlmostEqual(loaded.threshold, 0.77)
        self.assertAlmostEqual(loaded.cal_a, 2.5)
        self.assertAlmostEqual(loaded.cal_b, -0.4)

    def test_vocab_is_recoverable_from_fll_union(self):
        """The Swift port derives the vocabulary this way; if it ever stops
        matching model.vocab, closed-vocab filtering diverges."""
        inf = self.model.inference()
        self.assertEqual(inf.vocab, set(self.model.vocab))
        self.assertEqual(inf.vocab_size, len(self.model.vocab))

    def test_json_is_serializable_and_stable(self):
        a = json.dumps(self.model.to_dict(), sort_keys=True)
        b = json.dumps(self.model.to_dict(), sort_keys=True)
        self.assertEqual(a, b)


class TestInference(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.inf = MultinomialNB(alpha=1.0).fit(small_corpus()).inference()

    def test_probs_sum_to_one(self):
        for t in ["hey", "", "i hope you rot", "🔥", "a" * 500]:
            self.assertAlmostEqual(sum(self.inf.probs(t).values()), 1.0, places=12)

    def test_scores_are_in_the_unit_interval(self):
        for t in ["hey", "", "   ", "i hope you rot", "🔥🔥", "a" * 500, "!!!"]:
            s = self.inf.score(t)
            self.assertGreaterEqual(s, 0.0)
            self.assertLessEqual(s, 1.0)

    def test_empty_input_scores_exactly_one_half_uncalibrated(self):
        self.assertEqual(self.inf.raw_score(""), 0.5)
        self.assertEqual(self.inf.raw_score("   \t "), 0.5)

    def test_argmax_tie_break_is_lexicographic_first(self):
        """Empty input leaves only the priors. The rule must be deterministic
        and match the Swift port: first maximum in ascending class order."""
        p = self.inf.probs("")
        best = self.inf.predict("")[0]
        mx = max(p.values())
        expected = sorted(c for c in p if p[c] == mx)[0]
        self.assertEqual(best, expected)

    def test_closed_vocab_drops_out_of_vocabulary_features(self):
        t = "zqxvwk jjqzz vvvkkk"
        self.assertGreater(len(self.inf.features(t) if False else
                               __import__("featurize").featurize(t)), 0)
        self.assertEqual(self.inf.features(t), {})

    def test_out_of_vocabulary_text_does_not_drift_with_length(self):
        """THE v0 defect: with open-vocab scoring, every unseen n-gram added a
        per-class constant, so long gibberish marched to whichever class had the
        largest default_ll. Measured on v0: gibberish -> escalating at p=1.000
        regardless of length or content."""
        scores = []
        for n in (1, 5, 20, 80):
            g = " ".join(f"zqx{i}vwk" for i in range(n))
            self.assertEqual(self.inf.features(g), {})
            scores.append(self.inf.raw_score(g))
        self.assertEqual(len(set(scores)), 1, scores)
        self.assertEqual(scores[0], 0.5)

    def test_open_vocab_reproduces_the_pathology(self):
        """Guard rail: if someone flips closed_vocab off, this documents what
        they are turning back on."""
        m = MultinomialNB(alpha=1.0, closed_vocab=False).fit(small_corpus())
        inf = m.inference()
        preds = set()
        for n in (5, 20, 80):
            g = " ".join(f"zqx{i}vwk" for i in range(n))
            preds.add(inf.predict(g)[0])
        self.assertEqual(len(preds), 1)
        long_g = " ".join(f"zqx{i}vwk" for i in range(80))
        self.assertGreater(max(inf.probs(long_g).values()), 0.99)

    def test_risky_text_scores_above_neutral_text(self):
        neutral = self.inf.score("hey are we still on for friday")
        risky = self.inf.score("i hope you rot you ruined everything")
        self.assertGreater(risky, neutral)

    def test_explain_is_consistent_with_the_individual_accessors(self):
        t = "i am so tired of you doing this"
        d = self.inf.explain(t, threshold=0.6)
        self.assertEqual(d["argmax"], self.inf.predict(t)[0])
        self.assertAlmostEqual(d["score"], self.inf.score(t), places=12)
        self.assertAlmostEqual(d["raw_score"], self.inf.raw_score(t), places=12)
        self.assertEqual(d["nudge"], d["score"] >= 0.6)
        self.assertEqual(d["n_features"], len(self.inf.features(t)))


class TestCalibration(unittest.TestCase):
    def test_identity_calibration_is_a_no_op(self):
        for r in (0.01, 0.3, 0.5, 0.87, 0.999):
            self.assertEqual(_apply_platt(r, 1.0, 0.0), r)

    def test_sigmoid_and_logit_are_inverses(self):
        for x in (-8.0, -1.0, 0.0, 0.5, 3.0, 12.0):
            self.assertAlmostEqual(_logit(_sigmoid(x)), x, places=8)

    def test_calibration_is_strictly_monotone(self):
        a, b = 3.5, -0.9
        xs = [i / 100 for i in range(1, 100)]
        ys = [_apply_platt(x, a, b) for x in xs]
        self.assertEqual(ys, sorted(ys))
        self.assertEqual(len(set(ys)), len(ys))

    def test_calibration_is_deterministic(self):
        raw = [i / 50 + 0.005 for i in range(50)]
        pos = [i % 3 == 0 for i in range(50)]
        self.assertEqual(calibrate_platt(raw, pos), calibrate_platt(raw, pos))

    def test_calibration_improves_a_miscalibrated_score(self):
        """Scores compressed toward 0.5 should come out better calibrated."""
        raw, pos = [], []
        for i in range(200):
            y = i % 2 == 0
            raw.append(0.55 if y else 0.45)
            pos.append(y)
        _, _, ece_before = M.reliability(raw, pos)
        a, b = calibrate_platt(raw, pos)
        cal = [_apply_platt(r, a, b) for r in raw]
        _, _, ece_after = M.reliability(cal, pos)
        self.assertLess(ece_after, ece_before)

    def test_calibration_preserves_ranking(self):
        a, b = 4.0, -1.0
        raw = [0.1, 0.35, 0.5, 0.72, 0.9]
        cal = [_apply_platt(r, a, b) for r in raw]
        self.assertEqual(sorted(cal), cal)


class TestThresholdMonotonicity(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        rows = read_jsonl(TRAIN)
        model = MultinomialNB(alpha=1.0).fit(rows)
        inf = model.inference()
        cls.rows = rows
        cls.scores = [inf.score(r["text"]) for r in rows]
        cls.grid = [round(0.02 * i, 2) for i in range(1, 50)]
        cls.sweep = M.threshold_sweep(rows, cls.scores, RISK_CLASSES, cls.grid)

    def test_recall_is_non_increasing_in_threshold(self):
        r = [s["recall"] for s in self.sweep]
        self.assertEqual(r, sorted(r, reverse=True))

    def test_nudge_count_is_non_increasing_in_threshold(self):
        n = [s["nudges"] for s in self.sweep]
        self.assertEqual(n, sorted(n, reverse=True))

    def test_neutral_false_nudge_rate_is_non_increasing_in_threshold(self):
        f = [s["neutral_false_nudge_rate"] for s in self.sweep]
        self.assertEqual(f, sorted(f, reverse=True))

    def test_high_regret_recall_is_non_increasing_in_threshold(self):
        h = [s["high_regret_recall"] for s in self.sweep]
        self.assertEqual(h, sorted(h, reverse=True))

    def test_threshold_zero_nudges_everything(self):
        s = M.threshold_sweep(self.rows, self.scores, RISK_CLASSES, [0.0])[0]
        self.assertEqual(s["nudges"], len(self.rows))
        self.assertEqual(s["recall"], 1.0)

    def test_threshold_above_one_nudges_nothing(self):
        s = M.threshold_sweep(self.rows, self.scores, RISK_CLASSES, [1.01])[0]
        self.assertEqual(s["nudges"], 0)
        self.assertEqual(s["recall"], 0.0)

    def test_precision_recall_tradeoff_has_the_expected_sign(self):
        """Raising the threshold must not lower precision. Compared only over
        thresholds that still fire — precision is defined as 0.0 when nothing
        is nudged, which is a convention, not a measurement."""
        firing = [s for s in self.sweep if s["nudges"] > 0]
        self.assertGreater(len(firing), 1)
        lo, hi = firing[0], firing[-1]
        self.assertGreaterEqual(hi["precision"], lo["precision"])
        self.assertLessEqual(hi["recall"], lo["recall"])


class TestMetrics(unittest.TestCase):
    def test_prf_on_a_perfect_classifier(self):
        labs = ["a", "b"]
        per, macro, acc = M.prf(["a", "b", "a"], ["a", "b", "a"], labs)
        self.assertEqual(macro, 1.0)
        self.assertEqual(acc, 1.0)

    def test_prf_on_a_constant_classifier(self):
        labs = ["a", "b"]
        per, macro, acc = M.prf(["a", "b"], ["a", "a"], labs)
        self.assertEqual(per["a"]["recall"], 1.0)
        self.assertEqual(per["a"]["precision"], 0.5)
        self.assertEqual(per["b"]["f1"], 0.0)

    def test_confusion_rows_sum_to_support(self):
        labs = ["a", "b", "c"]
        gold = ["a", "a", "b", "c", "c", "c"]
        pred = ["a", "b", "b", "a", "c", "c"]
        m = M.confusion(gold, pred, labs)
        for lab in labs:
            self.assertEqual(sum(m[lab].values()), gold.count(lab))

    def test_wilson_ci_brackets_the_point_estimate(self):
        for k, n in ((0, 20), (1, 20), (10, 20), (20, 20)):
            p, lo, hi = M.wilson_ci(k, n)
            self.assertLessEqual(lo, p)
            self.assertLessEqual(p, hi)
            self.assertGreaterEqual(lo, 0.0)
            self.assertLessEqual(hi, 1.0)

    def test_bootstrap_is_deterministic_and_brackets_the_point(self):
        labs = ["a", "b"]
        gold = ["a"] * 10 + ["b"] * 10
        pred = ["a"] * 8 + ["b"] * 2 + ["b"] * 9 + ["a"]
        r1 = M.bootstrap_ci(gold, pred, labs, n=200)
        r2 = M.bootstrap_ci(gold, pred, labs, n=200)
        self.assertEqual(r1, r2)
        pt, lo, hi = r1
        self.assertLessEqual(lo, pt)
        self.assertLessEqual(pt, hi)

    def test_reliability_of_a_perfect_predictor(self):
        scores = [0.05] * 50 + [0.95] * 50
        y = [False] * 50 + [True] * 50
        rows, brier, ece = M.reliability(scores, y)
        self.assertLess(brier, 0.01)
        self.assertLess(ece, 0.06)


if __name__ == "__main__":
    unittest.main()
