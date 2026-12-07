# Caret trust at a word commit (2026-12-07)

The founder's recurring report — *"I go back to change a word and the keyboard
adds characters that shouldn't be there, or changes words by itself"* — survived
three fixes. This is the fourth pass, and the first one that stopped trusting a
single proxy read.

## What the three earlier fixes assumed

| Fix | What it added | The assumption |
|---|---|---|
| `bbe2226` (2026-09-09) | tail-anchored revert, accepted corrections | the document tail is the caret |
| `gh#257` (2026-11-27) | `isCaretInsideWord(after:)` | `documentContextAfterInput` is fresh |
| `gh#258`, `gh#259` (2026-12-07) | tap traces spell the word; refused reverts fall through | a trace is only used for *spatial scoring* |

All three reason through the document tail, and the guard that stands between
the user and the original corruption is one proxy read:

```swift
let after = textDocumentProxy.documentContextAfterInput ?? ""   // possibly stale, possibly empty
let plan = TextEditing.replacementPlan(precedingText: before, followingText: after, …)
```

Apple documents no freshness guarantee for that property. Third-party keyboards
report it truncated at line and paragraph boundaries, out of sync with the caret
in hosts that manage hidden characters themselves (Microsoft Word is the
published case), and KeyboardKit ships a cursor-move helper with an explicit
sleep because it does not refresh synchronously. The empty string is *also*
exactly what a caret at the end of the document returns, so the code cannot tell
"stale proxy" from "legitimate end of text" — and it deliberately treats both as
"not mid-word" to preserve old behaviour.

## What the investigation proved

A throwaway harness modelled the proxy asynchronously and pinned four failure
modes. Two of the initial hypotheses were falsified by it (the prefix
relationship `happy`/`happiness`, and `there` being outside the retro followers),
which is the reason to trust the rest.

**M1 — the original corruption returns on an empty/stale after-read.**
`replacementPlan("defin", after: "", "definitely")` plans delete 5 and produces
`definitelyitely`. Reachable whenever the after-read is empty or one edit behind,
which is most likely exactly after a caret move.

**M2 — a stale before-read after Aura moves the caret itself.** A space-bar drag
calls `adjustTextPosition`, then the next commit reads the context immediately.
If that read still describes the old position, the delete count comes from the
old word but the deletes happen at the new caret — characters from a different
word are consumed (`"i think th|eir happiness"` → nine characters replaced).

**M3 — the retro corrector ran even when the commit was correctly declined.**
`commitPendingWord` returned the fragment either way, and `applyRetroCorrection`
has no mid-word guard of its own — its only check is that the text ends with
"previous thisWord", which a fragment satisfies. Proven: `"i their the|re"` plus
a space produced `"i they're the re"`. Worse, the retro step uses the caret
fragment as the *whole* next word: `"lets go|ing"` fires `lets → let's` on `go`,
where the whole word `going` refuses it.

**M4 — the caret-jump heuristic cannot see a move back inside the same word.**
`isContiguousChange("i your running", "i your run")` is true by design, so the
stale trace survives the jump. `TapTrace.describes(word:)` does catch it,
synchronously, from Aura's own record.

**M5 — two smaller ones.** `currentWord` truncates at 65 characters, and the
replacement lands after six surviving letters (`"aaaaaax"`); and the
double-space shortcut had no caret check, so `"defin|itely"` plus two spaces
became `"defin. itely"`.

## The fix

**A second, independent signal.** `TextEditing.commitIsTrustworthy` combines the
after-read with the characters Aura itself recorded for the word being typed
(`TapTrace.typedWord`, quote-folded). An automatic replacement runs only when
the trace spells the word in front of the caret. Everything else fails closed:
text Aura did not type (paste, dictation, autofill, the letters that were
already there when the caret was moved into them) is left alone, and an empty
trace is a refusal — which is also what covers M2, because a space-bar drag
clears the trace.

**The commit reports what it did.** `commitPendingWord` now returns
`WordCommitOutcome` (`nothing` / `kept` / `corrected` / `declined`) instead of a
string that meant "the fragment, corrected or not". `insertSpace` only runs the
retro step for a `kept` or `corrected` whole word (M3), and remembers a declined
commit so the double-space shortcut cannot manufacture a sentence end inside a
fragment it just refused to touch (M5).

**Known-9 is closed.** The revert tuple carries `prefixBeforeWord` — the text
before the corrected word when the revert was armed — and `revertPlan` refuses
unless the document still has exactly that prefix, so a caret move can no longer
revert a different occurrence of the same word. `syncFromDocument` drops the
affordance when the prefix is gone. No reliance on `selectionDidChange`
attribution, which cannot be verified from this repo.

Two adjacent defects found while reading the path:

- Reverting a correction that contains an apostrophe silently failed, because
  the document holds U+2019 after `typographic` while the correction holds
  U+0027. Suffix comparisons are now quote-folded (also in the bar's revert
  chip).
- Tapping a *next-word prediction* inserted only a space: the gh#257 guard
  refuses any plan with `deleteCount == 0`, and a prediction has no word to
  delete. The empty-word case is now an explicit insertion.
- The tap trace is now recorded when a character is **inserted**, not when its
  key is touched down. Touch-down is not the same event: punctuation commits
  the word before the mark is inserted (so the trace was one character ahead at
  exactly the commit that needed it), and a touch that slides off a key never
  activates (so it left a phantom entry). Found by review of this change, and
  it would have disabled every punctuation-triggered correction.

## Verification

Linux, all green: `bash scripts/check.sh` 8/8, **991 tests, 0 failures, 11
skipped**, 194-file parse check. New `CaretCommitTrustTests` pin the trust rule,
the fail-closed directions, the revert-prefix contract, quote folding, and every
one of the four M1 failure paths.

**What is NOT verified** — and must not be implied by the green gate:

- The controller wiring. `AuraKeyboardController.swift` is excluded from
  `Package.swift`; only the parse check sees it. Nothing here has been compiled
  by a Mac.
- Whether the proxies in real hosts actually return empty/stale after-reads.
  Mechanism M1 is reachable *if* they do; the field report says the symptom
  exists, and the empty-after path is the only one that reproduces it exactly.
- The prediction-tap fix, and the decision that an explicit bar tap is vetoed
  too: a stale bar must not rewrite a word Aura did not type, so the tap is
  refused rather than applied to the wrong word.
- `AURA_EVAL` founder sweeps were not re-run.

## Device checklist

1. Type `definitely`, tap between `defin` and `itely`, press space. The word
   must not gain characters; the space should land where the caret is.
2. Same, then tap a suggestion in the bar. Explicit tap may replace the word,
   but must not strand `itely`.
3. Type `i their there`, tap between `the` and `re`, press space. Expect
   `i their the re` — the retro step must NOT fire.
4. Type `my word` , correct a word so the revert chip appears, tap elsewhere,
   then backspace once. Exactly one character must go.
5. Correct `you're`-type word (smart quotes on), then backspace: one tap must
   revert to the literal, not fail silently.
6. With a next-word prediction showing, tap it: the word must be inserted, not
   just a space.
