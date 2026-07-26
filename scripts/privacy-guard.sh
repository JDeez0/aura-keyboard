#!/usr/bin/env bash
# The privacy invariant. This is the one check that guards the product's
# central claim, so it runs the guard's own tests first — a broken checker
# that reports "clean" is the worst possible outcome.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_python
cd "$AURA_ROOT"

run "guard self-tests" \
  python3 -m unittest discover -s scripts/tests -t scripts/tests -k privacy

run "fixtures still caught" \
  python3 scripts/verify_guard_fixtures.py

run "repository scan" \
  python3 scripts/privacy_guard.py "$@"

summary
