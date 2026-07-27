# App Store Review Readiness

**Status:** Preparation material, not legal advice. **I am not a lawyer and this is not legal advice.**
Everything here is a research summary intended to brief the founder and (where flagged) counsel.
**Verification date: 26 July 2026.** Apple changes the guidelines several times a year — re-verify
every quoted passage before submission and update the date above.

**Source of truth for guideline text:** [App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
(fetched 26 Jul 2026). Last substantive revision announced by Apple:
[8 June 2026](https://developer.apple.com/news/?id=a233fmpw) (intro kid/teen safety, 1.2, 4.3(a), 4.3(b), 4.5.3).

---

## 0. The headline

Aura stacks **six** independent high-scrutiny attributes:

1. Custom keyboard extension (Guideline 4.4.1)
2. Requesting **Full Access** on that keyboard (4.4.1 + 5.1.1)
3. Requesting the **Family Controls entitlement** (manual Apple grant, separate from review)
4. Inferring **emotional state** from user text (1.4.1 territory)
5. Shipping a **generative model** that produces free-form text to a distressed user (1.4.1 + 4.3)
6. Submitting from an **Individual** developer account into a health-adjacent field (5.1.1(ix))

Any one of these is survivable. The combination means **first-submission rejection should be
treated as the expected outcome, not the risk case.** Plan for 2–4 review cycles and budget
4–8 weeks between "code complete" and "live," on top of the Family Controls entitlement wait.

### Three corrections to what the repo currently believes

| # | Repo currently says | Reality | Where |
|---|---|---|---|
| C1 | Keyboard rules are Guideline 5.1.1 | Keyboard rules are **4.4.1**. 5.1.1 is the general privacy/data section and applies too, but the keyboard-specific bullets are 4.4.1 | §1.1 |
| C2 | "v1 is free because Guideline 4.10 forbids monetizing Screen Time" (`planning/00-v1-scope.md` §B-14, §C) | 4.10 forbids *selling the capability itself*. Opal ($99.99/yr), Jomo, and one sec ($24.99/yr) all gate Screen-Time-backed blocking behind paid tiers and are live on the App Store. The free-v1 decision is defensible on other grounds but **is not compelled by 4.10** | §1.3 |
| C3 | "18+ age gate keeps us out of COPPA / Kids scrutiny" | An in-app self-declared age gate is *not* an App Store age rating. Since July 2025 there **is** a real 18+ rating tier, and the questionnaire now has an explicit **"medical or wellness topics"** question. You must set both, and the questionnaire answer is what parental controls enforce | §1.5 |

---

## 1. Guideline-by-guideline

### 1.1 Guideline 4.4.1 — Keyboard extensions (the actual rule)

Verbatim:

> **4.4.1** Keyboard extensions have some additional rules.
>
> They must:
> - Provide keyboard input functionality (e.g. typed characters);
> - Follow Sticker guidelines if the keyboard includes images or emoji;
> - Provide a method for progressing to the next keyboard;
> - Remain functional without full network access and without requiring full access;
> - Collect user activity only to enhance the functionality of the user's keyboard extension on the iOS device.
>
> They must not:
> - Launch other apps besides Settings; or
> - Repurpose keyboard buttons for other behaviors (e.g. holding down the "return" key to launch the camera).

**Where Aura stands on each:**

| Requirement | Aura status | Risk |
|---|---|---|
| Provide typed characters | In progress — `KeyboardLayout.swift`, `KeyView.swift`, `KeyboardView.swift`, `Autocorrect.swift` exist as of this writing but are unbuilt (no Xcode in this environment). Scope §A-0 commits to a real layout + bundled autocorrect lexicon | Build work, not a review risk once it genuinely works |
| Next-keyboard method | Must check `needsInputModeSwitchKey` and call `advanceToNextInputMode()` | Low — easy, but a classic auto-reject if missing |
| Functional without full access AND without network | Scope §A-0 is correct and this is the single most important design decision in the repo | Low if built as specced |
| **Collect user activity only to enhance the functionality of the keyboard extension on the device** | ⚠️ **This is the unflagged one.** Aura's keyboard reads typed content and uses the derived signal to (a) drive a nudge *in the keyboard* — clearly fine — and (b) trigger a **Screen Time shield on other apps** via the host app. A reviewer can read the shield as activity collection used for something other than enhancing the keyboard | **High. See RJ-1 in §5.** |
| Must not launch other apps besides Settings | The shield's "back to Aura" path must be from the **ShieldAction extension**, not from the keyboard. Do not add any keyboard affordance that opens the host app | Medium — a real design constraint |
| Must not repurpose keys | No long-press-globe-to-open-Aura, no swipe-on-return shortcuts | Low, but tempting; write it into the UI spec |

**Mitigation for the 4.4.1 fifth bullet:** frame the shield in the review notes as a
*user-configured action the user pre-authorized*, not as data collection. Emphasise that the
signal that crosses the App Group boundary is a coarse 4-band category, a coarse length bucket, a
15-minute-rounded timestamp, and a source tag — no continuous score, no app identifier, and no text.
Then be ready for RJ-1.

### 1.2 Full Access and the keyboard privacy rules

Apple's [App Extension Programming Guide — Custom Keyboard](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html)
(archived but still the normative description of the sandbox) sets the expectations that App
Review applies:

> "Do not store received keystroke or voice data except to provide services that are obvious to the user."

> "Consider the autocorrect lexicon to be private user data. Do not send it to your servers for any purpose that is not obvious to the user."

> "In general, treat user data with the greatest possible respect and do not use it for any purpose that is not obvious to the user."

> "Users want their keystrokes to go to the document or text field they're typing into, and not to be archived on a server or used for purposes that are not obvious to them."

The operative test is **"obvious to the user."** Aura's whole posture (`pre-flight/03-privacy-posture.md`)
is built to satisfy exactly this, which is good — but "obvious" has to be obvious *to the reviewer
in 90 seconds*, which means it lives in the App Store description, the first onboarding screen, and
the review notes, not just in an architecture doc.

Setting `RequestsOpenAccess = YES` also unlocks: shared container with the containing app,
network, `UIPasteboard`, Location, Address Book, Camera Roll, iCloud. **Aura should use exactly
one of those (the App Group shared container) and should say so.** Requesting Full Access and then
touching Location or Contacts would be a 5.1.1(iii) data-minimization rejection.

Also from the same guide, two facts that constrain the product and belong in the FAQ:

> "Because a custom keyboard can draw only within the primary view of its `UIInputViewController` object, it cannot select text."

> "Your custom keyboard is also ineligible to type into any *secure* text input object."

And, importantly for the "we catch every regretful message" pitch:

> "An app developer can elect to reject the use of all custom keyboards in their app. For example, the developer of a banking app, or the developer of an app that must conform to the HIPAA privacy rule in the US, might do this."

Any host app can disable third-party keyboards entirely via
`application:shouldAllowExtensionPointIdentifier:`. Aura's coverage is therefore not universal and
the marketing must not claim it is (that is also a 2.3.1 accuracy issue).

**Privacy policy:** Guideline 5.1.1(i) requires a privacy policy link in App Store Connect metadata
**and** inside the app, and it must identify what data is collected, how, all uses, third-party
sharing, and retention/deletion. For a keyboard this is enforced strictly. Draft is at
`docs/compliance/privacy-policy-draft.md` — it is on the critical path, not a launch-week task.

### 1.3 Guideline 4.10 — Monetizing built-in capabilities

Verbatim, in full (it is one sentence):

> **4.10 Monetizing Built-In Capabilities**
> You may not monetize built-in capabilities provided by the hardware or operating system, such as
> Push Notifications, the camera, or the gyroscope; or Apple services and technologies, such as
> Apple Music access, iCloud storage, or Screen Time APIs.

**What it actually prohibits:** charging the user *for the capability*. The paradigm cases Apple
polices are apps whose paid product is "we turn on push notifications for you," "we sell you iCloud
storage," "pay to unlock the camera." The prohibited thing is reselling Apple's plumbing.

**What it demonstrably does not prohibit:** charging for an app that is *built on* the Screen Time
APIs. Evidence:

- **Opal** — Pro tier $8.29/mo annual ($99.99/yr), $19.99/mo monthly, $399 lifetime; free tier is
  deliberately crippled (one recurring session, no whitelist blocking). Blocking *is* the paid feature.
- **one sec** — free tier blocks 1 app; Pro at ~$24.99/yr unlocks additional interventions.
- **Jomo** — paid subscription, same category.

All three hold the Family Controls entitlement and are live.

**Conclusion:** the repo's Guideline-4.10 rationale for a free v1
(`planning/00-v1-scope.md` §B-14 and §C) **rests on a misreading**. There are good reasons to ship
v1 free — no billing surface to build, no refund support load, faster review, no IAP-in-a-keyboard
problem (R15) — but "4.10 forbids it" is not one of them, and the anti-goal "❌ No monetizing the
Screen Time blocking primitive itself" is stated too broadly.

**Residual risk, stated honestly:** the guideline text is written broadly enough that a reviewer
*could* apply it to "pay to unlock longer shield durations," because that reads as selling access
to a Screen Time capability. The safe design when monetization arrives is to price the layer Aura
adds — the classifier, the conversational reflection, insights, history, personalization — and never
to price a shield parameter (duration, number of apps, number of rules) on its own. That distinction
is the one worth writing into the pricing design doc. **This is a decision-needed item, not a
settled one — see ISSUES.**

### 1.4 Guideline 1.4.1 and the medical line

Verbatim:

> **1.4.1** Medical apps that could provide inaccurate data or information, or that could be used
> for diagnosing or treating patients may be reviewed with greater scrutiny.
> - Apps must clearly disclose data and methodology to support accuracy claims relating to health
>   measurements, and if the level of accuracy or methodology cannot be validated, we will reject your app.
>   For example, apps that claim to take x-rays, measure blood pressure, body temperature, blood glucose
>   levels, or blood oxygen levels using only the sensors on the device are not permitted.
> - Apps should remind users to check with a doctor in addition to using the app and before making
>   medical decisions. If your medical app has received regulatory clearance, please submit a link to
>   that documentation with your app.

Two things to internalise.

**First: disclaimers do not reliably work.** A developer on Apple's own forums
([thread 807508](https://developer.apple.com/forums/thread/807508)) shipped a wellness app with
HRV-style and stress indicators, added in-UI disclaimers ("This feature provides wellness-only
information and is not intended for medical use"), avoided numeric medical measurements, used only
relative ranges ("slow / average / fast"), updated ToS and Privacy Policy, and benchmarked against
other live wellness apps. Apple still rejected under 1.4.1 for providing *"medical-related data,
health-related measurements, diagnoses or treatment advice without appropriate regulatory
clearance"* and offered no clarification beyond "file an appeal."

**Second — and this is the one nobody in the repo has flagged: the generative model's own
sentences can be the violation.** In [thread 772732](https://developer.apple.com/forums/thread/772732),
an AI chat app was rejected under 1.4.1 and the *specific text Apple flagged* was:

> "I hope you're doing well today. I'm here and ready to listen. If you want to share what's on your mind, feel free to talk to me."

That is not a medical claim by any reasonable reading. It is generic empathy. Apple read it as
positioning the app as a mental-health service. Aura's Phi-4-mini is designed to say things
materially closer to the line than that, in an emotionally loaded moment, with no human in the loop
and **no guarantee about what tokens come out**.

**Where "helps you notice and pause" lands vs "detects emotional dysregulation":**

| Phrasing | 1.4.1 exposure | Reasoning |
|---|---|---|
| "helps you notice and pause" | Low | Subject is the user; no measurement, no state claim |
| "notices when a message is getting heated" | Low–medium | Describes the message, not the person |
| "scores how likely you are to regret this message" | Medium | A score about a person's future behaviour starts to read as a measurement |
| "detects emotional dysregulation" | **High** | "Dysregulation" is clinical vocabulary; "detects" + a psychological state = a health measurement the app cannot validate → straight into bullet 1 |
| "detects when you're escalating" | Medium–high | "Escalating" is fine about text, dangerous about a person. Keep the object a *message*, never a *user* |

**Rule that falls out of this:** the grammatical object of every verb must be **the message**, never
**the person**. "This message looks heated" survives. "You look heated" does not. This is now
enforced in `docs/claims-language.md`.

**Do not** add "consult a doctor" boilerplate as a defensive move: bullet 2 applies to medical apps,
and volunteering it invites the reviewer to classify Aura as one. Counsel should weigh this — it is
a genuine judgement call and I am flagging it, not deciding it.

### 1.5 Guideline 5.1.1(ix) — the Individual-account problem

Verbatim:

> **(ix)** Apps that provide services in highly regulated fields (such as banking and financial
> services, healthcare, gambling, legal cannabis use, air travel and crypto exchanges) or that
> require sensitive user information should be submitted by a legal entity that provides the
> services, and not by an individual developer.

`notes/apple-account.md` records: **"Individual account, sole owner = Account Holder."**

If App Review classifies Aura as operating in healthcare — and an app that infers emotional state,
sits in Health & Fitness, and answers "yes" to the new age-rating "medical or wellness topics"
question is a plausible candidate — this is an **automatic rejection that no amount of appeal
argument fixes**, because the fix is administrative. Apple's rejection language in this family is
consistent ([forum thread 750018](https://developer.apple.com/forums/thread/750018)):

> "The guideline 5.1.1(ix) requirements give users confidence that apps operating in highly
> regulated fields or that require sensitive user information are qualified to provide these
> services and will responsibly manage their data."

and the remedy Apple offers is to resubmit from an Organization account or have the Account Holder
convert the account.

**Probability assessment.** I would put it at roughly **30–40%** that a reviewer applies 5.1.1(ix)
to Aura. It is not a treatment app and does not handle clinical records, which is the usual trigger.
But "wellness app that infers mental state, has a chatbot, and reads everything you type" is exactly
the profile a cautious reviewer escalates. The asymmetry matters more than the probability:

- Cost of forming an LLC + D-U-N-S + converting to an Organization account: a few hundred dollars,
  1–4 weeks, and it must be done **before renewal** (Apple requires membership changes at renewal
  time — check the current renewal date in `notes/apple-account.local.md`).
- Cost of *not* doing it and being hit: a full rejection cycle, an account conversion under time
  pressure, App Store seller-name change, and the app appearing under the founder's personal legal
  name on a product whose users are managing mental health — which is also a personal-safety and
  doxxing consideration for a solo founder.

**Recommendation: form the entity and convert to an Organization account before first submission.**
It also fixes an unrelated problem — the App Store seller name is currently the founder's personal
name, which is a poor look for a trust-first privacy brand. **See ISSUES.**

### 1.6 Age rating

Apple replaced the old tiers on [24 July 2025](https://developer.apple.com/news/?id=ks775ehf):

> The updated system adds **13+, 16+, and 18+** to the existing **4+** and **9+** ratings
> (12+ and 17+ are removed), and adds required questionnaire topics covering **in-app controls,
> capabilities, medical or wellness topics, and violent themes**.
> "Please provide responses to the updated age rating questions for each of your apps by
> **January 31, 2026**, to avoid an interruption when submitting your app updates in App Store Connect."

Guideline 2.3.6:

> Answer the age rating questions in App Store Connect honestly so that your app aligns properly
> with parental controls. If your app is mis-rated, customers might be surprised by what they get,
> or it could trigger an inquiry from government regulators.

**What this means for Aura, correcting the repo's assumption:**

1. There are now **two separate things** and the repo conflates them:
   - the **App Store age rating**, which is derived from the questionnaire, enforced by iOS parental
     controls and Screen Time, and visible on the product page; and
   - the **in-app 18+ self-declaration gate**, which is a contractual/ToS device with no
     enforcement whatsoever and no effect on who can download the app.
   `planning/00-v1-scope.md` treats the in-app gate as if it delivered the legal effect
   ("Simplest legally — no COPPA, no Kids-category review"). It does not, on its own.
2. Aura must answer **yes** to the medical/wellness topics question. Answering no when the app's
   entire premise is emotional wellness is a 2.3.6 problem and a 2.3.1(a) problem.
3. On the questionnaire alone Aura probably lands around **13+ or 16+** (wellness/medical topics,
   infrequent/mild mature themes, no violence, no gambling, no user-generated content). Apple lets
   you set a **higher** rating than the questionnaire produces when "your app has a policy requiring
   a higher minimum user age" — Aura's 18+-only policy is exactly that case, so **manually raise the
   rating to 18+**.
4. Rating the app 18+ does not remove COPPA risk if the app is nonetheless attractive to and used by
   minors; it substantially reduces it, but the actual COPPA test is directed-to-children plus actual
   knowledge. Not a lawyer — this is a question for counsel (now in `pre-flight/02`).
5. The app must not contain a UGC surface. If the on-device bot's output is ever shared, exported, or
   made social, guideline 1.2 (updated 6 Feb and 8 June 2026 for chat and kid/teen safety) engages.

### 1.7 Guideline 2.5.2 — self-contained apps and the model download

Verbatim:

> **2.5.2** Apps should be self-contained in their bundles, and may not read or write data outside
> the designated container area, nor may they download, install, or execute code which introduces or
> changes features or functionality of the app, including other apps.

The prohibition is on **code**. Model weights are data, and shipping-then-downloading weights is
common practice. But "changes features or functionality of the app" is broad, and Aura's model
*is* the feature. See `docs/compliance/regulatory-landscape.md` §Licensing for the current state of
this question — it is not fully settled and the conservative choice is to **bundle the quantized
model in the app binary** rather than fetch it on first run, unless bundle-size limits force
otherwise.

### 1.8 Guideline 4.3(b) — the June 2026 "low value" tightening

Apple [revised 4.3(a) and 4.3(b) on 8 June 2026](https://developer.apple.com/news/?id=a233fmpw) to
add examples, targeting apps "indistinguishable from what's already widely available." Aura is
genuinely differentiated (content-aware keyboard trigger; nothing else in the category does this),
but the App Store description must make the differentiation legible in the first two sentences, or a
reviewer skimming a screen-time app sees the fortieth app blocker. This is a metadata-craft issue,
not a compliance issue — but it is a real rejection vector in 2026 that did not exist in 2024.

---

## 2. The Family Controls entitlement — blunt assessment

### 2.1 Process (verified July 2026)

- Two separate entitlements: `com.apple.developer.family-controls.development` (self-serve, use it
  now to build on device) and **Family Controls (Distribution)** (manual Apple grant, required to ship).
- Requested from **Certificates, Identifiers & Profiles → Identifiers → your App ID → Capability
  Requests**, by the **Account Holder** only.
- **Every extension bundle ID needs its own request.** Approving the host app does **not** approve
  `…deviceactivity`, `…shieldconfig`, or `…shieldaction`. Multiple developers in 2026 have had the
  host app approved and the extensions left pending, which makes the build unsignable and
  unsubmittable ([forum thread 821650](https://developer.apple.com/forums/thread/821650)).
- Apple's stated evaluation criteria, per the request flow and third-party write-ups
  ([Newly](https://newly.app/how-to/family-controls-entitlement)): Screen Time must be *central* to
  the app; the use case must fit **family safety, parental control, or personal digital wellbeing**;
  no usage data for advertising or profiling; all extension bundle IDs covered.

### 2.2 Turnaround, from 2026 evidence

Not the "few days" the repo assumes. Actual reports:

| Report | Submitted | Outcome |
|---|---|---|
| [thread 818553](https://developer.apple.com/forums/thread/818553) | 9 Mar 2026 | No approval, no rejection, no status. DTS: "file a code-level support request" |
| same thread, second dev | 4 Mar 2026 | Same — nothing |
| [thread 821650](https://developer.apple.com/forums/thread/821650) | 27 Mar 2026 | No response after 9 days |
| same thread, second dev | 29 Mar 2026 | Host app approved; **extensions still not approved**; build unsubmittable; escalated via code-level support (Case-ID 19354911) |

A DTS engineer's on-record reply in that thread:

> "Our team is working to clear the backlog. Please file a code-level support if you are still having issues."

Published guidance ranges from "about four business days to a few weeks"; the empirically observed
2026 range is **1–8+ weeks, with silence as the default state and no status UI.**

### 2.3 Does a solo indie with no shipped app get it? — honest answer

**Yes, probably — around 70–80% eventually approved.** This is the one piece of good news, and the
repo is right to have prioritised it.

Reasons for optimism:
- Apple's own criterion explicitly names **"personal digital wellbeing"**, which is precisely
  `.individual` authorization for the device owner. Aura is a textbook fit, arguably a better fit
  than the parental-control apps.
- The entitlement is granted per-App-ID by a triage team against use-case criteria. It is not a
  prestige gate; there is no published requirement to have shipped before, and small teams
  demonstrably hold it (one sec started as a solo project).
- The documented rejection reasons are all fixable and all about the *justification*: use case not
  central, justification too vague, extensions forgotten, or data used for ads/profiling.

Reasons for caution, and they are real:
- **The backlog is the actual risk, not the decision.** A 6–8 week wait with no status is the
  realistic planning assumption, and the extension-approval gap can add weeks *after* you think you
  are approved.
- Aura's justification is harder than a normal blocker's, because the shield is triggered by
  **content analysis of what the user types**, not by a schedule or a tap. A triage reviewer who
  reads "keyboard reads your messages and then locks your apps" without careful framing has an easy
  reason to decline.
- The founder must be Account Holder. `notes/apple-account.md` confirms this — good. **But if the
  5.1.1(ix) recommendation is taken and the account converts to an Organization, verify whether the
  conversion invalidates a pending or granted entitlement.** I could not find a definitive answer;
  the safe sequencing is **convert the account first, then request the entitlement.** That ordering
  matters and it changes the pre-flight sequence.

### 2.4 Impact on the plan if it is denied or stalls

The scope doc makes the shield 1 of 6 v1 capabilities (§A-4) and makes the bot's *explanation of the
lockout* the heart of the experience (§A-3). If the entitlement never lands:

- §A-4 dies outright.
- §A-3 is gutted — the bot's premise is "I locked your apps, here's why." With no lock, it becomes a
  reflection chatbot, which is a much weaker and much more 1.4.1-exposed product.
- What survives: the offline keyboard (§A-0), content detection (§A-1), the in-keyboard nudge (§A-2),
  and learning over time (§A-5). That is still a coherent product — "a keyboard that makes you pause"
  — and it is the honest fallback.

**Recommendation:** the build plan should not treat the shield as load-bearing until the entitlement
email arrives. Sequence §A-0/§A-1/§A-2 first (they need no entitlement), submit the entitlement
request on day one, and hold §A-3's copy generic enough that it works with or without a lock.

### 2.5 The rewritten request

Rewritten to maximise approval odds — see `pre-flight/01-family-controls-entitlement-request.md`.
The main changes: lead with the platform-sanctioned category words, put `.individual` authorization
and user pre-selection in the first sentence, name every framework and every bundle ID explicitly,
state the no-advertising/no-profiling position affirmatively, and — critically — **describe the
trigger without saying "reads what you type"** while remaining completely truthful.

---

## 3. Submission checklist

Everything below is a discrete item to tick before hitting Submit. Items marked **⚑** are the ones
most likely to be missed and most likely to cause a rejection.

### 3.1 Account and identity

- [ ] **⚑** Apple Developer account is an **Organization**, not Individual (§1.5). D-U-N-S obtained;
      legal entity formed; conversion completed **before** membership renewal.
- [ ] Seller name and App Store display name are the entity name, and the entity name matches the
      name used in the app, on the landing page, and in the privacy policy (this exact mismatch is
      what got the app in forum thread 750018 rejected).
- [ ] Account Holder role confirmed (required for entitlement requests).
- [ ] Trader status / trader contact details completed (required in the EU under the DSA; App Store
      Connect blocks EU distribution without it).

### 3.2 Identifiers, capabilities, entitlements

- [ ] App IDs registered: `com.jasperdeen.aura`, `.keyboard`, `.deviceactivity`, `.shieldconfig`, `.shieldaction`
- [ ] App Group `group.com.jasper.aura` created and added to host + keyboard + all extensions
- [ ] Family Controls (**Development**) enabled for on-device work
- [ ] **⚑** Family Controls (**Distribution**) requested **separately for every bundle ID above** —
      record submission date and case ID for each
- [ ] Keyboard `Info.plist`: `RequestsOpenAccess = YES`, and **nothing else** privacy-sensitive requested
- [ ] **⚑** `PrivacyInfo.xcprivacy` present in **host app and every extension target**, declaring
      required-reason API usage. For App-Group `UserDefaults` from an extension the reason code is
      **`1C8F.1`** (App Group shared access); for app-only defaults it is **`CA92.1`**. Getting this
      wrong produces an automated ITMS email, not a human rejection, and blocks the upload
      ([Apple: Privacy manifest files](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files))
- [ ] Third-party SDK privacy manifests present for every SDK that has one (MLX ships as source, so
      verify whether a manifest is needed — see licensing doc)

### 3.3 App Store Connect metadata

| Field | Requirement | Aura's answer |
|---|---|---|
| App name | ≤30 chars, unique, no trademarked terms (2.3.7) | `Aura` — **⚑ check availability; "Aura" is a crowded name on the App Store, including a well-known identity-protection app. A conflict here is a 2.3.7 / 5.2 problem and possibly a trademark problem. Verify before anything else is built.** |
| Subtitle | ≤30 chars, no unverifiable product claims (2.3.7) | Must pass `claims-language.md`. Not "Detects when you're upset." |
| Description | Accurate, describes core experience (2.3) | Must state on-device processing, Full Access purpose, and 18+ in the first paragraph |
| Promotional text | Claims-checked | — |
| Keywords | No trademarked terms, no competitor names, no medical condition names | **⚑ Do not keyword-target "bipolar", "anxiety", "BPD", "impulse control", "mania". This is the single fastest way to convert Aura from wellness to healthcare in a reviewer's mind, and it is also an FDA intended-use problem (see `docs/claims-language.md`).** |
| Category | Primary: **Health & Fitness** or **Productivity**; Secondary optional | **⚑ Decision needed.** Health & Fitness maximises discovery but invites 1.4.1 and 5.1.1(ix). Productivity or Utilities is the lower-scrutiny choice and is defensible for a keyboard. **Recommendation: Productivity primary, Health & Fitness secondary — or no secondary at all for v1.** See ISSUES. |
| Support URL | Live, real, reachable | Required |
| Marketing URL | Optional; if present, claims-checked (2.3.1 covers marketing outside the App Store too) | — |
| Privacy Policy URL | **Hard requirement** for any app, enforced strictly for keyboards (5.1.1(i)) | `docs/compliance/privacy-policy-draft.md` → published page |
| Copyright | Entity name + year | — |
| Age rating | Questionnaire answered honestly incl. **medical/wellness = yes**; then **manually raised to 18+** (§1.6) | — |
| Content rights | Declare third-party content (the model weights — see licensing) | — |
| Export compliance | Uses encryption? Answer honestly. If only HTTPS + platform crypto, the exemption applies but must still be declared | — |
| Pricing | Free for v1 (§1.3 — a choice, not a requirement) | — |
| Availability | **⚑ Decide EU availability deliberately.** See `regulatory-landscape.md` — EU distribution engages the AI Act transparency analysis and DSA trader obligations. Shipping US-only for v1 is a legitimate risk-reduction move. |

### 3.4 Screenshots and previews

- [ ] Minimum 3 screenshots for the largest supported iPhone class. Primary size **1320 × 2868**
      (6.9"); 6.5" required if 6.9" absent. Exact pixel dimensions — App Store Connect rejects
      off-by-one.
- [ ] Screenshots show the app **in use**, not splash/title art (2.3.3)
- [ ] **⚑** Screenshot text must be 4+-appropriate (2.3.8) **and** claims-compliant. Every word of
      screenshot overlay copy goes through `claims-language.md`. A screenshot reading "Aura noticed
      you're spiralling" is a rejection in two guidelines at once.
- [ ] **⚑** Do not screenshot the Full Access permission alert or mirror its wording — alert
      mirroring reads as a dark pattern under 5.1.1(iv)
- [ ] If an app preview video is used, it must be screen capture of the app itself (2.3.4)

### 3.5 App privacy details (the "nutrition label")

Answer against `pre-flight/03-privacy-posture.md`'s inventory table, and make sure the two documents
can never drift. Expected answers for v1:

| Data type | Collected? | Notes |
|---|---|---|
| Health & Fitness | **⚑ Judgement call.** Apple defines this category as "any information related to health, wellness, or motion tracking." An escalation score arguably qualifies. | If the score never leaves the device, it is **not "collected"** in Apple's sense (collection means transmitted off device). Declare **not collected** *only if the opt-in aggregate-stats upload is off by default or cut from v1.* |
| Sensitive Info | No | Apple's Sensitive Info category is race/ethnicity, sexual orientation, pregnancy, disability, religion, union membership, political opinion. Emotional state is not in that list. |
| User Content | **⚑** Reflection text and user-written rule/prompt text are User Content **if uploaded**. On-device only → not collected. | The Twilio path is the one to watch — see below |
| Diagnostics | Yes, if crash reporting ships | Linked/not-linked and tracking answers must be honest |
| Usage Data | Yes, if opt-in aggregate stats ship | Must be genuinely opt-in (5.1.1(ii)) |
| Identifiers | No | No ad IDs, no ATT prompt |

- [ ] **⚑ Cut or gate the Twilio accountability-partner SMS for v1.** It is the only path that sends
      anything about the user's emotional state to a third party and to a *different human*. It turns
      a clean "nothing leaves the device" label into a disclosure with third-party sharing (5.1.2(i)
      requires explicit permission and clear disclosure of third-party sharing), and under
      Washington's My Health My Data Act "sharing" carries a separate consent burden (see
      `regulatory-landscape.md`). The privacy story is worth more than the feature. **See ISSUES.**
- [ ] Privacy label matches the privacy policy matches the app's actual behaviour, verified by a
      network-egress audit build (`pre-flight/03` enforcement checklist)

### 3.6 Review notes — the highest-leverage document in the submission

App Review will not find Aura's features by exploring. A keyboard requires the reviewer to install
it in Settings, and Screen Time requires an authorization grant. **If the reviewer cannot reach the
feature, the app is rejected as non-functional or "unable to review."** Write the notes as a script.

Required contents:

- [ ] **No account required** — state it explicitly so the demo-account fields are not flagged empty.
      Aura has no login (correct per 5.1.1(v): "If your app doesn't include significant account-based
      features, let people use it without a login").
- [ ] **Step-by-step keyboard enablement:** Settings → General → Keyboard → Keyboards → Add New
      Keyboard → Aura → tap Aura → Allow Full Access. With the exact strings and the note that the
      device will show a system warning.
- [ ] **Step-by-step Screen Time authorization**, and what to do if the entitlement is not yet
      granted on the review build.
- [ ] **⚑ A documented, deterministic way to trigger the classifier.** The reviewer will type "hello"
      and see nothing. Provide either a debug/review setting that forces sensitivity to maximum, or a
      documented trigger phrase. **This must be disclosed in the review notes** — an undisclosed
      hidden trigger is a 2.3.1(a) violation ("Don't include any hidden, dormant, or undocumented
      features"), and 2.3.1(a) also requires that "all new features, functionality, and product
      changes must be described with specificity … (generic descriptions will be rejected)."
- [ ] **A pre-emptive 4.4.1 paragraph** explaining that the keyboard is fully functional with Full
      Access off, that no keystroke data is stored or transmitted, and that the only data crossing the
      App Group boundary is a coarse category band, a coarse length bucket, and a 15-minute-rounded
      timestamp — no continuous score, no app identifier.
- [ ] **A pre-emptive 1.4.1 paragraph**: Aura makes no diagnostic, therapeutic, or measurement claim;
      it does not measure any physiological parameter; the output is a user-configured reminder to
      pause. Cite the FDA General Wellness position in one sentence (see `claims-language.md`).
- [ ] **A pre-emptive 4.10 paragraph** if and when a paid tier exists.
- [ ] A link to the privacy policy and to the "what Aura stores / doesn't" page.
- [ ] Contact email that is monitored hourly during review.

### 3.7 Build and functional gates

- [ ] Keyboard fully functional with Full Access **off** — real keys, autocorrect, globe key,
      no nag wall, no degraded typing (4.4.1)
- [ ] Keyboard never blocks typing under any condition, including classifier failure
- [ ] `needsInputModeSwitchKey` honoured; `advanceToNextInputMode()` wired
- [ ] Keyboard memory footprint under the extension jetsam limit on the oldest supported device
- [ ] No private API usage; no attempt to detect the foreground app from the keyboard
- [ ] VoiceOver / Dynamic Type pass on keyboard, nudge card, shield UI, and onboarding (R14; also a
      1.5/4.x quality vector and increasingly an accessibility-law issue in the EU)
- [ ] Account deletion not applicable (no accounts) — but a **data deletion** control exists for
      on-device signals, and the privacy policy describes it (5.1.1(i) requires describing how a
      user revokes consent and requests deletion)

---

## 4. Mock rejection dry-run

Three most likely rejection letters, written as Apple writes them, with the prepared response.
Rehearse these before submitting; do not compose them under a 24-hour clock.

---

### RJ-1 — Guideline 4.4.1 / 5.1.1 · Keyboard scope and data use

> **Guideline 4.4.1 - Design - Extensions**
>
> We noticed that your app's keyboard extension collects user activity that is not used to enhance
> the functionality of the keyboard extension on the device. Specifically, the keyboard extension
> analyzes the content the user types and uses that analysis to restrict the user's access to other
> applications.
>
> **Next Steps**
>
> Please revise your app so that the keyboard extension only collects user activity to enhance the
> functionality of the user's keyboard extension on the iOS device.
>
> If you believe your app does comply, please reply to this message in App Store Connect and provide
> detailed information as to how your app complies with this guideline.

**Probability: high — the most likely single rejection.** This is Aura's most novel behaviour and
the guideline bullet was not written with it in mind.

**Prepared response (reply in Resolution Center, no resubmission needed):**

> Thank you for the review. We would like to clarify how Aura's keyboard extension works, as we
> believe it complies with 4.4.1.
>
> 1. **The keyboard extension does not collect user activity.** Typed characters are held in an
>    in-memory ring buffer inside the extension process, are never written to disk, never leave the
>    device, and are overwritten continuously. No keystroke, no message, and no text of any kind is
>    persisted or transmitted by the extension or the containing app.
> 2. **The keyboard's own function is enhanced by the analysis.** The classifier's primary output is
>    an in-keyboard reflection card — a feature of the keyboard itself, displayed inside the keyboard's
>    input view. This is the default and only behaviour unless the user takes an additional,
>    separate action described below.
> 3. **The keyboard does not restrict access to any app.** The only value the extension writes to the
>    shared App Group container is a numeric structure containing a score, a rule identifier, and a
>    timestamp. It contains no text. The containing app reads that value and applies a Screen Time
>    shield **only** to apps the user personally selected in advance using Apple's
>    `FamilyActivityPicker`, for a duration the user personally configured, under a rule the user
>    personally created. The user may lift the shield at any time. The keyboard extension itself has
>    no ability to shield anything.
> 4. **This is off by default.** Shielding requires the user to grant Screen Time authorization, to
>    select apps, and to create at least one rule. A user who never does this has a keyboard, a
>    reflection card, and nothing else.
>
> We have added [screenshots / a screen recording] showing the default state and the
> user-configuration flow, and expanded the review notes with reproduction steps.

**If Apple holds the line:** the fallback that preserves the most product is to move the shield
trigger entirely into an explicit user action — the nudge card offers a "lock my apps" button that
the *user* taps. That removes the automatic keyboard→shield link, keeps the classifier as pure
keyboard enhancement, and costs the "it just happens" magic. **This fallback should be designed
before submission, not after rejection.**

---

### RJ-2 — Guideline 1.4.1 · Physical Harm (the LLM's mouth)

> **Guideline 1.4.1 - Safety - Physical Harm**
>
> Your app provides medical-related information or treatment advice without appropriate regulatory
> clearance. Specifically, your app's conversational feature responds to statements about the user's
> emotional state with guidance.
>
> **Next Steps**
>
> To resolve this issue, please remove the medical or treatment-related content from your app, or
> provide documentation of regulatory clearance for the features in question.

**Probability: high, and rising with every token the model is allowed to generate freely.** Forum
thread 772732 shows Apple flagging *"I'm here and ready to listen"* as the offending content. Aura's
model will say things much closer to the line, in an emotionally loaded moment, and — this is the
part the repo has not confronted — **you cannot fully predict what a 3.8B-parameter model will say.**

**Prepared response:**

> Thank you for the review. Aura makes no diagnostic, therapeutic, or preventive claim, and we would
> like to describe the controls on the conversational feature.
>
> 1. Aura does not name, detect, diagnose, treat, or reference any disease or condition. It does not
>    measure any physiological parameter. Its output is a reminder to pause before sending a message
>    the user may regret.
> 2. The conversational feature operates within a constrained system prompt and a hard refusal layer.
>    It is restricted to discussing the message the user was composing and the rule the user
>    configured. It is instructed and filtered to decline any request for advice about health,
>    diagnosis, medication, or treatment, and to decline any discussion of self-harm, directing the
>    user to appropriate resources instead.
> 3. Every output passes a deterministic post-generation filter that blocks a denylist of clinical and
>    diagnostic vocabulary before display. [Attach the denylist.]
> 4. The app is rated 18+ and its App Store description, screenshots, and in-app copy contain no
>    health, medical, or treatment claims.
>
> [If a specific string was cited:] We have removed the flagged text and revised the system prompt so
> the model cannot produce phrasing of that form. Build [N] is attached.

**Structural prerequisites — these must exist in the build before submission, or the response above
is a lie:**

- [ ] A frozen, reviewed system prompt, version-controlled and diffable
- [ ] A **post-generation output filter** with a clinical-term denylist, applied before display —
      not a prompt instruction, an actual code gate
- [ ] A self-harm / crisis input detector that hard-routes to a static, non-generated resource card
      and never invokes the model (scope §B-1 defers *detection as a feature*; it does not excuse
      having no floor under the chatbot when a user types "I want to die")
- [ ] An adversarial red-team suite over the model's outputs, with results logged
- [ ] A logged, reproducible generation path so a flagged string can be traced to a prompt

**This is the single biggest unbudgeted work item in the compliance surface, and it is on the
critical path for §A-3. See ISSUES.**

---

### RJ-3 — Guideline 5.1.1(ix) · Individual developer in a regulated field

> **Guideline 5.1.1(ix) - Legal - Privacy - Data Collection and Storage**
>
> Your app provides services in a highly regulated field but was submitted by an individual
> developer. Apps that provide services in highly regulated fields or that require sensitive user
> information should be submitted by a legal entity that provides the services, and not by an
> individual developer.
>
> **Next Steps**
>
> Please have the app submitted by an Apple Developer Program account enrolled as an organization.
> Alternatively, the Account Holder may request that the account be converted to an organization by
> contacting Apple Developer Support.

**Probability: 30–40%. There is no argument that wins this one.** Apple's position in this family of
rejections is administrative, and the forum record (thread 750018) shows Apple explicitly refusing
documentary workarounds: *"you cannot resolve this issue with documentation showing permission to
publish this app on behalf of the content owner or institution."*

**Prepared response — two branches:**

*Branch A (recommended — do the work in advance so this branch never runs):* form the entity and
convert the account **before** first submission. Then this rejection cannot occur.

*Branch B (if it happens anyway):*

> Aura is a general wellness product. It does not provide healthcare services, does not connect users
> to healthcare providers, does not handle protected health information, and does not collect or
> transmit any health data — all analysis is performed on device and no user text is stored or
> transmitted. We believe guideline 5.1.1(ix) is not engaged.
>
> Notwithstanding, we have [begun / completed] conversion of our Apple Developer Program membership to
> an organization enrolment under [Entity], D-U-N-S [number]. We will resubmit from that account.

The argument in the first paragraph is worth making once — it is true and it occasionally works —
but **do not plan around it winning.** Budget the entity formation.

---

### Honourable mentions (lower probability, still rehearse)

| Guideline | Trigger | One-line prep |
|---|---|---|
| 2.1 App Completeness | Reviewer cannot enable the keyboard or reach the classifier | Fixed by §3.6 review notes; this is the most common keyboard rejection of all |
| 2.3.1(a) | An undocumented review/debug trigger | Document it in review notes, or remove it |
| 5.1.1(i) | Privacy policy is missing, unreachable, or does not describe deletion | `privacy-policy-draft.md` must be published and live before submission |
| 2.3.7 / 5.2 | "Aura" collides with an existing App Store app or trademark | **Check now.** Renaming after launch costs everything. |
| 4.3(b) | Reads as another generic app blocker | Lead the description with the keyboard trigger, not with blocking |
| 4.10 | A future paid tier prices shield duration or app count | Price the reflection layer, never the shield parameter (§1.3) |

---

## 5. Pre-submission dry run (do this, in this order)

1. Form the entity; convert to Organization; verify at renewal timing. *(4–6 weeks lead time.)*
2. Verify the "Aura" name is clear on the App Store and in trademark search.
3. Submit Family Controls (Distribution) for **all five** bundle IDs on day one of development.
4. Publish the privacy policy and ToS at stable URLs.
5. Build the claims-compliance gate: frozen system prompt, output denylist filter, crisis floor,
   red-team suite. Run it. Keep the results.
6. Run an internal mock review against §3 with someone who has not seen the app, on a clean device,
   using only the review notes.
7. Run the network-egress audit build (`pre-flight/03`).
8. Reconcile privacy label ↔ privacy policy ↔ actual code, line by line.
9. Submit. Expect RJ-1 or RJ-2. Respond from the prepared text within hours, not days.

---

**Reminder: not legal advice.** Section 1.5, 1.6, and the whole of §4 raise questions that should be
put to counsel via `pre-flight/02-fda-lawyer-consult-briefing.md` before submission.
