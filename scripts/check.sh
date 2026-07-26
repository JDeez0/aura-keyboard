#!/usr/bin/env bash
# Everything that can be verified on Linux. This is what CI runs, minus the
# macOS half, and it is the command to run before opening a PR.
#
# It does NOT prove the Swift code compiles — nothing on Linux can. See
# `make mac-check`.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_python
cd "$AURA_ROOT"

run "privacy guard"      bash scripts/privacy-guard.sh
run "tests"              bash scripts/test.sh
run "lint"               bash scripts/lint.sh
run "classifier"         bash scripts/classifier.sh
run "docs references"    python3 scripts/check_docs_links.py

printf '\n%sLinux checks complete.%s\n' "$C_BOLD" "$C_OFF"
note "Not covered here: Swift compilation, XCTest, SwiftLint, the Swift half"
note "of the parity gate, and every on-device measurement. See 'make mac-check'."
summary
