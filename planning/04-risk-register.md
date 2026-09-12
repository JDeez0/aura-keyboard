# Aura — Risk Register

**Status:** CURRENT. Rewritten 2026-07-26 — renumbered, deduplicated, and extended with the risks a code and documentation review surfaced.
**How to use it:** re-read at every phase gate ([`10-phase-gates.md`](10-phase-gates.md)). External-dependency risks live in [`09-dependency-risk-matrix.md`](09-dependency-risk-matrix.md); this register is for risks we own.

**Severity:** ☠️ existential (kills the product or the company) · ⚠️ serious (changes scope, schedule or positioning) · • manageable (costs time, not the product).
**Tier = severity.** Every risk sits in the tier its own severity says it does — the previous version filed a risk titled "EXISTENTIAL" under "Manageable", which is how a register stops being read.

**ID rules.** `R` numbers are risks and only risks. Phase-1 tickets use `K/C/S/A/B/SH/N/Q`; hurdles use `H`; platform constraints use `CON`; live bugs use `KNOWN-`. See `07-phase1-tasks.md` §"ID namespaces". `R1–R16` keep their original meanings so existing citations elsewhere in the repo stay correct; `R17–R20` were re-tiered, not renumbered; `R21–R28` were added 2026-07-26 (morning); `R29–R35` were added 2026-07-26 (evening) from the twelve-agent verification audit.

> **Corrections applied 2026-07-26 (evening).** Four entries were factually wrong or unsupportable and
> are marked inline with what they used to say and why it was wrong. **R1** named the wrong constraint
> (shields *are* applied by imperative runtime writes; the blocker is process lifecycle). **R6** stated a
> memory cap Apple does not publish. **R11** recommended a Settings deep link that does not exist.
> **R17** was tiered existential on a citation about an unrelated linker error. A silent edit teaches
> nobody, so the old text is quoted in each case.

---

## Tier 1 — Existential ☠️

### R1. The keyboard cannot get a process running to apply a shield at the moment of detection
> **CORRECTED 2026-07-26.** The previous wording of this entry read: *"Screen Time shields apply to a
> **pre-selected** set on a schedule or trigger, not dynamically to whatever the user just opened."*
> **The second half of that was false, and the whole v1 re-scope was built on it.** `ManagedSettingsStore`
> is an ordinary iOS 15+ class and shields are applied by an **imperative runtime write** —
> `store.shield.applications = tokens` — with nothing in Apple's documentation restricting it to a
> schedule or to the containing app ([Apple — ManagedSettingsStore](https://developer.apple.com/documentation/managedsettings/managedsettingsstore),
> retrieved 2026-07-26). A shipping open-source module does exactly this: `setBlockConfiguration()`
> applies shields via `ManagedSettingsStore` and `temporaryUnlock()` removes them, with
> `DeviceActivityMonitor` used only to *re-apply* after an unlock window expires
> ([eylonshm/expo-app-blocker](https://github.com/eylonshm/expo-app-blocker), updated 2026-07-18).
> The correction does not rescue the deck's headline — but it moves the blocker, and the blocker it
> moves to is testable.

**What:** The original deck's headline ("type X → Aura disables apps") is not implementable as written on
consumer iOS, for **two constraints that are not the one this entry used to name**:

1. **Pre-selection.** The shieldable set must be chosen by the user in advance through
   `FamilyActivityPicker`. Tokens are opaque and there is no API to enumerate installed apps, so Aura
   can never shield "whatever they just opened" — only what the user picked. *(True; the surviving half
   of the original claim.)*
2. **Process lifecycle — the real blocker.** The shield write is cheap; **getting a process alive to
   make it is not.** The keyboard extension writes a signal and dies. Nothing wakes the host app:
   Guideline 4.4.1 states keyboard extensions "must not: Launch other apps besides Settings"
   ([App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), updated
   2026-06-08), and `BGProcessingTask` is idle-only and cannot be scheduled on demand. So the shield
   lands whenever the user next opens Aura. See **R29**.

**Likelihood:** 100% for (1). For (2), 100% *unless* the open question below resolves favourably.

**The open question this reframing exposes.** Nothing in Apple's docs restricts `ManagedSettingsStore`
writes to the containing app, and `DeviceActivityMonitor` / `ShieldAction` extensions demonstrably write
to it from inside extensions. **If a keyboard extension can hold `com.apple.developer.family-controls`
and write a shield, constraint (2) disappears and the real-time loop is buildable.** No evidence was
found that anyone has tried it, and Apple has made no statement either way. **Unverified hypothesis, not
fact** — a one-day device spike settles it (`docs/BACKLOG-TO-FILE.md` #4).

> **Research pass, 2026-07-27 — deepens the case against, still not conclusive.** A thorough primary-source
> pass (Apple's own current documentation, WWDC21 "Meet the Screen Time API," ~15 Developer Forums
> threads) found no explicit Apple statement ruling this out, but every piece of evidence Apple actually
> publishes points the same direction:
> - Apple's own name for the eligible extension category is **"Screen Time API app extensions,"**
>   enumerated **identically on two separate pages** as exactly four types — DeviceActivityMonitor,
>   DeviceActivityReport, ShieldAction, ShieldConfiguration — never a keyboard.
>   ([Requesting the Family Controls entitlement](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement),
>   [Configuring Family Controls](https://developer.apple.com/documentation/xcode/configuring-family-controls), both retrieved 2026-07-26.)
> - Apple's own **exhaustive-looking capability list** for `RequestsOpenAccess = YES` keyboards omits
>   Family Controls entirely, while explicitly routing comparable capabilities "through the containing
>   app" (Game Center, In-App Purchase) — Family Controls appears in neither category.
>   ([Configuring open access for a custom keyboard](https://developer.apple.com/documentation/uikit/configuring-open-access-for-a-custom-keyboard), retrieved 2026-07-26.)
> - The WWDC21 session that introduced this API never mentions keyboard extensions once, in ~17,000
>   characters of transcript.
> - App Store Connect's submission validator checks specific `NSExtensionPointIdentifier`s tied to the
>   entitlement grant (forum thread [829605](https://developer.apple.com/forums/thread/829605)) — a
>   keyboard's extension point (`com.apple.keyboard-service`) has never appeared in that context anywhere
>   in this research.
> - **Zero developers found anywhere** — in a targeted search of Apple Developer Forums — have reported
>   attempting this combination, positively or negatively.
>
> **Still genuinely unverifiable without a device.** Nothing forbids adding the entitlement to a keyboard
> target in Xcode's capability editor, and the entitlement reference page states no target-type
> restriction. **The specific test plan for the device spike, in order of cost:**
> 1. Add `com.apple.developer.family-controls.development` to the **keyboard extension target's**
>    entitlements file (self-serve, no waiting) and confirm Xcode accepts it.
> 2. From `UIInputViewController` code, call `AuthorizationCenter.shared.requestAuthorization(for: .individual)`
>    and log success/failure. Needs no App Store submission — can run today once step 1 works.
> 3. If authorized, call `store.shield.applications = tokens` from the keyboard process and check whether
>    a shield actually renders.
> 4. **Separately and later:** an Xcode archive/distribution build with only the keyboard target holding
>    the capability, to see whether App Store Connect's validator (finding above) accepts or rejects that
>    extension point — this is the step most likely to fail even if 1–3 succeed, since development
>    entitlements bypass the validation distribution builds go through. Needs the distribution
>    entitlement, the multi-week bottleneck already tracked in `pre-flight/01`.

**Mitigation:** current scope is in-keyboard nudge + notification + shield-on-pre-selected-apps
(`02-architecture.md`). **Do not do further architecture work on the shield path until the spike runs** —
it is cheap and it changes the answer. **The residual risk is human:** the founder must stay bought into
whichever headline the spike leaves standing.
**Status:** Partly mitigated by design; **the load-bearing premise is now known to have been wrong once,
and the corrected version has an untested branch.**

### R2. Medical-device / regulatory exposure
**What:** Anything that reads as detecting a mental-health state — especially suicide or self-harm — is plausibly FDA SaMD, with 510(k)/De Novo, EU MDR, and wrongful-death exposure on false negatives.
**Likelihood:** High if any clinical claim ships.
**Mitigation:** Self-harm detection is out of v1 entirely and lives only behind a funded regulatory project. Wellness-only language enforced by `docs/claims-language.md`. **Every public claim gated on the lawyer consult (P0-2), which has not happened yet.**
**Open flaw:** `pre-flight/02-fda-lawyer-consult-briefing.md:23–25` describes v1 to the lawyer with a fixed "1–3 min" shield, no conversational bot, and an accountability partner — **none of which match current scope.** Briefing the lawyer on the wrong product produces a memo that does not protect us. Fix before P0-2 runs.
**Status:** Mitigated by deferral; **the briefing itself is a live defect.**

### R3. Apple or Google restricts the permission model out from under us
**What:** Both platforms periodically tighten keyboard, accessibility, overlay and screen-time permissions. Apple already absorbed the third-party screen-time market with its own Screen Time.
**Likelihood:** Medium over 12–24 months; near-certain over five years.
**Mitigation:** Be a permission-model citizen and justify every entitlement honestly. Keep a fallback that survives losing the shield (nudge + reflection still works standalone). Build the credibility of the *content* layer, which is the part no platform gives away.
**Status:** Live. Watch iOS/Android beta release notes every cycle.

### R4. Breach or exfiltration of a keyboard used by a mental-health population
**What:** Software that can read everything typed is a high-value target, and the user population makes the blast radius worse. One incident ends the brand.
**Likelihood:** Low-medium; impact total.
**Mitigation:** Structural no-persistence (buffer in RAM only, discarded); text-free signal struct enforced by the type system; automated privacy assertions in CI (Q5); least-privilege; minimal cloud; external review before launch. **See also R21 (data at rest) and R22 (LLM input).**
**Status:** Design is right; enforcement does not exist yet because there are no tests.

### R5. Nothing in this repo is verified by a test
**What:** Zero tests, no CI. Every acceptance criterion in `07-phase1-tasks.md` — memory budget, no-persistence, classifier precision, model parity — is currently an assertion in a Markdown file. A privacy guarantee that is not tested is a marketing claim.
**Likelihood:** Certain; it is the present state, not a forecast.
**Mitigation:** Q5 (test + CI baseline) is a Phase-1 gating ticket. Minimum bar: classifier metric floor, Python↔Swift parity, and the no-raw-text assertions run on every push.
**Status:** **Open. Highest-leverage unstarted work in the repo.**

### R30. Adding keystroke *timing* would convert Aura into a regulated biometric emotion-recognition system
**What:** Two regimes classify *how* someone types — as distinct from *what* they type — as **biometric
data**, and Aura is one feature away from crossing into both.

- **EU AI Act**, Commission Guidelines on Prohibited AI Practices ¶251: *"An AI system inferring emotions
  from written text (content/sentiment analyses) … is not based on biometric data and therefore does not
  fall within the scope of the prohibition. An AI system inferring emotions from key stroke (way of
  typing) … IS based on biometric data and falls within the scope of the prohibition."*
- **Washington** RCW 19.373.010(4)(b): biometric data includes *"keystroke patterns or rhythms … that
  contain identifying information"*, and biometric data is enumerated consumer health data at
  §010(8)(b)(ix).

Crossing that line in one commit makes Aura an "emotion recognition system" under AI Act Art. 3(39) →
Art. 50(3) transparency, Annex III 1(c) high-risk classification, and Art. 5(1)(f) exposure at the
**7%-of-turnover** penalty tier, plus Washington biometric-consent machinery.

**Likelihood:** the *legal* consequence is near-certain if the feature ships; the risk is that it ships
by accident, because **four repo documents still recommend it**:
`research/hurdles-deep-dive.md` H2 mitigation and §Roadmap; the whole of
`research/behavioral-signals-raw-research.md` (which cites IJCB — the International Joint Conference on
**Biometrics** — and describes the approach as *"behavioural biometrics as a proxy for internal
states"*); and `research/behavioral-signals-raw-research.md`'s summary recommendation to key detection
on inter-key intervals and pause frequency. All are now annotated; none can be quietly promoted.

**The boundary, stated precisely — this is a hard architectural constraint, not a preference:**

| SAFE | FORBIDDEN |
|---|---|
| tokens, n-grams, embeddings | inter-key interval |
| message **length**, word count | words per minute / typing speed |
| punctuation density, capitalisation | cadence, accelerando |
| time of day | pause distribution |
| a fixed sampling schedule | backspace rhythm |
| an event timestamp on a completed sample | touch force / pressure |

**Mitigation:** the boundary is written into `planning/06-classifier-design.md` §1a and
`planning/02-architecture.md` CON9. `research/behavioral-signals-raw-research.md` carries a
superseded-on-legal-grounds header. **Still needed:** a CI check that no inter-keystroke delta is
computed or stored anywhere in the keyboard target, and Q18 in the lawyer briefing
(`pre-flight/02-fda-lawyer-consult-briefing.md`) confirming the boundary in writing.
**Status:** Mitigated by a stated boundary; the CI enforcement does not exist yet. The founder already
corrected this once on product grounds (commit `6312846`, "correct behavioral-primary drift"); it now
has a second and harder justification.

### R31. The conversational bot likely meets California SB 243 and New York companion-chatbot definitions
**What:** **California SB 243** (effective 2026-01-01) defines a companion chatbot as an AI system with a
natural-language interface providing **"adaptive, human-like responses"** and "capable of meeting a
user's social needs, including by exhibiting anthropomorphic features." **New York's law** (effective
2025-11-05) covers AI "designed to simulate a sustained human or human-like relationship" **by retaining
user information** and sustaining ongoing personal dialogue.

`00-v1-scope.md` §A-3 (back-and-forth, user-shaped personality) and §A-5 ("references past reflections
over time") describe a system that **meets both definitions on a plain reading**.

**Obligations if in scope:** AI-status disclosure (NY: at start *and at least every 3 hours*); **detect
suicidal ideation and refer to crisis services**; publish the crisis protocol; annual reports to the CA
Office of Suicide Prevention from 2027-07-01. **Enforcement:** CA has a **private right of action at
$1,000+ per violation plus attorney's fees**; NY is AG enforcement at up to $15,000/day. For a solo
founder either is company-ending.

**The direct contradiction that has to be resolved:** `00-v1-scope.md` §B-1 defers suicide/self-harm
detection out of v1. **If SB 243 applies, that deferral is not available.** Both cannot hold.

Also potentially in scope: **Illinois WOPR Act** (PA 104-0054), whose §20 prohibits AI from "directly
interacting with clients via therapeutic communication" and from "**detect[ing] emotions or mental
states**" — naming *both* §A-1 and §A-3 — with §35's self-help-materials exemption as the entire
defence, which makes `docs/claims-language.md` a legal control rather than a style guide. Plus Nevada
AB 406, WA HB 2225, OR SB 1546, and the NE/ID Conversational AI Safety Acts.

> **Deep research pass, 2026-07-27 — the deterministic-composer decision (issue #60) does not clear
> this uniformly across all five/six statutes; it clears some and does little for others.** Primary
> statutory text fetched directly from each state's legislature. Full findings belong in a proper
> `docs/compliance/regulatory-landscape.md` companion-chatbot section — this is a summary.
>
> - **California — better than previously assumed, contingent on the age gate.** The "every 3 hours"
>   reminder (§22602(c)) is **minor-only**, not general. If Aura's 18+ gate is real and enforced, only
>   §22602(a) (a one-time-ish disclosure "if a reasonable person... would be misled") and §22602(b)
>   (the crisis protocol) apply — the repeated-reminder burden the repo assumed doesn't bite at all.
>   "Adaptive" (the definitional term) is undefined by statute, regulation, or case law; no commentary
>   found takes a position on whether a deterministic composer with an intent classifier counts.
> - **Washington — newly enacted since this repo's last pass. HB 2225 is real, dated law now**, not a
>   placeholder: signed 2026-03-24, **effective 2027-01-01**. Same CA-shaped definition and disclosure
>   cadence (minor-gated 3-hour rule included). Enforcement runs through the WA Consumer Protection Act
>   via a legislative per-se-unfair-practice finding — the same *Hangman Ridge* mechanism §6.1 already
>   documents for MHMDA — which strongly implies a private right of action even though the bill text
>   doesn't say so explicitly.
> - **Oregon — also newly enacted, and the worst-positioned of the six for this defense.** SB 1546
>   (Chapter 85, 2026 Laws) defines the covered technology **disjunctively to include "algorithms that
>   recognize emotion from input"** — no generative-AI requirement at all. Aura's escalation classifier
>   is exactly this. The operative test is instead behavioral: retains prior-interaction info, asks
>   "unprompted or unsolicited questions... that suggest or concern emotional topics," sustains ongoing
>   personal dialogue. PRA at $1,000+/violation, same shape as CA. **Effective date unconfirmed** —
>   route to counsel directly.
> - **New York — same disjunctive-technology problem as Oregon.** §1700 covers "artificial intelligence,
>   generative artificial intelligence, **and/or emotional recognition algorithms**," separately defined
>   to include AI that "detects and interprets human emotional signals in text (using natural language
>   processing and sentiment analysis)" — i.e. Aura's classifier, by name, independent of whether the
>   composer is generative. The best remaining textual foothold is the behavioral element requiring
>   "unprompted or unsolicited emotion-based questions... that go beyond a direct response to a user
>   prompt": **checked directly against the shipped code** (`ScriptedReflectionEngine.swift`,
>   `InterventionCoordinator.swift:209`) — `reply()` is always triggered by the user's own message via
>   `Intent.classify`, never spontaneous. But `opening()` — the first message after a rule fires, which
>   ends in a question (`openingQuestion`, e.g. "What were you trying to say?") — is triggered by
>   **Aura's own system event, not by anything the user typed**, and on a strict reading that is
>   arguably itself an "unprompted" emotion-based question, not a response to a user prompt. **Do not
>   claim this element is clearly avoided; it's a genuine, unresolved textual question, not a settled
>   defense.**
> - **Illinois — a real threshold argument the repo previously missed, but genuinely unresolved.** §20's
>   four prohibitions (including "detect emotions or mental states," §20(b)(4)) are grammatically
>   restrictions on what **a licensed professional** may permit their AI tools to do, gated by §20(a)'s
>   own scope: "may not provide... therapy or psychotherapy services... **unless conducted by a licensed
>   professional**." Aura involves no licensed professional anywhere in the product. **Narrow reading**
>   (favorable): the Act only reaches entities offering statutorily-defined therapy services, so it
>   never engages Aura at all, and §35's self-help exemption becomes a reinforcing argument, not the
>   only one. **Broad reading** (the one previously assumed here): §20(a) itself bars AI-mediated
>   mental-health-adjacent services without a licensed professional in the loop, regardless of framing.
>   No case, no IDFPR guidance, in ~1 year the law has been in force. **Enforcement is administrative
>   only — up to $10,000/violation after a hearing, no PRA** — materially lower exposure than the
>   PRA/AG-per-day states, which the repo previously didn't distinguish.
> - **Nevada AB 406 was miscategorized — it's Illinois's cousin, not California's.** It is a
>   professional-licensing-protection statute (bars AI from providing services that would constitute
>   "the practice of professional mental or behavioral health care" if done by a person), not a
>   companion-chatbot disclosure law, and it already has a self-help exemption structurally identical to
>   Illinois's §35. Effective 2025-07-01 (already in force). No PRA; civil penalty up to $15,000/violation.
> - **This list is stale by an order of magnitude.** A Future of Privacy Forum tracker
>   (`fpf.org/2026-chatbot-legislation-tracker`, live-updated) counts **~98 chatbot-specific bills across
>   34 states** as of this research, with confirmed-enacted laws now also in CT, CO, GA, HI, IA, ID, ME,
>   NE, NH, RI, UT, plus a second NY bill (S9008C) beyond Article 47. **Federal GUARD Act** (S.3062)
>   cleared Senate Judiciary Committee 2026-04-30, not yet law — would bar under-18 companion-chatbot use
>   outright and mandate a specific disclosure sentence; worth a watch item, not a current obligation.
>   **Recommendation: this needs a standing watch (the FPF tracker or equivalent), not a point-in-time
>   research pass** — six months from now this section will be wrong again regardless of what's written
>   here today.
> - **No published legal commentary anywhere takes a position on the deterministic-vs-generative
>   question** this project's whole strategy rests on, for any of these statutes. That's not
>   disqualifying, but there is no persuasive authority to hand a regulator or a plaintiff's lawyer —
>   only the statutory text itself, which — per the above — cuts differently state by state, not
>   uniformly favorably.

**Likelihood:** high *if* the bot ships as specified in §A-3.
**Mitigation:** OD-7 (`03-build-plan.md` §8) — either build a deterministic, non-adaptive responder with
a genuine argument for falling outside both definitions, or be a companion chatbot and comply in full
(including the crisis protocol §B-1 currently defers). **Not a legal opinion.** These four statutes go
into the lawyer briefing as named questions before any bot ships.
**Status:** **Open, and it is a scope decision, not an engineering one.** Interacts with OD-1.

---

## Tier 2 — Serious ⚠️

### R6. Classifier latency and memory inside the keyboard process
> **CORRECTED 2026-07-26.** This entry used to state "~60–70 MB before Jetsam" as a fact. **Apple
> publishes no keyboard-extension memory limit at all.** The repo asserted 60–70 MB in nine documents
> and "~50 MB or less" in two, all uncited or citing each other.

**The evidence, with its spread:**

| Figure | Source | Kind |
|---|---|---|
| "not allowed to allocate more than ~60-70 MB", explicitly hedged as *"based on the device and iOS version"* | [KeyboardKit — memory management](https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/) (retrieved 2026-07-26) | `[vendor]` |
| **48 MB** — the most-cited community figure | [facebook/react-native#31910](https://github.com/facebook/react-native/issues/31910) | `[anecdote]` |
| jetsam kills observed **~40–70 MB**, device- and iOS-version-dependent | Apple Developer Forums / keyboard vendors, various | `[anecdote]` |
| **30 MB** / *"about 40M — depends on the actual device. There is no definite documentation"* | [SO 25354192](https://stackoverflow.com/questions/25354192/) (2014-10-30), [SO 44275990](https://stackoverflow.com/questions/44275990/) (2017-08-13) | `[anecdote]`, iOS 8–11 era |
| Apple: *"Call the `os_proc_available_memory` function to determine the amount of memory available."* | [Apple — increased-memory-limit entitlement](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit) (retrieved 2026-07-26) | `[apple]` |

**So: there is no number to design against, only a spread, and the repo's working figure was at the
optimistic end of it.** The two-tier architecture is dimensioned on that figure.

**Mitigation:** treat **48 MB as the planning ceiling** (the tightest well-attested figure, not the
most comfortable one) and hold a **<30 MB resident design target**, which is safe against every
reported figure — see `app-host/keyboards/ios/README.md` §Memory budget. Call
`os_proc_available_memory()` at launch and log it; that is the only authoritative answer and it is
per-device, at runtime. Event-triggered rather than per-keystroke inference (C4). Measure on a
physical device with Instruments → Allocations (K5); the simulator does not enforce any cap.
**Do not re-assert a single figure anywhere in the repo until K5 has measured one.**

### R7. Classifier quality — false positives annoy, false negatives erode trust
Escalation detection from short text is genuinely hard. The v0 baseline's neutral false-nudge rate is far above the <10% target. **Mitigation:** frame every output as a dismissable nudge; tune precision over recall; user-calibratable sensitivity; debounce; beta feedback before general release. **If precision cannot be reached, the honest answer is a narrower detector with a stated recall ceiling (OD-5 option d), not a looser threshold.**

> **Two notes added 2026-07-26.**
> **(a) The <10% target cannot coexist with the precision target.** See **R32** — the pair is
> arithmetically unsatisfiable below a ~24% base rate. "Far above the target" understates it: the
> required improvement at a realistic base rate is ~43×, not ~3×. An operating point must be chosen
> (OD-8) before this risk has a meaningful mitigation.
> **(b) An earlier version of this entry's mitigation read "combine linguistic score with behavioral
> signals (typing speed, length, time-of-day)". That is now forbidden.** Typing speed is keystroke
> timing, which is biometric data under the EU AI Act and Washington RCW 19.373 — see **R30**. Message
> *length* and time of day remain permitted; the interval between two keys does not.

### R8. The training dataset does not exist and no plan says how it will
Every ticket assumes ≥5k labelled, dialect-balanced, licence-documented examples per class. The repo has 65 authored seeds. **This is the schedule risk, not a data-quality risk.** **Mitigation:** OD-5 must be answered before C1 starts. Options and a recommendation are in `03-build-plan.md` §8.
**Status:** Open, and it gates the critical path.

### R9. App Store / Play rejection
Keyboard + Full Access + Screen Time + notifications is a high-scrutiny stack; first-submission rejection is likely. **Mitigation:** the two-mode keyboard requirement built in from K1; honest permission justifications; internal mock review (Q4); budget at least one rejection cycle in the launch schedule.

### R10. Schedule and cost are systematically under-estimated
"App development is affordable" is false for this product. **Mitigation:** the honest numbers are in `03-build-plan.md` §2 — 10–14 months full-time-equivalent to an iOS v1 with the bot. Non-obvious costs: Apple entitlement lead time, legal consults ($400–1,500), external security/privacy review ($5–15k), model hosting, and — if OD-5 chooses paid labelling — the dataset.

### R11. "Allow Full Access" kills conversion
Apple's warning reads as "this may be a keylogger", which is the worst possible framing for a trust-first mental-health brand. **Mitigation:** privacy-as-feature onboarding, honest copy, **a guided walkthrough plus in-app handshake detection** (`docs/design/ux-flows.md` §3.3), instrument the enable rate, redesign below 40%. *(Was R5 in the previous version; renumbered because R5 is now the tests risk. Cited as the "Full Access conversion" risk elsewhere.)*

> **CORRECTED 2026-07-26.** This mitigation previously read "deep link into Settings". **There is no
> supported deep link to Settings → General → Keyboard.** `UIApplication.openSettingsURLString` opens
> *the app's own* settings pane and nothing deeper
> ([Apple — openSettingsURLString](https://developer.apple.com/documentation/uikit/uiapplication/opensettingsurlstring),
> retrieved 2026-07-26). The `App-Prefs:` URL scheme that appears in forum answers is private API and a
> documented rejection cause under Guideline 2.5.1 ("Apps should only use public APIs",
> [App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), updated
> 2026-06-08). Planning a funnel around a deep link that does not exist would have under-estimated this
> risk, not mitigated it: the user must be walked there by instruction and the app must *detect* their
> return rather than route them. `docs/design/ux-flows.md` §3.3 specifies the walkthrough and §3.3.4 the
> handshake that detects success.

**Note the interaction with KNOWN-7:** if `UITextDocumentProxy` reads work without Full Access, this
risk is about a **policy** gate the product chose, not a technical one Apple imposed — which changes
what the honest copy can say.

### R12. Python↔Swift model parity drift (KNOWN-1)
Two independent implementations of the same model with different JSON schemas and different featurisation. The Swift side has historically fallen back to a stub at runtime while the docs claimed the real model was live — meaning the shipped behaviour was not the audited behaviour, and nobody could tell from reading the repo. **Mitigation:** ticket C6 (parity harness) with a CI gate. **Every bias-audit result is meaningless until parity is proven**, because the audit runs against the Python model and the phone runs the Swift one.

### R13. Non-reproducible dataset and model artefacts
A model you cannot regenerate is a model you cannot audit, defend to a reviewer, or roll back. Earlier dataset generation was non-deterministic across runs, and augmented rows leaked across the train/test split, inflating apparent sample size and hiding the generalisation gap. **Mitigation:** fixed seeds keyed independently of iteration order; a committed dataset manifest with a content hash; split by authored seed, never by augmented row; metrics emitted by the run, not transcribed. Regression-guard this in CI (Q5).

### R14. Two-brand / multi-use-case scope creep
Viral-youth + wellness-CBT + seven use cases is five products; building all of them satisfies none. **Mitigation:** one brand, one wedge for v1; `00-v1-scope.md` §F applied in writing to every request; expansion strictly sequenced to Phase 5+.

### R15. Documentation sprawl obscures the plan of record
Three build plans, three Phase-1 task lists and five summary documents contradicted each other on the two biggest questions in the project (is the bot in v1? is the host app Flutter?). Nobody — human or agent — could determine current intent without reading ~9,000 lines. **Mitigation:** one build plan, one task list, everything else in `planning/archive/` with a superseded header; `planning/README.md` as the ten-line index; open contradictions recorded as OD-1…OD-5 rather than silently re-decided.
**Status:** Mitigated 2026-07-26 — **stays on the register because it recurs.** The failure mode is writing a new "-updated" or "-v2" file instead of editing the current one.

### R16. Single founder, single point of failure
Solo founder, product authentic to a personal condition, no co-founder, no second reviewer on privacy-critical code, and — with an empty bus factor — no continuity if the founder is unavailable. **Mitigation:** document aggressively (this folder); find a clinical and a technical advisor early; get a second pair of eyes on every privacy-critical PR even informally; the auditable/open inference path so trust does not depend on one person's word.

### R18. The on-device LLM binding may not be production-ready
`lib_mlx` is v0.1.1 / "Phase 0". If the bot is in v1 (OD-1 default) this is on the critical path. **Mitigation:** ticket B1 is a real device spike with a binding decision at the end; fallbacks are `mlx-swift` directly (mature, Swift-only — which is also an argument in OD-2) or llama.cpp via FFI. Last-resort fallback is a non-LLM reflection surface, which is a **scope change requiring founder sign-off**, not an engineering decision.

### R19. Keyboard ↔ host app IPC is a silent-failure surface
App Group misconfiguration fails silently: writes appear to succeed and reads return nothing. If the bridge breaks, detection appears to work and nothing happens. **Mitigation:** startup round-trip validation on both sides (K4, A6); surface failure to the user rather than degrading invisibly; test on a physical device.

### R20. Template / framework debt
Adopting a large starter template wholesale imports code nobody understands and cannot maintain — the IoTone starter is 40–50% irrelevant (BLE/Wi-Fi). **Mitigation:** adopt patterns, not code; if OD-2 selects SwiftUI this risk lapses entirely and 1,751 lines of IoTone documentation should be archived with it.

### R21. Shared-container data at rest is not protected
Derived signals, rules, reflections and user goal text are written to an App Group container. That data is readable by anything with the App Group entitlement, is included in unencrypted device backups by default, and is available whenever the device is unlocked. It is not raw typed text — but "escalation events with timestamps and app bundle IDs, plus the user's own words about what they are struggling with" is sensitive on its own, and a reviewer will see it that way.
**Likelihood:** Medium. **Mitigation:** classify what is stored where; use Data Protection classes deliberately (`completeUntilFirstUserAuthentication` at minimum, Keychain with `first_unlock` for anything secret); exclude reflections from iCloud backup unless the user opts in; bound retention with a user-visible delete-all that actually deletes; document all of it in `pre-flight/03-privacy-posture.md`.
**Status:** Open. Not currently addressed anywhere.

### R22. LLM input is a privacy back door
The bot's whole value is context, and the shortest path to good context is feeding it what the user typed — which is precisely the thing that must never happen. This is a one-line mistake with existential consequences (R4).
**Mitigation:** structurally typed LLM input accepting only derived signals plus user-authored text; a test asserting no buffer-derived string can reach it; explicit code-review rule (`docs/DEVELOPMENT.md`); bounded, user-clearable conversation memory (B4).

### R29. The host app is not running when a rule fires, so the shield is not applied in real time
**What:** The keyboard writes a signal to the App Group and **nothing consumes it until the user next
opens Aura.** iOS gives a keyboard extension no supported way to launch or signal its containing app —
Guideline 4.4.1: keyboard extensions "must not: Launch other apps besides Settings"
([App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/), updated
2026-06-08) — and `BGProcessingTask` is idle-only and cannot be scheduled on demand.

**So the nudge is real-time and the shield is not.** It lands when the user least needs it — minutes or
hours after the moment it was supposed to interrupt. `02-architecture.md` §1's diagram skipped this step
entirely and **no planning document addressed it before 2026-07-26.** It materially changes what §A-4
delivers.

**Likelihood:** 100% as currently architected.
**Mitigation (partial, consequences only):** ingestion is watermarked, the pipeline is idempotent
whenever it runs, and `RuleEvaluator` anchors its sustain window on the newest *signal* rather than on
`now`, so a delayed pass evaluates the burst as it actually happened; reflection copy never claims a
lockout was immediate. **None of that makes the pass happen sooner.**
**The real fix is a decision, not code:** OD-6 in `03-build-plan.md` §8 — (a) spike whether the keyboard
target can hold the Family Controls entitlement and write the shield itself (same spike as R1's open
question, and it resolves both at once); (b) accept the latency and rename the capability; (c) cut
shielding from v1. **Status: open.** Tracked as KNOWN-5.

### R32. The classifier's acceptance criteria are arithmetically unsatisfiable
**What:** `classifier/README.md` requires **both** precision ≥ 0.70 at the operating point **and** a
neutral false-nudge rate < 10%. At the measured TPR of 0.75 those hold jointly only if ~23.7% of all
messages a user types are genuine escalations. The realistic base rate is under 2%; the founder's own
cited statistic implies ~0.05% of messages.

```
precision = p·TPR / (p·TPR + (1−p)·FPR)
required_base_rate(fpr, tpr=0.75, target=0.70)  =  target·fpr / ((1−target)·tpr + target·fpr)
  FPR 0.286 → 47.1%     FPR 0.10 → 23.7%     FPR 0.05 → 13.5%     FPR 0.01 → 3.0%
```

At p = 2%, precision 0.70 requires a neutral FPR ≤ **0.66%** — a **43× improvement** on measured, not
the 3× the plan implies. At the README's own 10% target the user gets roughly 27 nudges a week, about
19 in 20 of them wrong.

**Why this was invisible:** R7 used to frame false positives as "cheap because it's a dismissible
nudge." False positives are cheap **individually** and ruinous **in aggregate**, and aggregate is what
the user experiences. A tool that fires 14 times a day is uninstalled in week one — which is also kill
criterion K7 (habituation).

**Mitigation:** pick an operating point explicitly rather than inheriting two targets that cannot both
be met. The honest option is to fire only on the top ~0.5% of scores, accept catastrophic recall
(roughly 1 in 10 real escalations caught), and say so in onboarding — *"Aura catches the worst ones."*
This is the same conclusion OD-5 option (d) reaches from the data-supply direction.
**Status:** Open. Detail in `docs/audits/product-critical-review.md` §4. Registered as a decision in
`03-build-plan.md` §8 (OD-8).

### R33. ~18,000 lines of Swift exist and no compiler has ever seen them
**What:** There is no `.xcodeproj`, no `.xcworkspace`. ~40 Swift files totalling **~18,100 lines**
(counted 2026-07-26) across the host app, the keyboard, three Screen Time extensions and 18 test files
have never been type-checked on any machine. This is R5's specific, largest instance and it is
compounding daily.

**Likelihood:** certain; it is the present state.
**Consequence:** the Swift half of the parity harness cannot run, so a Python↔Swift divergence is
undetectable by any automated means (KNOWN-1a). Every acceptance criterion that mentions memory,
latency, thermal behaviour or an Apple framework is unverifiable. The volume of *carefully written but
entirely unverified* code is itself the risk — a large uncompiled codebase is not an asset.
**Mitigation:** someone with a Mac creates the project and commits it; the existing CI workflows start
running with no edit. A Linux SwiftPM manifest helps only for the Apple-framework-free subset, which
excludes the entire view layer and every Screen Time file.
**Status:** Open. Blocked on hardware, not on a decision.

### R34. Planning numbers were inherited from citations that do not contain them
**What:** A 2026-07-26 verification audit of 63 load-bearing claims found **11 false, 19 partly true,
9 stale** — and, in four separate cases, a real, resolvable URL attached to a number that appears
nowhere on the page (`docs/audits/claims-verification.md`). Two of them were the headline numbers in
the ML plan. Downstream documents then inherited them as fact, reasoning honestly from poisoned input.

**Why it is a standing risk and not a one-off cleanup:** the failure is invisible to any reader who does
not open the link, and the repo generates planning prose faster than anyone re-checks it.
**Mitigation:** the citation-hygiene rules in `docs/audits/claims-verification.md` §"Citation-hygiene
rule for this repo" are repo policy — no bare numbers, an `[apple]`/`[primary]`/`[secondary]`/
`[vendor]`/`[anecdote]` tag on every source, a retrieval date, quote-don't-paraphrase for anything
load-bearing, guideline numbers not guideline index pages, and **no promotion of a claim out of a
`*-raw-research.md` file without opening the underlying URL.** An honest `[UNSOURCED]` beats a fake
citation because it is greppable.
**Status:** Rules written; enforcement is by review only. **A claim may not be a ship-blocker, a risk
tier, or a scope item unless it rests on `[apple]`/`[primary]` or `[secondary]`.**

---

## Tier 3 — Manageable •

### R17. Flutter is not a supported path for an iOS app extension
> **RE-TIERED AND RE-CITED 2026-07-26.** This entry was filed as **☠️ existential at 100% likelihood**
> — *"The Flutter engine alone exceeds the keyboard memory cap; it crashes in debug on device and is
> unstable in release."* Its only citation was **Flutter issue #59753** (via `05-stack.md:32`), which is
> a 2020-06-18 how-to question about `ld: framework not found Flutter` — a **linker misconfiguration**,
> closed in under 24 hours when the reporter copied the frameworks across. It mentions neither memory
> nor crashes. A GitHub API search of `flutter/flutter` for keyboard-extension memory issues returns
> **zero** results. The #59753 reference has been deleted from `05-stack.md`. **The decision has not
> changed — only the evidence and the tier.** A register that tiers an unverified assertion as
> existential stops being read, which is exactly what this register's own preamble warns about.

**What (accurately stated):** Flutter's own documentation says Flutter *"doesn't fully support running
app extensions in debug mode on physical devices … because a physical device might run out of memory"*
and that *"it is advisable to only modify an app extension's UI if the app extension supports at least
100MB of memory"* ([Flutter docs — iOS app extensions](https://docs.flutter.dev/platform-integration/ios/app-extensions),
Flutter 3.44.7, page updated 2026-06-08). That is a **documented debug-on-device limitation plus a
100 MB advisory**, not "crashes, existential, unstable in release", and nothing in it is
keyboard-specific.

**Why the decision still stands, on independent grounds.** The 100 MB advisory is roughly **twice** the
tightest well-attested keyboard-extension jetsam figure (see R6: 48 MB most-cited, 40–70 MB observed),
so a Flutter UI in the keyboard is out on arithmetic alone. Losing debug-on-device in the one target
that can only be validated on a device is disqualifying on its own. And every API the keyboard touches
— `UIInputViewController`, `UITextDocumentProxy`, App Groups — is Swift-native, so Flutter would add a
Pigeon bridge in front of all of them for no reuse.

**Likelihood / impact:** manageable. It costs the option, not the product.
**Mitigation:** the keyboard is pure Swift, permanently and unconditionally. Holds regardless of how
OD-2 resolves the *host app* question. **Status:** Mitigated by design.

### R23. Model licensing and availability
Phi-4-mini (MIT) vs LFM2.5-8B-A1B (Liquid licence) vs Qwen (Apache-2.0) differ on licence, export and content-policy terms. **Mitigation:** keep the model layer swappable; prefer MIT/Apache; review any non-permissive licence before it ships, not after.

### R24. Battery and thermal cost of on-device inference
Continuous inference drains batteries and heats phones; competitor AI keyboards measurably do this. **Mitigation:** event-triggered classifier only; LLM strictly on explicit user action; respect Low Power mode; measure on device (Q2).

### R25. Accessibility of the app itself
A self-regulation app that a blind user cannot operate is both a rejection risk and a credibility failure. **Mitigation:** VoiceOver labels written at build time, not retrofitted (K3, Q3).

### R26. Billing and entitlement plumbing for a keyboard-led product
A keyboard extension cannot run StoreKit; purchases must happen in the host app and be read through shared storage. v1 is free, so this is deferred — but it constrains the eventual paid design, and Guideline 4.10 forbids monetising the Screen Time primitive itself.

### R27. Cross-device / cross-platform history
Users on two devices will want one history. **Mitigation:** if it ever happens, signal-only sync, opt-in, never text. Post-v1.

### R28. Unverified market and demand statistics
The positioning rests on numbers that do not survive checking. The deck's "$7.5B (2024) → $18B (2030) at 14.5% CAGR" is **internally inconsistent** — 14.5% compounded from $7.5B reaches ~$16.5B by 2030, not $18B. A second research file gives a different series entirely ($9.44B 2026 → $18.45B 2030 at 18.2%). The "$525B intelligent apps by 2034" figure is enterprise AI and irrelevant to a consumer keyboard. The "84% of heavy texters regret a text" stat is a single soft-sourced self-report survey.
**Why it matters:** these numbers will end up in a pitch, a landing page or an App Store description. Repeating a number you cannot source is an unforced credibility loss, and — for a health-adjacent product — an FTC-substantiation question.
**Mitigation:** cite nothing publicly that does not have a primary source and a date; prefer the universal, defensible framing ("people send texts they regret") over a borrowed market size; strike the $525B figure entirely.

### R35. The `DeviceActivitySchedule` minimum interval is undocumented and the workaround is unproven
`DeviceActivityCenter.startMonitoring` throws `MonitoringError.intervalTooShort` for short intervals.
**The error case is in the public API; the number is on no Apple page.** It is widely reported as
**15 minutes** — `[anecdote]`, not `[apple]`.
`app-host/ios/AuraHost/Core/Shield/LockoutScheduler.swift` implements the community workaround (pad
`intervalEnd` to 15 minutes, set `warningTime = 15min − desired`, clear the store from the monitor
extension on `intervalWillEndWarning`). **Unverified on hardware.**
**Consequence if it does not hold:** the shipped minimum lockout becomes 15 minutes and
`00-v1-scope.md` §A-4's "from minutes" promise changes. **Mitigation:** device spike — does a 15-minute
schedule with a 14-minute warning fire at T+1 min, does it fire with the device idle, does
`repeats: true` help. Tracked as KNOWN-6.

### R36. Needle embedding quality is unverified and its adoption strains the count-only insight rule
Filed 2026-10-04 with OD-11 (`03-build-plan.md` §8; decision brief `17-needle-integration-decision.md`).
Two separable risks from adopting the Cactus needle model for §A.5 reflection-memory retrieval:

1. **Embedding quality untested.** Whether needle's vectors actually group reflections Aura's users
   consider related is unknown — the vendor's own benchmarks are tool-calling/extraction, not
   Aura's regret-adjacency semantics. A 35 MB model that does not help is dead weight + surface.
   **Mitigation:** gate on Aura's own eval harness (does similarity match user-assessed relatedness?)
   before wiring anything downstream of it; keep the full 20-layer weights behind a `--layers 8`
   fallback. **Requires a physical-device spike** — the only genuinely open engineering item.
2. **Scope pressure toward narrative.** "Semantic similarity" naturally invites "you're more X on
   Sundays", which violates the load-bearing count-only insight rule (`InsightsCalculator`; 28.6%
   false-positive rationale). **Mitigation:** ship only the *retrieval* form in v1 (surface, don't
   diagnose); any narrative is a founder-gated v2 decision (OD-11 sub-decision).
**Also note:** do **not** substitute the Cactus *engine* for `libneedle.a` — its license is a
$2M-funding-or-$2M-revenue cap (17 §6), layered on R23's license-review discipline.

---

## Heatmap

```
Likelihood →     Low                Medium                    High / certain
Severity ↓
☠️ Existential   R4                 R3  R31                   R1  R2*  R5  R30*
⚠️ Serious       R18 R21 R22        R9 R12 R13 R19 R20 R28    R6 R7 R8 R10 R11 R14 R15 R16
                                    R32 R34                   R29 R33
•  Manageable    R23 R26 R27        R24 R25 R35 R36            R17*
```
`*` = high likelihood but mitigated by design or by a stated boundary (deferral, Swift-only keyboard,
the R30 timing boundary). **R1 lost its asterisk on 2026-07-26**: its mitigation rested on a claim that
turned out to be half false, and the corrected version has an untested branch.

The genuinely live existential concerns are **R5** (nothing is verified), **R30** (one commit from a
regulated biometric system, and four documents recommend that commit), **R31** (the bot as specified
appears to meet two statutory definitions), **R3** (platform restriction over time) and **R4** (breach).

Every ID in this diagram is defined above. The previous version's heatmap referenced two dozen identifiers (`J1`, `A4`, `C2`, `D1`, `E2`, `F3`, `G3`, `H1`…) that were defined in a different, now-archived document — which is how a heatmap becomes unreadable.

---

## What to watch weekly

1. **R5 / R12** — do tests exist yet, and does Python still agree with Swift?
2. **R8** — is the dataset question answered, and is precision actually moving?
3. **R4 / R21 / R22** — every PR touching the buffer, the signal struct, storage, logging or LLM input.
4. **R2** — has the lawyer been briefed on the *current* product, and has `docs/claims-language.md` been ratified?
5. **R11** — Full Access enable rate in beta; redesign below 40%.
6. **R3** — platform beta release notes touching keyboards, Screen Time or accessibility.
7. **R15** — is anyone about to create a `-v2` file instead of editing the current one?
8. **R30** — did any PR this week introduce a timestamp *delta between keystrokes*? Message length is
   safe; the interval between two keys is not. This is a one-line mistake with a 7%-of-turnover tail.
9. **R33 / R1** — has anyone with a Mac created the Xcode project, and has the keyboard→
   `ManagedSettingsStore` spike run? Those two answers unblock more than anything else open.
10. **R34** — every number added to a planning doc this week: does the cited page contain it?
