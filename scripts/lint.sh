#!/usr/bin/env bash
# Everything lint-shaped that runs without a package manager.
#
# SwiftLint is NOT run here: it is not installable on this box (no brew, no
# root) and swiftlint has no pure-Python substitute. It runs on the macOS CI
# runner instead — see .github/workflows/swift.yml. `make mac-check` documents
# the gap.
set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_python
cd "$AURA_ROOT"

run "workflow YAML + Actions rules" \
  python3 scripts/validate_workflows.py

run "whitespace / encoding / JSON" \
  python3 scripts/lint_text.py

run "python byte-compiles" \
  python3 -m compileall -q classifier/src classifier/tests scripts

section "shell script syntax"
# Select by SHEBANG, not by filename or path. An earlier version used
#   find scripts .github/hooks -name '*.sh' -o -path '*/hooks/*' -type f
# where `-o` binds looser than the implicit `-a`, so `-type f` applied only to
# the second branch and the hooks README got fed to `bash -n`.
sh_rc=0
checked=0
while IFS= read -r f; do
  head -c2 "$f" 2>/dev/null | grep -q '^#!' || continue
  head -n1 "$f" | grep -qE '^#!.*(bash|/bin/sh|env sh)' || continue
  checked=$((checked + 1))
  if ! bash -n "$f"; then
    echo "  syntax error in $f"
    sh_rc=1
  fi
done < <(find scripts .github/hooks -type f 2>/dev/null | sort)
note "$checked shell script(s) parsed"
if [ "$sh_rc" -eq 0 ]; then
  AURA_PASSED+=("shell script syntax")
  printf '%s    PASS%s  shell script syntax\n' "$C_GREEN" "$C_OFF"
else
  AURA_FAILED+=("shell script syntax")
  printf '%s    FAIL%s  shell script syntax\n' "$C_RED" "$C_OFF"
fi

if command -v swiftlint >/dev/null 2>&1; then
  run "swiftlint" swiftlint lint --strict
else
  skip "swiftlint" "not installed (macOS only; runs in CI on macos-15)"
fi

summary
