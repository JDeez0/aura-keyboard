# Autocorrect notebook

A running list of things noticed while actually typing on the keyboard. **Not a
backlog and not a spec** — the point is to write an observation down in ten
seconds and get back to whatever you were doing, so nothing gets lost between
noticing it and having time to fix it.

Rules for this file:

- **Anyone can add a line mid-test.** No format police. A half-sentence is fine.
- **Nothing here is a commitment.** Entries can sit for months, or be deleted as
  wrong, without ceremony.
- **When one gets fixed, move it to Fixed** with the commit, so the file also
  becomes a record of what changed and why.
- Real bugs with a device repro belong in a GitHub issue instead. This is for
  the smaller "huh, that's not right" that would otherwise evaporate.

---

## Open

### `fir` should autocorrect to `for`
*Noted 2026-08-15, founder, while testing.*

`fir` is a real word (the tree), and `for` is one of the ten commonest words in
the language. `i` and `o` are adjacent, so this is a natural slip.

**This collides head-on with the absolute rule, and that is the useful part of
the note.** The rule — a real word is NEVER auto-corrected to another word — was
set by the founder on 2026-08-12 after `Fable` became `table`, and he restated
it the next day when I tried to remove it: "i still want most uncommon words to
still be good like i want to be able to type fable". It is what makes `fir` stay
`fir` today, so this request is a partial reversal of it rather than a bug
report against it.

It is also the same shape as `mire` -> `more`, which he ASKED for first and then
explicitly withdrew under the absolute rule (`mire` stays; `more` is offered in
the bar). So do not simply implement this one — check first whether it is still
wanted, given that.

**What was already measured, so nobody re-runs it.** Removing the blanket rule
and letting the graded `literalGuard` decide alone was tried on 2026-08-15. The
guard is `y * log(N/(rank+1))`, so it protects a word in proportion to how
common it is, and the wanted and unwanted corrections interleave:

    ok      after "the"  ->  on      margin  4.17     BREAKS
    usa     after "the"  ->  use     margin  5.01     BREAKS
    fable   after "a"    ->  table   margin 13.54     BREAKS
    ans                  ->  and     margin 13.80     wanted
    mire                 ->  more    margin 14.50     wanted

No threshold separates them: 14 saves `fable` by a quarter of a point and loses
`ans`. That is why the blunt rule survived.

**Why `fir` might still separate where `fable` did not, and what to measure.**
`fable`/`table` are both mid-frequency; `for` is around rank 10 while `fir` is
far down the list. The promising test is not the guard's absolute margin but the
FREQUENCY RATIO between literal and target, combined with edit distance 1 and
adjacent keys. Measure the ratio for the wanted set (`fir`/`for`, `ans`/`and`,
`hae`/`had`) against the must-not-break set (`fable`/`table`, `mire`/`more`,
`ok`/`on`, `usa`/`use`, `wit`, `thy`, `ode`, `lore`) and see whether a ratio cut
exists where a margin cut did not. The eval harness already loads the real
lexicon and can answer this in one run.

The safe half is free either way: `for` should be offered in the suggestion bar
whenever `fir` is typed, which the absolute rule already permits and which costs
nothing to verify.

### Closing brackets and quotes should commit the word
*Noted 2026-08-15, founder, while testing.*

A closing parenthesis should end a word the same way a space or a full stop
does — right now typing `(hello wrold)` leaves the typo, because `)` is not
treated as a word boundary that commits the pending correction.

`TextEditing.commitsPendingWord` currently returns true for `.,!?;:` only. The
same argument applies to `)`, `]`, `}` and a closing quote: they can only appear
*after* a finished word, which is exactly the property that makes a full stop a
safe commit signal.

Deliberately NOT the opening forms `(`, `[`, `{` — those start a word rather
than end one, and treating them as commits would fire on nothing.

The one to think about is `"` and `'`, which are the same character opening and
closing. An apostrophe already has to be excluded because it lives *inside*
words (`don't`), so straight `'` should stay out. A double quote does not appear
inside words and is probably safe, but it is the case to check first.

### A space typed one letter early ("ana wesome")
*Noted 2026-08-15, founder, while testing.*

Typed `an awesome`, produced `ana wesome`, and nothing corrected it. The space
landed one character late, so both halves came out as real-looking tokens and
the corrector had no reason to touch either.

Why the existing machinery misses it: `SplitWordCorrector` handles the opposite
error — one long token that should be two (`thisnworking`). This is a token
*boundary* in the wrong place, where the character count is right and only the
split point is wrong. Nothing looks at a PAIR of adjacent words and asks whether
the boundary between them belongs one character to the left or right.

Worth noting the shape, because it generalises past this one example:

    an awesome  -> ana wesome     (space one late)
    the reason  -> ther eason     (space one late)
    my phone    -> myp hone       (space one late)
    i think     -> it hink        (space one early)

The general fix is a REJOIN-AND-RESPLIT check on the last two words: take
`w1 + w2`, try every split point, and prefer one that scores better than what
was typed by a wide margin. It needs the wide margin because "ana wesome" ->
"an awesome" is the same operation that would turn a legitimate "to gether"
into "together" — usually right — but also "at tack" into "attack" when
somebody meant two words. Both halves being real words is the signal to LEAVE
IT ALONE, and `ana` is not a word, which is what makes this case safe.

Also note `ana` IS a word in some lexicons, so this may interact with the
American-spellings additions from 2026-08-15. Check what `ana` resolves to
before building anything.

### Misplaced spaces, generally
*Noted 2026-08-15, founder. The `ti` half is FIXED; the split half is not.*

Two reports of the same family:

    "an awesome" -> "ana wesome"   (space one character late)
    "crazy to"   -> "crazy ti"     (adjacent-key slip on a two-letter word)

The second is fixed — see Fixed below — and was a self-inflicted lexicon bug
rather than a missing capability.

The first is a real gap. `SplitWordCorrector` handles one long token that should
be two; nothing looks at a PAIR of adjacent words and asks whether the boundary
between them sits one character off. The shape generalises:

    an awesome -> ana wesome      the reason -> ther eason
    my phone   -> myp hone        i think    -> it hink

The mechanism would be a REJOIN-AND-RESPLIT on the last two words: take
`w1 + w2`, try every split point, and take a different one only if it wins by a
wide margin. The margin has to be wide because the same operation that fixes
"ana wesome" would turn a deliberate "to gether" into "together" and "at tack"
into "attack". The safety signal is that BOTH halves being real words means
leave it alone — `ana` is not a word, which is exactly what makes that case
tractable, and `to`/`gether` is not, which is what makes it dangerous.

Worth checking before building: what the rejoin does to hyphenation, to
deliberate spacing for emphasis ("n o"), and to the founder's own habit of long
messages where a rejoin scan runs on every space.

### "ahra" corrects to "area", not "aura" — and the obvious fix is wrong
*Investigated 2026-08-15. No fix yet; the finding is the useful part.*

Measured, not reasoned about. `aura` IS in the lexicon, and IS found as a
distance-1 neighbour (h and u are adjacent keys, same length). It still loses:

    area  cost 42.43   <- wins, and is TWO edits away
    are   cost 43.82
    aura  cost 47.54   <- one edit away

Cost is `spatial + 3.0 x (-log frequency)`, so frequency counts three times as
much as letter evidence. `aura` is around 1500x rarer than `are`, worth ~22
points, which swamps its ~18-point spatial advantage.

**The obvious fix does not work, and this is the part worth remembering.**
Lowering the frequency weight was measured across five values against twelve
known cases:

    weight 3.0  11/12   ahra -> area
    weight 2.5  11/12   ahra -> area
    weight 2.0  10/12   ahra -> area, tommorow breaks
    weight 1.5  10/12   ahra -> agra, tommorow -> "tom row"
    weight 1.0   4/12   eight corrections break

At 1.5 `ahra` becomes `agra` — g is even closer to h than u is, and `agra` is
comparably rare, so the geometry says agra and the model is being consistent.
There is no weight at which this case comes out right.

**The real diagnosis: `aura` is a genuinely rare English word.** Nothing in a
general model should prefer it. It is salient to us because it is the product's
name, which is a fact about the person typing, not about English.

So the fix is PERSONALISATION, not tuning. Words this user actually types should
gain probability. What exists today is `LexiconSuggestionEngine.rememberUserChoice`,
which is session-scoped and only records "do not correct this word again" — it
does not persist, and it does not raise a word's likelihood as a correction
TARGET. A learned personal dictionary would fix this case and the whole family
it belongs to: friends' names, place names, slang, the product's own name.

That is a real feature with real risks (learning a typo you typed twice), so it
is written down rather than started.

### Splitting runs too late to help some words
*Found 2026-08-15 while fixing "keyboardnon". Not a blocker; worth knowing.*

`basedon` does not become `based on`, even though `based` and `on` are both
common and the split logic handles the shape. The reason is ORDERING, not the
splitter: in `TapAwareCorrector.rankedDecide`, splitting is only reached when the
single-word ranking returns `.leaveLiteral`. If some single-word candidate ranks
well enough to produce `.suggest`, the split is never attempted, and `basedon`
apparently has one.

The comment on that ordering explains why splitting is last — running it FIRST
turned "recieve" into "rec eve" and "occured" into "oct red", both halves being
real words over the length floor. So the ordering is deliberate and correct in
general; the gap is that `.suggest` blocks the split as firmly as `.autocorrect`
does, when it arguably should not — a weak single-word guess is worse evidence
than a clean two-word reading.

Small, contained change to try: attempt the split when the decision is
`.suggest` as well, and prefer the split only if its combined rank beats the
suggestion by a wide margin. Needs the eval harness to check it does not
resurrect "rec eve".

Also unhandled: three-word runs. "turnedniton" resolves to "turned icon" rather
than "turned it on", because the splitter cuts once. Rarer, and probably not
worth the combinatorics.

---

## Fixed

### "keyboardnon" left as "keyboard non"
*Noted and fixed 2026-08-15.*

N sits directly above the space bar, so a space landing on it is one of the most
likely slips there is: "keyboard on" typed becomes "keyboardnon".

The splitter already had the right idea — it has a branch for "a letter landed
where the space was meant, drop it" — but `minimumPartLength = 3` threw the
correct reading away, because the right half is "on". What survived was
"keyboard non", which is two real words and therefore looked entirely fine.

Fixed by allowing a two-letter half when it is one of the most common words in
the language (rank <= 300). Gating on RANK rather than length keeps the original
protection: "on", "to", "is" and "at" sit between rank 8 and 30, while the
obscure two-letter entries the floor was written to exclude are nowhere near it.
A test pins that ordinary words like "cameo" and "video" still cannot be split.

### `ti` never corrected to `to`
*Noted and fixed 2026-08-15.*

"it's crazy ti code" left `ti` alone. Cause: the 2026-08-15 American-spellings
pass added about ninety two-letter entries from SCOWL, including `ti` (the
musical note), and a word in the lexicon is protected by the absolute rule.
Nearly every one of those ninety is a single edit from a very common word, so
each had silently switched off the correction of a real typo — `ot` blocked
`of`, `ta` blocked `to`, `ne` blocked `be`.

Fixed by restricting two-letter additions to ten that are more often intended
than mistyped (ok, tv, uk, oh, ha, um, mr, ms, dr, vs). Units like `kg` and `ft`
are real words and stay out: rare in messages, and `ft` blocking `it` costs more
than it earns. Pinned in `LexiconCoverageTests`.

*(move entries here with the commit that fixed them)*
