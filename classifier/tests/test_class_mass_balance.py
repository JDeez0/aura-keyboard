"""Class-mass balancing, and the matched-denominator reporting that
`--include-external` needs to not overstate its own result.

Both were added 2026-07-31 after measuring WHY --include-external improves
accuracy while worsening register fairness (classifier/README.md, "What
actually goes wrong when external neutral rows are added").

The finding these tests pin: multinomial NB estimates
log P(f|c) = log((n + a) / (mass_c + a(V+1))), so adding documents to ONE class
pushes every one of that class's feature log-probabilities down by the growth in
its own denominator. With class-imbalanced added data that becomes a systematic,
CONTENT-INDEPENDENT shift in the risk-vs-neutral log-odds of every feature the
new data does not happen to contain — which is a fairness problem, because a
message absorbs the shift in proportion to how little the new data covers ITS
vocabulary, and register is exactly what determines that.
"""
import os
import unittest

import _ctx
import generate_dataset as gd
import train as T
from featurize import featurize
from nb import MultinomialNB, read_jsonl

TRAIN = os.path.join(_ctx.DATA, "train.jsonl")


def _class_mass(model_rows, cls, binary=True):
    total = 0
    for r in model_rows:
        if r["label"] != cls:
            continue
        total += sum(featurize(r["text"], binary=binary).values())
    return total


class TestClassMassBalance(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = read_jsonl(TRAIN)

    def test_off_by_default(self):
        """Every knob in this pipeline is off until measured. The default fit
        must be byte-identical to the pre-existing one."""
        a = MultinomialNB(alpha=1.0).fit(self.rows)
        b = MultinomialNB(alpha=1.0).fit(self.rows, class_mass_balance=False)
        self.assertEqual(a.to_dict(0.5), b.to_dict(0.5))

    def test_balancing_equalizes_the_per_class_denominator(self):
        """This is the whole point: `default_ll` is log(alpha/denom_c), so all
        classes sharing a denominator means all classes sharing a default_ll."""
        m = MultinomialNB(alpha=1.0).fit(self.rows, class_mass_balance=True)
        vals = sorted(m.default_ll.values())
        self.assertAlmostEqual(vals[0], vals[-1], places=12)

    def test_unbalanced_denominators_actually_differ(self):
        """Control for the test above — it would pass vacuously if the corpus
        were already mass-balanced."""
        m = MultinomialNB(alpha=1.0).fit(self.rows)
        vals = sorted(m.default_ll.values())
        self.assertNotAlmostEqual(vals[0], vals[-1], places=4)

    def test_balanced_fit_is_still_a_proper_log_distribution(self):
        m = MultinomialNB(alpha=1.0).fit(self.rows, class_mass_balance=True)
        for c in m.classes:
            for v in m.fll[c].values():
                self.assertLess(v, 0.0)
            self.assertLess(m.default_ll[c], 0.0)
            self.assertGreater(max(m.fll[c].values()), m.default_ll[c])

    def test_balanced_fit_still_fits_its_own_training_data(self):
        m = MultinomialNB(alpha=1.0).fit(self.rows, class_mass_balance=True)
        inf = m.inference()
        correct = sum(1 for r in self.rows if inf.predict(r["text"])[0] == r["label"])
        self.assertGreater(correct / len(self.rows), 0.95)

    def test_balancing_changes_nothing_about_the_serialized_schema(self):
        """Training-side only. The model JSON keys, `InferenceModel` and
        therefore the Swift/Kotlin parity contract must be untouched — that is
        the reason this fix was preferred over a featurizer change."""
        a = MultinomialNB(alpha=1.0).fit(self.rows).to_dict(0.5)
        b = MultinomialNB(alpha=1.0).fit(self.rows, class_mass_balance=True).to_dict(0.5)
        self.assertEqual(sorted(a), sorted(b))
        self.assertEqual(a["feature_config"], b["feature_config"])
        self.assertEqual(a["scoring"]["method"], b["scoring"]["method"])
        self.assertEqual(sorted(a["fll"]), sorted(b["fll"]))

    def test_class_imbalanced_data_causes_a_content_blind_score_shift(self):
        """The measured mechanism, as a regression test.

        Build a corpus, then add extra documents to ONE class only, using words
        that appear nowhere else. Under a plain fit every PRE-EXISTING feature's
        risk-vs-neutral log-odds moves by the SAME amount — a blanket offset that
        has nothing to do with what any of those features mean. Measured on the
        real corpus (README): the 100 external neutral rows move the top ~2,000
        most-shifted features by an identical +0.4466 nats.

        That content-blindness is precisely what makes it a fairness problem. A
        message absorbs the offset in proportion to the fraction of ITS features
        the added data fails to cover, and register is what decides that
        fraction — internet-casual seeds are 57.8% covered by the external
        corpus against sae's 62.8%, so they take the larger push.

        Class-mass balancing removes the blanket offset. NOTE what it does and
        does not promise: it does not make the shift SMALLER (here it is
        marginally larger), it makes it content-DEPENDENT — the spread across
        features goes from ~0.001 to ~0.50, i.e. features now move according to
        their own evidence instead of all moving together. Asserting "smaller"
        would be asserting something this fix does not do.
        """
        base = [
            {"text": "see you at the usual time tomorrow", "label": "neutral"},
            {"text": "bringing the drinks and some snacks", "label": "neutral"},
            {"text": "you never listen to a single word", "label": "escalating"},
            {"text": "i am tired of repeating myself here", "label": "escalating"},
            {"text": "lose my number you ruined everything", "label": "high_regret_risk"},
            {"text": "i hope you regret this for years", "label": "high_regret_risk"},
        ]
        # 12 extra NEUTRAL docs sharing no vocabulary with `base`
        extra = [{"text": f"zeta{i} omicron{i} kappa{i} lambda{i} upsilon{i}",
                  "label": "neutral"} for i in range(12)]

        def logodds(model, feats):
            out = {}
            for f in feats:
                risk = max(model.fll[c].get(f, model.default_ll[c])
                           for c in ("escalating", "high_regret_risk"))
                out[f] = risk - model.fll["neutral"].get(f, model.default_ll["neutral"])
            return out

        probe = sorted(set(featurize("you never listen to a single word")))
        out = {}
        for balance in (False, True):
            a = MultinomialNB(alpha=1.0).fit(base, class_mass_balance=balance)
            b = MultinomialNB(alpha=1.0).fit(base + extra, class_mass_balance=balance)
            shared = [f for f in probe if f in a.vocab and f in b.vocab]
            self.assertGreater(len(shared), 10)
            la, lb = logodds(a, shared), logodds(b, shared)
            shifts = [lb[f] - la[f] for f in shared]
            out[balance] = (sum(shifts) / len(shifts), max(shifts) - min(shifts))

        unbal_mean, unbal_spread = out[False]
        bal_mean, bal_spread = out[True]

        # 1. only NEUTRAL gained mass, so the push is toward "risk"
        self.assertGreater(unbal_mean, 0.1, f"expected a risk-ward push, got {unbal_mean}")
        # 2. and it is content-BLIND: every feature moves by essentially the same
        #    amount. (Not bit-identical — the offset is
        #    d(log-denom neutral) - d(log-denom of whichever risk class wins the
        #    max), and the two risk classes' denominators grow by marginally
        #    different amounts.)
        self.assertLess(unbal_spread, 0.05 * unbal_mean,
                        f"shift was not content-blind: spread {unbal_spread} "
                        f"vs mean {unbal_mean}")
        # 3. balancing breaks that blanket offset apart — features move by their
        #    own evidence. This is the property the fix actually buys; it is NOT
        #    a smaller shift.
        self.assertGreater(bal_spread, 20 * unbal_spread,
                           f"balanced shift still looks like a blanket offset: "
                           f"spread {bal_spread} vs unbalanced {unbal_spread}")


class TestMatchedDenominatorReporting(unittest.TestCase):
    """`--include-external` adds 100 rows to the `neutral` class, so every
    neutral-side metric is computed over a pool that is 52% external text and
    the operating point is chosen under a constraint evaluated on that diluted
    pool. train.matched_denominator_report exists to re-report on the authored
    seeds alone. This is defect #2's shape (README "What changed from v0")."""

    def test_authored_only_drops_exactly_the_external_rows(self):
        both = gd.load_seeds(include_external=True)
        auth = gd.load_seeds(include_external=False)
        self.assertEqual(len(T.authored_only(both)), len(auth))
        self.assertEqual({r["id"] for r in T.authored_only(both)},
                         {r["id"] for r in auth})

    def test_external_rows_are_not_register_tagged(self):
        """The mechanism authored_only relies on: external rows carry
        EXTERNAL_DIALECT, never one of the three authorial register tags."""
        ext = read_jsonl(gd.EXTERNAL_FILE)
        self.assertTrue(ext)
        for r in ext:
            self.assertEqual(r["dialect"], gd.EXTERNAL_DIALECT)
            self.assertNotIn(r["dialect"], gd.DIALECTS)

    def test_report_is_a_silent_noop_without_external_rows(self):
        rows = [dict(r, pred=r["label"], score=0.9)
                for r in gd.load_seeds(include_external=False)]
        self.assertIsNone(T.matched_denominator_report(rows, 0.78))

    def test_report_returns_the_authored_subset_metrics(self):
        import contextlib
        import io
        seeds = gd.load_seeds(include_external=True)
        rows = [dict(r, pred=r["label"], score=0.9) for r in seeds]
        buf = io.StringIO()
        with contextlib.redirect_stdout(buf):
            out = T.matched_denominator_report(rows, 0.78)
        self.assertIsNotNone(out)
        self.assertEqual(out["n"], len(gd.load_seeds(include_external=False)))
        self.assertLess(out["n"], len(rows))

    def test_dilution_is_real_on_this_corpus(self):
        """Pins the measured fact that motivated the reporting change: the
        neutral evaluation pool grows substantially, so a neutral-rate metric
        computed over it is not comparable to the no-external one.

        Was `1.9 *` when all ~100 real messages trained. Half of them are now
        held back as `real_message_holdout.jsonl` — never trained on, so they
        can measure false alarms honestly, which is the one thing this pipeline
        could not do before. The dilution is smaller (about 1.5x) and the point
        it pins is unchanged."""
        auth = [r for r in gd.load_seeds(include_external=False)
                if r["label"] == "neutral"]
        both = [r for r in gd.load_seeds(include_external=True)
                if r["label"] == "neutral"]
        self.assertGreater(len(both), 1.4 * len(auth))


if __name__ == "__main__":
    unittest.main()
