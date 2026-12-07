# Caret Inside a Word (gh#257)

Founder report, reproduced deterministically, fixed with one guard.

> "Finish typing a word, autocorrect works, and then I continue typing but I go
> back to change the word that I had typed and the keyboard adds characters that
> shouldn't be there to the word when I go back to it."

## Problem

Every commit path derived its delete count from the text **before** the cursor
only — `documentContextBeforeInput` — and never looked at
`documentContextAfterInput`. `TextEditing.currentWord(before:)` scans backwards
to the first boundary, so with the cursor parked **inside** a settled word "the
current word" is a **prefix** of the real one.

`replaceCurrentWord` then did exactly what the plan said: delete `prefix.count`
characters, insert the replacement. The prefix went, the replacement landed, and
the rest of the word stayed standing behind the insertion — visible characters
nobody typed.

```
"…definitel|y"  -> "definitely"   =>  "i will definitelyy"
"…becaus|e"     -> "became"       =>  "i becamee"
"…receiv|e"     -> "recent"       =>  "i recente"
```

Measured against the real 82,338-word lexicon and the bundled bigram model, over
every truncation of fifteen ordinary words: **43 commits, 43 of them stranded
characters.** Not a race, not a proxy-staleness artefact — plain arithmetic.
(The committed sweep uses a slightly different word list and reports **45
stranded** against the pre-fix code — see Evidence.)

Nothing else catches it, because every existing guard is expressed over "the
current word" and mid-word that word is a fragment:

- `TapAwareCorrector.literalGuard` returns **0** for any literal not in the
  lexicon (`realWordGuardWeight` is 6.0 for known words). A fragment is
  out-of-vocabulary by definition, so the founder-absolute "a real word is NEVER
  auto-corrected" is silently switched off *exactly when the cursor is inside a
  known word*.
- `.suggest` commits within edit distance 2 (`maxBarCommitEditDistance`), which
  a two-letter fragment satisfies for dozens of words.
- The split-word fallback fires on `!literalIsKnownWord`, turning a fragment into
  two words and maximising the debris.
- `acceptedCorrection(forLiteral:)` replaces with no guard, margin or cap at all.

## Fix

One pure predicate, one folded-in plan change, one guard call site.

```swift
public static func isCaretInsideWord(after text: String) -> Bool {
    guard let next = text.first else { return false }
    return !isWordBoundary(next)
}
```

`replacementPlan` gained `followingText:` (default `""`) and answers a mid-word
cursor with an **empty plan**:

```swift
guard !isCaretInsideWord(after: followingText) else {
    return (deleteCount: 0, insert: replacement)
}
```

`replaceCurrentWord` passes `documentContextAfterInput` and already refused an
empty plan (`guard plan.deleteCount > 0 else { return false }`), so all four
commit routes — `commitPendingWord` (space and closing punctuation),
`applyContextCorrection`, accepted-correction convergence, and the suggestion-bar
tap — are closed at once by one check.

Empty after-context is treated as **not** mid-word, so a host or proxy reporting
nothing degrades to the pre-fix behaviour rather than disabling every correction.
The guard can therefore only ever remove a corrupting edit, never add one.

> **Superseded in part, 2026-12-07.** Treating an empty after-read as "not
> mid-word" is exactly how this corruption returns when the proxy is stale or
> truncated, and Apple guarantees neither freshness nor completeness for
> `documentContextAfterInput`. The controller now combines this guard with a
> synchronous record of the characters Aura itself inserted
> (`TextEditing.commitIsTrustworthy`), so an empty after-read alone can no
> longer license a replacement. The function-level contract described here is
> unchanged; the claim that this guard alone makes the edit safe is not. See
> `docs/fixes/caret-commit-trust.md`.

## Why not a shorter delete

Shrinking `deleteCount` to "the safe part" produces a **partial** replacement and
keeps the suffix. That is the same debris, smaller, and harder to see. The only
correct answer mid-word is to decline the edit and let the user's own keystroke
(space, `.`, bar tap) land on their text unchanged.

## Evidence

`app-host/keyboards/ios/KeyboardTests/MidWordCaretTests.swift` — 8 tests, pure,
Linux-runnable:

- `testCaretIsInsideWordForWordContinuations` / `…AtAndAfterABoundary` — the
  predicate, including apostrophes and hyphens as word characters.
- `testEmptyFollowingTextKeepsTheOldBehaviour` — the fail-safe direction.
- `testPlanIsEmptyWhenTheWordContinuesAfterTheCaret` — the guard at the plan.
- `testGoingBackIntoACorrectedWordLeavesItAlone` — the founder's exact sequence.
- `testNoMidWordCommitStrandsCharactersAcrossTheRealLexicon` — the sweep, now
  asserting **0**.

Verified both ways: with `isCaretInsideWord` short-circuited to `false` the
committed sweep reports **45 stranded**; with the guard in place, **0**. Full
suite 944 tests, 0 failures. The numbers differ from the 43/43 first measured
only because the committed corpus drops two word/context pairs and adds two
others.

## Not covered here

- **On-device confirmation is still owed.** The controller is UIKit and excluded
  from the Linux target (`Package.swift:139-175`), so the wiring itself is
  untested here. `documentContextAfterInput` is asynchronous; a reading taken one
  edit behind would make the deletion count short and leave the same debris. The
  tap-into-a-word repro must be repeated on a physical iPhone before this is
  called done (DoD §8.2). Tracked on gh#257.
- **gh#258** — `tapBuffer` / `cachedCorrection` surviving a cursor move, so
  spatial scoring can use the wrong word's tap points. Different symptom (wrong
  candidate, not added characters). **Fixed** — see `caret-state-fix.md`.
- **gh#259** — `revertCorrection`'s silent early return swallowed a backspace
  when the cursor moved between the correction and the revert. **Fixed** — see
  `caret-state-fix.md`.
- `applyRetroCorrection` needs no guard: its deletions are anchored on
  `committedWord`, which is by construction what the document ends with, so a
  cursor move makes it not match and it declines on its own.
