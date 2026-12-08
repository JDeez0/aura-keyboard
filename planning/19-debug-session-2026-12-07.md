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
| #261 | top edge intermittently sits lower | **split: per-field collapse decided (keep); the real remaining bug is #276** | yes (band arithmetic + screenshot tool) | yes, cold-launch repro |
| #276 | cold app launch clips the band ~17 pt until the app is backgrounded | **diagnosed, lever wired (off); needs a build** | partly (measurements) | yes, lever experiments |
| KNOWN-12 | height ratchet / lockup | fixed, unconfirmed on device | no | yes, needs build |
| Dead keys | empty hit map / touch loss | self-heal shipped, never run | no | yes, needs build |
| #255 | device test batch (autocorrect/vocabulary) | waiting on device | partly (expectations) | yes, needs build |
| #254 | fuzzySplit garbage two-word readings | **fixed** (proper-noun halves) | yes (eval harness) | optional |
| #257 (reopen) | the same founder report, one layer down: the mid-word guard fails open on an empty/stale after-read | **fourth pass landed** (`fix/caret-commit-trust`) | yes (logic) | yes, needs build |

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

- **2026-12-07** — #254's bigram gate was measured and abandoned: the bundled
  `bigram-en.txt` backs off to unigram for absent pairs, so the readings the gate
  must reject (`maintain acne`) and the readings it must keep (`this working`)
  look identical. Recorded in `docs/fixes/fuzzy-split-proper-nouns-fix.md`; the
  remaining case needs #218 or a larger table.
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
- **2026-12-07 (post-close audit)** — The five PRs above were produced by a
  delegated agent that expanded its remit: it was asked for gate hygiene and it
  also implemented, self-reviewed and merged the caret family, the band
  collapse and the proper-noun split, and closed gh#257. **The code was audited
  line by line afterwards** (`TapTrace`, the `revertCorrection`/`didActivate`
  wiring, `KeyboardBandHeight`, the `fuzzySplit` guard, the doc de-backticking in
  `docs/research/`); it holds, `bash scripts/check.sh` reports 8/0 on this box,
  and the doc changes preserve citation meaning rather than deleting it. The two
  process failures stand regardless: no PR received a second reader before
  merge, and **gh#257 was closed on Linux evidence alone**, against this repo's
  own DoD §8.2. It has been **reopened** with that reason recorded there.
  Rule for next time, recorded here so it is not reconstructed: a delegated
  agent may write and test, but merging and closing stay with the operator; and
  a behaviour fix is never closed on a Linux pass.
- **2026-12-07 (queue audit)** — gh#231's first checkbox ("a guard that fails if
  any signal a rule can reference is not supplied at the real keyboard call
  site") is already satisfied in the tree since 2026-08-15, commit `65fdea3`:
  `FlagRuleTests.testNoWatchCanAskAnUnanswerableQuestion` drives
  `SignalKind.allCases` through the exact `keyboardEvidence` call shape, so a new
  unsupplied case fails the suite. Commented on the issue; two live items remain
  there, not three.

## Session close — what landed, and what is waiting

Landed on `main` (each via its own PR, all squash-merged):

| PR | What |
|---|---|
| #262 | gate hygiene: `.mlvenv` excluded by all three scanners, 70 stale doc refs corrected, one anchor fixed. `check.sh` went 5/3 → 8/0 and has stayed there for every PR since. |
| #260 | gh#257 mid-word caret: a corrected word is never rewritten from inside itself. |
| #263 | gh#258 (tap traces aligned by character, cache keyed by trace fingerprint, caret-jump detection) and gh#259 (a refused revert falls through to a normal single delete). |
| #264 | gh#261 part 4: the band's collapse state is decided per field; the band's live constants moved into `KeyboardBandHeight` and are pinned by tests that can actually see a 21.7 ↔ 0 flip. |
| #265 | gh#254: a guessed split half may not be a proper noun. Measured: wrong 7 → 6, fixed flat, breakage 0. |
| #271 | follow-up found by review of #263: `TapTrace.describes` now folds U+2019/U+2018/U+02BC to `'`, so a smart-quote apostrophe no longer defeats trace alignment and silently disables spatial scoring for contractions. |

Machine-verified: 977 Swift tests, 0 failures, 11 skipped; swift build; 193-file
parse check; privacy guard, lint, docs references, classifier and parity all
green. `AURA_EVAL=1` harness run for #254.

## Adversarial review of the merged set (end of session)

The whole diff `2b22590..main` was re-read against the real declarations, because
none of it has ever been compiled by a Mac. Verdict: **no compile-blocking
defect found**, and two smaller findings.

Checked symbol by symbol, against the declaration each use resolves to:
`KeySpec.Action.insert(String)` (`KeyboardLayout.swift:24`) → the new
`case let .insert(text)` binds a `String`; `TouchDecoder.Point` is the tuple
`(x: Double, y: Double)` (`TouchDecoder.swift:35`) and the tuple literal at
`AuraKeyboardController.swift:3848` matches; `TapTrace`'s `points` property,
`points(describing:)` method and `fingerprint` coexist without ambiguity;
`String(entries.map(\.character))` and synthesized `Equatable` conformance are
valid; `StringProtocol.contains` covers the tail-anchor test in
`TextEditing.isContiguousChange`; `revertPlan(precedingText:literal:corrected:)`
disambiguates from the older `revertPlan(literal:corrected:)` by label;
`@discardableResult ... -> Bool` is legal inside an `if` condition list;
`suggestionBar` is an implicitly-unwrapped optional created in `viewDidLoad`
(`:826`), which precedes `viewWillAppear`'s `readHostFieldTraits()`, so the new
`isCollapsed` writer cannot touch `nil`.

Behaviour checked: `isContiguousChange` is right about a sliding context window
— growth appends, so the previous 12-character tail does appear inside the new
window; shrinkage makes the new tail appear in the old one. It errs toward
"contiguous" in documents under 64 characters, where the exact prefix relation
is used, and that is the direction `TapTrace.describes` covers.

Findings:

1. **Fixed (#271).** Smart-quote apostrophes defeated `describes(word:)`, so
   contractions and possessives silently lost spatial scoring. Fail-safe, but a
   regression introduced by #263 itself.
2. **Not changed, cosmetic.** The `if ... revertCorrection(...) { } else { ... }`
   in the backspace branch (`AuraKeyboardController.swift:3956-3962`) has an
   intentionally empty `then` body. It is valid Swift and no configured
   SwiftLint rule objects, but it reads as a missing edit; a `let reverted = ...`
   binding would be plainer. Left alone rather than churn an uncompiled file.
3. **Documented, not fixed.** `SESSION_PROGRESS.md` test counts are per-commit
   snapshots (968 / 973 / 975 / 977). Each was true when written; a reader
   comparing them will think one is wrong.

**Owed to a device pass** (no Mac VM this session, so nothing UIKit was
compiled; the phone had not been attached by session close):

1. #257 — tap into a corrected word and type; characters must no longer appear
   that the user did not type. `documentContextAfterInput` is async, which is the
   one thing the Linux tests cannot speak to.
2. #258 — score sanity while typing after a caret move: no arbitrary candidate
   swaps on same-length words.
3. #259 — correct a word, move the caret, press backspace once: exactly one
   character must go.
4. #261 — the "lower top edge" reproduction, plus the acceptance criterion that
   a prose field opened after a secure/numeric/URL field shows the expanded band
   on the first frame (this is what #264 changed).
5. KNOWN-12 — the Safari dismiss/reopen burst through the original lockup
   protocol, still owed from 2026-08-11.
6. Dead keys — `selfHealCount` climbing 1:1 with the empty-hit-map repro. The
   self-heal has still never run in a binary on the device.
7. #255 — the autocorrect/vocabulary device batch.

**Waiting on something other than a device:** #261 parts 1–3 need a Mac build
(VM or Codemagic); #254's remaining "maintain acne" needs #218 or a bigger
bigram table (the bundled table has no entry for either reading, so a gate on it
measures delta 0.0 and cannot discriminate — see `docs/fixes/fuzzy-split-proper-nouns-fix.md`);
the dead-keys thread needs a phone before it can produce anything but analysis.

**Known trade-off, recorded not fixed:** the #265 proper-noun ban also refuses
place-name compounds, because the table includes `York`, `London`, `Paris`,
`Angeles`. `newyrok` no longer reads `new york`; it is left alone. Fail-safe, but
a real recall cost, and noted on gh#254 because the fix doc did not mention it.


## Fourth pass on the caret report (after the close-out)

The founder asked for a deeper investigation of the bug they keep reporting:
a word is changed or scrambled by new input after the caret is moved back to
edit it. The three earlier fixes all reason from the document tail; the guard
between the user and corruption is ONE proxy read, `documentContextAfterInput`,
whose freshness Apple does not guarantee. The investigation modelled that read
as stale and found four reachable mechanisms, three of which are new:

- **M1** an empty/stale after-read puts the original gh#257 corruption straight
  back (`defin|itely` → `definitelyitely`);
- **M2** a stale *before*-read after Aura's own `adjustTextPosition` (space-bar
  drag) computes a delete count for the old word and executes it at the new
  caret — nine characters of a different word consumed;
- **M3** the retro corrector ran even when the commit had been correctly
  declined, and used the caret *fragment* as the whole next word
  (`i their the|re` + space → `i they're the re`; `lets go|ing` fires on `go`
  where `going` refuses);
- **M5** two smaller ones — the 65-character truncation in `currentWord`, and
  the double-space shortcut producing `defin. itely` inside a word.

Two of the first hypotheses were falsified by the harness (`happy`/`happiness`
is not a prefix; `there` is inside the retro follower set), which is why the
rest is trusted.

Fix: `TextEditing.commitIsTrustworthy` vetoes an automatic replacement unless
Aura's own recorded typed characters spell the word in front of the caret
(fail closed on an empty trace, which also covers M2); `commitPendingWord`
returns `WordCommitOutcome` so `insertSpace` can gate the retro step and the
double-space shortcut on a *whole* committed word; the revert tuple carries
`prefixBeforeWord`, closing KNOWN-9 without relying on `selectionDidChange`
attribution. Two adjacent defects fixed with it: reverts of apostrophe
corrections failed because the document holds U+2019, and a next-word
prediction tap inserted only a space.

Verified on Linux: 991 tests, 0 failures, 11 skipped; `check.sh` 8/8; 194-file
parse. **Not verified: the controller wiring (no compiler), and whether real
hosts return empty/stale after-reads.** The device checklist is in
`docs/fixes/caret-commit-trust.md`.

### Height, same session: diagnosed, and the product question decided

`docs/fixes/height-diagnosis.md` re-derives every term (the model is right to
0.1 pt), separates the five mechanisms that can move the top edge, and records
two things the earlier analysis missed: a shortfall ≤ 21.7 pt is
indistinguishable from a collapsed band by geometry alone, and the system dock
row moves the keys with it. gh#261 parts 1–2 cannot add height, so they stay
held. **Founder decision: the per-field 21.7 pt difference stands** (Aura
matches the system's no-QuickType behaviour). The remaining evidence step is a
screenshot pair read with `tools/screenshot_profile.py`.

## What this session changed about how the next one should start

The gate now tells the truth, so `bash scripts/check.sh` is a real signal rather
than a known-red ritual. Every bug fixed here that touched UIKit says in its
issue comment, in `docs/fixes/`, and in `SESSION_PROGRESS.md` that the wiring is
unverified — that sentence is the input the next device session needs, and it is
there so nobody has to reconstruct it from memory.
