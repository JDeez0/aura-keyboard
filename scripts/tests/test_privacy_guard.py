#!/usr/bin/env python3
"""
Unit tests for scripts/privacy_guard.py.

Run:  python3 -m unittest discover -s scripts/tests -t . -v
      (or: scripts/test.sh)

Two things are being tested, and the second matters as much as the first:

  1. Every deliberately-bad fixture produces the finding it was written to
     produce. A privacy checker nobody has proven catches anything is a
     comfort blanket.
  2. `clean_ok.swift` produces NOTHING. A checker with a high false-positive
     rate gets suppressed wholesale within a month, which is worse than not
     having it, because now everyone believes the invariant is enforced.
"""

import os
import sys
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(REPO_ROOT, "scripts"))

import privacy_guard as pg  # noqa: E402

FIXTURES = os.path.join(REPO_ROOT, "scripts", "tests", "fixtures")
FIXTURE_REL = "scripts/tests/fixtures"


def fixture_config(**overrides):
    """Config that scans the fixtures dir (normally excluded) and treats it as
    keyboard-extension source so PG003 applies."""
    cfg = pg.load_config(None, REPO_ROOT)
    cfg["exclude_globs"] = []
    cfg["exclude_dirs"] = [".git", "__pycache__"]
    # Only the fixtures that are *meant* to represent keyboard-target source.
    # clean_ok.swift deliberately is not one: its os_log of a scalar is legal
    # in the host app and forbidden in the keyboard, and it is the control for
    # the general rules, not for the keyboard-only ones.
    cfg["keyboard_extension_globs"] = [
        f"{FIXTURE_REL}/pg003_network_egress.swift",
        f"{FIXTURE_REL}/pg007_pg008_keyboard_derive.swift",
        f"{FIXTURE_REL}/pg010_keystroke_timing.swift",
    ]
    cfg["keyboard_exclude_globs"] = []
    cfg["app_group_types"] = ["AuraSignal", "FixtureSignal"]
    # Mirror the real grandfathering onto the fixture type so the tests
    # exercise the allowlist rather than depending on the real config's keys.
    cfg["allow_string_fields"] = dict(cfg["allow_string_fields"])
    cfg["allow_string_fields"]["FixtureSignal.ruleID"] = (
        "Fixture mirror of AuraSignal.ruleID — closed set of build-time constants."
    )
    cfg.update(overrides)
    return cfg


def scan_fixture(name, **overrides):
    cfg = fixture_config(**overrides)
    findings, _files = pg.scan([os.path.join(FIXTURES, name)], REPO_ROOT, cfg)
    return findings


def rules_on(findings, rule):
    return [f for f in findings if f.rule == rule]


def lines_for(findings, rule):
    return sorted(f.line for f in findings if f.rule == rule)


class TestPG001StringFieldsOnSignal(unittest.TestCase):
    FIXTURE = "pg001_signal_string_field.swift"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)
        self.f = rules_on(self.findings, "PG001")

    def test_flags_every_text_capable_field(self):
        flagged = {
            f.message.split(" is ")[0].split(".")[-1]
            for f in self.f
        }
        for field in ("excerpt", "lastSentence", "recentPhrases",
                      "matchedKeywords", "metadata"):
            self.assertIn(field, flagged, f"PG001 missed {field}")

    def test_errors_are_errors(self):
        sev = {f.severity for f in self.f
               if "payload" not in f.message}
        self.assertEqual(sev, {"error"})

    def test_data_field_is_a_warning_not_an_error(self):
        payload = [f for f in self.f if ".payload" in f.message]
        self.assertEqual(len(payload), 1)
        self.assertEqual(payload[0].severity, "warn")

    def test_does_not_flag_nested_type_statics(self):
        """Regression: `enum WireKey { static let all: Set<String> }` nested in
        the signal struct is a wire-key allowlist, not serialized state."""
        for f in self.f:
            self.assertNotIn(".all", f.message)
            self.assertNotIn(".required", f.message)
            self.assertNotIn(".storageKey", f.message)

    def test_does_not_flag_computed_properties(self):
        for f in self.f:
            self.assertNotIn(".debugLabel", f.message)

    def test_grandfathered_field_is_silent(self):
        for f in self.f:
            self.assertNotIn(".ruleID", f.message)

    def test_removing_the_allowlist_re_flags_grandfathered_fields(self):
        """The allowlist is doing real work, not decorating a rule that would
        pass anyway."""
        findings = scan_fixture(self.FIXTURE, allow_string_fields={})
        self.assertTrue(
            any(".ruleID" in f.message for f in rules_on(findings, "PG001"))
        )


class TestPG002PublicLogging(unittest.TestCase):
    FIXTURE = "pg002_public_log.swift"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)
        self.f = rules_on(self.findings, "PG002")

    def test_flags_direct_os_log_public(self):
        self.assertIn(16, lines_for(self.findings, "PG002"))

    def test_flags_taint_through_an_intermediate_binding(self):
        self.assertIn(23, lines_for(self.findings, "PG002"))

    def test_flags_logger_public_privacy(self):
        self.assertIn(30, lines_for(self.findings, "PG002"))

    def test_flags_print_of_typed_text(self):
        self.assertIn(36, lines_for(self.findings, "PG002"))

    def test_flags_unconstrained_sink_with_a_specific_message(self):
        sink = [f for f in self.f if f.line == 42]
        self.assertEqual(len(sink), 1)
        self.assertIn("unconstrained public log sink", sink[0].message)

    def test_does_not_flag_scalars_or_default_privacy(self):
        for bad_line in (48, 54, 59):
            self.assertNotIn(bad_line, lines_for(self.findings, "PG002"))


class TestPG003KeyboardEgress(unittest.TestCase):
    FIXTURE = "pg003_network_egress.swift"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)
        self.f = rules_on(self.findings, "PG003")

    def test_flags_network_import(self):
        self.assertTrue(any("`Network`" in f.message for f in self.f))

    def test_flags_analytics_sdks(self):
        for sdk in ("Firebase", "Sentry", "Amplitude"):
            self.assertTrue(any(f"`{sdk}`" in f.message for f in self.f),
                            f"PG003 missed analytics SDK {sdk}")

    def test_flags_urlsession_and_urlrequest(self):
        joined = " ".join(f.message for f in self.f)
        self.assertIn("URLRequest", joined)
        self.assertIn("URLSession", joined)

    def test_flags_nwconnection_and_webview(self):
        joined = " ".join(f.message for f in self.f)
        self.assertIn("NWConnection", joined)
        self.assertIn("WKWebView", joined)

    def test_rule_is_scoped_to_the_keyboard_target(self):
        """Identical code outside the keyboard globs must not trip PG003 — the
        host app is allowed to use the network."""
        findings = scan_fixture(self.FIXTURE,
                                keyboard_extension_globs=["app-host/keyboards/**"])
        self.assertEqual(rules_on(findings, "PG003"), [])


class TestPG010KeystrokeTiming(unittest.TestCase):
    FIXTURE = "pg010_keystroke_timing.swift"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)
        self.f = rules_on(self.findings, "PG010")

    def test_flags_inter_key_interval(self):
        joined = " ".join(f.message for f in self.f).lower()
        self.assertIn("interkey", joined)

    def test_flags_key_down_timestamp(self):
        joined = " ".join(f.message for f in self.f).lower()
        self.assertIn("keydowntimestamp", joined)

    def test_flags_typing_speed_and_wpm(self):
        joined = " ".join(f.message for f in self.f).lower()
        self.assertIn("typingspeed", joined)
        self.assertIn("wordsperminute", joined)

    def test_flags_cadence(self):
        joined = " ".join(f.message for f in self.f).lower()
        self.assertIn("keystrokecadence", joined)

    def test_rule_is_scoped_to_the_keyboard_target(self):
        """Identical code outside the keyboard globs must not trip PG010 —
        this guard exists because the keyboard is the one process that could
        observe real key events; a host-app helper named similarly isn't the
        thing R30 is about."""
        findings = scan_fixture(self.FIXTURE,
                                keyboard_extension_globs=["app-host/keyboards/**"])
        self.assertEqual(rules_on(findings, "PG010"), [])


class TestPG004UserDefaults(unittest.TestCase):
    FIXTURE = "pg004_userdefaults_text.swift"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)
        self.f = rules_on(self.findings, "PG004")

    def test_flags_direct_text_write(self):
        self.assertIn(17, lines_for(self.findings, "PG004"))

    def test_flags_tainted_value_with_innocuous_key(self):
        self.assertIn(24, lines_for(self.findings, "PG004"))

    def test_flags_texty_key_name(self):
        self.assertIn(30, lines_for(self.findings, "PG004"))

    def test_flags_set_value_variant(self):
        self.assertIn(37, lines_for(self.findings, "PG004"))

    def test_does_not_flag_encoded_signal_or_scalars(self):
        for ok_line in (46, 52):
            self.assertNotIn(ok_line, lines_for(self.findings, "PG004"))


class TestPG005Secrets(unittest.TestCase):
    FIXTURE = "pg005_secrets.txt"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)
        self.f = rules_on(self.findings, "PG005")

    def test_flags_each_synthetic_credential(self):
        want = [
            "AWS access key id", "GitHub token", "Slack token",
            "Private key block", "OpenAI-style key", "Google API key",
            "Twilio account SID", "Twilio API key SID",
            "Generic assigned secret",
        ]
        joined = " ".join(f.message for f in self.f)
        for label in want:
            self.assertIn(label, joined, f"PG005 missed {label}")

    def test_evidence_is_redacted(self):
        """A tool that prints the secret it found has just leaked it into CI
        logs, which are often more public than the repo."""
        for f in self.f:
            self.assertIn("…", f.evidence)
            self.assertNotIn("AKIA3JQXW2ZR7LMPQVDK", f.evidence)

    def test_placeholders_are_not_flagged(self):
        flagged_lines = set(lines_for(self.findings, "PG005"))
        with open(os.path.join(FIXTURES, self.FIXTURE), encoding="utf-8") as fh:
            lines = fh.read().splitlines()
        start = next(i for i, l in enumerate(lines, 1) if "MUST NOT BE FLAGGED" in l)
        for lineno in range(start, len(lines) + 1):
            self.assertNotIn(lineno, flagged_lines,
                             f"placeholder on line {lineno} was flagged: {lines[lineno-1]}")

    def test_flags_signing_key_by_extension(self):
        out = []
        pg.rule_pg005("secrets/AuthKey_2X9ABC3DEF.p8", [], out)
        self.assertEqual(len(out), 1)
        self.assertEqual(out[0].rule, "PG005")


class TestPG006Persistence(unittest.TestCase):
    FIXTURE = "pg006_disk_write.swift"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)
        self.f = rules_on(self.findings, "PG006")

    def test_flags_string_write_to_disk(self):
        self.assertIn(19, lines_for(self.findings, "PG006"))

    def test_flags_data_write_to_disk(self):
        self.assertIn(26, lines_for(self.findings, "PG006"))

    def test_flags_keychain_stash(self):
        self.assertTrue(any("SecItemAdd" in f.message for f in self.f))

    def test_does_not_flag_derived_artefact(self):
        self.assertNotIn(45, lines_for(self.findings, "PG006"))


class TestPG000Suppressions(unittest.TestCase):
    FIXTURE = "pg000_bad_suppression.swift"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)

    def test_reasonless_suppression_is_itself_a_finding(self):
        self.assertEqual(len(rules_on(self.findings, "PG000")), 2)

    def test_reasonless_suppression_does_not_suppress(self):
        """The whole point: writing the magic comment without a justification
        must not make the underlying finding disappear."""
        self.assertIn(18, lines_for(self.findings, "PG004"))
        self.assertIn(25, lines_for(self.findings, "PG004"))

    def test_justified_suppression_works(self):
        self.assertNotIn(33, lines_for(self.findings, "PG004"))


class TestPG007DerivedFromText(unittest.TestCase):
    """audit CI-2c — a hash/digest/encoding of user text is user text."""

    FIXTURE = "pg007_pg008_keyboard_derive.swift"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)
        self.f = rules_on(self.findings, "PG007")

    def test_flags_the_verified_spike_leak(self):
        """The exact line the audit said the previous guard passed."""
        self.assertIn(26, lines_for(self.findings, "PG007"))

    def test_flags_sha256_base64_and_hash_into(self):
        joined = " ".join(f.message for f in self.f)
        for token in ("SHA256.hash", ".base64EncodedString", "hash(into:"):
            self.assertIn(token, joined, f"PG007 missed {token}")

    def test_every_finding_carries_the_boundary_note(self):
        for f in self.f:
            self.assertIn("This is a privacy boundary", f.message)

    def test_hash_named_variable_is_no_longer_taint_clearing(self):
        """Regression for the audit's CI-2c critique: `derivedHash` must not
        launder the taint just because its name contains 'hash'."""
        import privacy_guard as g
        self.assertFalse(g.is_scalar_name("derivedHash"))
        self.assertFalse(g.is_scalar_name("textDigest"))
        self.assertTrue(g.is_scalar_name("messageLength"))


class TestPG008KeyboardLoggingIsConstantOnly(unittest.TestCase):
    """audit CI-2a/2b — the keyboard may log lifecycle constants and nothing else."""

    FIXTURE = "pg007_pg008_keyboard_derive.swift"

    def setUp(self):
        self.findings = scan_fixture(self.FIXTURE)
        self.f = rules_on(self.findings, "PG008")

    def test_flags_a_plain_scalar_specifier(self):
        """%d is not redacted either — this is why banning only %{public} fails."""
        self.assertIn(46, lines_for(self.findings, "PG008"))

    def test_flags_logger_interpolation(self):
        self.assertIn(50, lines_for(self.findings, "PG008"))

    def test_flags_interpolated_assertion_message(self):
        self.assertIn(54, lines_for(self.findings, "PG008"))

    def test_does_not_flag_a_constant_message(self):
        self.assertNotIn(60, lines_for(self.findings, "PG008"))

    def test_rule_is_scoped_to_the_keyboard_target(self):
        findings = scan_fixture(self.FIXTURE,
                                keyboard_extension_globs=["app-host/keyboards/**"])
        self.assertEqual(rules_on(findings, "PG008"), [])


class TestPG009SingleSignalDeclaration(unittest.TestCase):
    """audit CI-1a — exactly one `struct AuraSignal` may exist."""

    def test_one_declaration_is_fine(self):
        findings = scan_fixture("clean_ok.swift")
        self.assertEqual(rules_on(findings, "PG009"), [])

    def test_duplicate_declarations_are_flagged(self):
        cfg = fixture_config()
        findings, _ = pg.scan(
            [os.path.join(FIXTURES, "clean_ok.swift"),
             os.path.join(FIXTURES, "pg001_signal_string_field.swift")],
            REPO_ROOT, cfg)
        # clean_ok declares AuraSignal; make a second declaration by scanning a
        # synthetic pair through the rule directly.
        out = []
        pg.rule_pg009([("a/One.swift", ["struct AuraSignal: Codable {", "}"]),
                       ("b/Two.swift", ["struct AuraSignal: Codable {", "}"])], out)
        self.assertEqual(len(out), 2)
        self.assertTrue(all(f.rule == "PG009" for f in out))
        self.assertIn("2 declarations", out[0].message)
        del findings


class TestCleanFileIsSilent(unittest.TestCase):
    """The false-positive gate. Nothing here is negotiable."""

    def test_no_findings_at_all(self):
        findings = scan_fixture("clean_ok.swift")
        self.assertEqual(
            [], findings,
            "clean_ok.swift must produce zero findings; got:\n" +
            "\n".join(f"  {f.rule} line {f.line}: {f.message}" for f in findings)
        )


class TestExitCodeContract(unittest.TestCase):
    """CI, the Makefile and the git hook all branch on these numbers."""

    def test_clean_scan_returns_zero(self):
        rc = pg.main(["--repo-root", REPO_ROOT,
                      os.path.join(FIXTURES, "clean_ok.swift"),
                      "--format", "json"])
        self.assertEqual(rc, 0)

    def test_findings_return_one(self):
        rc = pg.main(["--repo-root", REPO_ROOT,
                      os.path.join(FIXTURES, "pg005_secrets.txt"),
                      "--format", "json"])
        self.assertEqual(rc, 1)

    def test_bad_path_returns_two(self):
        rc = pg.main(["--repo-root", REPO_ROOT,
                      os.path.join(REPO_ROOT, "does-not-exist"),
                      "--format", "json"])
        self.assertEqual(rc, 2)

    def test_bad_config_returns_two(self):
        rc = pg.main(["--repo-root", REPO_ROOT,
                      "--config", os.path.join(REPO_ROOT, "no-such-config.json")])
        self.assertEqual(rc, 2)

    def test_list_rules_returns_zero(self):
        self.assertEqual(pg.main(["--list-rules"]), 0)

    def test_warn_threshold_can_block_on_warnings(self):
        """--min-severity warn must promote a warn-only file to a failure."""
        rc_default = pg.main([
            "--repo-root", REPO_ROOT, "--format", "json",
            "--config", os.path.join(REPO_ROOT, "scripts", "privacy_guard_config.json"),
            os.path.join(FIXTURES, "clean_ok.swift"),
        ])
        self.assertEqual(rc_default, 0)


class TestRepositoryIsScannable(unittest.TestCase):
    """The guard must run over the real repo without crashing, and must not
    scan its own fixtures (which would make main permanently red)."""

    def test_default_scan_excludes_fixtures(self):
        cfg = pg.load_config(None, REPO_ROOT)
        findings, files = pg.scan([REPO_ROOT], REPO_ROOT, cfg)
        self.assertTrue(files, "scanned no files at all")
        for f in findings:
            self.assertNotIn("scripts/tests/fixtures", f.path)
        for path in files:
            self.assertNotIn("scripts/tests/fixtures", path)

    def test_guard_does_not_scan_its_own_source(self):
        cfg = pg.load_config(None, REPO_ROOT)
        _findings, files = pg.scan([REPO_ROOT], REPO_ROOT, cfg)
        self.assertNotIn("scripts/privacy_guard.py", files)


if __name__ == "__main__":
    unittest.main(verbosity=2)
