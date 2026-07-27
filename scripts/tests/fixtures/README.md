# privacy-guard fixtures

Every file here is **deliberately wrong**. They are the inputs to
`scripts/tests/test_privacy_guard.py`, which asserts that
`scripts/privacy_guard.py` catches each one.

Do not "fix" these files. Do not copy from them. If a fixture stops producing a
finding, that is the guard regressing, and the test will fail.

This directory is excluded from normal scans by `exclude_globs` in
`scripts/privacy_guard_config.json` — otherwise the repo would be permanently
red. The test suite re-enables it explicitly.

| Fixture | Rule | What it does wrong |
|---|---|---|
| `pg001_signal_string_field.swift` | PG001 | Adds `String` fields to an App-Group-serialized signal struct |
| `pg002_public_log.swift` | PG002 | Logs typed text at `%{public}` / `.public`, and `print()`s it |
| `pg003_network_egress.swift` | PG003 | Keyboard extension imports `Network` and an analytics SDK, and calls `URLSession` |
| `pg004_userdefaults_text.swift` | PG004 | Persists the ring buffer into `UserDefaults` |
| `pg005_secrets.txt` | PG005 | Contains secret-shaped strings (all synthetic — see below) |
| `pg006_disk_write.swift` | PG006 | Writes typed text to disk and into the Keychain |
| `pg010_keystroke_timing.swift` | PG010 | Computes inter-keystroke intervals, typing speed, and cadence in the keyboard target (R30/CON9) |
| `pg000_bad_suppression.swift` | PG000 | Suppresses a rule without giving a reason |
| `clean_ok.swift` | (none) | Correct code — must produce **zero** findings |

`clean_ok.swift` matters as much as the bad ones. A checker that flags
everything is worthless; the test asserts the guard stays quiet on code that
follows the posture.

## About `pg005_secrets.txt`

The credentials in it are **synthetic** — invented strings that match the
*shape* of real credentials so the regexes fire. None of them authenticate
against anything, and none were ever valid. They exist so that PG005 is tested
rather than assumed.

The file also contains near-miss values (`AKIAIOSFODNN7EXAMPLE`,
`api_key = "your_api_key_here"`) that must **not** fire, proving the
placeholder filter works and the rule will not drown reviewers in noise.
