#!/usr/bin/env bash
#
# swift_parse_check.sh — syntax-only validation for every Swift file,
# including the UIKit/SwiftUI-gated ones Package.swift excludes from the
# real Linux build.
#
# `swiftc -parse` does pure syntactic parsing with no import resolution, so
# it succeeds on a file that `import UIKit` even without UIKit available --
# unlike `swift build`, which needs every imported module to actually
# resolve. It cannot catch a type error, a missing API, or anything
# semantic; it catches unbalanced braces, malformed syntax, and the class
# of mistake a merge conflict resolution leaves behind. That is a real gap
# this closes: today, nothing else in this repo's own tooling runs so much
# as a syntax check over AuraKeyboardController.swift, KeyView.swift,
# KeyboardView.swift, KeyboardTheme.swift, or any other UIKit/SwiftUI file,
# ever, until a Mac builds it.
#
# Deliberately does not try to enumerate Package.swift's exclude list --
# that list drifts, and this script should not have to track it. It just
# parse-checks every .swift file in the repo; files already covered by
# `swift build` get checked twice, harmlessly.
#
# Usage:
#   scripts/swift_parse_check.sh              # every .swift file in the repo
#   scripts/swift_parse_check.sh FILE...      # just these (pre-commit hook)

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=scripts/swift_env.sh
. "$REPO_ROOT/scripts/swift_env.sh"

cd "$REPO_ROOT"

checked=0
failures=0

while IFS= read -r -d '' file; do
    checked=$((checked + 1))
    if ! output=$(swiftc -parse "$file" 2>&1); then
        echo "FAIL  $file"
        echo "$output" | sed 's/^/      /'
        failures=$((failures + 1))
    fi
done < <(
    if [ "$#" -gt 0 ]; then
        printf '%s\0' "$@"
    else
        find . -name "*.swift" -not -path "./.git/*" -print0
    fi
)

echo
echo "swift-parse-check: $checked files, $failures failed"
[ "$failures" -eq 0 ]
