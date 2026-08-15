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

---

## Fixed

*(move entries here with the commit that fixed them)*
