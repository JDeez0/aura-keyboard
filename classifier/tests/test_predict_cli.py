"""End-to-end CLI behaviour, run as real subprocesses.

Also pins the defect that motivated rewriting predict.py: v0 inlined a
hand-copied mirror of the featurizer inside NBModel.predict_proba
(predict.py:31-40). `test_predict_does_not_reimplement_featurization` fails if
anyone does that again.
"""
import json
import os
import subprocess
import sys
import re
import unittest

import _ctx

PREDICT = os.path.join(_ctx.SRC, "predict.py")


def run(*args, env=None):
    return subprocess.run([sys.executable, PREDICT, *args],
                          capture_output=True, text=True, cwd=_ctx.ROOT,
                          env=env or os.environ)


class TestPredictCLI(unittest.TestCase):
    def test_no_args_prints_help_and_exits_zero(self):
        r = run()
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("usage", r.stdout.lower())

    def test_scores_a_single_string(self):
        r = run("i am honestly so tired of you doing this")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("predicted:", r.stdout)
        self.assertIn("score:", r.stdout)
        self.assertRegex(r.stdout, r"=> (NUDGE|no nudge)")

    def test_json_output_is_valid_and_complete(self):
        r = run("--json", "you never listen to a word i say")
        self.assertEqual(r.returncode, 0, r.stderr)
        d = json.loads(r.stdout)
        for k in ("text", "argmax", "probs", "log_scores", "score",
                  "raw_score", "nudge", "threshold", "n_features"):
            self.assertIn(k, d)
        self.assertAlmostEqual(sum(d["probs"].values()), 1.0, places=9)
        self.assertEqual(d["nudge"], d["score"] >= d["threshold"])

    def test_explain_reports_oov_drops(self):
        r = run("--explain", "zqxvwk jjqzz vvvkkk")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("dropped as OOV", r.stdout)
        # Asserts the RATIO, not a literal "0 in-vocab". Growing the vocabulary
        # is a legitimate change — training on real messages took it from 16,242
        # to 20,220 — and a couple of this gibberish's character n-grams now
        # match something. What must stay true is that nonsense is overwhelmingly
        # out of vocabulary; pinning zero made a vocabulary change look like an
        # OOV-reporting bug.
        m = re.search(r"(\d+) in-vocab \(of (\d+) extracted", r.stdout)
        self.assertIsNotNone(m, r.stdout)
        in_vocab, extracted = int(m.group(1)), int(m.group(2))
        self.assertLess(in_vocab / extracted, 0.15,
                        f"{in_vocab}/{extracted} of gibberish matched the vocabulary")

    def test_empty_string_argument_does_not_crash(self):
        r = run("--json", "")
        self.assertEqual(r.returncode, 0, r.stderr)
        d = json.loads(r.stdout)
        self.assertEqual(d["raw_score"], 0.5)

    def test_unicode_and_emoji_do_not_crash(self):
        for t in ["🔥🔥🔥", "你好，今天怎么样", "مرحبا كيف حالك", "très fatigué"]:
            r = run("--json", t)
            self.assertEqual(r.returncode, 0, f"{t}: {r.stderr}")
            json.loads(r.stdout)

    def test_very_long_input_does_not_crash(self):
        r = run("--json", "you always do this " * 300)
        self.assertEqual(r.returncode, 0, r.stderr)
        d = json.loads(r.stdout)
        self.assertGreaterEqual(d["score"], 0.0)
        self.assertLessEqual(d["score"], 1.0)

    def test_threshold_flag_is_actually_honoured(self):
        """v0 accepted a threshold argument and ignored it: NBModel.predict
        took `threshold=0.5` and returned a bare argmax (predict.py:54-57)."""
        text = "i am honestly so tired of you doing this"
        base = json.loads(run("--json", text).stdout)
        score = base["score"]
        # a threshold strictly below the score must nudge; strictly above must not
        below, above = max(score - 1e-6, 0.0), min(score + 1e-6, 2.0)
        lo = json.loads(run("--json", "--threshold", repr(below), text).stdout)
        hi = json.loads(run("--json", "--threshold", repr(above), text).stdout)
        self.assertTrue(lo["nudge"], (score, below))
        self.assertFalse(hi["nudge"], (score, above))
        # the score itself must not depend on the threshold
        self.assertAlmostEqual(lo["score"], hi["score"], places=12)
        self.assertAlmostEqual(lo["score"], score, places=12)

    def test_space_separated_threshold_form_works(self):
        """The v0 docstring documented `--threshold 0.5` while the parser did
        `args[2].split('=')[1]`, which raised IndexError on the documented form."""
        r = run("--file", os.path.join(_ctx.DATA, "test.jsonl"), "--threshold", "0.5")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("nudge @ score >= 0.50", r.stdout)

    def test_file_mode_reports_metrics_and_a_confusion_matrix(self):
        r = run("--file", os.path.join(_ctx.DATA, "test.jsonl"))
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("confusion matrix", r.stdout)
        self.assertIn("macro F1", r.stdout)
        for lab in ("neutral", "escalating", "high_regret_risk"):
            self.assertIn(lab, r.stdout)

    def test_file_mode_sweep(self):
        r = run("--file", os.path.join(_ctx.DATA, "test.jsonl"), "--sweep")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("threshold sweep", r.stdout)
        self.assertIn("neutFNR", r.stdout)

    def test_missing_model_fails_loudly(self):
        r = run("--model", "/nonexistent/model.json", "hello")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("no model", (r.stdout + r.stderr))

    def test_output_is_independent_of_pythonhashseed(self):
        outs = set()
        for seed in ("0", "1", "99991"):
            env = dict(os.environ, PYTHONHASHSEED=seed)
            outs.add(run("--json", "you never listen to a word i say", env=env).stdout)
        self.assertEqual(len(outs), 1)


class TestNoDuplicatedFeaturization(unittest.TestCase):
    def test_predict_does_not_reimplement_featurization(self):
        with open(PREDICT, encoding="utf-8") as fh:
            src = fh.read()
        body = src.split('"""', 2)[-1]  # skip the module docstring
        for marker in ("re.findall", "[a-z0-9']+", 'f"c{n}:', "re.sub"):
            self.assertNotIn(marker, body,
                             f"predict.py appears to inline featurization ({marker!r}); "
                             "it must import featurize.featurize via nb.InferenceModel")

    def test_single_featurizer_definition_in_the_tree(self):
        hits = []
        for d in (_ctx.SRC, _ctx.TOOLS):
            for fn in sorted(os.listdir(d)):
                if not fn.endswith(".py"):
                    continue
                with open(os.path.join(d, fn), encoding="utf-8") as fh:
                    src = fh.read()
                if "def featurize(" in src:
                    hits.append(fn)
        self.assertEqual(hits, ["featurize.py"], hits)


class TestOtherEntryPoints(unittest.TestCase):
    """Every script must at least run. They are the documented interface."""

    def _run(self, script, *args):
        return subprocess.run([sys.executable, os.path.join(_ctx.SRC, script), *args],
                              capture_output=True, text=True, cwd=_ctx.ROOT)

    def test_bias_audit_runs_and_produces_a_verdict(self):
        r = self._run("bias_audit.py")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("=== VERDICT ===", r.stdout)
        self.assertIn("PAIRED PROBES", r.stdout)

    def test_bias_audit_reports_more_than_one_register(self):
        """v0's audit could never return a verdict: every row was dialect=mixed,
        so the >=2 group branch was unreachable (KNOWN-4)."""
        r = self._run("bias_audit.py")
        for d in ("sae", "aave", "internet-casual"):
            self.assertIn(d, r.stdout)
        self.assertNotIn("only one dialect group", r.stdout)

    def test_threshold_sweep_runs_and_picks_an_operating_point(self):
        r = self._run("threshold_sweep.py")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("Chosen operating point", r.stdout)
        self.assertIn("Criteria met:", r.stdout)

    def test_threshold_sweep_compare_runs(self):
        r = self._run("threshold_sweep.py", "--compare")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("Matched operating point", r.stdout)


if __name__ == "__main__":
    unittest.main()
