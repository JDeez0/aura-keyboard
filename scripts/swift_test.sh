#!/usr/bin/env bash
#
# swift_test.sh — run the Swift tests that can run on Linux.
#
# Exits non-zero if any test fails, so it is safe to use as a CI gate.
# See docs/swift-on-linux.md for which tests are covered here and which need a Mac.
#
# Usage:
#   scripts/swift_test.sh
#   scripts/swift_test.sh --filter AuraClassifierTests

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=scripts/swift_env.sh
. "$REPO_ROOT/scripts/swift_env.sh"

cd "$REPO_ROOT"
exec swift test "$@"
