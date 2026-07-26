#!/usr/bin/env bash
#
# swift_build.sh — build the Linux-buildable subset of Aura's Swift.
#
# This does NOT build the app. It builds the pure-logic targets that need no Apple
# frameworks (see Package.swift and docs/swift-on-linux.md). Exits non-zero on any
# compile error.
#
# Usage:
#   scripts/swift_build.sh              # debug build
#   scripts/swift_build.sh -c release   # any extra args are passed to `swift build`

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=scripts/swift_env.sh
. "$REPO_ROOT/scripts/swift_env.sh"

cd "$REPO_ROOT"
exec swift build --build-tests "$@"
