#!/usr/bin/env bash
# Bootstrap a development machine.
#
# There is very little to install, and that is deliberate: the Python side is
# stdlib-only because the primary dev box has no pip and no root, and a
# dependency that cannot be installed there is a dependency that splits the
# team. The real setup cost is on the macOS side, and this script is honest
# about what it cannot do for you.
#
# Idempotent. Installs nothing without telling you. Does NOT install the git
# hook — see .github/hooks/README.md.

set -uo pipefail
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
cd "$AURA_ROOT"

os="$(uname -s)"
echo "Aura setup — detected $os"
echo

# ---------------------------------------------------------------------------
section "1. Python (required everywhere)"
# ---------------------------------------------------------------------------
if command -v python3 >/dev/null 2>&1; then
  ver="$(python3 -c 'import sys; print(".".join(map(str, sys.version_info[:3])))')"
  if python3 -c 'import sys; raise SystemExit(0 if sys.version_info[:2] >= (3, 13) else 1)'; then
    echo "  python3 $ver — OK"
  else
    echo "  python3 $ver — TOO OLD. 3.13+ required."
    echo "  The tooling uses 3.13 syntax and stdlib behaviour."
  fi
else
  echo "  python3 NOT FOUND."
  case "$os" in
    Darwin) echo "    brew install python@3.13" ;;
    Linux)  echo "    sudo apt install python3.13   (or use pyenv/uv without root)" ;;
  esac
fi
echo
note "There are no Python dependencies to install. If you ever find yourself"
note "wanting one, check whether the work belongs on the Mac side instead —"
note "the classifier is pure stdlib by necessity, not preference (KNOWN-2)."

# ---------------------------------------------------------------------------
section "2. Repository self-check"
# ---------------------------------------------------------------------------
if [ -d .git ]; then
  echo "  git repo — OK ($(git rev-parse --abbrev-ref HEAD 2>/dev/null || echo 'detached'))"
else
  echo "  not a git repository — the hooks and preflight script need one"
fi
for f in scripts/privacy_guard.py classifier/src/train.py .swiftlint.yml; do
  [ -f "$f" ] && echo "  $f — present" || echo "  $f — MISSING"
done

# ---------------------------------------------------------------------------
section "3. macOS-only toolchain"
# ---------------------------------------------------------------------------
if [ "$os" = "Darwin" ]; then
  if command -v xcodebuild >/dev/null 2>&1; then
    echo "  $(xcodebuild -version | head -n1) — OK"
  else
    echo "  xcodebuild NOT FOUND. Install Xcode from the App Store, then:"
    echo "    sudo xcode-select --switch /Applications/Xcode.app"
    echo "    sudo xcodebuild -license accept"
  fi
  if command -v swiftlint >/dev/null 2>&1; then
    echo "  swiftlint $(swiftlint version) — OK"
  else
    echo "  swiftlint NOT FOUND:  brew install swiftlint"
  fi
  echo
  note "There is no Xcode project in this repo yet. Until one exists, Xcode"
  note "buys you nothing here — see 'make mac-check'."
else
  echo "  Not macOS. The following are UNAVAILABLE on this machine, permanently:"
  echo "    - Swift compiler, Xcode, iOS Simulator, SwiftLint"
  echo "    - anything that builds or runs app-host/**/*.swift"
  echo "    - the Swift half of the Python<->Swift parity gate"
  echo
  note "This is a hard constraint, not a setup step. Write Swift carefully,"
  note "reason about compilation by hand, and let CI's macOS runner be the"
  note "first machine that ever compiles it. Run 'make mac-check' for the list."
fi

# ---------------------------------------------------------------------------
section "4. Optional tools"
# ---------------------------------------------------------------------------
for t in make gh shellcheck; do
  if command -v "$t" >/dev/null 2>&1; then
    echo "  $t — present"
  else
    case "$t" in
      make)       echo "  make — absent. Not required: use 'bash scripts/check.sh' etc." ;;
      gh)         echo "  gh — absent. Only needed for issue/PR automation." ;;
      shellcheck) echo "  shellcheck — absent. 'make lint' falls back to 'bash -n'." ;;
    esac
  fi
done

# ---------------------------------------------------------------------------
section "5. Verify the toolchain actually works"
# ---------------------------------------------------------------------------
echo "  Running the fast checks..."
if python3 scripts/validate_workflows.py >/dev/null 2>&1 \
   && python3 scripts/verify_guard_fixtures.py >/dev/null 2>&1; then
  echo "  Workflow validation and privacy-guard fixtures — OK"
else
  echo "  Something is wrong: run 'bash scripts/lint.sh' and"
  echo "  'bash scripts/privacy-guard.sh' to see the detail."
fi

cat <<'NEXT'

Next steps
  1. Read planning/00-v1-scope.md — it is the declared source of truth for
     scope, and CONTRIBUTING.md requires every change to be checked against
     its section F.
  2. Read pre-flight/03-privacy-posture.md — the privacy rules that will get a
     PR rejected.
  3. Install the pre-commit hook (optional, recommended):
       cat .github/hooks/README.md
  4. Run the full Linux suite:
       bash scripts/check.sh          (or: make check)
NEXT
