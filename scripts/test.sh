#!/usr/bin/env bash
# All Python test suites. Runs on Linux with no dependencies.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_python
cd "$AURA_ROOT"

run "classifier unit tests" \
  bash -c 'cd classifier && python3 -m unittest discover -s tests -t . "$@"' _ "$@"

run "tooling unit tests (privacy guard, workflow validator)" \
  python3 -m unittest discover -s scripts/tests -t scripts/tests "$@"

summary
