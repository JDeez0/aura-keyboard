# A guessed split half must not be a name (gh#254)

The splitter recovers two words typed as one ("thisnworking" → "this working").
Its fuzzy path also allows each half to be **itself** corrected by one edit,
which is what catches "thsi nworkign". That second guess is where the garbage
came from: a misspelling resolved into two real words, at least one of them a
proper noun, reads as a sentence someone else wrote.

Founder-visible failures (harness list, 2026-11-27):

```
embarass    -> emma ross        (emba → emma, rass → ross)
maintainance-> maintain anne    (ance → anne)
```

Earlier members of the same class — "harrass" → "hard ass", "embarass" → "emma
ass" — were closed on 2026-08-25 (`5879949`) by raising both halves to four
letters, for exact halves too. The class survived because a four-letter name
still passes.

## Fix

`SplitWordCorrector.fuzzySplit`'s `resolve` refuses a neighbour that is a
proper noun:

```swift
guard let best = neighbours.filter({
    $0.rank <= maximumPartRank && $0.word.count >= minimumFuzzyPartLength
        && !AlwaysCapitalized.isProperNoun($0.word)
}).min(by: { … }) else { return nil }
```

`AlwaysCapitalized.isProperNoun(_:)` is new and answers from the same table that
decides which words must carry a capital — the 643 entries generated from SCOWL's
casing (`ProperNouns.swift`), plus the hand-entered calendar and brand lists. The
generator's rule is what makes this trustworthy: a word appears only when
lower-casing it destroys its meaning, so "march", "may", "polish", "turkey",
"china" and "google" are NOT in the list and remain available as split halves.

**The ban applies only to the GUESSED side** (`edits > 0`). An exact half is the
user's own characters — "paristrip" → "paris trip" still splits.

## Evidence

`AURA_EVAL=1 swift test --filter AutocorrectEval`, real 82k lexicon + bigram
model, 31 knowledge-error misspellings against 65 valid words that must not
change:

| | fixed | wrong | missed | valid-word breakage |
|---|---|---|---|---|
| before | 21 (68%) | **7 (23%)** | 3 (10%) | 0 |
| after | 21 (68%) | **6 (19%)** | 4 (13%) | 0 |

The gate the issue set — *wrong must go DOWN without fixed going down* — is met:
one fewer wrong reading, no loss of corrections, no valid word flipped. "embarass"
moves from a wrong reading to uncorrected, which is the strictly better outcome
and exactly what "leaving those tokens uncorrected is better" predicted.

`maintainance` still reads "maintain acne" — "acne" is an ordinary noun, not a
proper noun, so this guard does not reach it. It is one edit on one side of an
otherwise exact half, inside the existing budget, and killing it needs the
second proposal in the issue: a bigram test between the halves. That is #218's
territory (a weighted error model that makes the single-word correction win
these races) and is not attempted here.

## Tests

`SplitWordCorrectorTests`:

- `testAFuzzyHalfResolvedToAProperNounIsRefused` — both reported readings
  (`emma ross`, `maintain anne`) must be refused.
- `testAnExactHalfMayStillBeAProperNoun` — "paris trip" must still split, so the
  guard is not a blanket ban on names.

Full suite: 975 tests, 0 failures.

## Not verified

Nothing here touches UIKit; every line is in the Linux target and the evidence
above is from the real lexicon. The remaining `maintainance → maintain acne`
reading is a known, documented gap, not an unverified change.

## The bigram gate does not work with the bundled model (measured 2026-12-07)

The issue's second proposal — require a bigram between the halves for a fuzzy
reading — was measured before any code was written, by printing
`BigramLanguageModel.logProbability(of:given:)` for the reported readings and
for good readings, on the shipped `bigram-en.txt`:

```
maintain+acne   cond=-20.0000  uni=-20.0000  delta=0.0000
maintain+anne   cond=-12.5482  uni=-12.5482  delta=0.0000
this+working    cond=-10.4807  uni=-10.4807  delta=0.0000
emma+ross       cond=-12.9723  uni=-12.9723  delta=0.0000
define+tell     cond=-10.4904  uni=-10.4904  delta=0.0000
in+a            cond= -5.8524  uni= -5.8524  delta=+5.8524
new+york        cond= -0.3346  uni= -9.8288  delta=+9.4942
```

`delta == 0` is the model backing off: `logProbability` returns
`unigram - backoffPenalty` whenever the pair has no entry
(`ContextLanguageModel.swift:120-141`). The pairs the gate must reject and the
pairs it must keep are **both** absent from the table — `maintain acne` and
`this working` are indistinguishable by this evidence. `contextualLogProbability`
does distinguish them (it returns `nil` for an absent pair), but it returns
`nil` for nearly every pair, good readings included, so a gate built on it
rejects the whole fuzzy path rather than the wrong readings.

Conclusion: the bigram proposal is not implementable with the bundled tables.
The remaining reading needs either a far larger bigram table or #218's weighted
error model. No behavioural change was made; this section records the negative
result so the next attempt does not repeat it.
