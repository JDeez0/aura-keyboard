# Caret state after a move (gh#258, gh#259)

Two bugs found while fixing gh#257, both consequences of the same habit: the
controller reasoned about the caret through the document **tail** and through
**counts**, and never checked that the per-word state it was holding still
described the word in front of the caret. gh#257 (mid-word replacement) was the
visible one. These are the two it left behind.

## gh#258 — a stale tap trace, scored as if it were the current word's

The spatial corrector is fed the touch points of the characters the user typed.
That buffer was `[TouchDecoder.Point]`, and the only test for "does this buffer
describe the word I am correcting" was:

```swift
let taps = (Self.useContextCorrector && tapBuffer.count == word.count) ? tapBuffer : nil
```

`AuraKeyboardController.swift:3062` and `:4122` (before this fix)

A **count coincidence is not an alignment.** Two failures followed from it:

- `tapBuffer` was cleared in seven places, but not in `selectionDidChange` or
  `syncFromDocument` — the only two places a host-side caret move is observed.
  Tap into the text to reposition, and the previous word's points stayed.
- When the next word happened to have the same number of characters, the
  corrector scored the new word's candidates against touch coordinates from a
  different region of the keyboard. The output is an arbitrary candidate
  choice — a good correction rejected, or a plausible word replaced by an
  unrelated one — and never an added character, which is why it reads as
  "autocorrect is randomly wrong" rather than as a reproducible bug.

`cachedCorrection` had the same gap at a smaller scale: keyed by
`(word, previous)` with no position component (`:553`, hit at `:4119`).

### Fix

`TapTrace` (`TapTrace.swift`, pure Foundation, in the Linux target) stores the
point **and the character** for each tap. Alignment becomes a claim that can be
falsified:

```swift
public func describes(word: String) -> Bool {
    guard count == word.count, let typed = typedWord else { return false }
    return typed == word
}
```

A stale trace from a different word cannot pass, whatever its length. Three
supporting changes:

1. **The cache key describes what the decision used.** `cachedCorrection` now
   carries `taps: String` — the trace fingerprint, which includes the rounded
   coordinates of every tap, not just the letters. Same word typed in a
   different region (or orientation) is a different spatial score and no longer
   reuses the old decision. A decision computed with no taps carries `""`, so
   it can never answer for one computed with taps.
2. **Noticed jumps.** `syncFromDocument` compares the preceding text it has
   just read with the previous reading and drops the trace and the cached
   decision when the change cannot be explained by the document growing or
   shrinking (`TextEditing.isContiguousChange`). This is a heuristic in an
   untested UIKit file, so it only ever *removes* state.
3. The old inline 64-tap overflow check moved into `TapTrace`, which clears
   rather than keeping a misleading tail.

### What it does not cover

- A caret jump back to a position whose preceding text is an exact prefix of the
  last sync, followed by typing the **same letters on the same layout**. The
  letters match, so the trace is accepted and the points are stale. The
  `isContiguousChange` guard is meant to catch the jump, but it is a heuristic:
  `documentContextBeforeInput` is a bounded, sliding window and the function
  errs toward "contiguous" on purpose (false clears cost corrections; false
  clears on every keystroke would silently disable spatial scoring for long
  messages).

  **Narrowed, 2026-12-07:** the trace is now also the veto on whether a
  *replacement* may run at all (`TextEditing.commitIsTrustworthy`), so this
  residual can no longer corrupt a word — at worst a stale trace is used to
  score candidates for the word the caret is inside, and the replacement is
  declined. `docs/fixes/caret-commit-trust.md`.
- Nothing here is on-device confirmed. See "Verification".

## gh#259 — a swallowed backspace

`keyboardView(_:didActivate:isRepeat:)` consumed `pendingRevertibleCorrection`
*before* the switch looked at which key was pressed (`:3864`, now `:3901`). The
`.backspace` branch handed the correction to `revertCorrection`, which refused —
correctly — when the caret was no longer immediately after the corrected word,
because a fixed-count delete would have erased a different word. But the refusal
was a bare `return` in a function returning `Void`:

```swift
} else {
    // Caret not after the corrected word (or the proxy is stale).
    return
}
```

The flag was already gone, nothing was deleted, and the key did nothing. The
comment above the function claimed the opposite — *"it degrades to a normal
single backspace"* — which was the intent, not the behaviour.

### Fix

The refusal is now reachable by the caller. The branch arithmetic moved into
`TextEditing.revertPlan(precedingText:literal:corrected:)`, which returns the
plan or `nil`, and `revertCorrection` is `-> Bool`. The call site reads:

```swift
if let revertibleCorrection, !isRepeat, !hasNonEmptySelection,
   revertCorrection(revertibleCorrection) {
    // reverted
} else {
    // ordinary single delete
}
```

Declining the revert stays right; declining the keystroke the user pressed does
not. The one-character delete is what they asked for.

## Verification

Linux (`bash scripts/check.sh`): 968 Swift tests, 0 failures, 11 skipped;
swift build and the 193-file parse check green. New tests
(`app-host/keyboards/ios/KeyboardTests/CaretStateTests.swift`) pin the arithmetic both bugs depend on:

| Test | Pins |
|---|---|
| `TapTraceTests.testATraceOfTheRightLengthForADifferentWordIsNotUsed` | gh#258, the exact failure |
| `TapTraceTests.testCharacterOrderMattersNotJustTheLetters` | an anagram is not alignment |
| `TapTraceTests.testTheSameWordTypedInDifferentPlacesHasADifferentFingerprint` | cache key has a position |
| `TapTraceTests.testOverflowingTheCapacityClearsRatherThanTruncating` | overflow behaviour preserved |
| `RevertPlanTests.testDeclinesWhenTheCaretIsNotAfterTheCorrectedWord` | gh#259's decline is explicit |
| `RevertPlanTests.testReversesASpaceCommittedCorrection` / `…Punctuation…` / `…NothingAfterIt` | the three revert shapes |
| `DocumentContinuityTests.*` | jump detection, and that a sliding window is not a jump |

**Not verified, per DoD §8.2:** the UIKit wiring. `AuraKeyboardController.swift`
is excluded from `Package.swift` (`:139-175`), so `scripts/swift_parse_check.sh`
(syntax only) is the only check it receives on Linux. Specifically unproven:
that `selectionDidChange`/`syncFromDocument` reach the continuity check with a
`documentContextBeforeInput` that behaves as the tests assume; that
`TapTrace.describes` accepts the trace at the moment `space` commits (any tap
recorded for a key whose `KeySpec.Action.insert` carries more than one character
makes the trace unusable — safe, but spatial scoring would silently stop);
and that the fall-through backspace deletes in the right place. **A device pass
is required before #258 and #259 can be called closed.**

## Follow-up found by review, 2026-12-07

`insertCharacter` runs the key's text through `typographic`, which rewrites `'`
to `’` on any host with smart quotes enabled — the default. The trace recorded
the key's own `'`, so `TapTrace.describes` failed for every contraction and
possessive and spatial scoring silently switched off for those words. Nothing
corrupted (the fail-safe direction), but it was a quality regression introduced
by the alignment fix itself. `TapTrace.describes` now folds U+2019 / U+2018 /
U+02BC to `'` on both sides before comparing; nothing else is folded, so a
trace still cannot describe a word it does not spell. Pinned by
`TapTraceTests.testTheTraceMatchesAWordTheInsertionPathMadeTypographic` and
`testOnlyQuoteFormsAreFolded`.

## Related

- gh#257 and `docs/fixes/caret-mid-word-fix.md` — the mid-word replacement bug
  that led here. Fixed and merged (#260).
- #219 (touch alignment) — shares the geometry this trace is scored against.
- `AuraKeyboardController.swift:509-521` and KNOWN-9: UIKit callback ordering in
  this area cannot be verified from this repository.
