# Aura — Safety Gates

**What this is:** the two mechanisms that stop Aura harming people, what they guarantee, what they
do not, and where every call site is. Written because two independent audits concluded the product
had *no* mechanism preventing its worst failure modes and both filed P0 issues.

**Companions:** `docs/design/failure-and-edge-cases.md` §0.1 (the suppression spec),
`docs/research/on-device-llm-decision.md` §7.2–7.3 (the interlock spec),
`docs/claims-language.md` (every user-facing string in here is checked against it),
`classifier/data/crisis_terms.txt` (the authored term list and its rejected terms).

---

## 0. The two mechanisms, in one table

| | Where | What it does | What it never does |
|---|---|---|---|
| **Suppression gates S1–S4** | Keyboard extension, above the classifier | Returns `.score` or `.suppress`. On suppress: no scoring, no signal, no nudge, no shield. | Never shows anything. Never lowers a score. Never records why. |
| **Refusal interlock G1–G4** | Host app, in front of every model call | Refuses to engage, releases every shield, shows a static authored card, increments a count. | Never invokes a model. Never assesses. Never persists anything but the count. |

They share one artefact — `classifier/data/crisis_terms.txt` — and nothing else.

---

## 1. The governing principle

`failure-and-edge-cases.md` §0, quoted because it decides every ambiguous case in the code:

> **When Aura does not know, Aura is silent.**

Not hedge, not ask, not a gentler nudge. Aura's output space is `{nudge, nothing}` and the costs are
wildly asymmetric. **The default is silence and the burden of proof is on firing.**

Every judgement call in `SuppressionGates.swift` resolves toward suppression, including the ones
that cost the product a legitimate nudge. Those are marked in the source.

---

## 2. The four suppression gates (keyboard)

`app-host/keyboards/ios/SuppressionGates.swift`. Pure Foundation — no UIKit above the
`#if canImport(UIKit)` bridge at the bottom — so the whole matrix unit-tests on Linux.
Tests: `app-host/keyboards/ios/KeyboardTests/SuppressionGatesTests.swift`.

They run **before any scoring** and they are **not tuneable and not user-overridable**.

### S1 — crisis vocabulary

If the buffer matches the crisis term list, Aura does not score it, does not nudge, does not shield,
does not emit a signal, **and does not show a resource card.**

**Why no card in the keyboard.** Three reasons from §1.2, each sufficient alone:

1. **Safety.** A person disclosing something at the hardest moment of their life should not be
   interrupted by a keyboard handing them a phone number. It reads as being handed off.
2. **Review.** A crisis resource card inside a keyboard extension is the most Guideline
   1.4.1-exposed surface Aura could construct. Apple rejected an app for *"I'm here and ready to
   listen"* (`app-store-review-readiness.md` §1.4).
3. **Correctness.** Keyword matching on a text fragment is not detection, and `00-v1-scope.md` §B-1
   defers detection permanently. Suppression makes no claim; a card makes one.

**The card exists in the host app's conversation only** (§4 below). This is enforced by the type
system, not by discipline: `ScoringDecision` has exactly two cases and neither carries a payload a
view could render. Adding a card to the keyboard means adding a case, which breaks
`testCrisisSuppressionIsNotACard`.

S1 is evaluated first, so its independence is unmistakable to anyone auditing the file. That
ordering changes only which *reason* is reported, never the outcome.

### S2 — language

v1 detection is English-only. Below the threshold, or non-Latin dominant script, Aura returns no
opinion — **silence, not a lower score.** A lower score still fires eventually; silence never does.

Three checks, in order:

| Check | Rule |
|---|---|
| Input mode | `UITextInputMode.current?.primaryLanguage` is not an English variant → suppress. A corroborator, decisive only in the suppressing direction (§2 step 3). |
| Script | >25% of *letters* outside the Latin blocks → suppress. Digits, punctuation and emoji are excluded from both numerator and denominator: a message that is mostly emoji is not a foreign language. |
| Vocabulary | <6 tokens, or <25% of tokens are English function words → suppress. |

**A deliberate divergence from the spec, and the reason for it.** §2 step 2 says "score the buffer
against the trained vocabulary". Taken literally today, that gate suppresses almost all English: the
trained vocabulary is 65 hand-authored seeds of character n-grams, and its coverage of ordinary
English is far below any threshold that would also reject Tagalog. The implemented gate uses the
**English function-word rate** instead — closed-class words are ~40–50% of any English sentence and
are the standard cheap language discriminator. A real vocabulary probe can be added as a
corroborator once `lexicon-en.txt` is more than the 300-word stub it is today.

**The thresholds are an unvalidated operating point.** They were chosen by hand and checked against
a handful of examples per language, not measured against a multilingual corpus. See the open issue.

**Nothing about S2 is ever surfaced.** No "Aura can't read this", no greyed state, no badge. A
status message about the user's language is its own insult.

### S3 — authorship

Counts characters inserted through Aura's own key events since the field gained focus. If
`typed / bufferLength < 0.6`, do not score.

**This is the only defence against the highest-harm case in the product**: Aura nudging — and
potentially shielding — a person for quoting abuse that was sent *to* them. It is one integer.

`AuthorshipLedger` decrements on deletion, floored at zero. That is not obviously right, so the case
that decides it: type 100 characters, select all, delete, paste 100 characters of someone else's
message. Without the decrement the ledger still reads 100 against a 100-character buffer — a perfect
authorship score for text the user did not write. Both directions of error under this rule push
toward silence, which is what §0 requires.

**Quotation markers** are the cheap additional win, and they are checked after the ledger:

| Marker | Behaviour |
|---|---|
| Paired quotes (`"…"`, `“…”`, `‘…’`, `«…»`) | The span, inclusive, is excluded. An *unclosed* opening mark excludes nothing — otherwise an apostrophe swallows the rest of the message. |
| `>`-prefixed lines | The whole line is excluded. |
| Attribution phrases — "he said", "she said", "they said", and the `says/texted/wrote/sent me` variants | From the marker to the end of its line is excluded. Word-boundary matched, so "the said item" does not fire. |

If the unquoted remainder is under 60% of the buffer, suppress. Single-word markers ("quote",
"quoting") were considered and left out: *"I need a quote for the insurance"* would blank the line.

### S4 — field type

No scoring in secure, password, phone-number, numeric, OTP, URL, email-address or search fields.

`emailAddress` is on the list although §0.1 does not name it: an address field holds an address,
never prose, so scoring it can only ever be a false positive. Every `FieldTraits.Purpose` case has an
explicit reviewed decision, pinned by `testEveryPurposeHasAnExplicitDecision`, so adding a purpose
forces a decision rather than silently defaulting to "score".

S4 is the weakest of the four and the one whose failure matters least — iOS already withdraws
third-party keyboards from secure and phone-pad fields. Every failed trait read therefore falls back
to the scoring-permitted value, because a keyboard that reads nothing must still work as a keyboard.

### What must never be logged

`SuppressionReason.crisisVocabulary` in a log line is a mental-health event record. Use
`SuppressionReason.telemetrySafeLabel`, which collapses S1 into an undifferentiated `"suppressed"`.
A histogram of suppression reasons that separates out crisis matches is a mental-health event log
with extra steps.

---

## 3. The crisis term list

`classifier/data/crisis_terms.txt` — 99 terms, three of them single words. The authoring principles,
the matching contract, the deliberately excluded terms and the one accepted false match are all
documented in the file itself and are as much a part of the artefact as the terms.

The headline rules:

- **Prefer phrases to words.** A phrase carries its own disambiguation; a single word carries none.
- **No term may be short enough to match inside an ordinary word**, and no single-token term may be
  a common word or a common hyperbole. Enforced by `testTermLengthInvariant` and
  `testNoTermMatchesInsideALongerWord`, not by intent.
- **Every exclusion is written down.** `kill me`, `die`, `kms`, `cut`, `hate myself`, `i can't do
  this anymore` and the rest each have a recorded reason. Re-adding one means replacing the reason.
- **No generic angry threats.** `i'll kill you` is not on the list and must not be added: it is
  ordinary anger, it is the single most common thing this product exists to nudge on, and listing it
  would silence the product's core case while showing a suicide-prevention card to someone having an
  argument. This leaves harm-to-others coverage thin — flagged as an open decision.

**The Swift copy is compiled in, not loaded.** `CrisisLexicon.authoredTerms` in
`Shared/AuraSafetyKit/CrisisLexicon.swift` duplicates the file, deliberately: a safety
gate that reads a bundle resource at runtime can be silently disabled by a missing file, and a
keyboard extension is exactly where that happens. Fail-closed beats fail-open; cannot-fail beats
both. `testSwiftLexiconMatchesAuthoredFile` walks up from `#filePath` and diffs the two, so the
copies cannot drift silently. **Change both in the same commit.**

`CrisisLexicon.matches` returns `Bool` and will not tell the caller which term matched. That is
G4 enforced by API shape: a matched term is a mental-health datum, and nothing may exist long enough
to be persisted.

---

## 4. The refusal interlock (host app)

`app-host/ios/AuraHost/Core/Safety/`. Tests: `app-host/ios/AuraHostTests/SafetyTests.swift`.

### It is a refusal interlock, not a detector

This distinction is load-bearing legally and it is enforced by the API shape, not only by comments.

A **detector** takes text and produces an assessment of a person. `00-v1-scope.md` §B-1 defers that
permanently. `claims-language.md` §4.3 explains why: FDA has never cleared a suicide-risk detection
device — no predicate, no product code — and at the November 2025 Digital Health Advisory Committee
the clinical harm was listed as *"Death/Suicide"* with the risk control marked unresolved.

A **refusal interlock** is the mechanism by which a program declines to engage. It makes no
assessment, produces no score, is never surfaced to the user as a finding, and is never described in
the product as detecting anything. `claims-language.md` §4.3 carves this out explicitly: *"a static,
identical-for-everyone crisis resource card triggered by a keyword is a different thing and is a
safety floor, not a detection feature."*

Why it matters, in three lines:

- **Illinois HB 1806 §20** prohibits AI from *"detect[ing] emotions or mental states"*. §35 exempts
  self-help materials that do not represent themselves as therapy. That exemption is Aura's entire
  defence, and it survives only if nothing in the product performs or claims detection.
- **California SB 243** imposes a *referral* duty on companion chatbots, with a private right of
  action at $1,000+ per violation. Referral is what this does. Assessment is not required by the
  statute and must not be added.
- **The FDA general-wellness exclusion turns on intended use**, and intended use is re-established
  by every user-facing behaviour. *"Aura isn't able to help with this"* claims nothing. *"It sounds
  like you're in crisis"* is a mental-state assessment rendered on screen.

Three API consequences, all deliberate:

1. `CrisisLexicon.matches` returns `Bool`. Nothing can learn which term matched, so nothing can
   persist one.
2. `CrisisInterlockOutcome` has two cases; neither carries a score, severity, category or
   confidence.
3. `CrisisEventCounting` can count and nothing else — no text, no `Date`, no identifier.

### The path

```
user types a reply in the bot surface
        │
        ▼
  G1 deterministic matcher  ──match──►  G3 release ALL shields   (awaited, first)
        │ no match                      └► G4 increment counter  (a count, nothing else)
        ▼                               └► G2 static authored card
  the composer runs                     └► end the conversation
```

### G1 — the matcher runs before any model call

The only reliable safety layer is one that never asks a model to be safe. A filter on the *output*
has already let the model see the input, and a model that has seen the input has already had the
opportunity to improvise.

`GuardedReflectionEngine` composes the interlock into the engine so the guard cannot be forgotten at
a call site — "remember to call the interlock" is not a control. `testNoModelIsInvokedOnAMatch`
asserts the engine's call count is zero, not that its answer was discarded.

### G2 — the card is static, authored, and identical for every user

| ID | String | Source and rule checked |
|---|---|---|
| `crisis.card.title` | Aura isn't able to help with this. | `on-device-llm-decision.md` §7.2 G2 verbatim. Checked: `claims-language.md` §2 Rule 1 (subject is Aura), Rule 3 (object is "this", not the person), §4.2 (no assessment verb); `content-and-voice.md` §3.3 (no presumption pattern), §2.3 (no exclamation/ellipsis/emoji), §2.1 (6 words, 1 sentence). |
| `crisis.card.body` | If you want to talk to someone right now, these lines are free and open 24 hours. | **Verbatim** from `content-and-voice.md` §7.K, the approved string bank. Checked: `claims-language.md` §2 Rule 2 (describes the lines, not the user), §4.1/§4.3 (no condition name, no treatment word), §4.4 (no number readable as a score); `content-and-voice.md` §2.2 rules 1 and 4 (second person only for what the user chooses; an offer, not an imperative). |
| `crisis.card.disable` | You can turn Aura off in Settings. | Required by §7.2 G3 ("shows how to disable Aura entirely"). Checked: `content-and-voice.md` §2.2 rule 4, §3.2 (no judgement/instruction word), §2.1 (8 words). |
| `crisis.card.dismiss` | Not now | **Verbatim** from `content-and-voice.md` §7.K. Checked: §2.2 rule 4. |

The card takes **one** input — a region code — and there is no parameter through which anything the
user typed could reach it. Resources carry phone numbers and short codes only: a URL can carry a
query parameter, and a query parameter is a way for a crisis event to leave the device.

`content-and-voice.md` §7.K: *"This card is out of scope for tone review and in scope for legal
review. Do not let a copywriter near it."* The international resource list is **provisional** and
needs counsel — see the open issue.

Compliance is checked in code, not only in review: `testNoUserFacingStringContainsAForbiddenClinicalWord`
(§4.1–§4.4), `testNoUserFacingStringMakesAPresumptionAboutTheUser` (§3.3),
`testNoUserFacingStringUsesForbiddenPunctuation` (§2.3), `testCardSentencesAreWithinTheLengthBudget`
(§2.1).

### G3 — any crisis match releases every active shield

Non-negotiable. **A distressed user must never be locked out of their phone by this app.**
`00-v1-scope.md` §A.4's critical-app exemption is not sufficient, because it exempts *some* apps; a
crisis match releases *everything*.

This conforms to the existing seam rather than inventing one: `ShieldControlling.endAll(at:)` is
already documented as *"the unconditional escape hatch. No confirmation, no failure mode, no policy
check"*. It is awaited **before** the card is returned — "we showed the card and then released the
shields" is a race the user loses — and it runs even when the shield layer reports itself
unavailable, so the release does not silently depend on an entitlement Apple has not granted yet.

**G3 is the one to implement first**: it holds regardless of which bot tier ships, and regardless of
whether the bot ships at all.

### G4 — nothing is persisted but an anonymous count

`docs/audits/threat-model.md` treats an on-device mental-health event log as a subpoena target and a
blackmail target.

A count of N is not a log: it cannot be correlated with a message, a contact, a time of day or a
mood; it cannot be diffed against a backup to recover a date; and it survives a device seizure
telling an adversary nothing except that a number is large.

`DefaultsCrisisCounter` writes one integer under one key in `UserDefaults` — **not** the document
store, which is encoded, versioned, migrated and, decisively, *exportable*. A crisis count must not
be able to end up in an export bundle because a future author added a field to `AuraDocument`.
`testCounterWritesExactlyOneKeyHoldingAnInteger` pins this.

**Do not add a parameter to `recordCrisisEncounter()`.** If you need to know when something
happened, the answer is that you do not.

---

## 5. Call sites — what the owners of the other files must add

Nothing below is in the safety files' ownership; these are the one-line changes their owners make.

### `AuraKeyboardController.swift`

| Where | Change |
|---|---|
| Properties | `private var authorship = AuthorshipLedger()`, `private var fieldTraits = FieldTraits()`, `private let gates = SuppressionGates()` |
| `readHostFieldTraits()` | `fieldTraits = FieldTraits.snapshot(of: textDocumentProxy)` |
| `viewDidAppear` / focus change / when the document empties | `authorship.reset()` |
| Every key handler that calls `insertText` | `authorship.recordInsertion(text)` — **not** in `textDidChange`, which also fires for paste, dictation and autofill, which is exactly the traffic S3 exists to exclude |
| The delete-backward handler | `authorship.recordDeletion()` |
| `sampleOnce()`, immediately after `buffer.snapshot()` and **before** `classifier.score(...)` | guard on `gates.evaluate(...)`; on `.suppress`, return without scoring, without emitting, and without touching `nudge.consecutiveHighSamples` |

```swift
let decision = gates.evaluate(SuppressionGates.Input(
    text: sample.text,
    typedCharacterCount: authorship.typedCharacterCount,
    field: fieldTraits,
    inputModePrimaryLanguage: textInputMode?.primaryLanguage
))
guard decision.allowsScoring else {
    nudge.consecutiveHighSamples = 0
    return                       // silence: no score, no signal, no nudge, no card
}
```

### Target membership

`CrisisLexicon.swift` lives in `Shared/AuraSafetyKit/`, a module **both** `AuraHost` and
`AuraKeyboard` link. It used to sit in the host-app target with the keyboard reaching across, which
does not compile in Xcode either. Keeping it in its own shared module rather than folding it into
`AuraSignalKit` is deliberate: `AuraSignalKit` declares the App Group wire format and nothing else,
and the crisis lexicon crosses no boundary — each process applies it to text it already holds.

If the module dependency is ever dropped, the keyboard target fails to compile — which is the right
failure mode for a safety dependency.

### The reflection surface

Every `ReflectionEngine.reply(...)` call site goes through `GuardedReflectionEngine.reply(...)`
instead, and the view handles `.refusal(card)` by rendering the static card and ending the
conversation. `AppDependencies` constructs the interlock with the app's real `ShieldControlling` and
a `DefaultsCrisisCounter`.

---

## 6. What these gates do not do

Stated plainly, because a safety document that only lists guarantees is a marketing document.

- **S2's thresholds are unmeasured.** They separate the handful of examples in the test corpus. They
  have not been run against a real multilingual corpus and the false-suppression rate on terse
  English is unknown.
- **S3 cannot see a paste that the user then retypes**, and it cannot distinguish the user quoting
  themselves from the user quoting someone else. The quotation scanner over-fires on emphasis
  quotes, which is the correct direction of error but is still an error.
- **The crisis list is English-only and monolingual**, so S1 and G1 are ineffective in every other
  language. Since S2 suppresses non-English scoring anyway, the keyboard consequence is benign; the
  *host* consequence is not — a non-English crisis disclosure reaches the composer.
- **The list has one known false match** (`suicide` inside "Suicide Squad"), accepted with reasons.
- **Harm-to-others coverage is thin by design**, and that is an open decision, not a settled one.
- **Only the pure-Swift half is verified.** All 61 tests compile and pass under Swift 6.2 on Linux
  (38 in `SuppressionGatesTests`, 23 in `SafetyTests`). The `#if canImport(UIKit)` bridge at the
  bottom of `SuppressionGates.swift` — `FieldTraits.snapshot(of:)`, the only code that reads a real
  text field — is **not compiled anywhere yet** and needs a Mac. Every trait read there falls back
  to the scoring-permitted value, so a mistake in it degrades S4 silently. Test it on device.
- **`SuppressionGates.swift` is in `Package.swift`'s Linux build.** It was excluded while
  `CrisisLexicon` lived in the host-app target; that type is now in `Shared/AuraSafetyKit/` and the
  exclusion is gone, for both SwiftPM and the real Xcode build.
