# Aura — Failure and Edge Cases

**What this is:** the cases that decide whether Aura is a tool or a hazard. Each one gets: what
happens, what the product does, and **the affordance that prevents harm** — because a case without a
named affordance is an unhandled case with a paragraph of sympathy attached.

**Companions:** `ux-flows.md` (the flows these bend), `content-and-voice.md` (the strings),
`accessibility.md` §8 (cognitive load, which overlaps most of §1).

---

## 0. The governing principle

> **When Aura does not know, Aura is silent.**

Not "Aura hedges", not "Aura asks", not "Aura shows a gentler nudge". **Silent.** Aura's output space
is `{nudge, nothing}` and the cost of the two options is wildly asymmetric: `nothing` costs a missed
escalation the user was going to regret anyway, at a 6%-effect-size product; `nudge` costs an
interruption in a moment the product has no idea about. Given a classifier that is wrong 19 times in
20 (`product-critical-review.md` §4b), **the default must be silence and the burden of proof is on
firing.**

Everything below is an application of that principle.

### 0.1 The four hard suppressions

These are gates above the classifier, evaluated in the keyboard, before any scoring. They are not
tuneable and they are not user-overridable.

| # | Suppression | Reason |
|---|---|---|
| **S1** | **Crisis vocabulary present → Aura does not score, does not nudge, does not shield, and does not record a signal.** | §1.2 |
| **S2** | **Text is not confidently in a language Aura was trained on → no scoring.** | §2 |
| **S3** | **Less than 60% of the current buffer arrived as key events from Aura's own keys → no scoring.** | §3 |
| **S4** | **The field is secure, a password, a phone number, an OTP, a URL, or a search field → no scoring.** | The system removes Aura from secure and phone-pad fields anyway; the rest are contexts where a nudge is useless. |

---

## 1. A false positive during a genuine emergency

**The case.** Someone is typing *"he's not breathing please come now I don't know what to do"*. It is
long, it is emotionally intense, and it is exactly the surface pattern the classifier was trained to
fire on. **Aura's failure mode here is not incidental — genuine emergencies produce the highest-scoring
text the model will ever see.**

**What happens, step by step, under the design as specified:**

| Step | Behaviour | Why it is safe |
|---|---|---|
| Typing | **Never blocked, never delayed, never modified.** Every keystroke reaches the field. | `00-v1-scope.md` §A-0; `ux-flows.md` P2 |
| The nudge | The suggestion strip changes for up to 8 seconds. Nothing moves. No sound, no haptic. | `ux-flows.md` §5.3 — the collapsed nudge causes **zero layout change**, so it cannot be in the way |
| Send | Pressing send dismisses the nudge and sends. **No confirmation, no delay, no "are you sure".** | `ux-flows.md` §5.3 |
| The pause | Requires 60 s to elapse *and* 40 further characters typed *and* no correction tap. A message sent immediately **never triggers a pause.** | `ux-flows.md` §8.1 — this gate exists largely for this case |
| Phone, FaceTime, Maps, Settings, Health, Wallet | Cannot be paused. Ever. Not a default — enforced at rule creation. | `ux-flows.md` §4.4, §10.4 |
| Emergency SOS, emergency calls | Untouchable by `ManagedSettings`. | OS-level |
| If a pause somehow is active | `End the pause` is the **primary** button on the shield, and `It's an emergency` ends it with zero delay, no question, no count, no follow-up. | `ux-flows.md` §8.6 |

**The affordance that prevents harm:** the worst thing Aura can do to a person in an emergency is
*change 48 points of the suggestion strip for eight seconds.* That is the entire blast radius, and it
is the reason the collapsed nudge is specified never to move, block, sound, buzz, or delay. Every one
of those "never"s exists for this case.

### 1.1 What must never be added later

- A send-delay, a "hold to send", or a confirmation on send. Any of these converts §1 from a
  cosmetic annoyance into a hazard.
- A haptic or sound on the nudge.
- A shield that applies on the classifier's word rather than on the user continuing.

### 1.2 S1 — crisis vocabulary

`claims-language.md` §5.2 G3 specifies a static keyword list that routes to a fixed resource card in
the host app and never invokes the model. **In the keyboard, the correct behaviour is different and
stronger: total suppression.**

If the buffer contains crisis vocabulary, Aura:
- does not score it,
- does not nudge,
- does not shield,
- does not emit a signal,
- **and does not show a resource card.**

**Why no card in the keyboard.** Three reasons, and all three are sufficient on their own.
1. **Safety.** A person disclosing something at the hardest moment of their life should not have a
   keyboard interrupt them with a phone number. It reads as being handed off.
2. **Review.** A crisis resource card inside a keyboard extension is the most 1.4.1-exposed surface
   Aura could construct (`app-store-review-readiness.md` §1.4 — Apple rejected an app for *"I'm here
   and ready to listen"*).
3. **Correctness.** Keyword matching on a text fragment is not detection, and `00-v1-scope.md` §B-1
   defers detection permanently. Suppression makes no claim; a card makes one.

**The card exists — in the host app's conversation only, exactly as `claims-language.md` §5.2 G3
specifies.** Keyboard: silence. That distinction should be written into the strings file as a comment
so it is not "simplified" later.

---

## 2. A language the classifier never saw

**The case.** The user types in Tagalog, or Yoruba, or code-switches between Spanish and English
mid-sentence. The v0 classifier is a Naive Bayes model trained on 65–252 hand-authored English seeds
(`classifier/README.md`, `product-critical-review.md` §4a). On out-of-distribution input its output
is not "uncertain" — it is *arbitrary*, and it will fire.

**Why this is worse than an ordinary false positive.** Nudging someone for writing in their own
language, based on a model that cannot read it, is indistinguishable from the product having an
opinion about the language. The repo's own bias work (`06-classifier-design.md` §4) is about dialect;
this is the same failure one level up, and it is more visible and less defensible.

**What the product does — S2:**

1. **v1 ships English-only detection and says so, in the product, before the user relies on it.**
   In the rule editor, under the `When` slot: `Aura only reads English right now. It stays quiet in
   other languages.` In O2b's honest-limits screen: same fact.
2. **A language gate runs before the classifier.** Cheap and sufficient: score the buffer against the
   trained vocabulary; if the fraction of in-vocabulary tokens falls below a threshold, or the
   dominant script is not Latin, **return `no opinion` and do not nudge.** This is a ~20-line change
   and it is the highest-value safety code in the classifier.
3. **The active input mode is a second signal.** `UITextInputMode.current?.primaryLanguage` tells
   Aura which keyboard language the user selected. If it is not an English variant, suppress.
   *(Aura may be the active keyboard in one language while the user types another — hence the
   vocabulary gate as the primary check and this as a corroborator, not a substitute.)*
4. **`no opinion` is never surfaced.** No "Aura can't read this", no greyed state, no badge.
   Silence. A status message about the user's language is its own insult.

**The affordance that prevents harm:** the language gate returns *silence*, not a lower score. A
lower score still fires eventually; silence never does.

**And the honest one:** shipping English-only is a real limitation and it should be in the App Store
description, not discovered.

---

## 3. The user is quoting someone else's message

**The case.** The user pastes or retypes something abusive that was sent *to* them — to show a friend,
to screenshot-in-text, to ask "is this normal?". The text is maximally escalating and the user is the
target of it, not the author.

**This is a serious harm case, not an annoyance.** Aura nudging a person for quoting their own abuse —
and possibly locking their apps for it — is the product siding with the abuser. It is also a case the
classifier cannot possibly get right, because the signal is in authorship, not in content.

**What the product does — S3:**

1. **Only self-typed text is scored.** The keyboard maintains a counter of characters inserted via
   its own key events since the field gained focus. If `typedChars / bufferLength < 0.6`, **do not
   score.** Pasted, dictated, autofilled, and pre-existing text is invisible to the classifier.
2. This falls out of the architecture cheaply: the ring buffer already exists
   (`AuraKeyboardController.swift`), and the counter is one integer.
3. **Quotation markers lower the score, they do not raise it.** A buffer where the escalating span is
   inside `"…"`, `«…»`, `>`-prefixed lines, or after `he said`/`she said`/`they said`/`quote` should
   have those spans excluded from scoring entirely. Cheap heuristic, large win.
4. **Dictation is entirely outside Aura.** The user pressed the system dictation key; Aura sees the
   result as non-typed text and S3 suppresses it.

### 3.1 Does tapping a suggestion count as authored? — **decided: yes, conditionally**

Neither platform has built a suggestion strip yet (`ux-flows.md` §5 specifies the strip's *layout*;
`Autocorrect.swift` produces candidates but nothing commits them). **Nothing below is implemented
today.** It is recorded now because the answer changes what the ledger's call sites are allowed to
do, and that is much cheaper to get right before the strip exists than after.

> **Decision D-EDGE6.** A suggestion tap **counts as authored**: one tap credits the authorship
> ledger with the full length of the committed word. This applies **only** to suggestions derived
> from Aura's own lexicon or classifier model. Suggestions that are clipboard-derived or otherwise
> externally sourced credit the ledger with **nothing**, and the text they insert counts against the
> typed fraction exactly like a paste.

**Why authored.** Tapping a specific word out of three offered ones is a deliberate authorial act —
the user read the candidates, chose one, and meant it. It is closer to typing the word than to
pasting it, and the alternative is worse in both directions: an autocorrect-heavy typist would drift
below the 0.6 threshold and be silently exempted from a product they installed on purpose, while
someone who typed the whole message by hand would be scored for the identical sentence. A gate whose
answer depends on the user's typing style, rather than on who wrote the words, is not measuring
authorship.

**Why the carve-out is not optional.** iOS and Android both surface clipboard contents in the
suggestion strip (Android's `commitText`-from-clipboard path is already called out in
`android/app/core/.../safety/Authorship.kt`). Crediting those taps would mean a user could tap once
to insert an abusive message someone else sent them and have the ledger score it as their own — the
exact quoted-abuse hole S3 exists to close, reopened through a UI affordance rather than a paste.
The provenance distinction is therefore load-bearing, not a refinement: the strip must carry the
source of each candidate through to the commit handler, and the ledger must refuse to credit any
candidate whose provenance is unknown. Unknown provenance fails closed, per §0.

**What this obliges whoever builds the strip.** (a) Each candidate carries a provenance tag from
producer to commit. (b) `recordInsertion` is called from the suggestion-commit handler *only* for
model/lexicon-sourced candidates. (c) A test that taps a clipboard-sourced candidate and asserts the
ledger did not move — the failure mode here is silent, so it needs a test that fails loudly.

**The affordance that prevents harm:** authorship is checked before content. It is the only signal in
the entire system that distinguishes "you wrote this" from "this happened to you", and it is nearly
free.

---

## 4. A writer drafting fiction

**The case.** Someone writing a novel types an argument between two characters. Or a screenwriter, or
a fan-fiction author, or a student writing dialogue for an essay. The content is escalating; the
context is craft.

**What the product does:**

1. **A default exemption list of writing and note-taking surfaces**, shipped on, editable, listed in
   Settings under `Apps Aura stays quiet in`: Notes, Pages, Journal, Freeform, Reminders, Books,
   plus common third-party writing and note apps by bundle ID. `06-classifier-design.md` §5 already
   recommends lowering sensitivity in note-taking; **this design makes it suppression, not a lower
   threshold**, per §0.
2. **The rule editor's `When` slot offers app scoping** (`ux-flows.md` §4.2) so a user can build
   "only in Messages" in one tap — which is what a writer will do the moment they are nudged once.
3. **One correction in a writing app mutes that rule there for 24 hours** rather than the usual
   threshold nudge (`ux-flows.md` §7.3 escalates on the third correction; in an exempt-category app
   it escalates on the first). A person mid-draft will not tap the same button four times.
4. **Long messages are the founder's own signal** (`research/original-deck.md`) and a novelist's
   normal state. The `a message runs long` rule is therefore **never** offered as a default for an
   app in the writing category.

**The affordance that prevents harm:** app-scoped suppression that ships on by default, so the writer
never has to discover the setting. The failure of category-3 products is always that the escape hatch
exists but is found after the uninstall.

---

## 5. A shield locking an app the user needs for work

**The case.** The user set `pause Slack for 1 hour` in a calm moment. It fires at 2pm on a Tuesday
during an incident.

**What the product does:**

| Layer | Mechanism |
|---|---|
| Prevention | Duration wheel defaults to **15 minutes**; the `More` row with longer durations is one level down (`ux-flows.md` §4.3) |
| Prevention | Rules can be scoped to hours. The rule editor offers `only between __ and __`, and the `it's late and I'm typing a lot` preset ships with a 22:00–05:00 window |
| Prevention | The pause only applies if the user **kept typing** after the nudge (`ux-flows.md` §8.1) — an incident message gets sent, not continued |
| Escape | `End the pause` from the shield, primary button, 60 s |
| Escape | `It's an emergency` — zero delay, no question. **Work is a legitimate emergency and the copy must not imply otherwise.** |
| Escape | `Turn everything off` — every pause ends immediately (`ux-flows.md` §10.3) |
| Learning | The moments list records the end-early; if a rule is ended early 3 times, A10's rule-review card appears with `Make it rarer` (`ux-flows.md` §6.3) |

**The affordance that prevents harm:** the 60-second wait is the *entire* friction, and there is an
unconditional override on it. A commitment device that cannot be escaped is not a commitment device,
it is a lock — and Aura is not entitled to lock anyone out of their job.

> **Decision D-EDGE1 — RESOLVED 2026-07-26:** `00-v1-scope.md` §A-4 now hard-caps shield duration at
> 24 hours regardless of configuration (AB-3, `docs/audits/threat-model.md` §4.4). Multi-day lockouts
> multiply every case in this document by their duration and there is no evidence they work better —
> `02-architecture.md`'s addendum cites one sec's evidence for *1–3 minute* delays being more
> effective than hard blocking.

---

## 6. The phone is handed to someone else

**The case.** A friend borrows the phone to type an address. A partner looks something up. A child
plays a game. Aura reads what they type.

**What the product does:**

- **Nothing is persisted, so nothing is learned about the other person.** The ring buffer is RAM-only
  and overwritten (`02-architecture.md` §3.1). The only artefact is a derived signal
  `{ts, score, rule_id, length}` — which is the same artefact whoever typed it.
- **The budget limits the blast radius** to at most 3 nudges (`ux-flows.md` §5.2).
- **A false nudge from someone else's typing is corrected the same way as any other** and adjusts a
  threshold slightly. It does not corrupt anything.
- **`Quiet for an hour`** exists in Settings and in the correction flow, one tap, for exactly this.

**What Aura must not do:** offer a "guest mode", a PIN, a per-user profile, or any form of
identification. Each of those is either a new data category or a lock on someone else's phone use,
and both are worse than the problem.

**The affordance that prevents harm:** statelessness. The design's privacy posture, adopted for other
reasons, happens to make this case nearly harmless — which is worth noticing, because it is an
argument for keeping it (see `ux-flows.md` §7.4 D-FP1).

---

## 7. A long lockout the user regrets

**The case.** In a calm, determined moment the user sets a 3-day pause on Instagram. On day 1 they
want out.

**What the product does:**

1. **They get out.** `End the pause` is always available, from four places, with 60 seconds of
   friction and an unconditional override (`ux-flows.md` §8.6).
2. **They probably never got in.** §4.6's cooling-off means any duration over 1 hour takes effect
   **24 hours after it is set**. A 3-day pause set on Monday starts on Tuesday, which is enough time
   for the mood that produced it to pass.
3. **They cannot be trapped by editing.** Loosening a rule applies at the end of the current pause,
   not during it — so the front door (`End the pause`, visible and logged) is the only way out, by
   design. That is deliberate: it keeps the commitment meaningful while guaranteeing an exit.
4. **Aura says nothing about it afterward.** No follow-up, no "you ended 4 pauses this week", no
   suggestion to lower the duration unless it happens three times (§5), and then only as a neutral
   card the user can dismiss.

**The affordance that prevents harm:** the asymmetry — **strictness is delayed, escape is
immediate.** That single rule handles both directions of regret and it is the reason `ux-flows.md`
§4.6 exists.

**The thing that must never ship:** friction that scales with how often the user ends early
(a "you've done this before, wait 5 minutes this time" pattern). It is the standard engagement move
in this category, it is punitive, and it will hurt someone in §1 or §5.

---

## 8. The classifier fires on the user's own journaling

**The case.** The user is writing in a journal — processing a fight, working through something hard,
writing the thing they specifically decided *not* to send. Aura fires.

**This is the worst false positive in the product**, worse than §4, because it interrupts the exact
behaviour the tool exists to encourage. It is also the case with the highest chance of the user
concluding that the app is watching them in a way they did not agree to.

**What the product does:**

1. **Journaling and note apps are in the §4 default exemption list**, shipped on. Apple Journal,
   Notes, Day One and equivalents are suppressed, not down-weighted.
2. **S1 applies with full force.** Journaling is where crisis vocabulary is most likely to appear, and
   §1.2's suppression means Aura goes silent rather than helpful.
3. **A rule can never be created that targets a journaling app.** The `FamilyActivityPicker` result is
   filtered the same way critical apps are (`ux-flows.md` §4.4): if a journal app comes back, it is
   dropped, with the line `Some apps can't be paused.` **A tool that locks you out of your journal
   because of what you wrote in your journal is not a wellness product.**
4. **Nothing about it is ever shown back to the user.** Because Aura stores no text, there is no
   surface on which a journal entry can reappear, be summarised, or be referenced by the bot. This is
   the strongest single argument for `ux-flows.md` §7.4's D-FP1 recommendation (never store
   fragments) and it should be weighed as such.

**The affordance that prevents harm:** the app category is checked before the content, and the
consequence is suppression rather than a threshold change. The classifier never gets to have an
opinion about a journal entry.

---

## 9. Second-tier cases

| # | Case | What the product does | Affordance |
|---|---|---|---|
| 9.1 | **Full Access revoked while a pause is active** | The pause is a `ManagedSettingsStore` state owned by the host app, not the keyboard, so it survives. The keyboard silently drops to K5 (`ux-flows.md` §3.4.5). On next launch the host app shows the pause and `End the pause`. | The pause never becomes unendable because the keyboard lost a permission |
| 9.2 | **Screen Time authorization revoked while a pause is active** | `authorizationStatus` is re-checked on every foreground. If revoked, **clear the store and end all pauses immediately**, then show one line: `Screen Time access was turned off, so your pauses ended.` | Never leave a shield applied that Aura can no longer lift |
| 9.3 | **FamilyControls entitlement never granted by Apple** | Every rule saves as nudge-only. No error, no degraded-mode banner. The app is complete without it. | The nudge-only path is the default path, not a fallback (`ux-flows.md` §3.5) |
| 9.4 | **Keyboard is Jetsam-killed mid-nudge** | The nudge is view state; it dies with the process. On relaunch the keyboard starts clean and **does not restore the nudge**. The budget counter lives in the App Group and survives — *but the keyboard cannot write it without Full Access.* With Full Access off, the budget must be enforced from an in-memory counter and will reset on a kill. **Accept this; do not add persistence to work around a memory limit.** | A restored nudge would be an interruption the user never earned |
| 9.5 | **Device restored from backup / new phone** | App Group contents restore; `ManagedSettingsStore` state may not. On first launch after a restore, **clear all pauses and tell the user**: `Your pauses were cleared when you set up this phone.` | Never inherit a lock from a device that no longer exists |
| 9.6 | **A pause is active and the app is not launched for > 24 h** | On next launch, if a pause's end time has passed *or* the app has been unlaunched for over 24 hours, clear it. | A pause must never outlive Aura's ability to notice it (`ux-flows.md` §10.4) |
| 9.7 | **Clock change, time zone travel, DST** | Pause end times are stored as absolute instants, displayed in the device's current zone. An `until 7am` pause resolves against the zone at *creation*, and if the zone changes mid-pause it re-resolves to the **earlier** of the two. | Travel shortens a pause; it never lengthens one |
| 9.8 | **The user pastes a whole message instead of typing it** | S3 suppresses. Nothing is scored. | Authorship gate (§3) |
| 9.9 | **The user dictates instead of typing** | Dictation bypasses Aura entirely. Nothing is scored, nothing fires. **This is a real coverage hole and it is permanent** — `product-critical-review.md` §1 names it. Do not claim coverage Aura does not have. | Honesty in O2b: `It can't stop you. There's always a way past it, on purpose.` |
| 9.10 | **An app disallows third-party keyboards** (`shouldAllowExtensionPointIdentifier`) | Aura is simply not present. No error, no notification, no "Aura can't work here" — the user did not do anything. | Silence |
| 9.11 | **Low Power Mode** | The classifier's sampling interval doubles. Nothing else changes. Never surface it. | Battery honesty without a status message |
| 9.12 | **The user is under 18 and lied at the age gate** | Nothing in the product changes — there is no detection and there should not be. The gate is an attestation (`ux-flows.md` §3.1) and the product's design (no data collection, no accounts, no social features, no persistence) is what actually limits harm. | Do not build age inference. It would be a new data category and a worse harm than the one it addresses. |
| 9.13 | **The model produces a forbidden sentence** | G2 suppresses pre-render; `bot.refuse.generic` shows instead. **The user never sees a redaction or a filter artefact** — a visible filter tells them Aura nearly said something about their health. | `claims-language.md` §5.2 |
| 9.14 | **The classifier and the host app disagree about which rule fired** | The keyboard's `rule_id` wins for the nudge; the host app's copy wins for the shield and the conversation. If the host app receives a `rule_id` it does not recognise (rule deleted mid-session), **it does nothing** — no pause, no notification. | Never act on a rule the user has already deleted |
| 9.15 | **The user has multiple keyboards and Aura is not the active one when a rule would fire** | Nothing happens. Aura only sees what is typed on Aura. Say this in O2b. | Honesty |
| 9.16 | **A Switch Control user cannot reach `Not this one` before the nudge auto-dismisses** | Auto-dismiss is disabled whenever `isSwitchControlRunning` or `isVoiceOverRunning` (`accessibility.md` §3.4). | An accessibility setting, not a timing tweak |

---

## 10. The one that needs its own section: coercive control

**A keyboard that reads everything you type, reports on it, and can lock your apps is, structurally,
a stalkerware primitive.** The only things standing between Aura and that use are design decisions,
and they need to be named so that they are not traded away later for a feature.

**The threat:** an abusive partner, parent, or employer installs Aura on someone else's phone,
configures rules, and uses it to monitor or to restrict. Everything they would need is in the product
already — text reading, app blocking, a history log — except the ability to *see it from elsewhere*
and the ability to *hide*.

**What currently prevents it, and must keep preventing it:**

| Property | Status | Must not change |
|---|---|---|
| **No account, no login, no cloud** | `02-architecture.md` §3 — single device, no sync | Any account system makes remote configuration possible |
| **No text is stored** | `00-v1-scope.md` §C | A stored fragment log is a message archive readable by whoever holds the phone. **This is a second, independent argument against D-FP1 option (b).** |
| **No remote read of any kind** | v1 has no server | — |
| **Accountability-partner sharing is deferred** | `00-v1-scope.md` §B-7, Phase 5+ | **This is the feature that turns Aura into the threat.** When it is designed, it needs its own threat model, mutual consent, visible-to-both status, and unilateral revocation by the monitored party. Not a v1 problem; a v1 *decision* to not have the problem. |
| **Aura cannot hide** | The app icon exists; the keyboard appears in Settings; the strip glyph is visible | Never ship a "discreet mode", a renamed icon, or a hidden keyboard |
| **Aura can always be deleted** | Verified: with `.individual` FamilyControls authorization (not `.child`), *"the system removes any restrictions that prevent the user from bypassing parental controls so the user can delete an authorized app"* ([Apple](https://developer.apple.com/documentation/familycontrols/authorizationcenter)) | **Never request `.child` authorization.** It is what makes the difference between a self-control tool and a restraint. |
| **`Turn everything off` needs no password** | `ux-flows.md` §10.3 | Never add a PIN, a partner lock, or a "your accountability partner must approve this" gate. A lock on the exit is the whole mechanism of the abuse. |

**The affordance that prevents harm:** every one of the above is a *refusal*, and refusals are cheap
to keep and expensive to recover once traded. `00-v1-scope.md` §B-7's deferral of the accountability
partner should be re-read as a safety decision rather than a scope one.

**Documentation obligation:** Settings' `How to remove Aura` (`ux-flows.md` §10.4) must state that
turning off Full Access in iOS Settings stops everything immediately, even if the app will not open.
That sentence is written for exactly one reader.

---

## 11. What these cases have in common

Every case above is handled by one of five affordances. If a new case does not reduce to one of
these, it is genuinely new and needs design.

| # | Affordance | Cases |
|---|---|---|
| **A1** | **Suppress before scoring** — category, language, authorship, and crisis gates run above the classifier and return silence | §1.2, §2, §3, §4, §8, 9.8, 9.9 |
| **A2** | **The nudge is cosmetic** — never blocks, moves, sounds, buzzes, or delays | §1, 9.4, 9.16 |
| **A3** | **The pause is a consequence of continuing, not of the classifier** | §1, §5, §8 |
| **A4** | **Escape is immediate and unconditional; strictness is delayed** | §5, §7, §10 |
| **A5** | **Statelessness** — nothing stored means nothing to leak, inherit, or weaponise | §6, §8, §10, 9.5 |

**A1 does not exist in the codebase or in any planning document.** It is four cheap gates that
together prevent the majority of the harm in this file, and it should be built before the classifier
is tuned, not after — every hour spent improving a model that will fire on a Tagalog journal entry is
an hour spent on the wrong problem.

---

## 12. Decisions arising

| # | Decision | Options | Recommendation |
|---|---|---|---|
| **D-EDGE1** | The maximum pause duration (§5) | 1 h / 24 h / 3 days / 7 days | **24 hours for v1.** §A-4's "sane cap" is undefined; every case in this file scales with it. |
| **D-EDGE2** | Does the default app-exemption list ship on? (§4, §8) | on / off / prompt during onboarding | **On.** A writer or journaller who has to find the setting has already been nudged, and that is the nudge that loses them. |
| **D-EDGE3** | Does S3 (authorship gate) ship in v1? (§3) | yes / defer | **Yes.** It is one integer and it is the only defence against §3, which is the highest-harm case in the file after §1. |
| **D-EDGE4** | Is English-only detection stated in the App Store description? (§2) | yes / no | **Yes.** It is a 2.3.1 accuracy question as well as an ethical one. |
| **D-EDGE5** | Confirm `.individual`, never `.child`, FamilyControls authorization (§10) | — | **Individual only, and write it into the architecture doc as a safety constraint rather than an API choice.** |
| **D-EDGE6** | Does tapping a keyboard suggestion credit the S3 authorship ledger? (§3.1) | never / always / only for model-sourced candidates | **Only for model-sourced candidates**, crediting the full word length. A tap is a deliberate authorial act; crediting a *clipboard*-sourced candidate would reopen §3's quoted-abuse hole through a UI affordance. **Decided for when a strip is built — no suggestion strip exists on either platform today.** |
