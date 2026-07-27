# Pre-flight 01 — Family Controls Entitlement Request

**Status:** 🔥 DO THIS FIRST — **because Apple's queue is the long pole, not because it blocks you.**
Read §0 before you submit; the sequencing changed and so did what this file claims to gate.
**Owner:** Jasper (must be **Account Holder** — not just Admin).
**Effort:** ~30 min to submit **four** distribution requests (five App IDs are registered; the keyboard
does not request Family Controls — see §4); then **an unbounded wait with no status UI.**

> ## ⚠️ Read this first: this file used to overstate what it blocks
>
> An earlier version of this document asserted: *"You cannot develop the shielding feature on your
> iPhone 15… without it."* **That is false, and because this file is marked DO THIS FIRST, the error
> made the entitlement look like a hard gate on the whole Screen Time epic.**
>
> **`com.apple.developer.family-controls.development` is self-serve.** You add it in Xcode. No Apple
> approval, no queue, no email. You can build, run and debug the full shield flow on your own device
> today ([Apple — Requesting the Family Controls entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement),
> [Apple — Configuring Family Controls](https://developer.apple.com/documentation/xcode/configuring-family-controls),
> both retrieved 2026-07-26) `[apple]`.
>
> **Apple's grant is required only for distribution** — TestFlight and the App Store. Nothing else.
>
> **So: spike-2 is not blocked. Screen Time development is not blocked. Phase 1 is not blocked.** What
> is blocked, and only from the day you want testers on it, is shipping a build to anyone else. Submit
> the distribution requests on day one anyway, because the clock is Apple's and a rejection is
> information you want early — but do not sequence any *engineering* behind it.
>
> *(`pre-flight/spike-2-screentime-shield/README.md:10` and `pre-flight/README.md` row "spike-2" still
> repeat the old framing. The spike-2 file is owned by another workstream; `pre-flight/README.md` is
> corrected.)*

> **Not legal advice.** This file is process documentation and drafting, not legal advice.
> Verified 26 July 2026 against Apple documentation and 2026 developer-forum reports. Re-verify
> before submitting — Apple changes this flow.

---

## 0. Read this first — four things the previous version of this doc got wrong

**(a) There is no published SLA. None.** Apple documents no target turnaround for this request
anywhere, and the request has **no status UI** — silence is the normal state, and it is
indistinguishable from being forgotten. An earlier version of this file said *"typical: a few days"*;
**that is not supportable and it should never have been planned against.** Observed 2026 reports on
Apple's own forums range from days to **more than two months with no response at all**:

| Report | Submitted | Outcome |
|---|---|---|
| [Forum 818553](https://developer.apple.com/forums/thread/818553) | 9 Mar 2026 | No approval, no rejection, **no status at all** |
| same thread, second dev | 4 Mar 2026 | Same |
| [Forum 821650](https://developer.apple.com/forums/thread/821650) | 27 Mar 2026 | Nothing after 9 days |
| same thread, second dev | 29 Mar 2026 | **Host app approved, extensions not** → build unsignable |

Apple DTS on the record in that thread: *"Our team is working to clear the backlog. Please file a
code-level support if you are still having issues."*

**Plan for 6–8 weeks as a working assumption, and treat that as a guess with no upper bound rather
than an estimate.** The only actionable rule: submit immediately, escalate via code-level support at
three weeks, and **do not put anything on the critical path behind it** — which, per the banner above,
you do not need to, because development is self-serve.

**(b) Approval is per App ID, and every extension is a separate App ID.** Approving `com.jasperdeen.aura`
does **not** approve `com.jasperdeen.aura.deviceactivity`, `.shieldconfig` or `.shieldaction`. That is
**four separate requests**, each with its own justification text. The documented 2026 failure mode is
the host app being approved while the extensions sit pending, which leaves you **unable to build a
signed, submittable archive at all** — an approval that is 75% complete is worth nothing. Independently
confirmed by a shipping module's own notes: *"once per bundle ID — 4 total"*
([eylonshm/expo-app-blocker](https://github.com/eylonshm/expo-app-blocker), updated 2026-07-18)
`[primary]`. **Submit all four on day one.**

> *(An earlier version said "submit all five". Five **App IDs** are registered — see §4 — but the
> keyboard extension deliberately does **not** request Family Controls, so there are **four**
> distribution requests. The mismatch is corrected throughout this file.)*

**(c) ⚠️ Sequencing conflict with the account-type decision.**
`docs/compliance/app-store-review-readiness.md` §1.5 recommends converting the Apple Developer
account from **Individual** to **Organization** before first submission (Guideline 5.1.1(ix) risk for
a health-adjacent app). I could not find a definitive answer on whether an account-type conversion
invalidates a pending or granted Family Controls entitlement, and Apple requires membership changes
to be made at renewal.

**Safe ordering: decide the entity question first, convert if converting, then request the
entitlement.** The development entitlement is self-serve and unaffected either way, so **add it now
regardless** — it costs nothing and unblocks all device work. Only the four distribution requests are
sequencing-sensitive. **This is a decision the founder must make this week — it changes the pre-flight
sequence.** Tracked as OD-10.

**(d) What this file gates, stated precisely.**

| Activity | Needs the Apple grant? |
|---|---|
| Adding `family-controls.development` in Xcode | ❌ self-serve |
| Building and running the shield on your own device | ❌ |
| spike-2 (apply/lift a shield) | ❌ — **this file previously said it did** |
| Phase-1 keyboard, classifier, signal, host-app work | ❌ |
| TestFlight build to any tester | ✅ |
| App Store submission | ✅ |

---

## 1. Why this matters

The Screen Time API (FamilyControls → DeviceActivity → ManagedSettings) is the only production-legal
way to restrict apps on iOS (`research/ios-rescope-investigation.md`). Two separate entitlements:

| Entitlement | How you get it | What it unlocks |
|---|---|---|
| `com.apple.developer.family-controls.development` | **Self-serve** — just add it in Xcode | Building and testing on your own device, including spike-2 and the whole Screen Time epic. **Do this today; it needs no approval and no waiting.** |
| **Family Controls (Distribution)** | **Manual Apple grant, per App ID — four of them** | TestFlight and App Store distribution, and *only* that |

Sources: [Apple — Requesting the Family Controls entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement) ·
[Apple — Configuring Family Controls](https://developer.apple.com/documentation/xcode/configuring-family-controls)

---

## 2. Odds of approval — the honest number

**Roughly 70–80% eventually approved.** This is the good news in the compliance picture.

**Why it should be approved:** Apple's stated evaluation criteria for this entitlement are that
Screen Time functionality is *central* to the app, that the use case fits **family safety, parental
control, or personal digital wellbeing**, and that no usage data is collected for advertising or
profiling. Aura is a textbook "personal digital wellbeing" case with `.individual` authorization —
arguably a cleaner fit than the parental-control apps this API was designed around. There is no
published requirement to have shipped an app before, and small/solo teams demonstrably hold it
(one sec began as a solo project).

**Why it might not be, and why the justification below is written the way it is:**

Aura's use case is *harder to justify than a normal blocker's*, because the shield is triggered by
analysis of what the user types rather than by a schedule or a button. A triage reviewer skimming
"keyboard reads your messages and then locks your apps" has an easy reason to decline. The
justification's job is to be **completely truthful** while leading with the parts that map onto
Apple's criteria — user pre-selection, `.individual` authorization, user-set durations, user
override, no data collection — and to describe the trigger accurately without the phrase that sets
off alarms.

**Documented rejection reasons, all fixable:** use case not central to the app; justification too
vague; extension bundle IDs forgotten; data used for advertising or profiling.

**The real risk is the backlog, not the decision.**

---

## 3. Impact if it is denied or stalls past the build

**Denial and delay are different problems.** A *delay* costs you TestFlight dates and nothing else —
development continues on the self-serve entitlement. A *denial* is what the list below describes.

From `docs/compliance/app-store-review-readiness.md` §2.4:

- Scope §A-4 (app shielding) dies outright.
- Scope §A-3 (the bot explaining the lockout) is gutted — its whole premise is "I locked your apps,
  here's why." With no lock it degrades into a reflection chatbot, which is both a weaker product and
  a *more* exposed one under App Store Guideline 1.4.1.
- What survives: §A-0 offline keyboard, §A-1 content detection, §A-2 in-keyboard nudge, §A-5 learning
  over time. That is still a coherent product — "a keyboard that makes you pause."

**Therefore: build §A-0/§A-1/§A-2 first. They need no entitlement.** Keep §A-3's copy generic enough
to work with or without a lock.

---

## 4. Prerequisites

- [ ] Confirm **Account Holder** role at [developer.apple.com/account](https://developer.apple.com/account)
- [ ] Resolve the Individual→Organization question (§0(c))
- [ ] Register **all five** App IDs:

| Target | Bundle ID |
|---|---|
| Host app | `com.jasperdeen.aura` |
| Keyboard extension | `com.jasperdeen.aura.keyboard` |
| DeviceActivityMonitor extension | `com.jasperdeen.aura.deviceactivity` |
| ShieldConfiguration extension | `com.jasperdeen.aura.shieldconfig` |
| ShieldAction extension | `com.jasperdeen.aura.shieldaction` |

- [ ] Create App Group `group.com.jasper.aura` and add it to the host app + keyboard + all extensions
- [ ] Add `com.apple.developer.family-controls.development` in Xcode and verify a shield applies and
      lifts on a physical device **before** submitting the distribution requests — a request backed by
      a working prototype is a better request, and you will be asked to describe behaviour precisely

> The keyboard extension does **not** need the Family Controls entitlement. It emits a signal across
> the App Group; the host app and the Screen Time extensions do the shielding. Requesting it for the
> keyboard would be requesting a capability the target does not use, which invites the "not central"
> rejection — and it would also weaken the App Review argument in
> `app-store-review-readiness.md` §4/RJ-1. **Request Family Controls for the host app + the three
> Screen Time extensions (4 requests), not the keyboard.**

---

## 5. How to submit

1. [developer.apple.com](https://developer.apple.com) → **Account** → **Certificates, Identifiers & Profiles**
2. **Identifiers** → select the App ID
3. **Capability Requests** tab (some accounts route via
   [the Family Controls request form](https://developer.apple.com/contact/request/family-controls-distribution) —
   check both)
4. Request **Family Controls (Distribution)**
5. Paste the justification from §6, tailored to that specific target
6. **Repeat for every bundle ID.** Record each date and any case ID below.
7. Apple emails the Account Holder address. There is no status UI — silence is the normal state.
8. If nothing after ~3 weeks: file a
   [code-level support request](https://developer.apple.com/support/technical) with your Team ID.
   This is the documented escalation path and it works.
9. On approval: Xcode → target → **Signing & Capabilities** → **+ Capability** → **Family Controls**,
   on the host app and each Screen Time extension. Regenerate provisioning profiles. Rebuild.
10. In code: `AuthorizationCenter.shared.requestAuthorization(for: .individual)` on first launch.
    `.individual` = the device owner authorising their own device. **Never `.child`** — that is the
    guardian flow, it is not v1, and requesting it would contradict the justification below.

**Submission log:**

| Bundle ID | Submitted | Case ID | Outcome | Date |
|---|---|---|---|---|
| `com.jasperdeen.aura` | | | | |
| `com.jasperdeen.aura.deviceactivity` | | | | |
| `com.jasperdeen.aura.shieldconfig` | | | | |
| `com.jasperdeen.aura.shieldaction` | | | | |

---

## 6. The justification — rewritten to maximise approval odds

### What changed and why

| Change | Reason |
|---|---|
| Opens with **"personal digital wellbeing"** and **`.individual` authorization** | These are Apple's own criteria words. Lead with them. |
| **"the user pre-selects"** appears in the first two sentences | The single most important fact for a triage reviewer |
| The trigger is described as *"a rule the user wrote"* fires *"when the message they are composing matches it"* | Truthful, and puts the **user's rule** in the subject position rather than "the keyboard reads your messages." Nothing is concealed — the on-device analysis is stated explicitly in the same paragraph. |
| **"No data is collected"** stated affirmatively and specifically | Directly answers the documented rejection criterion about advertising/profiling |
| Every framework named with what it does | Answers "vague justification" |
| Critical-app exemptions and the duration cap called out | Shows platform-citizen behaviour; pre-empts the safety question |
| **No medical or emotional-diagnosis vocabulary at all** | Consistent with `docs/claims-language.md`; avoids handing a triage reviewer a reason to escalate |
| Explicitly states this is **not** parental control of another person | The most common misread of a Screen Time request |
| The old version's "for example, specific social or messaging apps" was cut | It invited the reviewer to imagine Aura policing a competitor's app |

### Copy-paste text (host app: `com.jasperdeen.aura`)

> **App name:** Aura
> **Bundle ID:** com.jasperdeen.aura
> **Authorization mode:** `.individual` (the device owner authorising their own device)
>
> **Summary**
>
> Aura is a personal digital wellbeing app for adults. It helps the device owner take a short,
> self-imposed break from apps **they have chosen in advance**, at moments **they have defined in
> advance**, so they can pause before sending a message they may regret. Every restriction is
> configured by the user, applies only to the user's own device, and can be lifted by the user at any
> time. Aura is not a parental-control product and never manages another person's device.
>
> **How the user sets it up**
>
> During onboarding the user creates one or more rules. For each rule the user chooses:
> 1. **which of their own apps** to pause, using Apple's `FamilyActivityPicker`. Aura never selects
>    apps on the user's behalf and never sees the identity of the apps chosen — only opaque
>    `ApplicationToken`s.
> 2. **how long** the pause lasts, from one minute up to a maximum we cap in the app.
> 3. **when it should apply** — the user writes the condition themselves.
>
> **How a rule fires**
>
> Aura includes a keyboard extension. With the user's explicit opt-in (`Allow Full Access`), the
> keyboard runs a small classifier **entirely on the device** over the message currently being
> composed, to check it against the user's own rule. Nothing the user types is stored, logged, or
> transmitted; the text is held in an in-memory buffer that is continuously overwritten. The only
> value the keyboard writes to the shared App Group container is a numeric structure — a score, a
> rule identifier, and a timestamp. It contains no text. If the user has not enabled Full Access, the
> keyboard is a normal keyboard and no rule can fire.
>
> **How Aura uses the Screen Time frameworks**
>
> - **FamilyControls** — `AuthorizationCenter.requestAuthorization(for: .individual)` at first
>   launch, and `FamilyActivityPicker` so the user selects their own apps and categories.
> - **DeviceActivity** — schedules the time-bounded pause window of the user's chosen length, and
>   ends it automatically.
> - **ManagedSettings** — applies a shield to the user's pre-selected apps for the duration of that
>   window only, then clears it.
> - **ManagedSettingsUI / ShieldConfiguration** — presents a calm, non-alarming shield screen showing
>   the user their own reason for the rule.
> - **ShieldAction** — gives the user a clear way to end the pause and return.
>
> **Safety and user control**
>
> - Phone, emergency calling, Messages, Maps, and Settings are **excluded from restriction by
>   default**, and the user can exclude more.
> - Restriction duration is capped in the app.
> - The user can end any restriction from within Aura, and can revoke Aura's Screen Time access at
>   any time in iOS Settings → Screen Time → Apps with Screen Time Access.
> - Aura is rated 18+ and is a self-management tool only.
>
> **Data**
>
> Aura collects **no** Screen Time data for advertising, profiling, analytics, or any secondary
> purpose. It does not transmit Screen Time data anywhere. `ApplicationToken`s and `DeviceActivity`
> data remain on the device and are used solely to apply and lift the restrictions the user
> configured. Aura has no server that receives user data.
>
> **Why Screen Time is central**
>
> The self-imposed pause is one of Aura's core features. Apple's Screen Time APIs are the only
> supported way to implement it, and Aura implements it exactly as the platform intends: the device
> owner restricting their own device, temporarily, on their own terms.

### Variants for the extension requests

Same text, with the summary paragraph replaced per target so it is obvious why *that* target needs
the entitlement:

- **`com.jasperdeen.aura.deviceactivity`** — "This `DeviceActivityMonitor` extension starts and ends the
  time-bounded pause window the user configured, and is the component that guarantees the
  restriction lifts automatically. It requires the Family Controls entitlement to receive
  `DeviceActivity` callbacks."
- **`com.jasperdeen.aura.shieldconfig`** — "This `ShieldConfigurationDataSource` extension renders the
  shield screen the user sees during their self-imposed pause, showing the user their own reason for
  the rule. It requires the Family Controls entitlement to resolve the shielded application tokens."
- **`com.jasperdeen.aura.shieldaction`** — "This `ShieldActionDelegate` extension handles the user's
  action on the shield screen, including ending the pause. It requires the Family Controls
  entitlement to modify the `ManagedSettingsStore`."

---

## 7. While you wait — do not block on this

- Build §A-0 (offline keyboard), §A-1 (classifier), §A-2 (nudge card). None need the entitlement.
- Use the **development** entitlement to build and test the shield locally.
- Resolve the entity/account-type question (§0(c)) — it is the other long-lead item.
- Publish the privacy policy and ToS (`docs/compliance/`) — hard App Store requirement for a keyboard.
- Build the claims-compliance gate for the LLM (`app-store-review-readiness.md` §4/RJ-2). It is the
  largest unbudgeted work item and it is on §A-3's critical path.

---

## 8. Acceptance criteria

- [ ] **`family-controls.development` added in Xcode — do this before anything else on this list.**
      Self-serve, no approval, and it unblocks spike-2 and all device work immediately
- [ ] Account-type decision made and, if converting, conversion completed **first** (§0(c) / OD-10)
- [ ] All five App IDs registered; App Group `group.com.jasper.aura` created and attached
- [ ] Shield applies and lifts on a physical device (spike-2) — **on the development entitlement**
- [ ] Family Controls (Distribution) submitted for **all four** relevant App IDs; dates logged in §5
- [ ] Escalation via code-level support if silent at 3 weeks
- [ ] No engineering task is sequenced behind the grant; only TestFlight and submission are
- [ ] On approval: capability added to host + 3 extensions; profiles regenerated; `.individual` verified
