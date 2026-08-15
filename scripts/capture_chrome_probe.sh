#!/usr/bin/env bash
#
# capture_chrome_probe.sh — record what the keyboard can see about the host it
# was put in, in one host app at a time.
#
# WHY THIS EXISTS
# ---------------
# On iOS 26 the system draws the rounded keyboard surface behind the extension,
# but only when the HOST app is a Liquid-Glass app. There is no API to ask which
# kind of host you are in (Apple Developer Forums 793686 / 800971, unanswered;
# `_hostBundleID` blocked since 26.4). The only lead is geometric: glass hosts
# reserve strips around the left/right/top edges that the extension cannot draw
# in (thread 800838). Whether those strips are VISIBLE from inside the extension
# has never been measured. That is the entire question this script answers.
#
# USAGE
#   scripts/capture_chrome_probe.sh notes
#   scripts/capture_chrome_probe.sh spotify
#
# The argument is just a label for the output file. Run it, then on the phone
# open that app, tap into a text field so the Aura keyboard appears, type a
# character, and switch away. Ctrl-C here when done.
#
# Then compare the two captures:
#   diff /tmp/aura-chrome-notes.log /tmp/aura-chrome-spotify.log
#
# A difference in `view=`, `win=`, `screenW=` or `hInset=` between a glass host
# and a bare one means the probe works and strategy C is buildable. Identical
# lines mean the wrapper lives in the host's process where we cannot see it, and
# geometric detection is dead — which is just as valuable to know, and cheaper
# to find out here than after shipping it.
#
set -euo pipefail

LABEL="${1:-unlabelled}"
OUT="/tmp/aura-chrome-${LABEL}.log"

echo "Capturing to ${OUT}"
echo "On the phone: open the app, tap a text field, type one character."
echo "Ctrl-C when done."
echo

# `-m` on grep so lines appear as they arrive rather than sitting in a pipe
# buffer until the capture is killed — a buffered capture that is Ctrl-C'd is an
# empty file, which has cost a session before.
pymobiledevice3 syslog live \
  | grep --line-buffered "\[chrome\]" \
  | tee "$OUT"
