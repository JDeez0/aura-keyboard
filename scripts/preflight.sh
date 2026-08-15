#!/usr/bin/env bash
# Pre-commit check. Fast enough to run on every commit; installed as a git hook
# via .github/hooks/pre-commit (see .github/hooks/README.md — we do not install
# it for you).
#
# Scope: the STAGED changes only. A pre-commit hook that scans the whole repo
# punishes you for other people's debt and gets bypassed with --no-verify
# within a week.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_python
cd "$AURA_ROOT"

staged=$(git diff --cached --name-only --diff-filter=ACMR 2>/dev/null || true)
if [ -z "$staged" ]; then
  echo "preflight: nothing staged."
  exit 0
fi

echo "preflight: checking $(echo "$staged" | wc -l | tr -d ' ') staged file(s)"

# 1. The privacy invariant, on the staged files only. This is the check that
#    must never be skipped: a raw-text leak is not recoverable by a later fix,
#    because by then it has shipped.
existing=()
while IFS= read -r f; do
  [ -f "$f" ] && existing+=("$f")
done <<< "$staged"

if [ ${#existing[@]} -gt 0 ]; then
  run "privacy guard (staged files)" \
    python3 scripts/privacy_guard.py "${existing[@]}"
else
  skip "privacy guard" "no staged files exist on disk"
fi

# 2. Workflows, if any changed.
if echo "$staged" | grep -q '^\.github/workflows/'; then
  run "workflow validation" python3 scripts/validate_workflows.py
else
  skip "workflow validation" "no workflow files staged"
fi

# 3. Whitespace/JSON on staged files.
if [ ${#existing[@]} -gt 0 ]; then
  run "whitespace / JSON" bash -c '
    rc=0
    for f in "$@"; do
      python3 - "$f" <<PY || rc=1
import sys, os
sys.path.insert(0, "scripts")
from lint_text import check, should_skip, is_checked
rel = sys.argv[1]
if should_skip(rel) or not is_checked(rel):
    raise SystemExit(0)
out = check(rel, rel)
for r, line, code, msg in out:
    print(f"{r}:{line}: {code} {msg}")
raise SystemExit(1 if out else 0)
PY
    done
    exit $rc
  ' _ "${existing[@]}"
fi

# 4. Python syntax on staged .py files.
py=()
while IFS= read -r f; do
  case "$f" in *.py) [ -f "$f" ] && py+=("$f");; esac
done <<< "$staged"
if [ ${#py[@]} -gt 0 ]; then
  run "python syntax" python3 -m py_compile "${py[@]}"
else
  skip "python syntax" "no python files staged"
fi

# ---------------------------------------------------------------------------
# Test suites. GitHub Actions was disabled on 2026-08-11 (founder decision —
# macOS runner billing), so this hook is now the only automated gate. Each
# suite runs only when files it covers are staged, keeping the no-op commit
# path fast. Nothing here type-checks the UIKit layer — that is verified only
# by a real Mac build — but step 5 does at least parse it.
# ---------------------------------------------------------------------------

# 5. Swift SYNTAX on staged .swift files (~40ms each). `swift build` excludes
#    every UIKit/SwiftUI file on Linux, so until this ran, a stray brace in
#    AuraKeyboardController.swift could pass the whole hook and only surface
#    on the paid Mac runner ten minutes later — which is exactly what
#    happened on 2026-08-14. Syntax only: no type errors, no missing APIs.
sw=()
while IFS= read -r f; do
  case "$f" in *.swift) [ -f "$f" ] && sw+=("$f");; esac
done <<< "$staged"
if [ ${#sw[@]} -gt 0 ]; then
  run "swift parse" bash scripts/swift_parse_check.sh "${sw[@]}"
else
  skip "swift parse" "no swift files staged"
fi

# 6. Swift tests (SwiftPM, Linux-compilable layer). ~5s warm; first run after
#    a toolchain change rebuilds and takes minutes — that cost is real but
#    rare, and losing the suite entirely would be worse.
if echo "$staged" | grep -qE '(\.swift$|^Package\.swift$)'; then
  run "swift tests" bash scripts/swift_test.sh
else
  skip "swift tests" "no swift files staged"
fi

# 7. Python test suite (~13s), when any .py is staged.
if [ ${#py[@]} -gt 0 ]; then
  run "python tests" bash scripts/test.sh
else
  skip "python tests" "no python files staged"
fi

# 8. Classifier/signal parity (<1s), when either side of the parity boundary
#    is staged (Python trainer, parity harness, or the Swift/Kotlin ports).
if echo "$staged" | grep -qE '(^classifier/|^tools/parity/|AuraClassifier|AuraSignal)'; then
  run "parity verify" python3 tools/parity/check_parity.py verify
else
  skip "parity" "no classifier/signal files staged"
fi

# 9. Classifier regression suite (~1.7s), when anything the model is derived
#    from is staged.
#
#    These five checks existed and were enforced ONLY by
#    .github/workflows/python.yml, which has not run since GitHub Actions
#    billing lapsed — so from that day the escalation classifier had no
#    regression gate anywhere. Any edit to the training data, the featuriser or
#    the scoring could silently degrade it and nothing would notice. Found
#    2026-08-15 while auditing how the flagging system is tested.
#
#    Cheap enough to have been local all along: stdlib only, no venv, ~1.7s
#    total, and `train.py` is deterministic — it reproduces the committed
#    model byte for byte, so a clean tree afterwards is itself the assertion
#    that the model in the repo matches the data in the repo.
#
#    The order matters. Dataset first (is the corpus reproducible from its
#    seeds?), then retrain, then the metric gates, then the bundled-copy check
#    — so a failure names the earliest broken link rather than a downstream
#    symptom.
if echo "$staged" | grep -qE '(^classifier/|^app-host/keyboards/ios/nb_v0\.json$|^scripts/(check_quality_gates|check_dataset_determinism|sync_classifier_model)\.py$)'; then
  run "dataset reproducible" bash -c 'cd classifier && python3 src/generate_dataset.py --check'
  run "dataset determinism" python3 scripts/check_dataset_determinism.py
  run "classifier retrain" python3 classifier/src/train.py
  run "classifier quality gates" python3 scripts/check_quality_gates.py
  run "bundled model in sync" python3 scripts/sync_classifier_model.py --check
  # The retrain above rewrites classifier/models/. If that produced a diff, the
  # committed model did not match the committed data — stage the regenerated
  # files. This is the check that would have caught a data edit shipped without
  # a retrain, which is the drift class KNOWN-1 came from.
  run "model matches data" git diff --quiet -- classifier/models/
else
  skip "classifier suite" "no classifier files staged"
fi

if ! summary; then
  cat <<'MSG'

Commit blocked. To bypass in an emergency:  git commit --no-verify
If you bypass the PRIVACY GUARD, say so in the PR description — CI will catch
it anyway, and the reviewer needs to know it was deliberate.
MSG
  exit 1
fi
