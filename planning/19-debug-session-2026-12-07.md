# 19 — Debug session plan, 2026-12-07

A working plan for one long session spent on keyboard bugs. It records what is
being fixed, in what order, what each item is evidence-gated on, and what could
not be verified. It is not a schedule; it is the board we work from, and it is
updated as items close.

## Goal

Reduce the open keyboard-bug surface, in the order that makes later evidence
trustworthy: make the gate honest, land work that is already finished, then fix
the caret family, then the geometry sign the founder reported, then take
whatever the device can settle.

## Constraints understood at the start

- **No Mac VM.** `aura-mac` (port 2225) refuses connections, so no UIKit code
  can be *compiled* this session. `scripts/swift_parse_check.sh` (syntax only)
  and the Linux `swift test` target are the entire safety net for the UIKit
  half. `AuraKeyboardController.swift` is excluded from `Package.swift`.
- **A phone is available** (`usbmuxd` restart needed: `sudo systemctl restart
  usbmuxd`). Without a build path, on-device work is limited to the build
  already installed: screenshots, layout measurements, and behaviour that does
  not depend on new code. Anything requiring a new binary stays unverified.
- **`gh` is authenticated**; issue/PR filing and merging work. `main` is
  protected, so every fix goes through a branch and a squash merge.
- **Gate baseline** (measured 2026-12-07, `bash scripts/check.sh`): 944 Swift
  tests / 11 skipped / 0 failures; swift build and 191-file parse green;
  privacy guard, lint and docs-references red for environmental reasons only.

## Thread board

| Item | Thread | Status at open | Verifiable here | Verifiable on device |
|---|---|---|---|---|
| G1 | `.mlvenv` not excluded by the three scanners | **done** (#262) | yes | n/a |
| G2 | 70 stale doc references (pre-move paths) | **done** (#262) | yes | n/a |
| #257 / PR #260 | mid-word caret strands characters | **merged** (`71c5109`) | yes (logic) | yes, needs build |
| #258 | `tapBuffer`/`cachedCorrection` survive a caret move | **fixed, in review** | yes (logic) | yes, needs build |
| #259 | backspace swallowed when a revert declines | **fixed, in review** | yes (logic) | yes, needs build |
| #261 | top edge intermittently sits lower | **part 4 + test pinning done**; parts 1–3 held for a Mac build | yes (band arithmetic) | yes, screenshot pair + build |
| KNOWN-12 | height ratchet / lockup | fixed, unconfirmed on device | no | yes, needs build |
| Dead keys | empty hit map / touch loss | self-heal shipped, never run | no | yes, needs build |
| #255 | device test batch (autocorrect/vocabulary) | waiting on device | partly (expectations) | yes, needs build |
| #254 | fuzzySplit garbage two-word readings | **fixed** (proper-noun halves) | yes (eval harness) | optional |

## Order of work

1. **G1 + G2 — gate hygiene.** Two-value scanner exclusion plus doc-path
   corrections, so that every later "the gate is green" claim is real. Done
   when `bash scripts/check.sh` reports 0 failed.
2. **#257 / PR #260 — land the finished fix.** Six-route guard at
   `replacementPlan`, eight pure tests, 0 stranded characters over the lexicon.
   Merge on its own merits; it removes corruption and adds no behaviour.
3. **#258 + #259 — one caret-family branch.** Both are consequences of reasoning
   about the caret only via the document tail. Extract the decisions into pure,
   testable functions, wire them in the controller, and add regression tests
   naming the issues. The controller half is recorded as unverified until a
   device pass.
4. **#261 — geometry.** Pin the live band constants in tests (the current band
   tests assert inputs that no longer exist, so they cannot see the 21.7 ↔ 0
   flip). Land parts 1, 2 and 4 of the proposed fix; part 3 (the 24 pt surplus
   cap) waits for one instrumented capture, because it is a judgement, not a
   measurement.
5. **#254 — the fuzzy-split garbage readings.** Take the cheap guard the issue
   asks for (proper-noun halves) and measure it on the eval harness before and
   after, because the issue sets a numerical gate: wrong readings must fall
   without corrections falling. **Done**, 7 → 6 wrong with fixed flat at 21 and
   valid-word breakage 0.
6. **Device pass.** With the phone attached: capture the #261 "lower" vs
   "normal" pair, and run whatever of #255/#257/#258/#259 the installed build
   can exercise. Record explicitly which conclusions the installed binary does
   and does not license.
7. **Documentation.** One `SESSION_PROGRESS.md` entry per material change, a
   `docs/fixes/` write-up per bug fixed, and the two notes in `KNOWN-ISSUES.md`
   that contradict the code (KNOWN-12 stated open; KNOWN-1b stated broken).

## Done criteria

Per CONTRIBUTING §"before you open a PR": output proving the change pasted into
the PR, the privacy checklist ticked, no claim the code does not support, and
any doc the change contradicts fixed in the same PR.

Nothing in this session may be called *done* on the strength of a Linux pass
alone if it changes keyboard *behaviour*; the highest status available without
a device is **unverified pending a device pass**, stated in the issue.

## Decision log (kept current)

- **2026-12-07** — Gate hygiene first, rather than last: a red gate that is red
  for noise trains everyone to ignore it, and every later claim inherits that.
- **2026-12-07** — Land #260 separately rather than folding #258/#259 into it.
  The #257 guard changes corruption into a decline; #258/#259 change state
  clearing and key handling. One review each keeps the blame surface clean.
- **2026-12-07** — #261 part 3 is deliberately deferred: the 24 pt cap is a
  judgement with no measurement behind it yet.
- **2026-12-07** — #258's fix went further than the issue's prescription. The
  issue asked for `tapBuffer`/`cachedCorrection` to be cleared in
  `selectionDidChange`; clearing there unconditionally would wipe the trace on
  every keystroke (UIKit fires selection callbacks for the insertion point
  moving too), which would quietly disable spatial scoring. Instead the trace
  names its own characters, so a stale trace fails on its merits, and a
  continuity check handles the jump. Both are pure and tested where the
  controller wiring is not.
- **2026-12-07** — A stale trace that spells the same word at the same place is
  still accepted, and `isContiguousChange` errs toward "contiguous" by design.
  Recorded as a residual limit, not silently claimed as solved.
- **2026-12-07** — #254 was taken only as far as the evidence carries it. The
  proper-noun ban is measurable and moved the number; the bigram test that would
  also kill "maintain acne" changes recall in a way the harness cannot yet
  price, so it stays with #218.
- **2026-12-07** — #261 was split rather than taken whole. The collapse reset
  and the band constants are cheap, pure-testable or mechanical; the three
  constraint changes are Auto Layout priority edits in a 4,400-line file that no
  compiler on this machine will read, so they wait for the VM. Shipping an
  uncompiled priority change to fix a *cosmetic* variance would trade one
  founder-visible bug for a possible crash on launch.
