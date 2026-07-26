# Privacy Policy — DRAFT

> ## ⚠️ DRAFT REQUIRING COUNSEL REVIEW — NOT LEGAL ADVICE
>
> **I am not a lawyer. This is not legal advice.** This is a structured first draft written to save
> billable hours. It has **not** been reviewed by an attorney and **must not be published** until it
> has been.
>
> **A privacy policy is a hard App Store requirement** (Guideline 5.1.1(i): a link in App Store
> Connect metadata **and** in the app), enforced strictly for keyboard extensions. This document is
> therefore **on the critical path to submission**, not a launch-week task.
>
> **This policy must describe what the code actually does.** Publishing a policy that overstates the
> privacy posture is an FTC Section 5 deceptive-practice exposure and a Guideline 2.3.1 accuracy
> problem. Before publication, every factual sentence below must be verified against a network-egress
> audit build (`pre-flight/03-privacy-posture.md` enforcement checklist). **Items in `{{BRACES}}` and
> marked [VERIFY] are unconfirmed and must be checked against shipped code.**
>
> **Drafted:** 26 July 2026 · **Status:** unreviewed draft · **Version:** 0.1-draft

---

**Aura Privacy Policy**

**Last updated:** {{DATE}} · **Effective:** {{DATE}}

---

## The short version

**Aura does not send what you type anywhere. Ever.**

Aura's keyboard analyses the message you are composing **on your own device**, in memory, and
discards it. The text is never written to storage, never logged, never backed up, and never
transmitted to us or to anyone else. **We do not operate a server that receives your data.** We
cannot read your messages, because they never reach us.

The rest of this policy explains exactly what that means and where the edges are. Please read
Section 3 — it is the honest account of what *is* stored.

---

## 1. Who we are

{{LEGAL_ENTITY_NAME}} ("Aura", "we", "us"), {{ADDRESS}}. Questions: {{PRIVACY_EMAIL}}.

For users in the {{EEA/UK}}: {{DATA_PROTECTION_CONTACT}}. **[COUNSEL]** — confirm whether an
Art. 27 GDPR representative is required. See §9 and `docs/compliance/regulatory-landscape.md`; the
analysis is that if we are not a controller of any personal data there is nothing to represent, but
that should be confirmed rather than assumed.

## 2. What Aura does with what you type

This is the part that matters, so it comes first.

**When Full Access is off** (the default), the keyboard is an ordinary keyboard. It has no network
access, no shared storage with the Aura app, and no way to send anything anywhere. iOS enforces this,
not us.

**When you turn Full Access on**, the keyboard additionally does the following, entirely on your
device:

1. Holds the message you are currently composing in a small **in-memory buffer**. This buffer is
   never written to disk, never included in backups, and is continuously overwritten as you type.
2. Runs a small classifier over that buffer to check it against **the rules you created**.
3. Produces a **derived signal** — a numeric score, the identifier of the rule, and a timestamp.
   **This signal contains no text.**
4. Discards the text.

The derived signal is the only thing the keyboard shares with the Aura app. It is passed through a
private storage area shared between the keyboard and the app on your device (an "App Group"), and it
does not leave your phone.

**We never receive your messages, drafts, contacts, passwords, or any text you type.** We have no
technical means to do so.

### Why the keyboard asks for Full Access

iOS shows a warning when you enable Full Access for any keyboard. That warning is accurate and you
should take it seriously — Full Access is the permission that *would* allow a keyboard to send what
you type to a server. We ask for it for one reason: without it, the keyboard cannot share the derived
signal with the Aura app, so the pause card and app-pausing features cannot work.

**Aura is fully usable with Full Access turned off.** You get a working keyboard. You just don't get
the content-aware features.

## 3. What is stored, and where

**Everything in this table is stored on your device only, unless the last column says otherwise.**

| Data | What it is | Where | Why | Leaves device? |
|---|---|---|---|---|
| Derived signals | Score, rule ID, timestamp, and the app category involved | Your device | To show you your own history | **No** |
| Your rules and settings | The rules you wrote, apps you selected, durations you chose, sensitivity | Your device | To make Aura work the way you configured it | **No** |
| Your reflections | Anything you choose to write in the app | Your device | So you can read it back | **No** |
| Conversation history with the assistant | Your side and the assistant's side | Your device | Continuity within and across sessions | **No** |
| Screen Time tokens | Opaque identifiers for the apps you chose, provided by iOS | Your device | To apply and lift the pauses you configured | **No** |
| **Raw typed text** | — | **Nowhere.** In memory only, continuously overwritten | — | **No** |
| Crash reports | Technical diagnostics: stack traces, device model, OS version | {{CRASH_PROVIDER}} | To fix crashes | **Yes** — see §4 |

**Notes on the Screen Time tokens:** iOS gives apps opaque tokens, not app names. **We cannot see
which apps you selected** — only iOS can resolve those tokens.

**[VERIFY]** before publication: (a) the buffer is the only structure holding text and nothing else
writes it; (b) the derived-signal struct has no text fields; (c) crash reports cannot contain buffer
contents; (d) nothing in this table is written to iCloud or included in device backups in a form that
contains text; (e) the conversation history row is accurate — confirm whether assistant conversations
are persisted, and if so, whether they can contain quoted user text.

## 4. What leaves your device

Currently: **crash reports only.** {{CONFIRM AT SHIP}}

- **Crash reports** — sent to {{CRASH_PROVIDER}} when the app or keyboard crashes. They contain
  technical information about the crash, not your content. They are configured to exclude the text
  buffer. **[VERIFY]** — confirm the redaction configuration and that no crash payload can carry
  buffer contents.
  {{If crash reporting is opt-in, say so and say how to turn it off.}}

**What does not leave your device, and will not:**

- the text you type
- your reflections, rules, or conversations
- which apps you selected
- your scores or history
- any advertising or tracking identifier

**We do not:** sell your data · share your data with advertisers or data brokers · use your data to
build a profile of you · use tracking technologies · show ads · use App Tracking Transparency (we
have nothing to track).

**On future features:** `pre-flight/03-privacy-posture.md` contemplates an optional
accountability-partner SMS and opt-in aggregate statistics. **Neither is in v1.** If either ships,
this policy will be updated *before* the feature is enabled, and each will be strictly opt-in.
**[COUNSEL]** — the accountability-partner SMS would send a signal about a user's emotional state to
a *third person* and to a third-party vendor. It is the only feature that would change this policy
materially, and `docs/compliance/app-store-review-readiness.md` §3.5 recommends cutting it from v1.

## 5. The on-device AI assistant

The assistant runs **entirely on your device**. Your conversations with it are not transmitted to us
or to any third party. There is no API call, no cloud inference, and no server involved.

The assistant is a language model. It is not a person, and it is not a professional of any kind.
See the Terms of Service, Section 1 and Section 4.

**{{If model weights are downloaded after installation:}}** The app downloads the assistant's model
files on first launch. That download requests a file; it does not send us anything about you.

## 6. Legal bases (for users in the EEA/UK)

Because Aura processes your information **on your own device and we never receive it**, our position
is that we are **not a controller** of that information — there is no processing by us.

To the limited extent we do process personal data (crash diagnostics, and any correspondence you send
us), our legal basis is:

| Processing | Basis |
|---|---|
| Crash diagnostics | {{Legitimate interests — maintaining a working product / Consent, if opt-in}} |
| Support correspondence | Legitimate interests, and performance of our terms |

**[COUNSEL]** — this is the most important open question in this document. Please confirm the
"not a controller" analysis for on-device-only processing, and whether it survives the CJEU's
expansive joint-controllership line (*Fashion ID*, *Wirtschaftsakademie*). Our reading is that those
cases all involved data actually flowing to a party, which is not the case here — but this is
unsettled and we would rather be told than assume.

## 7. Your rights and controls

**On your device — you have complete control, immediately, without asking us:**

- **See everything Aura has stored:** Settings → Your Data.
- **Delete everything:** Settings → Your Data → Delete All. This is immediate and permanent.
- **Delete the app.** Deleting Aura removes everything it stored on your device.
- **Turn off Full Access** at any time in iOS Settings → General → Keyboard → Keyboards → Aura. The
  content-aware features stop; the keyboard keeps working.
- **Revoke Screen Time access** at any time in iOS Settings → Screen Time → Apps with Screen Time
  Access.

**Rights you may have under law** (GDPR/UK GDPR, CCPA/CPRA, Washington My Health My Data Act, and
similar): access, correction, deletion, portability, objection, restriction, and non-discrimination
for exercising them. Because we hold almost nothing about you, most of these resolve to the on-device
controls above. To exercise any right against data we hold, contact {{PRIVACY_EMAIL}}. We will
respond within the period required by the applicable law.

**We do not sell or share your personal information** as those terms are defined under the CCPA/CPRA
or the Washington My Health My Data Act, and we do not use it for cross-context behavioural
advertising. There is therefore nothing to opt out of — but you may still contact us to confirm.

## 8. Washington consumer health data

**[COUNSEL — STRUCTURAL]** Washington's My Health My Data Act requires a **separate** Consumer Health
Data Privacy Policy, linked distinctly from the homepage, and requires that it not be combined with
the general privacy policy. Nevada's SB 370 imposes similar obligations. **If counsel concludes we
are a "regulated entity" — which turns on whether we "collect" consumer health data at all, given
that we never receive it — this section must be split into a separate document at a separate URL
before launch.** Do not publish this as a combined policy without that determination.

Placeholder content, pending that determination:

> Aura does not collect consumer health data. All analysis occurs on your device; the derived signals
> and any inference about your emotional state remain on your device and are never received by,
> transmitted to, or accessible by {{LEGAL_ENTITY_NAME}}. We do not sell consumer health data, and we
> do not use geofencing around any health care facility.

## 9. Children

Aura is for adults **18 and over**. We do not knowingly collect information from anyone under 18.
If you believe a minor has provided us information, contact {{PRIVACY_EMAIL}}.

## 10. Security

Your data stays on your device, protected by iOS's app sandbox and device encryption. Keep your
device passcode on and your OS updated — that is genuinely the most important security control here.

We do not claim Aura is unhackable, and you should be suspicious of any app that does. What we claim
is narrower and more useful: **there is no server holding your messages, so there is no server to
breach.**

## 11. Changes

We will post changes here and update the date above. For any change that materially reduces your
privacy — in particular, any change that would cause data to leave your device — **we will tell you
in the app and obtain your consent before it takes effect.**

## 12. Contact

{{LEGAL_ENTITY_NAME}} · {{ADDRESS}} · {{PRIVACY_EMAIL}}

---

## Appendix — drafting notes (delete before publication)

### Blocking items

| # | Item | Why it blocks |
|---|---|---|
| B1 | Legal entity name and address | Required, and the App Store seller name must match (`app-store-review-readiness.md` §1.5) |
| B2 | Crash reporter choice + redaction config | §3 and §4 are unverifiable without it |
| B3 | Network-egress audit | Every factual claim here must be verified in a build, not asserted |
| B4 | Twilio SMS in or out of v1 | Changes §4 materially |
| B5 | WMHMDA regulated-entity determination | Decides whether §8 splits into a separate document at a separate URL |
| B6 | Whether assistant conversations persist, and whether they can contain quoted user text | §3 row is currently unverified and is the most likely place for the "no text is stored" claim to be quietly false |

### Consistency requirement

Three artefacts must say the same thing and are trivially easy to let drift:

1. this policy,
2. the App Store **App Privacy** answers (`app-store-review-readiness.md` §3.5),
3. `pre-flight/03-privacy-posture.md`'s inventory table.

**Make one of them the source of truth and generate or check the others against it.** A mismatch
between the privacy label and the policy is both an App Review rejection and an FTC Section 5
exposure — the FTC's BetterHelp and GoodRx actions turned on exactly this kind of gap between stated
and actual practice.

### On tone

This policy is deliberately written in plain language with the strongest claim first. That is a
product decision as much as a legal one: `pre-flight/03` correctly identifies the privacy posture as
the counter-narrative to Apple's Full Access warning, and a policy written in defensive legalese
undercuts it. **But plain language raises the stakes on accuracy** — "never" and "ever" are absolute
words and there is no wiggle room in them. If any of B1–B6 turns out to complicate the story, soften
the language rather than shading the truth.

### Deliberate omissions

- **No "we may share data in a merger" clause.** Standard boilerplate, but if the claim is that we
  hold nothing, the clause invites the question of what would be transferred. Counsel should decide;
  the argument for including it is that an acquirer's counsel will want it.
- **No third-party analytics.** Not an oversight. Adding an analytics SDK to a keyboard with Full
  Access would be the single fastest way to destroy the product's premise.
