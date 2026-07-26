#!/usr/bin/env python3
"""
Unit tests for scripts/validate_workflows.py.

The parser was cross-checked against the `yaml` npm package and produced an
identical structure for every file in .github/workflows. These tests pin the
behaviour that cross-check cannot: that the validator REJECTS the things it
claims to reject. A validator that accepts everything agrees with any parser.
"""

import os
import sys
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(REPO_ROOT, "scripts"))

import validate_workflows as vw  # noqa: E402

GOOD = """\
name: example
on:
  pull_request:
permissions:
  contents: read
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - name: Check out
        uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
      - name: Run
        run: |
          echo hello

          # a comment inside the script
          echo world
"""


def findings_for(text, path="wf.yml"):
    data = vw.parse_yaml(text)
    return vw.check_workflow(path, text, data)


def codes(findings):
    return {c for (_p, _l, c, _m) in findings}


class TestParser(unittest.TestCase):

    def test_parses_a_good_workflow(self):
        d = vw.parse_yaml(GOOD)
        self.assertEqual(list(d["jobs"]), ["build"])
        self.assertEqual(d["jobs"]["build"]["runs-on"], "ubuntu-latest")
        self.assertEqual(len(d["jobs"]["build"]["steps"]), 2)

    def test_on_stays_a_string_key(self):
        """YAML 1.1 turns a bare `on` into boolean True. GitHub means the string.
        A parser that booleans it reports every workflow as missing a trigger."""
        d = vw.parse_yaml(GOOD)
        self.assertIn("on", d)
        self.assertNotIn(True, d)

    def test_block_scalar_keeps_comments_and_blank_lines(self):
        """These are shell content, not YAML comments. Dropping them means the
        validator inspects a script the runner never executes."""
        d = vw.parse_yaml(GOOD)
        run = d["jobs"]["build"]["steps"][1]["run"]
        self.assertIn("# a comment inside the script", run)
        self.assertIn("\n\n", run)
        self.assertEqual(run.splitlines()[0], "echo hello")

    def test_tab_indentation_is_rejected(self):
        with self.assertRaises(vw.YamlError) as cm:
            vw.parse_yaml("name: x\njobs:\n\tbuild: y\n")
        self.assertEqual(cm.exception.code, "Y001")

    def test_missing_space_after_colon_is_rejected(self):
        with self.assertRaises(vw.YamlError) as cm:
            vw.parse_yaml("name: x\njobs:\n  build:\n    runs-on:ubuntu\n")
        self.assertEqual(cm.exception.code, "Y002")

    def test_duplicate_key_is_rejected(self):
        with self.assertRaises(vw.YamlError) as cm:
            vw.parse_yaml("name: a\nname: b\n")
        self.assertEqual(cm.exception.code, "Y003")

    def test_unbalanced_quote_is_rejected(self):
        with self.assertRaises(vw.YamlError) as cm:
            vw.parse_yaml('name: "unterminated\n')
        self.assertEqual(cm.exception.code, "Y004")

    def test_flow_sequence_and_mapping(self):
        d = vw.parse_yaml("a: [1, 2, 'x']\nb: {k: v}\n")
        self.assertEqual(d["a"], [1, 2, "x"])
        self.assertEqual(d["b"], {"k": "v"})


class TestActionsRules(unittest.TestCase):

    def test_good_workflow_is_clean(self):
        self.assertEqual(findings_for(GOOD), [])

    def test_unpinned_action_is_flagged(self):
        bad = GOOD.replace(
            "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1",
            "actions/checkout@v7")
        self.assertIn("A004", codes(findings_for(bad)))

    def test_sha_pin_without_a_version_comment_is_flagged(self):
        bad = GOOD.replace(
            "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1",
            "actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1")
        self.assertIn("A005", codes(findings_for(bad)))

    def test_missing_permissions_is_flagged(self):
        bad = GOOD.replace("permissions:\n  contents: read\n", "")
        self.assertIn("A007", codes(findings_for(bad)))

    def test_missing_runs_on_is_flagged(self):
        bad = GOOD.replace("    runs-on: ubuntu-latest\n", "")
        self.assertIn("A002", codes(findings_for(bad)))

    def test_script_injection_is_flagged(self):
        """The classic Actions vulnerability: the PR title is attacker text and
        is pasted straight into a shell."""
        bad = GOOD.replace("          echo hello",
                           "          echo ${{ github.event.pull_request.title }}")
        self.assertIn("A006", codes(findings_for(bad)))

    def test_env_indirection_is_not_flagged(self):
        """The documented fix must actually pass, or nobody will adopt it."""
        ok = GOOD.replace("      - name: Run\n        run: |\n",
                          "      - name: Run\n"
                          "        env:\n"
                          "          TITLE: ${{ github.event.pull_request.title }}\n"
                          "        run: |\n")
        self.assertNotIn("A006", codes(findings_for(ok)))

    def test_trailing_whitespace_is_flagged(self):
        self.assertIn("Y006", codes(findings_for(GOOD.replace(
            "name: example", "name: example   "))))


class TestRealWorkflows(unittest.TestCase):
    """The workflows actually in this repo must pass their own validator."""

    def test_repo_workflows_are_valid(self):
        rc = vw.main([])
        self.assertEqual(rc, 0, "the repo's own workflows do not validate")

    def test_every_workflow_pins_actions_by_sha(self):
        wf_dir = os.path.join(REPO_ROOT, ".github", "workflows")
        for fn in sorted(os.listdir(wf_dir)):
            if not fn.endswith((".yml", ".yaml")):
                continue
            with open(os.path.join(wf_dir, fn), encoding="utf-8") as fh:
                text = fh.read()
            data = vw.parse_yaml(text)
            self.assertNotIn("A004", codes(vw.check_workflow(fn, text, data)),
                             f"{fn} has an unpinned action")


class TestExitCodes(unittest.TestCase):

    def test_missing_directory_returns_two(self):
        self.assertEqual(vw.main([os.path.join(REPO_ROOT, "nope.yml")]), 2)


if __name__ == "__main__":
    unittest.main(verbosity=2)
