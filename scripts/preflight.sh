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

if ! summary; then
  cat <<'MSG'

Commit blocked. To bypass in an emergency:  git commit --no-verify
If you bypass the PRIVACY GUARD, say so in the PR description — CI will catch
it anyway, and the reviewer needs to know it was deliberate.
MSG
  exit 1
fi
