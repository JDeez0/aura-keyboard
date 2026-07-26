# Aura — UX Flows (complete screen and state specification)

**Scope:** every screen and state in v1, specified closely enough to build from. Companion documents:
`design-system.md` (metrics, colour, motion), `content-and-voice.md` (every string),
`accessibility.md`, `failure-and-edge-cases.md`.

**Authority:** `planning/00-v1-scope.md` is the scope source of truth; `docs/claims-language.md` is
the copy source of truth. Where this document proposes something outside either, it says so and
files it as a decision.

**Status:** proposal. Founder decisions are collected in §12; nothing in §12 has been decided here.

---

## 1. The design problem, stated honestly

Three facts, all from the repo's own evidence, define what can be designed:

1. **The intervention's realistic effect is small.** Twitter's own RCT of the equivalent prompt —
   more data, zero friction, mandatory placement, no escape — produced **6% fewer offensive tweets**
   ([Katsaros et al., ICWSM 2022](https://arxiv.org/abs/2112.00773), via
   `docs/audits/product-critical-review.md` §2).
2. **Aura is wrong most times it fires.** At the project's own target false-positive rate,
   ~19 of 20 nudges are on messages the user had no problem with
   (`product-critical-review.md` §4b–4c). The measured rate is worse.
3. **The escape is one tap and Apple mandates it.** Every third-party keyboard must show a
   next-keyboard (globe) button. It sits beside the nudge and removes it instantly
   (`product-critical-review.md` §1).

**Therefore the product cannot be designed as "a correct nudge that the user complies with."** It has
to be designed as **an instrument the user aims at themselves, which occasionally goes off at the
wrong time, and which is still worth keeping in the drawer.** Four principles follow, and every
screen in this document is checkable against them:

| # | Principle | Consequence |
|---|---|---|
| **P1** | **The nudge is never the product.** The product is a decent keyboard plus a commitment the user made to themselves. | The keyboard must be good enough to keep on its own merits (`00-v1-scope.md` §A-0). Nothing in the nudge path may degrade typing. |
| **P2** | **Being wrong must be cheap.** A false fire costs one tap, zero screen movement, and under a second. | The nudge never changes layout, never covers a key, never requires reading, and always carries a one-tap correction that is also the veto on any consequence. |
| **P3** | **Aura reports its own error rate.** The user is told how often Aura spoke up and how often they said it was wrong. | Trust survives a bad classifier only if the product is the first to admit it. This is the single strongest lever available and it costs nothing to build. |
| **P4** | **Aura removes its own features rather than becoming wallpaper.** | The habituation ladder (§6) ends with rules turning themselves off. A silent Aura is a better product than an ignored one. |

**The mechanism that carries P2 and P4 is the nudge budget (§5.2).** It is the most important single
design decision in this document, because it is the only one that works no matter how bad the
classifier turns out to be.

---

## 2. Screen inventory

| # | Screen / state | Surface | §ref |
|---|---|---|---|
| O1 | Age attestation | Host app | 3.1 |
| O2 | What Aura is | Host app | 3.2 |
| O3 | Add the keyboard (Settings walkthrough) | Host app + iOS Settings | 3.3 |
| O4 | Keyboard handshake / "say hello" | Host app | 3.3.4 |
| O5 | The rest of it (Full Access) | Host app + iOS Settings | 3.4 |
| O6 | Pausing apps (Screen Time authorization) | Host app + system sheet | 3.5 |
| O7 | Your first rule | Host app | 4 |
| O8 | Done | Host app | 3.6 |
| K1 | Keyboard — normal | Keyboard | 5.1 |
| K2 | Keyboard — nudge, collapsed | Keyboard | 5.3 |
| K3 | Keyboard — nudge, expanded (breath) | Keyboard | 5.4 |
| K4 | Keyboard — correction acknowledged | Keyboard | 7.2 |
| K5 | Keyboard — no Full Access | Keyboard | 3.4.5 |
| K6 | Keyboard — Aura off / quiet hours | Keyboard | 10.2 |
| S1 | Pause notification | System | 8.2 |
| S2 | Shield screen | ShieldConfiguration ext | 8.3 |
| S3 | Ending a pause early | Host app | 8.6 |
| A1 | Home | Host app | 9.1 |
| A2 | The conversation | Host app | 8.5 |
| A3 | Moments (history) | Host app | 9.2 |
| A4 | A single moment | Host app | 9.3 |
| A5 | Corrections | Host app | 7.4 |
| A6 | Rules list | Host app | 10.1 |
| A7 | Rule editor | Host app | 4 |
| A8 | Settings | Host app | 10 |
| A9 | Turn everything off | Host app | 10.3 |
| A10 | Rule review (habituation) | Host app | 6.3 |
| X1 | Crisis floor card | Host app | `content-and-voice.md` §7K |

---

## 3. Onboarding

**Target: a working keyboard in under 4 minutes, and a working keyboard is not the same as a
finished setup.** Onboarding's job is to get the user to a state they will keep, not to collect
every permission.

### 3.0 The sequencing decision that everything else hangs on

`00-v1-scope.md` §G describes onboarding as: install keyboard → Full Access → Screen Time → first
rule. That is four permission cliffs in a row, and R5 (`planning/04-risk-register.md`) already
identifies Full Access as the biggest funnel drop in the product with **no empirical enable-rate
data anywhere** (`research/hurdles-deep-dive.md` H6).

**This document proposes a different order, and it is a real change to §G:**

```
O1 age  →  O2 what it is  →  O3 add keyboard  →  O4 handshake  →  O7 first rule (nudge-only)
                                                                        │
                                                                        ▼
                                                                     O8 done  ← THE USER IS FINISHED HERE
                                                                        │
                                        ┌───────────────────────────────┤
                                        ▼                               ▼
                              O5 Full Access                     O6 Screen Time
                          (offered, deferrable,              (offered when the user
                           re-offered contextually)           adds apps to a rule)
```

**Why:** a rule with zero apps and no Full Access still produces a real, working artefact — the user
has written down a commitment and Aura will show it to them (see §3.4.5 for what the keyboard can do
with Full Access off). That is a complete, if thin, product. Every permission after that is an
*upgrade the user chooses when they can see what it buys*, which is the only framing under which a
scary permission converts.

The cost of this order is that Aura's headline capability is off by default. **That is the correct
trade** given R5 and given that the alternative — a hard gate — converts a 40% drop into a 40%
uninstall. `04-risk-register.md` R5's own mitigation is "instrument the enable rate, redesign below
40%"; this design assumes the redesign and starts there.

> **Decision D-ONB1 (§12):** does Full Access become a hard gate if beta data shows deferred asks
> convert worse than an in-line ask? Instrument both from day one.

### 3.1 O1 — Age attestation

**Why it exists:** `00-v1-scope.md` locks v1 at 18+; `docs/compliance/app-store-review-readiness.md`
treats an under-18 user on an emotion-adjacent app as a COPPA and review problem.

**Screen:** full-bleed background per `design-system.md` §7. One line of copy, two buttons.

- Heading: `Aura is for adults.`
- Body: `You need to be 18 or over to use it.`
- Primary: `I'm 18 or over`
- Secondary (plain text, not destructive-red): `I'm not`

**Behaviour**
- Tapping `I'm 18 or over` writes `ageAttested: true` + timestamp to local storage. Never leaves the
  device. This is an attestation, not a verification, and the copy does not pretend otherwise.
- Tapping `I'm not` → a terminal screen: `Aura isn't ready for under-18s yet.` with no retry
  affordance on this launch. Re-attemptable on next cold launch (do not permanently brick the app on
  a mis-tap; do not make lying frictionless either).

**What this screen must not do**
- No date-of-birth picker. Collecting a DOB in a privacy-first app creates a data-minimisation
  liability under Guideline 5.1.1(iii) for no gain — an attestation and a DOB are equally easy to
  falsify. **Recommendation: attestation only.**
- No name, email, or account. v1 has no account (`02-architecture.md` §3 — single-device, no cloud).

> **Unverified:** Apple shipped a *Declared Age Range* API in the iOS 26 cycle that returns an age
> band without the app collecting a birthdate. If it exists and is available to a non-Kids-category
> app, it is strictly better than an attestation and should replace this screen. **Someone with a Mac
> must check `DeclaredAgeRange` in the current SDK.** Filed as an issue.

### 3.2 O2 — What Aura is

One screen. This is the only place the product explains itself, and it should be honest enough that
the wrong users leave here rather than after granting Full Access.

- Heading: `A keyboard that holds you to your own rules.`
- Three lines, each with the orb-mark bullet (`design-system.md` §8):
  - `You write a rule — like "pause when a message runs long."`
  - `Aura types normally, and speaks up when your rule matches.`
  - `Nothing you type leaves this phone. Ever.`
- One founder line (see `content-and-voice.md` §9 V4):
  `Built after too many messages written at 3am.`
- Primary: `Set it up`
- Text link: `What Aura can't do` → **O2b**

**O2b — "What Aura can't do."** A screen almost no product ships, and the highest-ROI screen in this
onboarding given P3.

- `Aura will get it wrong. Often.`
- `It reads the words, not you — so it will speak up on messages that were fine.`
- `Tap "Not this one" and it gets quieter. That's how it learns.`
- `It can't see who you're texting.`
- `It can't stop you. There's always a way past it, on purpose.`
- Button: `Fine by me`

**Justification:** expectation-setting is the only defence against a 19-in-20 false-positive rate.
A user who was told the tool is imprecise experiences a false fire as *the tool working as described*;
a user who was told it "understands what you're typing" experiences the same event as a broken
product. This screen costs one tap and buys the entire tolerance budget. Every string on it also
passes `claims-language.md` — it makes no efficacy claim in either direction.

### 3.3 O3 — Adding the keyboard

The iOS third-party keyboard install is a five-level Settings dive with no deep link. This is where
most keyboards lose people, and it must be treated as a guided task, not a link.

#### 3.3.1 The deep-link problem — state it plainly

`UIApplication.openSettingsURLString` opens **your app's own settings pane**, not the keyboard pane.
The `App-Prefs:root=General&path=Keyboard` scheme is private and is a documented rejection cause.
**There is no supported deep link to the keyboard list.** `04-risk-register.md` R5's mitigation
mentions "deep link into Settings" — that mitigation is weaker than it reads and should be corrected.

Consequence: the walkthrough must survive the user leaving the app with only their memory. Design
accordingly.

#### 3.3.2 The screen

A vertical list of **five steps**, each a row with a number, the exact Settings label in the exact
system phrasing, and a small replica of the row the user is looking for. Replicas, not screenshots —
screenshots of Apple UI age badly and are a review risk.

```
1   Settings              ⚙︎  (open the grey gear app)
2   General
3   Keyboard
4   Keyboards
5   Add New Keyboard…     →  then choose  Aura
```

This path is Apple-documented and **did not change in iOS 26** despite that release's Settings
reorganisation: *"Go to Settings > General > Keyboard. Tap Keyboards, then do any of the following:
**Add a keyboard:** Tap Add New Keyboard, then choose a keyboard from the list."*
([iPhone User Guide, iOS 26](https://support.apple.com/guide/iphone/add-or-change-keyboards-iph73b71eb/ios)).
Aura appears under a **Third-Party Keyboards** heading inside that list — name the heading in the
walkthrough copy, because it is the step users miss.

Below: `Then come back here. This screen will be waiting.`
Primary button: `Open Settings` (uses `openSettingsURLString`, which lands on Aura's own pane —
the copy must say so: `Settings will open on Aura's page. Tap "General" at the top left, then follow
the list above.`)

Secondary: `Show me` → **O3b**, a 12-second silent screen recording of the journey, looping, with a
scrub bar. Reduced-motion: replaced by five static frames with the same captions.

#### 3.3.3 Persistence across the app switch

- The onboarding step index is written to disk on every transition. Returning to Aura, cold or warm,
  restores O3 exactly, never restarts onboarding.
- On `willEnterForeground` from O3, the app checks the handshake state (§3.3.4) and advances
  automatically if the keyboard has been used. No "did you do it?" confirmation button — that screen
  is where people give up.
- A **Live Activity or Dynamic Island** presence during the Settings trip is tempting and should be
  considered. It is the only way to keep the instructions visible while the user is inside Settings.
  Filed as **decision D-ONB2** — it needs an entitlement review and adds a target.

#### 3.3.4 O4 — The handshake ("say hello")

**The problem, stated precisely.** Apple's *Configuring open access for a custom keyboard*:

> "This sandbox's default configuration disallows access to the network and **prevents writing to
> the containing app's shared group containers (reading is permitted)**."
> — [Apple](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)

So the channel is **one-way** without Full Access: the keyboard can *read* what the host app wrote,
but cannot *write* anything back. The host app therefore **cannot detect that the keyboard was
installed** by the obvious method. Every "we detected your keyboard" flow in the repo's planning
assumes a channel that does not exist at this point in onboarding.

*(That same sentence has a much larger consequence for the product — see §3.4.0.)*

**The channel that does exist:** `UITextDocumentProxy` reading and writing works without Full Access,
inside the current text field. So the two halves can talk *through a text field in the host app.*

Spec:

1. O4 shows a text field pre-filled with a token: `aura-hello-` + 6 random chars, regenerated per
   session, shown greyed.
2. Copy: `Tap the box, then press the globe key until you see Aura.`
3. When the Aura keyboard becomes active in any field, it reads `documentContextBeforeInput`. If the
   content matches `^aura-hello-[A-Za-z0-9]{6}$`, it deletes it and inserts `hello`.
4. The host app observes its own field changing to `hello`, and advances.
5. If nothing happens in 20 seconds, a quiet line appears: `Not seeing it? Step 5 is the one people
   miss — you have to tap "Add New Keyboard…" and then pick Aura from the list.`
6. Fallback after 60 seconds: a `Skip for now` link. Never trap.

**This handshake must be verified on a device** — it depends on `documentContextBeforeInput` being
readable without Full Access, which is the documented behaviour but is not verified in this repo.
Filed as an issue.

**Guardrail:** the token-match branch is the *only* circumstance in which the keyboard writes text it
was not asked to write. Hard-code the regex; never generalise it. (`app-store-review-readiness.md`
§1.1: "must not repurpose keys" — this is adjacent and should be in the review notes.)

### 3.4 O5 — Full Access

This is R5. Everything here is deliberate.

#### 3.4.0 ⚠️ What Full Access actually buys — a finding that may resize this whole section

`02-architecture.md` C2 states: *"iOS keyboard needs **Allow Full Access** to read typed text across
apps."* **Apple's documentation does not say that, and appears to contradict it.**

What Apple's [*Configuring open access*](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard)
page lists as available **without** Full Access:

> "Ability to perform all the normal duties expected of a basic keyboard · Access to a common words
> lexicon for autocorrect and text suggestion · Access to the text shortcuts list in Settings · No
> access to the file system apart from the keyboard's own sandbox container, and **read-only access
> to the containing app's shared containers** · No access to microphone and speaker · No ability to
> participate directly or indirectly in iCloud, Game Center, or In-App Purchase"

`UITextDocumentProxy` is not on the restricted list. If `documentContextBeforeInput` returns text
without Full Access — which the documentation implies and does not contradict anywhere — then:

| Aura capability | Needs Full Access? |
|---|---|
| Read what is being typed in the current field | **Apparently not** |
| Run the classifier on it | No — it runs in-process |
| Read the user's rules from the App Group | **No** — reading is permitted |
| Show the nudge (§5) | **No** |
| Write derived signals back to the host app | **Yes** — writing is blocked |
| Therefore: pauses, moments history, corrections log, habituation counters | **Yes** |
| Network | Yes — and Aura uses none |

**If this is right, R5's funnel cliff applies only to the shield-and-history half of the product, and
the real-time nudge — the thing users are being asked to grant a keylogger permission for — works
without it.** That would change the onboarding order, the copy in §3.4.2, the offline keyboard spec
in §3.4.5, and arguably the scope doc.

**This is a P0 research question and it cannot be resolved from Linux.** It needs one hour on a
device: build the keyboard, turn Full Access off, log
`textDocumentProxy.documentContextBeforeInput`, and see whether text comes back. **Nothing in this
document should be built against C2 until that test is run.** Filed as an issue.

The rest of §3.4 assumes the conservative case (C2 is right and Full Access is needed for content
analysis). If the test comes back the other way, §3.4 becomes an optional upgrade prompt shown at
the moment the user first adds apps to a rule, and the product gets materially easier to adopt.

#### 3.4.1 What Apple shows and why the copy must precede it

When the user flips *Allow Full Access*, iOS presents a confirmation alert. The wording reported
consistently from iOS 8 through sources updated in 2026 is:

> "Full Access allows the developer of this keyboard to transmit anything you type, including things
> you have previously typed with this keyboard. This could include sensitive information such as your
> credit card number or street address."

*(Apple does not publish this string. Sourced from
[Ask Different 145696](https://apple.stackexchange.com/questions/145696/) and
[Softonic, 2014](https://en.softonic.com/articles/why-does-a-keyboard-app-need-full-access-to-my-iphone);
Microsoft's SwiftKey support page acknowledges it as "Apple's warning message". **No iOS 18- or
26-era screenshot-sourced confirmation was found, and casing and the second sentence vary between
sources. Screenshot it on a current device before finalising the copy that answers it.** There is
also a separate explanatory footer under the toggle whose current text could not be confirmed.)*

It is a strong warning and it is correct to be strong.

`app-store-review-readiness.md` §checklist explicitly says: **do not screenshot the alert and do not
mirror its wording.** So Aura cannot pre-empt by quoting. It must pre-empt by *answering* — which is
why the copy below tracks the alert's three claims (transmit / anything you type / previously typed)
sentence by sentence without reproducing any of its phrasing.

**Sequencing rule: the honest, specific answer must be read before the alarming, generic question is
asked.** A user who reads Aura's explanation after Apple's alert is doing damage control on a
decision they already emotionally made.

#### 3.4.2 The screen, word for word

> **Heading**
> `The next screen has a warning on it.`
>
> **Body**
> `iOS will tell you this keyboard could send everything you type to whoever made it. That warning
> is on every third-party keyboard, and it's there for a good reason.`
>
> `Here's what Aura actually does.`
>
> `Your words stay in memory for a few seconds while Aura checks them against your rules, then
> they're gone. They are never written to disk. They are never sent anywhere. Aura has no server to
> send them to.`
>
> `Aura asks for one thing this unlocks: a shared folder between the keyboard and this app, so the
> keyboard can read your rules. It does not use the network, your contacts, your photos, or your
> location.`
>
> `You can turn this off in Settings whenever you want, and Aura keeps typing.`
>
> **Primary** `Show me the switch`
> **Secondary** `Not now`
> **Text link** `How to check I'm telling the truth` → O5b

**Sentence-by-sentence justification**, since this copy is load-bearing:

| Sentence | Job | Why this phrasing |
|---|---|---|
| "The next screen has a warning on it." | Removes surprise. | Surprise is what converts caution into refusal. Naming the warning first makes Aura the guide rather than the suspect. |
| "iOS will tell you this keyboard could send everything you type…" | Paraphrases without mirroring. | Satisfies the no-mirroring constraint while making it clear Aura knows exactly what is coming. Paraphrase, not quote. |
| "That warning is on every third-party keyboard" | De-personalises. | It is a category warning, not a finding about Aura. True, checkable, and defuses "why does *this* app need it." |
| "and it's there for a good reason." | Concedes. | Refusing to argue with the warning is the whole trust move. A product that says "don't worry about it" is the product the warning is about. |
| "Your words stay in memory for a few seconds… then they're gone." | The claim. | Mechanism, not reassurance. Matches `02-architecture.md` §3.1 exactly, so it is a true statement about the code, auditable in review. |
| "They are never written to disk. They are never sent anywhere." | Two absolutes. | Short declaratives, no hedging. These are the only absolute claims in the product and they must be architecturally true (`00-v1-scope.md` §C). |
| "Aura has no server to send them to." | The verifiable one. | This is the sentence that does the most work, because it is falsifiable and a sceptical user can check it. |
| "Aura asks for one thing this unlocks: a shared folder…" | Data minimisation, stated. | Directly answers "why do you need the scary permission" with the smallest true answer. Also pre-writes the App Review note (`app-store-review-readiness.md` §1.2). |
| "It does not use the network, your contacts, your photos, or your location." | Enumerated denial. | Full Access unlocks all of these. Naming each and denying it is more convincing than a general assurance, and it is a commitment engineering must keep. |
| "You can turn this off in Settings whenever you want, and Aura keeps typing." | The exit. | Reversibility is the strongest single predictor of granting a permission. The second clause is the important one: it says the product survives the decision. |
| "Show me the switch" (not "Allow" / "Continue") | Honest button. | Aura cannot grant the permission; the button opens Settings. A button labelled "Allow" that opens Settings is a small lie at the exact moment trust is being negotiated. |
| "Not now" (not "Skip" / "Maybe later") | Neutral defer. | "Skip" implies the user is skipping something they should do. "Not now" is a schedule, not a failure, and it is honest — Aura *will* ask again (§3.4.4). |

**O5b — "How to check I'm telling the truth."** Not decoration; it is the substantiation for the only
claims Aura makes.
- `Turn on Airplane Mode and use Aura. Everything still works.`
- `Aura's keyboard is open source. Here's the file that handles what you type: [link]`
  *(depends on `02-architecture.md` §3.5's "open-source the keyboard inference path" — if that
  decision is not taken, delete this line rather than soften it.)*
- `Settings → Privacy & Security → App Privacy Report will show you every connection Aura makes.`

The last line is the strongest and costs nothing: it points the user at Apple's own instrumentation.

#### 3.4.3 The Settings walkthrough (second dive)

Same pattern as §3.3.2, four steps: `Settings → General → Keyboard → Keyboards → Aura → Allow Full
Access`. Identical replica-row treatment. The last row shows a toggle.

Detection on return is now trivial: with Full Access on, the keyboard writes to the App Group on next
launch. Advance automatically.

#### 3.4.4 If the user says "Not now"

- Onboarding continues to O7. **No dark pattern, no red badge, no "your setup is incomplete."**
- Aura re-offers Full Access at exactly **three** moments, and never otherwise:
  1. **On the fourth day of use**, once, as a card on A1: `Aura's been typing for you. Want it to
     start watching for your rules too?`
  2. **When the user creates a second rule** — a one-line inline note in the rule editor:
     `Rules only run with Full Access on.` with a `Turn it on` link.
  3. **When the user taps a rule that has never fired** and Full Access is off.
- After a third decline, Aura stops asking permanently and moves the option into Settings. Log
  `fullAccessDeclinedFinal`.

**Justification:** repeated asking is the standard growth pattern and it is the wrong one here. The
product's entire pitch is that it does not take liberties with you. An app that nags for the
keylogger permission has contradicted its own copy.

#### 3.4.5 K5 — What the keyboard is with Full Access off

**Required by `00-v1-scope.md` §A-0 and by Apple.** Must be a real keyboard, not a wall.

- Full QWERTY, numbers, symbols, emoji key, globe key, dictation passthrough, autocorrect from the
  bundled lexicon, caps behaviour, long-press accents. Indistinguishable from a competent keyboard.
- **One** persistent affordance: the suggestion strip's leftmost slot carries the orb-mark. Tapping
  it swaps the strip, for 3 seconds, to `state.nofullaccess` — *"Aura types. It isn't reading
  anything."* — and then returns. It does **not** open the host app (`app-store-review-readiness.md`
  §1.1: a keyboard must not launch other apps besides Settings).
- Nothing else. No banner, no badge, no periodic prompt, no "unlock" language. The offline keyboard
  is a product, not a trailer.

### 3.5 O6 — Screen Time authorization

**Deferred until the user actually adds apps to a rule** (§4.4). Asking for Screen Time before the
user has expressed any desire to pause an app is asking for a powerful permission to do nothing.

- Pre-prompt screen, shown once, immediately before the system sheet:
  - `To pause apps, Aura needs Screen Time access.`
  - `This is Apple's own system. Aura can only pause the apps you pick, and only for as long as you
    set.`
  - `Aura can't see what you do in those apps.`
  - Primary: `Continue` → `AuthorizationCenter.shared.requestAuthorization(for: .individual)`
  - Secondary: `Skip — just nudge me`
- On denial: the rule saves as **nudge-only**, with an inline row: `This rule can nudge but can't
  pause apps.` and a `Fix this` link that shows the Settings path. Never blocks saving the rule.
- On success: proceed directly to `FamilyActivityPicker`.

**What the system actually does**, per WWDC22 *What's new in Screen Time API*: the first
`requestAuthorization(for: .individual)` shows an alert with an **Allow** button, and *"tapping on
Allow will then prompt the user to authenticate with Face ID, Touch ID, or device passcode."*
Subsequent calls succeed silently.
([Apple](https://developer.apple.com/documentation/familycontrols/authorizationcenter) ·
[WWDC22 110336](https://developer.apple.com/videos/play/wwdc2022/110336/))
**The verbatim alert title and body are not published anywhere and could not be found. Do not write
copy that quotes them — screenshot on a device first.**

**Three things that must be designed for, not discovered:**
- The **FamilyControls entitlement is Apple-granted and manually reviewed**, with documented
  multi-week silences (`docs/audits/competitive-landscape.md` §A.4). Until it lands, every build
  behaves as if the user declined. **The nudge-only path is therefore not a fallback, it is the
  default path during most of development,** and it must be a complete experience on its own.
- Apple says *"Always request authorization when your app first launches."* **This design does not,
  and the deviation is deliberate** (§3.5's opening paragraph). Note it in the App Review notes so it
  does not read as a bug.
- The revocation path is a real screen users will find: **Settings → Screen Time → Apps with Screen
  Time Access → Aura**, or **Settings → Apps → Aura → Screen Time Restrictions** (WWDC22, ibid.).
  `authorizationStatus` can therefore change without Aura being open — **A1 must re-check it on every
  foreground and degrade rules to nudge-only silently rather than erroring.** Failure copy must not
  blame the user: `iOS wouldn't let that through. It usually means Screen Time isn't switched on in
  Settings.`
- Useful for `10.3`: with `.individual` (unlike `.child`), *"the system removes any restrictions that
  prevent the user from bypassing parental controls so the user can delete an authorized app"* —
  i.e. **Aura can always be deleted.** Say so in onboarding; it is a trust asset.

### 3.6 O8 — Done

- `That's it.`
- A one-sentence summary of the rule they wrote, in their words.
- `Aura can speak up at most 3 times a day. You can change that.` — **the budget promise (§5.2),
  made explicit at the first opportunity.** This is a contract, and stating it here is what makes it
  worth honouring.
- Primary: `Start typing`
- No confetti, no checkmark animation, no celebration. `content-and-voice.md` §3.2 forbids
  congratulation, and a celebratory finish sets an expectation of a rewarding product.

---

## 4. First-rule creation

**The differentiator (`00-v1-scope.md` §G) and the hardest UX problem in the app.** A stressed,
non-technical adult must produce a working rule in under three minutes without being asked a single
question about themselves.

### 4.1 The form: one sentence with blanks

Directly descended from the reference image's `If ______, then ______` panel
(`docs/onboarding-screen-visual-design.md`). The rule is a sentence, not a form:

```
        When   [ a message runs long        ▾ ]

        pause  [ pick apps                  ▾ ]

        for    [ 15 minutes                 ▾ ]

        and say  [ "you said you'd sleep on it" ]      ← optional
```

Each blank is a tappable slot rendered as an underlined gap, filled with the chosen value. Empty
slots show a hint in `subduedForeground`. The sentence is always grammatical and always readable
aloud — which is also what makes it announce correctly under VoiceOver (`accessibility.md` §3).

**Word choice:** "When", not "Trigger" (`content-and-voice.md` §5). "Pause", not "block" or "lock."

### 4.2 Slot 1 — When

A sheet with five options and no free-text field on first run:

| Option | Underlying rule |
|---|---|
| `a message runs long` | length threshold only. **No classifier.** |
| `a message gets heated` | classifier, high threshold |
| `it's late and I'm typing a lot` | length + hour window (22:00–05:00, editable) |
| `I'm typing in a certain app` | app-context only |
| `something else` | free text, ≤ 60 chars — **stored as the nudge label, matched by the closest available rule.** |

**`a message runs long` is the default and is listed first, deliberately.** It uses no classifier at
all, so its false-positive rate is exactly what the user set it to. It is the only rule in v1 that
is *guaranteed* not to misfire, it is the founder's actual problem
(`research/original-deck.md`: "uncontrollably lengthy… text messages"), and it gives every user a
working, trustworthy rule on day one regardless of how the classifier turns out. Given §1's premise,
**a length rule may be the most valuable thing in v1.**

`something else` is honest about its limits: choosing it shows `Aura will use its best guess for
this one, and it will get it wrong sometimes.` The user's text becomes the nudge string (rung 1 of
`content-and-voice.md` §4), which is the whole point — Aura says *their* words back.

Picking `a message runs long` reveals one inline stepper: `after [300] words` with presets 150 / 300
/ 500. Default 300. No slider — a slider implies precision that does not exist.

**What this sheet must not contain:** any question about the user. No "what do you struggle with,"
no mood check, no severity scale, no "tell us about yourself." Every one of those is an interrogation
and several are `claims-language.md` §4.4 violations on their own.

### 4.3 Slot 3 — For (specified before slot 2, because it is the safer default)

Wheel with five stops: `5 minutes · 15 minutes · 30 minutes · 1 hour · until 7am`.
Default **15 minutes**.

- The wheel's stops are fixed. Arbitrary durations are available only in the rule editor (A7), behind
  a `More` row, and are subject to §4.6.
- `until 7am` is the only overnight option and shows a subline: `Ends at 7am. You can end it sooner.`

**Why a short default:** `00-v1-scope.md` §A-4 permits "minutes to days." A 3-day lockout chosen in a
calm moment is regretted in a bad one and is the source of the worst failure in the product
(`failure-and-edge-cases.md` §7). A 15-minute default is well inside the delayed-intervention band
that `02-architecture.md`'s addendum cites one sec's evidence for, and it makes the first experience
of a pause survivable.

### 4.4 Slot 2 — Pause (apps)

- Tapping it, with no Screen Time authorization yet, runs §3.5 first.
- Then `FamilyActivityPicker` — Apple's sheet, unmodifiable. Precede it with one line:
  `Pick one or two. You can change this later.`
- **Selection is optional.** A rule with zero apps is valid and is labelled in the sentence as
  `nothing (just nudge me)`.
- **Critical-app exemption is enforced, not advised.** Phone, FaceTime, Messages*, Maps, Settings,
  Health, Wallet, and the user's own editable list cannot be added. If the picker returns any of
  them, they are silently dropped and a line appears: `Some apps can't be paused. Phone and Maps
  always stay open.` (`00-v1-scope.md` §A-4.)
  - *\*Messages is contentious — it is both the most common danger app and a genuine emergency
    channel. **Decision D-RULE1 (§12).** Recommendation: allow Messages to be paused, but the shield
    screen's "It's an emergency" path (§10.4) lifts it in one tap with no delay.*

### 4.5 Slot 4 — And say (optional)

- Free text, ≤ 40 characters, live-counted.
- Pre-filled with a suggestion derived from slot 1, editable, and **skippable with one tap**
  (`Use Aura's words`).
- Placeholder: `in your own words`.
- **This is the single highest-value optional field in the product** (`content-and-voice.md` §0 and
  §4 rung 1) and it is also the one most likely to be skipped by a hurried user. It is placed last so
  that skipping it still yields a complete rule.
- Live validation against the `content-and-voice.md` §3 denylist? **No.** The user may write whatever
  they like to themselves; it is their text, shown only to them, and censoring it would be both
  patronising and a claim that Aura is assessing it. It is excluded from the model prompt for the
  same reason it is excluded from CI: it is user content, not Aura's speech. *(Confirm with counsel —
  a user-authored string that Aura renders is arguably still Aura's UI. Flagged in §12.)*

### 4.6 Cooling-off on strict rules

**Rules that increase strictness take effect after a delay. Rules that decrease strictness take
effect at the end of the current session.**

| Change | When it applies |
|---|---|
| New rule, duration ≤ 1 hour | Immediately |
| New rule, duration > 1 hour | After **24 hours**, shown as `Starts tomorrow at {time}` |
| Raising a duration above 1 hour | After 24 hours |
| Lowering a duration, loosening a threshold, removing apps | **At the end of the current pause**, or immediately if no pause is active |
| Deleting a rule | Immediately |
| Turning Aura off entirely | Immediately (§10.3) |

**Why the asymmetry:** a commitment device that can be set in a heated moment is a weapon. A
commitment device that cannot be escaped is a trap. Delaying strictness prevents the first; allowing
loosening (but not mid-pause, so it cannot be used as a back door) and always allowing the explicit
"End the pause" (§8.6) prevents the second. The user always has an exit; they just have to use the
front door, which is logged and visible, rather than quietly editing the rule.

### 4.7 Time budget

| Step | Target | Taps |
|---|---|---|
| Slot 1 (When) | 25 s | 2–3 |
| Slot 3 (For) | 10 s | 2 |
| Slot 2 (Apps) — incl. Screen Time prompt | 60 s | 4–6 |
| Slot 4 (Say) | 30 s or skipped | 1–10 |
| Name + save | 15 s | 2 |
| **Total** | **≈ 2:20** | **11–23** |

If Screen Time is skipped, total is **≈ 1:10**. Instrument the real distribution; if p75 exceeds
3 minutes, cut slot 4 from first-run entirely.

---

## 5. The in-keyboard nudge

The only real-time surface Aura owns, the surface where it is usually wrong, and the surface with a
one-tap escape mandated by Apple sitting next to it.

### 5.1 K1 — The normal keyboard

Metrics in `design-system.md` §5. Relevant here: the keyboard is a **216 pt** key area (224 on
Plus/Max) plus a **48 pt suggestion strip**. In normal operation the strip holds three autocorrect
candidates. **The strip is the nudge's home.**

> ⚠️ **A review risk nobody in the repo has flagged.** Apple's HIG for virtual keyboards says:
> *"Avoid displaying help content within the keyboard itself."*
> ([HIG › Virtual keyboards](https://developer.apple.com/design/human-interface-guidelines/virtual-keyboards))
> Aura's entire real-time product is content inside the keyboard. The defensible framing — and it
> should be written into the App Review notes next to RJ-1 — is that the nudge is **not** help
> content or a tutorial: it is a function of the keyboard that the user configured and switched on,
> in the same category as an autocorrect suggestion. Everything that genuinely *is* help content —
> the install walkthrough, the Full Access explanation, the "what Aura can't do" screen — lives in
> the host app, which is what the same HIG section prescribes.

### 5.2 The nudge budget — the central mechanic

Before any nudge renders, it must pass the budget. This is a hard gate in the keyboard process, above
the classifier, and it is not a preference.

| Limit | Value | Rationale |
|---|---|---|
| Per rolling 24 h | **3** | At the plan's own target FPR the classifier would fire ~4/day and at the measured rate ~14/day (`product-critical-review.md` §4c). A cap of 3 makes the worst case indistinguishable from the best case *from the user's side*, which is the only thing that matters for retention. |
| Minimum gap | **20 minutes** | Prevents a single bad evening from consuming the day's budget in one thread. |
| Per composition session | **1** | A "session" starts on `textWillChange` into a new document. One nudge per message. Aura never argues. |
| Per rule per day | **2** | Stops one badly-tuned rule from owning the whole budget. |
| Never during | first 60 s after app launch; while a pause is active; in a field that is secure, a password, a URL, a search, a phone number, or an OTP; in an app on the exempt list; when the device is in a call | Each is a context where an interruption is either impossible, useless, or actively harmful. |

**Adaptive tightening.** Let *d* = number of the last 5 nudges dismissed within 2 seconds with no
engagement.

| *d* | Daily budget |
|---|---|
| 0–1 | 3 |
| 2–3 | 2 |
| 4 | 1 |
| 5 | 1, and the habituation ladder (§6) advances |

**Adaptive loosening** requires an explicit positive signal — the user completing a breath, editing
the message after a nudge, or marking a moment as `That was right` (§9.3). Time alone never restores
budget. A user who ignores Aura for a week and then does nothing different should not be re-interrupted
three times a day on Monday.

**The budget is user-visible and user-editable** in Settings (§10.2), with a floor of 1 and a ceiling
of 5. It is stated at O8. **A cap the user was promised and can verify is a different product from a
cap they discover.**

### 5.3 K2 — The nudge, collapsed

**The single most important constraint: the collapsed nudge changes nothing about the layout.**
It occupies the suggestion strip that was already there. No height change, no key moves, no content
in the host app shifts. Cost of being wrong: the user loses their autocorrect suggestions for a few
seconds.

**Composition**

```
┌──────────────────────────────────────────────────────────┐
│ ◍  your rule text, one line, truncating…            ⊘   │   ← strip, same height as candidate bar
├──────────────────────────────────────────────────────────┤
│  q  w  e  r  t  y  u  i  o  p                            │
│   a  s  d  f  g  h  j  k  l                              │
│  ⇧   z  x  c  v  b  n  m   ⌫                             │
│ 123  🌐  [        space        ]  return                 │   ← globe key untouched
└──────────────────────────────────────────────────────────┘
```

- **Left:** the orb-mark, 20pt, `subduedForeground`. Not animated. Tapping it expands (§5.4).
- **Centre:** one line of text. Rung 1 (the user's rule) if available, else rung 2
  (`content-and-voice.md` §7A/B). Truncates with a tail ellipsis at the string level — this is the
  one permitted ellipsis, because it is a truncation glyph and not punctuation.
- **Right:** `⊘` `Not this one`. 44×44pt hit target, glyph only, 20pt. **The only control.**
- Tapping the centre text also expands.
- Background: `cardBackground` at 100%. Not translucent — translucency over a moving host app is
  unreadable and reads as an alert overlay.

**Timing**
- Appears: cross-fade, `opacity 0→1 over 260 ms`, `easeOut`. Suggestions cross-fade out over the same
  260 ms. **No slide, no scale, no bounce, no haptic.** (`design-system.md` §9.)
- Persists until the first of: user taps `⊘`; user expands it; **8 seconds** elapse; **25 further
  characters** are typed; the field loses focus; a key that submits (return/send) is pressed.
- Disappears: cross-fade `opacity 1→0 over 200 ms`, `easeInOut`. Suggestions return.
- **On the send/return key: the nudge dismisses and the send proceeds. Aura never intercepts a
  send.** There is no "are you sure" and there is no delay. (`00-v1-scope.md` §A-0: never hard-block
  typing; §C: no trapping the user.)

**What the collapsed nudge must never do**

| Never | Why |
|---|---|
| Block, delay, swallow, or modify a keystroke | §A-0, and it is the fastest uninstall in the product |
| Cover, shrink, move, or disable any key | P2; also `app-store-review-readiness.md` §1.1 "must not repurpose keys" |
| Sit anywhere near the globe key | It would read as competing with the escape, which is both futile and hostile |
| Change the keyboard's height | Any layout shift makes a false positive expensive |
| Play a sound or fire a haptic | An interruption the user did not ask for, in a moment of arousal, delivered through the body |
| Use the word "you" about a state, or any word in `content-and-voice.md` §3 | — |
| Show a score, a percentage, a bar, a colour-coded severity, or a face | `claims-language.md` §4.4; and an anthropomorphic mark that is wrong 19 times in 20 becomes a character the user resents |
| Appear more than once per message | Arguing |
| Appear at all when the classifier merely crossed threshold without passing §5.2 | The budget is the gate, not the model |

### 5.4 K3 — The nudge, expanded (breath)

Reached only by an explicit tap on the strip. **Never automatic.**

- The inputView height grows by **+96 pt** (arithmetic in `design-system.md` §6), animated over
  **320 ms, `easeInOut`**, via an Auto Layout height constraint at priority **999** — not
  `.required`, which collides with `UIView-Encapsulated-Layout-Height`. All keys remain
  visible, in place, and fully functional. The host app's content scrolls up as it would for any
  keyboard height change.
- Content:
  - Rule text, up to 2 lines, `body`.
  - A breath ring, 56pt diameter, 3pt stroke, sweeping clockwise from 12 o'clock over the chosen
    duration. Centre shows integer seconds remaining. **Stroke sweep only — no pulse, no scale, no
    colour change, no particle.** (`design-system.md` §9.2.)
  - Two text buttons, equal weight, side by side: `Keep typing` · `Not this one`.
- Duration: **15 s default**; user-settable 5 / 15 / 30 in Settings. Not 60 — 60 seconds of enforced
  waiting on a possibly-false alarm is a wall.
- **Typing during the breath is permitted and does not cancel it.** The ring keeps going. Aura does
  not require attention; it offers a place to put it.
- On completion: the ring completes, `breath.done` shows for 800 ms, the card collapses to the strip
  and then away. **Nothing else happens. No praise, no logging visible to the user, no follow-up.**
- Collapse: reverse of expansion, 320 ms.

**The expanded card also must never** auto-send, auto-clear, auto-save, or in any way touch the
user's draft.

### 5.5 The globe key, addressed directly

`product-critical-review.md` §1 makes this the finding that should change the product. One platform
detail sharpens it further, and it is worse than the review assumed:

> "On iPhones with Face ID, iOS automatically shows the globe icon **below your keyboard view** and
> sets [`needsInputModeSwitchKey`] to `false`, indicating that you shouldn't show your button."
> — [Creating a custom keyboard](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard)

**On every modern iPhone the globe key is not Aura's key at all.** It sits in a system-drawn dock row
outside Aura's view, next to dictation. Aura cannot style it, move it, delay it, or attach a handler
to it — and cannot directly observe that it was pressed.

**Design response: stop treating it as an escape and start treating it as a signal you can only
infer.**

- **Nothing about the globe key changes when a nudge is showing.** Nothing *can*. This is settled by
  the platform, not by taste, and any workaround (a competing affordance, a delay, a "wait" state) is
  both a guideline violation and the controlling behaviour the reactance literature says backfires.
- **Escape is measured by inference, not by event.** If Aura's input view disappears within 3 s of a
  nudge rendering, with no `Not this one` tap and no send, record `escape`. This conflates
  globe-switch, dictation, and dismissing the keyboard entirely — all three are the same behaviour
  for Aura's purposes ("the user removed the nudge without engaging"), so the conflation is
  acceptable. **It must be documented as an approximation and never reported as a globe-key rate.**
- `escape` counts double toward §5.2's adaptive tightening and §6's habituation ladder, because it
  cost the user their keyboard.
- The escape rate at week 1 vs week 4 is the **primary beta metric** (`product-critical-review.md`
  §1: "beta data showing users don't globe-key away during a fired nudge… should be a Phase-1 gate
  metric. Right now it isn't one."). §11 makes it one.
- **On SE-class and Touch ID devices Aura does draw the key**, when `needsInputModeSwitchKey` is
  `true`. Wire it to `handleInputModeList(from:with:)`, not `advanceToNextInputMode()` — the former
  gives the long-press keyboard picker for free, which is what users expect. Place it bottom-left,
  where the system puts it.

---

## 6. Habituation

`product-critical-review.md` §2b: compliance with repeated warnings decays sharply with exposure, and
this is not in the plan at all. It is now.

### 6.1 The counters

Per rule, persisted in the App Group:

- `shown` — nudges rendered
- `ignoredStreak` — consecutive nudges ending in dismissal, escape, or timeout with no engagement
- `corrected` — `Not this one` taps
- `engaged` — expansions, completed breaths, post-nudge edits, `That was right` marks

`engaged` resets `ignoredStreak` to 0. Nothing else does.

### 6.2 The ladder

| `ignoredStreak` | What changes | User-visible? |
|---|---|---|
| 1–4 | Nothing | — |
| **5** | The nudge **steps down**: the strip shows only the orb-mark and the rule's first three words, in `subduedForeground`, at 60% opacity. No `⊘` glyph — tapping anywhere dismisses. Duration 5 s not 8 s. | Silently. `habit.stepdown.line`. |
| **10** | This rule's daily budget drops to **1**. A card appears on A1 (§6.3). | Yes — A10. |
| **15** | This rule stops firing in the app where it has been ignored most. | A line on A10. |
| **20** | **The rule turns itself off.** A notification and a persistent A1 card: `"{rule}" is off. You can switch it back on any time.` | Yes. |

**The rule does not delete itself and its history is kept.** Turning it back on is one tap and
restores everything.

**Why 20 and why off, not quieter:** a rule that has been waved away twenty consecutive times is not
a tuning problem, it is a rule the user does not actually want. Keeping it alive at reduced volume
converts Aura into background noise, which is P4's failure state. Turning it off is a product that
noticed. It is also the only honest response available to a tool that cannot tell whether it was
wrong or merely unwelcome — and the two have the same remedy.

### 6.3 A10 — Rule review

Triggered at `ignoredStreak` 10 and again at 15. A card on A1, dismissible, non-badged.

- Title: `habit.review.title` — *One of your rules isn't earning its place*
- Body: `habit.review.body` — *"{rule}" has spoken up {n} times. You kept typing every time.*
- Three buttons, equal weight, no default: `Make it rarer` · `Turn it off` · `Leave it as it is`
  - `Make it rarer` → raises the rule's threshold one notch and resets `ignoredStreak`.
  - `Turn it off` → immediate, no confirm.
  - `Leave it as it is` → resets `ignoredStreak` to 0 and suppresses A10 for this rule for 14 days.

**No judgement, no statistics beyond the count, no "you've been ignoring Aura."** The subject of
every sentence is the rule.

---

## 7. False-positive recovery

**Given §1, this is the most-used flow in the product.** It is specified as a primary path.

### 7.1 What "wrong" means here

Aura cannot distinguish *the classifier misread this text* from *the classifier read it correctly and
the user does not want to be interrupted*. **It should not try.** Both have the same user intent —
"not this" — and the same correct remedy — fire less here. Any UI that asks the user to diagnose
Aura's failure is an interrogation and will be skipped.

**Therefore: one control, one meaning, no follow-up question.**

### 7.2 K4 — The in-keyboard correction

1. User taps `⊘` on the collapsed card, or `Not this one` on the expanded one.
2. **Immediately** (no animation delay), the strip cross-fades over **180 ms** to `correct.ack` —
   *"Noted."* — centred, `subduedForeground`.
3. After **1,200 ms**, cross-fades over 180 ms back to autocorrect suggestions.
4. If the card was expanded, it collapses over 320 ms concurrently with step 2.
5. **Total cost to the user: one tap, 1.4 s, zero layout movement, zero decisions.**

No haptic. No sound. No "thanks." No "want to tell us why?" No undo (the correction is a threshold
nudge, not a destructive act; an undo affordance would cost more attention than the thing it undoes).

### 7.3 What the correction actually does

Recorded, in the App Group, **with no text**:

```
{ ts, rule_id, score, buffer_length, app_category_bucket, hour_bucket, verdict: "wrong" | "escape" }
```

`app_category_bucket` is a coarse bucket (messaging / social / mail / notes / search / other), not a
bundle ID, because a bundle ID plus a timestamp plus a score is a behavioural profile and the
architecture's privacy posture (`02-architecture.md` §3.2) should not acquire one by accident.
*(`AuraSignal` in `AuraKeyboardController.swift` currently carries `appBundleID` — flagged in §13.)*

**Effect, in order of immediacy:**

| When | Effect |
|---|---|
| Immediately | `threshold[rule, app_bucket, hour_bucket] += δ` where **δ = 0.04**, capped at +0.20 total. Held in the App Group; the keyboard reads it on next sample. |
| Immediately | `ignoredStreak += 1` (a correction is not engagement) |
| 2nd correction, same rule, same session | The strip offers `correct.offer.mute` — *"Quiet for an hour?"* — as a single tappable line for 3 s. One tap mutes the rule everywhere for 60 minutes. |
| 3rd correction, same rule, same app, within 24 h | The rule auto-mutes in that app for 24 h. A line appears on A1. |
| Weekly | The threshold offsets decay by 20% toward zero, so a bad week does not permanently deafen a rule the user still wants. |

**δ = 0.04 with a +0.20 cap is a starting value, not a finding.** It should be tuned against the real
FPR the validation sprint produces (`product-critical-review.md` §8b). What matters structurally is
that (a) the effect is immediate and local, (b) it is bounded, and (c) it decays.

### 7.4 A5 — Corrections (host app)

The screen that makes P3 real.

- A reverse-chronological list. Each row, one line:
  `Tue 11:04 PM · Messages · you said this wasn't one`
- Grouped by rule, with a header per rule: `"pause when a message runs long" — 5 of 7 were wrong`
- Two actions per rule group: `Make this rarer` · `It's fine as it is`
- **No text is shown, because none is stored.** A short line explains that, once, at the top:
  `Aura doesn't keep what you typed, so these are just times and places. You'll know which ones they
  were.`

**The honest limitation, stated:** without the text, Aura can only learn *when and where* to be
quieter, never *what* it misread. That is a real ceiling on how good this loop can get, and it is a
direct consequence of `00-v1-scope.md` §C's no-persistence anti-goal.

> **Decision D-FP1 (§12) — the sharpest privacy/utility trade in the product.** Options:
> **(a)** As specified: no text, threshold-only learning. Privacy posture intact, learning capped.
> **(b)** Per-correction opt-in: tapping `Not this one` a second time offers *"Keep this one so I can
> learn from it?"* — storing the fragment locally, in the host app, visible only to the user,
> deletable, auto-expiring at 14 days, never uploaded, default off, with a global switch that is off
> by default.
> **(c)** Full local correction log, opt-in at onboarding.
> **Recommendation: (a) for v1, and design (b) so it can be added.** §C's "no persistence of raw
> typed text. Anywhere." is stated as structural and is the marketing claim in §3.4.2's copy
> ("never written to disk"). Softening it in v1 costs the one claim the product can actually prove.
> Revisit once there is evidence the threshold-only loop is insufficient.

### 7.5 The correction as veto

**A `Not this one` tap within the nudge window cancels any pause that rule would have applied**
(§8.1). This is the single mechanism that keeps a false positive from having a consequence, and it is
why the correction control must be present on the collapsed card, not one level down.

---

## 8. Intervention aftermath

### 8.1 When a pause actually applies

`00-v1-scope.md` §A-4 reads as "on a trigger, the chosen apps get shielded."
`planning/06-classifier-design.md` §6.5 says "never auto-act." **These contradict each other**
(flagged in §13). This document resolves it as follows, and the resolution is load-bearing:

> **The pause is the consequence of continuing, not the consequence of the classifier.**

Sequence:

1. Rule matches, budget passes → nudge appears (§5.3).
2. **60-second window** opens.
3. The pause applies **only if all of**: the window elapses; the user did not tap `Not this one`; the
   user did not press globe within 3 s; the user typed **≥ 40 further characters** in the same
   document after the nudge appeared.
4. Otherwise, nothing happens at all.

**Why this shape:**
- It makes the pause **legible**: "I got a nudge, I kept going anyway, so the thing I set up
  happened." That is a Ulysses contract functioning as designed, and the user's own action is the
  proximate cause — which is exactly `claims-language.md` §2 Rule 1's framing and also the honest one.
- It reduces auto-action on false positives to near zero, because the correction tap is the veto
  (§7.5) and a user who was falsely nudged taps it.
- It keeps the escape-resistant half of the product (the shield — `product-critical-review.md` §1's
  "the shield, not the nudge, is the actual product") intact for the case it was built for.
- It costs recall: a user who ignores the nudge silently and *stops typing* gets no pause. That is
  acceptable — they stopped typing, which was the goal.

### 8.2 S1 — The notification

- Fires the moment the pause applies. **Time Sensitive**, never Critical Alert
  (`00-v1-scope.md` §C).
- Title `Paused` / body `{appList} paused until {time}. You set this.`
- No badge on the app icon, ever. A badge is a nag.
- Tapping opens A2 (the conversation). This is the *only* automatic route into the conversation.

### 8.3 S2 — The shield screen

Rendered by the `ShieldConfiguration` extension. Apple's template allows an icon, a title, a subtitle,
a primary button and a secondary button; nothing else.

- Icon: orb-mark, monochrome.
- Title: `Paused until {time}`
- Subtitle: `Your rule: {rule}. You chose {duration} for this one.`
- Primary: `End the pause`
- Secondary: `OK`

**The primary button ends the pause.** Not "open Aura", not "explain". Putting the exit in the
primary position is deliberate: the shield's job is to introduce a beat of friction and remind the
user of their own words, not to hold them. A shield with a hidden exit is the trap that
`00-v1-scope.md` §C warns against, and it is also how a user in a genuine emergency gets hurt
(`failure-and-edge-cases.md` §1).

**Implementation caveat:** `ShieldActionDelegate` responds with `.close` / `.defer` / `.none`;
whether it can open the containing app is **not verified in this repo** and appears constrained.
Design assumes it cannot. The route into the conversation is the notification (§8.2) and A1.

### 8.4 What happens to the draft

**Nothing. Ever.** The user's in-progress message is untouched by every path in this document. Aura
never clears, saves, sends, edits, or reads-back a draft. If the shield closes the app the user was
typing in, iOS's own state restoration handles the draft, exactly as it would for any other reason.

### 8.5 A2 — The conversation

`00-v1-scope.md` §A-3 calls this "the heart of the v1 experience." It is also, per
`claims-language.md` §5, "the single largest uncontrolled claims risk in the product." The design has
to serve both.

**Layout**

- Pinned header, always visible, never scrolls away:
  `disclose.ai` — *"You're talking to a program running on your phone, not a person."*
  (Required from 2 August 2026, `claims-language.md` §5.2 G8.)
- Pinned footer button, always visible: `End the pause` (§8.6). Not buried in a menu.
- Message list, plain. **No typing indicator, no avatar, no read receipts, no bubbles styled to
  resemble a person.** The orb-mark appears once, at the top, small.
- Input field with the user's *own* keyboard — do **not** force Aura's keyboard here.

**Turn structure**

| Turn | Source | Content |
|---|---|---|
| 1 | **Fixed string** | `bot.open.1`/`.4` — states the rule, the fact, the duration. Never generated. |
| 2 | Fixed | `bot.open.5` — *"I can explain what happened, or I can get out of the way."* Two suggested replies as taps: `Explain` · `Not now` |
| 3–8 | **Model**, gated | Governed by G1–G7. Max 3 sentences, 18 words/sentence (`content-and-voice.md` §2.1). |
| 9 | **Fixed** | `bot.close.turncap` — *"I'll stop here. Everything you wrote stays on this phone."* Input disabled. |

**Turn cap of 8 model turns** implements `claims-language.md` §5.2 G4 and Microsoft's own drift
warning for Phi-4-mini. `Not now` at any point closes the conversation with `bot.close.user`.

**On a G2 denylist hit:** the generation is suppressed *before render* and replaced with
`bot.refuse.generic`. The user never sees a redaction, a warning, or a filtered artefact — a visible
filter tells the user Aura almost said something about their health.

**On a G3 crisis-keyword hit:** the model is not invoked at all. X1 is presented. The conversation
closes. This is a floor, not a feature (`claims-language.md` §4.3, §5.2 G3).

**What this screen never contains:** a mood picker, a scale, a check-in, a journal prompt, a history
graph, a score, an emoji reaction row, a streak, or any question about how the user is. Every one is
either a §4.4 violation or an interrogation.

### 8.6 S3 — Ending a pause early

**Always available. Never hidden. Never conditional.**

Reachable from: the shield screen (primary button), A2 (pinned footer), A1 (the active-pause card),
and Settings.

1. Tap `End the pause`.
2. A sheet: `Ending in 60` with a live countdown, one button `Cancel`, and one text link
   `It's an emergency`.
3. On countdown completion or on the emergency link, the pause ends immediately —
   `ManagedSettingsStore` cleared, `pause.end.confirm` shown for 1 s, sheet dismisses.

**Rules:**
- The 60 seconds is the *entire* friction. No typed reason, no puzzle, no "are you sure", no
  "you're on a 3-day streak", no second confirmation, no delay that scales with how often the user
  does this.
- `It's an emergency` is **never questioned, never counted against the user, never surfaced in any
  list or summary, and never changes any rule.** It is logged as a bare count for engineering only.
  A person who has to argue with software to reach their phone in an emergency has been harmed by
  this product.
- After ending early, **Aura says nothing.** No follow-up notification, no card, no "want to talk
  about it?", no rule suggestion. (`content-and-voice.md` §3.2 — no judgement.)

---

## 9. Moments and minimal insights

`00-v1-scope.md` §B-6 keeps this minimal. `claims-language.md` §4.4 forbids scores, scales, clinical
axes, and longitudinal displays framed as tracking a condition. What survives is a **log**, not a
dashboard.

### 9.1 A1 — Home

Top to bottom:

1. **The master switch.** `Aura is on` with a toggle, top-right. One tap, no confirmation, immediate.
   Long-press → A9 (§10.3).
2. **Active pause card**, if any: `{appList} paused until {time}` + `End the pause`.
3. **Your rules**, as sentences, in the §4.1 form. Tapping one opens A7.
   `+ Write a rule` at the end.
4. **This week**, one card, three lines, no chart:
   - `Aura spoke up 4 times.`
   - `You kept typing 3 times.`
   - `You said 2 of them weren't right.`
5. Any pending A10 card (§6.3) or Full Access re-offer (§3.4.4).

**Line 4c is P3 and it is not negotiable.** A product that is wrong most of the time and does not say
so is asking the user to conclude it on their own, which they will, less charitably.

**What A1 must not contain:** a streak, a score, a percentage, a graph, a mood, a "you're doing
great", a comparison to last week framed as better/worse, or a notification badge.

### 9.2 A3 — Moments

A flat, reverse-chronological list. One row per nudge:

```
Tue  11:04 PM   Messages     "pause when a message runs long"    you kept typing
Tue   9:31 PM   Mail         "pause when a message runs long"    not this one
Mon  10:15 PM   Messages     "a message gets heated"             paused 15 min
```

- Filter chips: `All · Paused · Not this one`.
- No search (there is nothing to search — no text is stored).
- Retention: **90 days, then deleted.** Stated on the screen. A `Delete everything` row at the bottom,
  one confirm, immediate.

### 9.3 A4 — A single moment

Tapping a row:

- The four facts: when, where (category), which rule, what happened.
- If a conversation happened, it is here, in full, read-only.
- Two buttons: `That was right` · `That wasn't right`.
  - `That was right` is the **only** positive engagement signal in the product and is what restores
    budget (§5.2) and resets `ignoredStreak` (§6.1). It exists because without it, Aura can only ever
    learn to be quieter, which converges on silence.
  - `That wasn't right` is identical in effect to an in-keyboard correction (§7.3).

### 9.4 The weekly sentence

At most one per week, on A1, generated from a **fixed template set — not the LLM.**

- `Aura spoke up 4 times this week. Most were late at night.`
- `Aura spoke up twice this week. You said both were right.`
- `Aura didn't speak up this week.`

Template rules: only counts and time-of-day buckets; no comparison to previous weeks; no adjectives;
no second person about a state; no trend language. **If a template cannot be filled with observable
facts alone, it is not a template.**

---

## 10. Settings and the panic path

### 10.1 A6 / A7 — Rules

- A6 is the list from A1, plus per-rule `shown / corrected` counts and a `Turn off` toggle.
- A7 is the §4.1 sentence editor, plus:
  - `How often Aura speaks up` — three named stops: `rarely · sometimes · often`. Named, not
    numeric, per `claims-language.md` §4.4. `rarely` is the default and maps to the highest threshold.
  - `Pause for` — includes the `More` row with arbitrary durations, subject to §4.6.
  - `Quiet in these apps` — an exception list.
  - `Delete this rule` — one confirm, immediate.

### 10.2 A8 — Settings

| Section | Rows |
|---|---|
| Aura | `Aura is on` · `Aura can speak up at most [3] times a day` (stepper 1–5) · `Quiet hours` · `Breath timer length` (5/15/30 s) |
| Keyboard | `Sound on keypress` · `Haptics` · `Autocorrect` · `How to add Aura` (repeats §3.3) |
| Access | `Full Access` (status + how to change) · `Screen Time` (status) · `Apps that can never be paused` (editable, Phone/Maps/etc. locked) |
| Privacy | `What Aura keeps` · `Delete everything` · `Privacy policy` |
| About | `Aura is a general wellness tool…` (`disclose.notmedical`) · version · open-source link |
| — | **`Turn everything off`** — full-width, destructive style, at the bottom |

**K6 — the keyboard when Aura is off.** Identical to K5 (§3.4.5): a normal, good keyboard with no
banner, no badge, no reminder. The orb-mark in the strip shows `state.paused.global` — *"Aura is off.
Nothing is watching."* — on tap.

### 10.3 A9 — Turn everything off (the panic path)

**The requirement:** when the product is wrong in a way the user cannot tolerate, they must be able
to stop it completely, in under five seconds, from anywhere, without reading anything.

**Entry points**
1. `Settings → Turn everything off`
2. **Long-press the A1 master switch** (0.5 s) — goes straight to the sheet.
3. The shield screen's `End the pause`, then `Turn Aura off` on the confirmation sheet.
4. **Turning off Full Access in iOS Settings** achieves the same thing and the app should say so on
   this screen, because it is the one path Aura cannot fail to honour.

**The sheet**
- Title: `Turn everything off?`
- Body: `Every rule stops. Every pause ends now. Aura keeps working as a keyboard.`
- Buttons: `Turn it all off` (destructive) · `Cancel`
- **One tap. No countdown. No typed confirmation. No delay.**

**Effects, all immediate and atomic:**
- All rules disabled (not deleted).
- `ManagedSettingsStore` cleared — **every active pause ends**, including ones with hours left.
- Nudges off. Notifications off.
- A1 shows a single line: `Aura is off.` + `Turn it back on`.
- Nothing is deleted. Turning it back on restores every rule exactly.

**No dark pattern is permitted on this path.** No "are you sure you want to lose your progress",
no re-onboarding, no exit survey, no "we'll miss you." The panic path is a promise, and the user must
be able to believe it before they need it — which means it is described in onboarding (O2b's
*"There's always a way past it, on purpose"*).

### 10.4 Genuine emergency

Distinct from panic. Panic is "this product is wrong"; emergency is "I need my phone now."

| Guarantee | Mechanism |
|---|---|
| The Phone app, FaceTime, Maps, Settings, Health, Wallet and the user's own exempt list can never be paused | Enforced at rule-creation (§4.4), not at shield time |
| iOS Emergency SOS and emergency calls are unaffected | OS-level; `ManagedSettings` cannot touch them. State this in O2b and Settings so the user knows it. |
| Any pause ends in one tap plus 0 seconds | `It's an emergency` on S3 (§8.6) |
| The emergency exit is never questioned, counted, or mentioned again | §8.6 |
| A pause never survives a reboot silently | On launch, if a pause is active and its end time has passed or the app has been unlaunched >24 h, clear it and tell the user |

**Uninstall.** Settings contains `How to remove Aura`, with the real steps, including *"Turning off
Full Access in iOS Settings stops everything immediately, even if the app won't open."* A product
that documents its own removal is one users are willing to install.

---

## 11. What to instrument

`00-v1-scope.md` §E measures whether features work. Per `product-critical-review.md` §2b it should
measure whether the *intervention* works. These are the metrics the flows above are designed to
produce, all local, all aggregate, all opt-in before any leaves the device
(`02-architecture.md` §3.4).

| # | Metric | Why | Gate |
|---|---|---|---|
| M1 | **Escape rate within 3 s of a nudge**, week 1 vs week 4 — measured by inference per §5.5, not by a globe-key event | The §1 finding, made measurable. `product-critical-review.md` §1 asks for exactly this. | Rising past 50% by week 4 = the surface is wrong |
| M2 | **Nudge engagement rate** (expand, breath, or edit), week 1 vs week 4 | Habituation. §2b asks for this. | Below 20% at week 4 = thesis in trouble |
| M3 | **Correction rate** (`Not this one` ÷ nudges) | The real FPR proxy, from real users, on real text | Above 80% sustained = re-scope the operating point |
| M4 | Onboarding step-through: O1→O2→O3→O4→O7→O8, and separately O5 accept/defer/decline | R5, which currently has no empirical basis anywhere | O4 completion below 60% = the install walkthrough is the problem, not Full Access |
| M5 | Full Access enable rate, and enable rate of the deferred re-offers (§3.4.4) | Tests D-ONB1 directly | R5's own "redesign below 40%" |
| M6 | Time-to-first-rule, p50 and p75 | §4.7's budget | p75 > 3 min = cut slot 4 |
| M7 | Pauses applied ÷ nudges shown | Whether §8.1's gate is too tight or too loose | — |
| M8 | Early-end rate, and `It's an emergency` count | Whether durations are set too long | Emergency count > 1 per user per month = the exempt list is wrong |
| M9 | Rules reaching `ignoredStreak` 10 / 20 | Whether §6's ladder fires and whether it fires too often | — |
| M10 | D1 / D7 / D30 keyboard-as-daily-driver retention | P1. If the keyboard is not kept, nothing else matters. | — |

---

## 12. Founder decisions

| # | Decision | Options | Recommendation |
|---|---|---|---|
| **D-ONB1** | Is Full Access a hard onboarding gate or a deferred offer (§3.0)? | gate / deferred | **Deferred.** Instrument M5 and revisit. A gate turns R5's funnel drop into an uninstall. |
| **D-ONB2** | Live Activity during the Settings trip (§3.3.3)? | yes / no | Prototype it. It is the only way to keep instructions visible inside Settings, and the Settings trip is where O3 loses people. |
| **D-RULE1** | Can Messages be paused (§4.4)? | yes / no / yes-with-instant-exit | **Yes with instant exit.** It is the primary danger app; excluding it guts the product. The `It's an emergency` path is the safety mechanism. |
| **D-FP1** | Does Aura ever keep a message fragment to learn from (§7.4)? | never / per-instance opt-in / logged opt-in | **Never in v1.** It is the only claim Aura can prove. Design (b) so it can be added on evidence. |
| **D-VOICE** | See `content-and-voice.md` §9 (V1–V6). | | |
| **D-ORB** | See `design-system.md` §8. | | |
| **D-SLOT4** | Is the user's own nudge text subject to claims review (§4.5)? | no / yes / no-but-excluded-from-model | **No, and excluded from the model prompt.** Needs counsel — a user-authored string rendered by Aura is arguably still Aura's UI. |
| **D-EDGE6** | Does tapping a suggestion in the strip (§5) count as authored text for gate S3? | See `failure-and-edge-cases.md` §3.1 | **Decided there: yes for model/lexicon-sourced candidates, never for clipboard-sourced ones.** Binds whoever builds the strip — candidates must carry provenance through to the commit handler. |

## 13. Contradictions found in existing docs

Reported, not fixed, per file ownership.

1. **`00-v1-scope.md` §A-4 vs `planning/06-classifier-design.md` §6.5.** The scope doc says a trigger
   shields the chosen apps; the classifier doc says "never auto-act." §8.1 above proposes the
   resolution (the pause is a consequence of *continuing*, not of the classifier) but the scope doc
   is the source of truth and should say which it means.
2. **`04-risk-register.md` R5's mitigation cites "deep link into Settings."** There is no supported
   deep link to the keyboard settings pane (§3.3.1). The mitigation should be corrected to a guided
   walkthrough or it will be planned against.
3. **`AuraSignal` carries `appBundleID`** (`app-host/keyboards/ios/AuraKeyboardController.swift`).
   §7.3 argues for a coarse category bucket instead. A bundle ID plus timestamp plus score is a
   behavioural profile the privacy posture does not intend to hold.
4. **`docs/onboarding-screen-visual-design.md` described the reference image incorrectly.** Corrected
   in that file; see `design-system.md` §8 for what the image actually shows.
5. **`02-architecture.md` C2 — "iOS keyboard needs Allow Full Access to read typed text across
   apps" — is not supported by Apple's documentation and may be wrong.** See §3.4.0. This is the
   single highest-leverage unverified claim in the repo: it is the sole justification for the
   product's biggest funnel cliff (R5). One hour on a device settles it.
6. **HIG says "Avoid displaying help content within the keyboard itself"** (§5.1). Not flagged
   anywhere in `app-store-review-readiness.md`, which is otherwise thorough on 4.4.1. It belongs in
   the review notes.
7. **`app-store-review-readiness.md` §1.2 says Full Access "unlocks: shared container with the
   containing app."** Precisely, it unlocks *writing* to it; reading is permitted without. The
   distinction changes what the offline keyboard can do (§3.4.0).
