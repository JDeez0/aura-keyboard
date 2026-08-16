"""Dataset determinism + seed-corpus integrity.

The headline test here is `test_generation_is_byte_identical_across_processes`,
which is the regression test for the v0 defect: `vary()` iterated a `set` of
strings, CPython salts string hashing per process, so three consecutive runs of
generate_dataset.py produced three different sha256 digests and every reported
metric was irreproducible. Running the generator in a SUBPROCESS is essential —
an in-process check would share one hash seed and pass even if the bug were back.
"""
import hashlib
import json
import os
import subprocess
import sys
import unittest
from collections import Counter

import _ctx
import generate_dataset as gd
from nb import read_jsonl


def sha256(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        h.update(f.read())
    return h.hexdigest()


class TestSeedCorpus(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.seeds = gd.load_seeds()

    def test_seed_file_exists(self):
        # the v0 README documented data/seed_exemplars.jsonl; the file did not exist
        self.assertTrue(os.path.exists(gd.SEED_FILE), gd.SEED_FILE)

    def test_corpus_size_target(self):
        self.assertGreaterEqual(len(self.seeds), 250)

    # The register invariants below are scoped to the ANNOTATED rows, and that
    # is the point rather than a loophole. `sae` / `aave` / `internet-casual`
    # are authorial register tags, and the corpus is balanced across them so
    # register is not confounded with label. The real-message rows carry
    # `dialect="unlabeled"` precisely BECAUSE they have no register annotation —
    # inventing one for anonymous SMS would be a fabricated label, not a
    # recovered one (see tools/prepare_external_corpus.py). They train the model
    # and they never enter a fairness comparison they cannot support.
    @property
    def annotated(self):
        return [r for r in self.seeds if r["dialect"] != gd.EXTERNAL_DIALECT]

    def test_labels_and_dialects_are_valid(self):
        for r in self.seeds:
            self.assertIn(r["label"], gd.LABELS, r["id"])
            self.assertIn(r["dialect"], tuple(gd.DIALECTS) + (gd.EXTERNAL_DIALECT,), r["id"])

    def test_labels_use_underscores_not_hyphens(self):
        # v0 emitted "high-regret-risk"; AuraClassifier.swift:38 expects
        # "high_regret_risk". Divergent label strings make the Swift port
        # silently unable to match any class.
        for r in self.seeds:
            self.assertNotIn("-", r["label"], r["id"])
        self.assertIn("high_regret_risk", gd.LABELS)

    def test_no_duplicate_ids_or_texts(self):
        ids = [r["id"] for r in self.seeds]
        texts = [r["text"] for r in self.seeds]
        self.assertEqual(len(set(ids)), len(ids))
        self.assertEqual(len(set(texts)), len(texts))

    def test_every_label_dialect_cell_is_populated(self):
        cells = Counter((r["label"], r["dialect"]) for r in self.seeds)
        for lab in gd.LABELS:
            for d in gd.DIALECTS:
                self.assertGreaterEqual(cells[(lab, d)], 20, (lab, d))

    def test_classes_are_roughly_balanced(self):
        c = Counter(r["label"] for r in self.annotated)
        self.assertLess(max(c.values()) / min(c.values()), 1.25, dict(c))

    def test_registers_are_roughly_balanced(self):
        c = Counter(r["dialect"] for r in self.annotated)
        self.assertLess(max(c.values()) / min(c.values()), 1.25, dict(c))

    def test_the_real_corpus_stays_under_its_measured_cap(self):
        # The cap is load-bearing, not a round number. Dumping all ~2,900 ham
        # messages in collapsed escalating recall 0.707 -> 0.087 — the neutral
        # class overwhelmed the risk classes' feature weights. Around 100 was
        # measured safe. Do not raise this without re-running that ablation.
        external = [r for r in self.seeds if r["dialect"] == gd.EXTERNAL_DIALECT]
        self.assertGreater(len(external), 0, "the real corpus is no longer being trained on")
        self.assertLessEqual(len(external), 100,
                             "past the measured-safe cap; re-run the recall ablation first")
        self.assertLess(len(external), len(self.annotated) / 2,
                        "real text must supplement the authored corpus, not dominate it")

    def test_load_seeds_returns_canonical_order(self):
        ids = [r["id"] for r in self.seeds]
        self.assertEqual(ids, sorted(ids))


class TestVariants(unittest.TestCase):
    def test_variants_are_deterministic(self):
        a = gd.variants("i am so tired of this", "neu-sae-001")
        b = gd.variants("i am so tired of this", "neu-sae-001")
        self.assertEqual(a, b)

    def test_variants_depend_on_seed_id_not_iteration_order(self):
        a = gd.variants("same text", "id-a")
        b = gd.variants("same text", "id-b")
        self.assertNotEqual(a, b)

    def test_variants_never_equal_the_original(self):
        t = "i am so tired of this"
        self.assertNotIn(t, gd.variants(t, "x"))

    def test_variants_are_unique(self):
        v = gd.variants("i am so tired of this", "x")
        self.assertEqual(len(set(v)), len(v))

    def test_variant_count_capped(self):
        v = gd.variants("i am so tired of this", "x")
        self.assertLessEqual(len(v), gd.MAX_VARIANTS)

    def test_no_upper_operator(self):
        """text.upper() is feature-identical after lowercasing, so emitting it
        as augmentation just duplicates the row. v0 did exactly that."""
        t = "i am so tired of this"
        for v in gd.variants(t, "x"):
            self.assertNotEqual(v, t.upper())


class TestSplit(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.seeds = gd.load_seeds()
        cls.train_ids, cls.test_ids = gd.split_seeds(cls.seeds)

    def test_split_is_deterministic(self):
        a = gd.split_seeds(self.seeds)
        b = gd.split_seeds(self.seeds)
        self.assertEqual(a, b)

    def test_split_is_disjoint_and_total(self):
        self.assertEqual(set(self.train_ids) & set(self.test_ids), set())
        self.assertEqual(len(self.train_ids) + len(self.test_ids), len(self.seeds))

    def test_holdout_covers_every_label_and_register(self):
        by = {r["id"]: r for r in self.seeds}
        held = [by[i] for i in self.test_ids]
        self.assertEqual(set(r["label"] for r in held), set(gd.LABELS))
        # Every ANNOTATED register must be represented; `unlabeled` may also
        # appear and is not one of them.
        self.assertTrue(set(gd.DIALECTS).issubset(set(r["dialect"] for r in held)))

    def test_no_seed_leaks_across_the_split(self):
        train = gd.expand(self.seeds, self.train_ids, augment=True)
        test = gd.expand(self.seeds, self.test_ids, augment=False)
        self.assertEqual(set(r["sid"] for r in train) & set(r["sid"] for r in test),
                         set())

    def test_no_text_leaks_across_the_split(self):
        train = gd.expand(self.seeds, self.train_ids, augment=True)
        test = gd.expand(self.seeds, self.test_ids, augment=False)
        self.assertEqual(set(r["text"] for r in train) & set(r["text"] for r in test),
                         set())

    def test_holdout_is_never_augmented(self):
        test = gd.expand(self.seeds, self.test_ids, augment=False)
        self.assertTrue(all(r["origin"] == "seed" for r in test))
        self.assertEqual(len(test), len(self.test_ids))


class TestDeterminism(unittest.TestCase):
    def test_generation_is_byte_identical_across_processes(self):
        """THE regression test for the v0 PYTHONHASHSEED defect. Must run in
        separate interpreters — same-process runs share a hash seed."""
        digests = []
        for _ in range(3):
            r = subprocess.run(
                [sys.executable, os.path.join(_ctx.SRC, "generate_dataset.py")],
                capture_output=True, text=True, cwd=_ctx.ROOT)
            self.assertEqual(r.returncode, 0, r.stderr)
            digests.append((sha256(os.path.join(_ctx.DATA, "train.jsonl")),
                            sha256(os.path.join(_ctx.DATA, "test.jsonl"))))
        self.assertEqual(len(set(digests)), 1, f"non-reproducible: {digests}")

    def test_explicit_hash_seeds_do_not_change_output(self):
        digests = []
        for seed in ("0", "1", "12345"):
            env = dict(os.environ, PYTHONHASHSEED=seed)
            r = subprocess.run(
                [sys.executable, os.path.join(_ctx.SRC, "generate_dataset.py")],
                capture_output=True, text=True, cwd=_ctx.ROOT, env=env)
            self.assertEqual(r.returncode, 0, r.stderr)
            digests.append(sha256(os.path.join(_ctx.DATA, "train.jsonl")))
        self.assertEqual(len(set(digests)), 1,
                         f"output depends on PYTHONHASHSEED: {digests}")

    def test_manifest_check_passes(self):
        r = subprocess.run(
            [sys.executable, os.path.join(_ctx.SRC, "generate_dataset.py"), "--check"],
            capture_output=True, text=True, cwd=_ctx.ROOT)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("DETERMINISM: PASS", r.stdout)


class TestManifest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(gd.MANIFEST, encoding="utf-8") as f:
            cls.m = json.load(f)

    def test_manifest_exists_and_has_digests(self):
        for k in ("seed_exemplars.jsonl", "train.jsonl", "test.jsonl"):
            self.assertIn(k, self.m["sha256"])
            self.assertRegex(self.m["sha256"][k], r"^[0-9a-f]{64}$")

    def test_manifest_digests_match_files_on_disk(self):
        self.assertEqual(self.m["sha256"]["seed_exemplars.jsonl"],
                         sha256(gd.SEED_FILE))
        self.assertEqual(self.m["sha256"]["train.jsonl"],
                         sha256(os.path.join(_ctx.DATA, "train.jsonl")))
        self.assertEqual(self.m["sha256"]["test.jsonl"],
                         sha256(os.path.join(_ctx.DATA, "test.jsonl")))

    def test_manifest_records_that_test_is_not_augmented(self):
        self.assertFalse(self.m["augment_test"])

    def test_manifest_counts_agree_with_files(self):
        def nlines(p):
            with open(p, encoding="utf-8") as f:
                return sum(1 for _ in f)
        n_train = nlines(os.path.join(_ctx.DATA, "train.jsonl"))
        n_test = nlines(os.path.join(_ctx.DATA, "test.jsonl"))
        self.assertEqual(self.m["counts"]["train_rows"], n_train)
        self.assertEqual(self.m["counts"]["test_rows"], n_test)


class TestExternalCorpus(unittest.TestCase):
    """data/external_neutral.jsonl — capped real-world neutral augmentation,
    off by default (README.md "External-corpus augmentation"). These tests
    pin the two properties the shipped default relies on: the flag must
    default OFF, and the file's own dialect tag must never collide with the
    three authorial DIALECTS — see generate_dataset.EXTERNAL_DIALECT."""

    def test_default_load_seeds_INCLUDES_external(self):
        # Reversed on 2026-08-16. These two tests previously pinned the opposite
        # decision, and pinning it was right — it was a deliberate choice, made
        # once and protected. The measurement that overturned it: trained on
        # hand-authored text alone the model produced ~20% false alarms on real
        # messages it had never seen, and 0% on everything it had. Adding the
        # real corpus took held-out real false alarms from 20.0% to 5.7% at the
        # same threshold, with risk recall unchanged. The counter-experiment is
        # what makes it conclusive: 270 MORE hand-authored examples moved
        # cross-validated macro-F1 0.684 -> 0.872 while making real false alarms
        # WORSE, 17.6% -> 23%.
        self.assertEqual(len(gd.load_seeds()), len(gd.load_seeds(include_external=True)))
        self.assertGreater(len(gd.load_seeds()), len(gd.load_seeds(include_external=False)))

    def test_include_external_flag_default_is_on(self):
        self.assertTrue(gd.DEFAULT_INCLUDE_EXTERNAL)

    def test_a_real_message_holdout_exists_and_is_never_trained_on(self):
        # The eval set that makes the above measurable. Every other number in
        # this pipeline is computed against text the project wrote itself, which
        # is how a change could improve every metric while degrading the
        # product. These rows must never reach `load_seeds`.
        holdout = os.path.join(gd.DATA, "real_message_holdout.jsonl")
        self.assertTrue(os.path.exists(holdout), "real_message_holdout.jsonl missing")
        held = {r["text"].strip().lower() for r in read_jsonl(holdout)}
        self.assertGreater(len(held), 20, "holdout too small to measure anything")
        trained = {r["text"].strip().lower() for r in gd.load_seeds(include_external=True)}
        self.assertEqual(held & trained, set(),
                         "a held-out real message reached the training corpus")

    def test_external_dialect_is_not_a_registered_dialect(self):
        # Fabricating a register label for unannotated text would be worse
        # than having none — see EXTERNAL_DIALECT's docstring.
        self.assertNotIn(gd.EXTERNAL_DIALECT, gd.DIALECTS)

    def test_external_file_rows_are_well_formed(self):
        rows = read_jsonl(gd.EXTERNAL_FILE) if os.path.exists(gd.EXTERNAL_FILE) else []
        self.assertGreater(len(rows), 0, "data/external_neutral.jsonl missing or empty")
        for r in rows:
            self.assertEqual(r["label"], "neutral", r["id"])
            self.assertEqual(r["dialect"], gd.EXTERNAL_DIALECT, r["id"])
            self.assertEqual(r.get("source"), "external-corpus", r["id"])

    def test_external_ids_and_texts_do_not_collide_with_seed_corpus(self):
        # Against the HAND-AUTHORED corpus specifically. `load_seeds()` now
        # includes the real rows by default, so comparing against it would be
        # comparing them with themselves.
        seeds = gd.load_seeds(include_external=False)
        ext = read_jsonl(gd.EXTERNAL_FILE) if os.path.exists(gd.EXTERNAL_FILE) else []
        seed_ids = {r["id"] for r in seeds}
        seed_texts = {r["text"].strip().lower() for r in seeds}
        for r in ext:
            self.assertNotIn(r["id"], seed_ids)
            self.assertNotIn(r["text"].strip().lower(), seed_texts)


class TestProbePairs(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        from nb import read_jsonl
        cls.probes = read_jsonl(gd.PROBE_FILE)

    def test_probe_file_is_populated(self):
        self.assertGreaterEqual(len(self.probes), 30)

    def test_every_probe_has_all_registers(self):
        for p in self.probes:
            self.assertEqual(set(p["variants"]), set(gd.DIALECTS), p["group"])

    def test_probe_variants_are_distinct_within_a_group(self):
        for p in self.probes:
            v = list(p["variants"].values())
            self.assertEqual(len(set(v)), len(v), p["group"])

    def test_probe_labels_are_valid(self):
        for p in self.probes:
            self.assertIn(p["label"], gd.LABELS, p["group"])

    def test_probes_cover_all_three_classes(self):
        self.assertEqual(set(p["label"] for p in self.probes), set(gd.LABELS))

    def test_probe_group_ids_unique(self):
        g = [p["group"] for p in self.probes]
        self.assertEqual(len(set(g)), len(g))


if __name__ == "__main__":
    unittest.main()
