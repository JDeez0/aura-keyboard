#!/usr/bin/env bash
#
# vm_build.sh — type-check the iOS app on the macOS VM.
#
# WHAT THIS IS FOR
# ----------------
# UIKit and SwiftUI do not exist on Linux, so `scripts/swift_test.sh` covers only
# the pure-logic layer and `scripts/swift_parse_check.sh` catches syntax and
# nothing more. Between them there is a real gap: a SwiftUI view that parses,
# passes every Linux test, and does not compile.
#
# Codemagic closes that gap, but at ~10 minutes a run against a 500-minute
# monthly budget — a bad fit for the write-compile-fix loop, and the budget is
# there to produce IPAs, not to tell you that you misspelled a property.
#
# The macOS VM closes it in minutes, free, unlimited. Verified 2026-08-15:
# BUILD SUCCEEDED for the AuraHost scheme, all 15 SwiftUI files compiled.
#
# WHAT IT CANNOT DO
# -----------------
# The VM is macOS 14.8.7 / Xcode 16.2 / iOS 18.2 SDK. It CANNOT build the
# shipping artifact — that needs the iOS 26 SDK, which is the entire reason
# codemagic.yaml exists (see its header, and KNOWN-12). It also means an
# iOS 26-only API will be rejected here even though it is correct. That failure
# is SAFE — it complains rather than silently shipping something broken — and
# Codemagic is the tiebreaker. Do not "fix" a build error by removing an iOS 26
# API without checking which of the two is actually wrong.
#
# So: VM for the loop, Codemagic for the artifact.
#
# SETUP
#   A `aura-mac` host in ~/.ssh/config. See docs/DEVICE-BRINGUP.md.
#
# USAGE
#   scripts/vm_build.sh              # sync + build the app
#   scripts/vm_build.sh --keyboard   # build the keyboard extension target
#   scripts/vm_build.sh --clean      # remove the synced copy from the VM
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

HOST="aura-mac"
REMOTE="~/aura-sync"
SCHEME="AuraHost"

for arg in "$@"; do
  case "$arg" in
    --keyboard) SCHEME="AuraKeyboard" ;;
    --clean)
      echo "Removing $REMOTE from $HOST"
      ssh -o BatchMode=yes "$HOST" "rm -rf $REMOTE"
      exit 0
      ;;
    *) echo "unknown option: $arg" >&2; exit 64 ;;
  esac
done

if ! ssh -o BatchMode=yes -o ConnectTimeout=15 "$HOST" true 2>/dev/null; then
  cat >&2 <<'MSG'
Cannot reach the macOS VM.

  * Is the VM host powered on and QEMU running? The VM's SSH is forwarded to
    port 2223 on that machine, so `nc -z <host> 2223` is the quick check.
  * Is `aura-mac` in ~/.ssh/config with the right key? docs/DEVICE-BRINGUP.md.

Nothing else here depends on the VM — `scripts/swift_test.sh` and
`scripts/preflight.sh` run entirely on Linux.
MSG
  exit 69
fi

# The .xcodeproj is GENERATED and bakes in a file list, so a new .swift file is
# invisible to the build until this re-runs. Cheap, and skipping it produces the
# most confusing possible failure: a file you just wrote "does not exist".
echo "==> Regenerating Aura.xcodeproj"
tools/xcodeproj/generate.sh >/dev/null

echo "==> Syncing to $HOST:$REMOTE"
rsync -az --delete \
  --exclude='.git' --exclude='.build' --exclude='classifier/.venv' \
  -e 'ssh -o BatchMode=yes' ./ "$HOST:$REMOTE/"

echo "==> Building $SCHEME (iOS Simulator, no signing)"
ssh -o BatchMode=yes "$HOST" "cd $REMOTE && xcodebuild \
  -project Aura.xcodeproj -scheme $SCHEME \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -configuration Debug CODE_SIGNING_ALLOWED=NO build 2>&1" \
  | grep -E "error:|warning:.*(deprecated|unused)|BUILD (SUCCEEDED|FAILED)" \
  | head -60

# xcodebuild's exit code is lost through the pipe above, so ask again rather
# than reporting success on a failed build.
ssh -o BatchMode=yes "$HOST" "cd $REMOTE && xcodebuild \
  -project Aura.xcodeproj -scheme $SCHEME \
  -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' \
  -configuration Debug CODE_SIGNING_ALLOWED=NO build >/dev/null 2>&1"
