#!/usr/bin/env bash
#
# vm_screenshot.sh — run the app in a simulator on the macOS VM and bring back
# a picture of it.
#
# WHY THIS EXISTS
# ---------------
# 2026-08-15: the onboarding interview shipped a screen with nothing on it and
# no way forward. Every gate passed — 810 Linux tests, BUILD SUCCEEDED on the
# VM — because a view that compiles and does nothing is indistinguishable from
# one that works, to a compiler. The founder found it by opening the app.
#
# `vm_build.sh` proves the code compiles. This proves it draws something.
#
# WHAT IT CANNOT DO
# -----------------
# It launches and photographs; it does not tap. Reaching a screen behind three
# taps needs UI automation (XCUITest), which is real work and not yet done — so
# this catches launch crashes, blank screens and layout disasters on whatever
# the app opens to, and nothing deeper. That is still the class of bug that got
# through, so it earns its place.
#
# The three Screen Time extensions are stripped before install: they need Family
# Controls entitlements the simulator cannot grant, and the installer refuses
# the whole app over them. Nothing in the UI depends on them being present.
#
# USAGE
#   scripts/vm_screenshot.sh              # -> /tmp/aura-sim.png
#   scripts/vm_screenshot.sh out.png
#
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

HOST="aura-mac"
REMOTE="~/aura-sync"
OUT="${1:-/tmp/aura-sim.png}"
BUNDLE="com.jasperdeen.aura"

if ! ssh -o BatchMode=yes -o ConnectTimeout=15 "$HOST" true 2>/dev/null; then
  echo "Cannot reach the macOS VM — see scripts/vm_build.sh for the checks." >&2
  exit 69
fi

echo "==> Building for the simulator"
scripts/vm_build.sh >/dev/null

echo "==> Installing and launching"
ssh -o BatchMode=yes "$HOST" 'set -e
SIM=$(xcrun simctl list devices | grep -m1 "iPhone 16 (" | sed -E "s/.*\(([0-9A-F-]{36})\).*/\1/")
xcrun simctl boot "$SIM" 2>/dev/null || true
xcrun simctl bootstatus "$SIM" -b >/dev/null 2>&1 || true
SRC=$(find ~/Library/Developer/Xcode/DerivedData -name "AuraHost.app" -path "*Debug-iphonesimulator*" | head -1)
rm -rf /tmp/AuraSim && mkdir -p /tmp/AuraSim && cp -R "$SRC" /tmp/AuraSim/
for x in AuraShieldAction AuraShieldConfiguration AuraDeviceActivityMonitor; do
  rm -rf "/tmp/AuraSim/AuraHost.app/PlugIns/$x.appex"
done
xcrun simctl uninstall "$SIM" '"$BUNDLE"' >/dev/null 2>&1 || true
xcrun simctl install "$SIM" /tmp/AuraSim/AuraHost.app
xcrun simctl launch "$SIM" '"$BUNDLE"' >/dev/null
sleep 8
xcrun simctl io "$SIM" screenshot --type=png ~/aura-shot.png >/dev/null'

echo "==> Fetching"
scp -q -o BatchMode=yes "$HOST:~/aura-shot.png" "$OUT"
echo "$OUT"
