#!/usr/bin/env bash
# Everything that can be verified on Linux. This is what CI runs, minus the
# macOS half, and it is the command to run before opening a PR.
#
# Swift IS covered here now. `Package.swift` builds the pure-logic subset of the
# tree with a real compiler (see docs/swift-on-linux.md); what a Mac still owns
# is the UIKit/SwiftUI/Screen-Time half and the on-device measurements. If the
# toolchain is not installed the two Swift steps SKIP — they never silently pass.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_python
cd "$AURA_ROOT"

run "privacy guard"      bash scripts/privacy-guard.sh
run "tests"              bash scripts/test.sh
run "lint"               bash scripts/lint.sh
run "classifier"         bash scripts/classifier.sh
run "docs references"    python3 scripts/check_docs_links.py

if ( . scripts/swift_env.sh ) >/dev/null 2>&1; then
  run "swift build"      bash scripts/swift_build.sh
  run "swift test"       bash scripts/swift_test.sh
else
  skip "swift build" "no Swift toolchain — run scripts/swift_bootstrap.sh"
  skip "swift test"  "no Swift toolchain — run scripts/swift_bootstrap.sh"
fi

printf '\n%sLinux checks complete.%s\n' "$C_BOLD" "$C_OFF"
note "Not covered here: the UIKit/SwiftUI/FamilyControls half of the Swift tree,"
note "XCTest on a simulator, SwiftLint, and every on-device measurement."
note "See 'make mac-check' for the full list."
summary
