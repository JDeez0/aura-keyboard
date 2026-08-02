#!/usr/bin/env bash
# Shared helpers for the scripts/ entry points.
#
# Sourced, never executed. Every script here is POSIX-ish bash with `set -uo
# pipefail` — deliberately NOT `set -e`, because these scripts run several
# independent checks and must report all of them rather than stopping at the
# first. Failures are accumulated and re-raised at the end.

# Repo root, resolved from this file's location so the scripts work from any cwd.
AURA_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export AURA_ROOT

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'
  C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'; C_OFF=$'\033[0m'
else
  C_RED=''; C_GREEN=''; C_YELLOW=''; C_BOLD=''; C_DIM=''; C_OFF=''
fi

AURA_FAILED=()
AURA_SKIPPED=()
AURA_PASSED=()

section() {
  printf '\n%s==> %s%s\n' "$C_BOLD" "$1" "$C_OFF"
}

note() {
  printf '%s    %s%s\n' "$C_DIM" "$1" "$C_OFF"
}

# run <label> <command...>
# Runs a check, records the outcome, never aborts the script.
run() {
  local label="$1"; shift
  section "$label"
  # `rc` must be captured from the command itself. Reading $? after an `if`
  # gives the status of the `if` construct, which is always 0 — that bug
  # printed "FAIL (exit 0)" and would have made a failing check look like a
  # tooling glitch.
  local rc=0
  "$@" || rc=$?
  if [ "$rc" -eq 0 ]; then
    AURA_PASSED+=("$label")
    printf '%s    PASS%s  %s\n' "$C_GREEN" "$C_OFF" "$label"
    return 0
  fi
  AURA_FAILED+=("$label (exit $rc)")
  printf '%s    FAIL%s  %s (exit %s)\n' "$C_RED" "$C_OFF" "$label" "$rc"
  return "$rc"
}

skip() {
  AURA_SKIPPED+=("$1 — $2")
  section "$1"
  printf '%s    SKIP%s  %s\n' "$C_YELLOW" "$C_OFF" "$2"
}

# Prints the tally and returns 1 if anything failed.
summary() {
  printf '\n%s%s%s\n' "$C_BOLD" "────────────────────────────────────────" "$C_OFF"
  local p
  for p in "${AURA_PASSED[@]+"${AURA_PASSED[@]}"}"; do
    printf '%s  PASS%s  %s\n' "$C_GREEN" "$C_OFF" "$p"
  done
  for p in "${AURA_SKIPPED[@]+"${AURA_SKIPPED[@]}"}"; do
    printf '%s  SKIP%s  %s\n' "$C_YELLOW" "$C_OFF" "$p"
  done
  for p in "${AURA_FAILED[@]+"${AURA_FAILED[@]}"}"; do
    printf '%s  FAIL%s  %s\n' "$C_RED" "$C_OFF" "$p"
  done
  local nf=${#AURA_FAILED[@]}
  printf '\n%s passed, %s skipped, %s failed\n' \
    "${#AURA_PASSED[@]}" "${#AURA_SKIPPED[@]}" "$nf"
  [ "$nf" -eq 0 ]
}

require_python() {
  if ! command -v python3 >/dev/null 2>&1; then
    echo "python3 not found. Aura's tooling is Python 3.13 stdlib only." >&2
    exit 2
  fi
  python3 - <<'PY' || exit 2
import sys
if sys.version_info[:2] < (3, 13):
    sys.stderr.write(f"python3 is {sys.version.split()[0]}; 3.13+ required\n")
    raise SystemExit(2)
PY
}
