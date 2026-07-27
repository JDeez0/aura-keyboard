# Pre-flight 02 — Regulatory Counsel Consult Briefing

**Purpose:** a briefing a lawyer can bill against. Precise questions, the facts needed to answer
them, and the specific decision blocked on each answer.
**Owner:** Jasper.
**Status:** Not scheduled. **The scope of this consult has changed materially — read §0.**

> **Not legal advice.** This file, and the analysis in `docs/compliance/`, is preparation material
> written by a non-lawyer. Its purpose is to make the consult cheaper by arriving with the facts
> organised and the research done. **Every position stated as "our reading" is a hypothesis for
> counsel to confirm or correct, not a conclusion.**

---

## 0. What changed — read this before booking anything

The previous version of this briefing scoped a ~1-hour FDA/SaMD consult at $400–$1,500. **That was
scoped to the wrong problem.** Research completed 26 July 2026 (`docs/compliance/regulatory-landscape.md`)
found:

1. **FDA is not the top risk.** As scoped, Aura is not a device under a *statutory exclusion*
   (21 U.S.C. § 360j(o)(1)(B)), not by grace. The FDA question is important but comparatively
   tractable.
2. **The top risk is the Washington My Health My Data Act**, which nobody had considered. It defines
   "collect" to include **"infer"** and **"derive"**, expressly covers ML-derived mental-state
   inferences, has a **private right of action with fee-shifting**, and its compliance date passed
   in **June 2024**. The on-device architecture does **not** clearly escape it.
3. **The FTC Health Breach Notification Rule** probably applies, via definitional amendments
   effective July 2024. It carries **civil penalties**.
4. **The General Wellness guidance was reissued 6 January 2026** and now reaches "labeling,
   advertising, **user interface, or functionality**". The previous analysis was built on the 2016
   version.
5. **The on-device LLM is a claims surface** nobody had treated as one.
6. **The EU AI Act exists** and was not mentioned anywhere in the repo. It turns out to be *less*
   dangerous than feared — but only because Aura reads *what* is typed rather than *how*, and the
   repo currently recommends adding keystroke-timing features that would reverse that.

### Revised ask

| | Previous | Revised |
|---|---|---|
| Counsel type | FDA/SaMD attorney | **Digital-health regulatory attorney with a US consumer-privacy practice** — the FDA question alone will not get the WMHMDA/HBNR/§5 answers, and those are the higher-probability risks |
| Format | 1 hour + memo | **2 hours + written memo**, or a fixed-fee "consumer health app regulatory + privacy memo" |
| Budget | $400–$1,500 | **$2,500–$6,000** realistically. Ask for a fixed fee; many boutiques offer this scope as a package |
| Timing | "within 2 weeks, not critical path" | **Q1, Q2, Q7, and Q12 are on the critical path.** They block the privacy policy, the consent flow, and the entity decision — all of which block App Store submission |

**Do not split this across two firms** unless budget forces it. The questions interact: the FDA
answer determines the claims language, which determines the App Store positioning, which determines
whether Guideline 5.1.1(ix) bites, which determines the entity structure.

---

## 1. What we are buying (deliverables)

1. **A written memo** stating whether v1 as scoped is (a) not a device under § 360j(o)(1)(B), and
   (b) a "regulated entity" under RCW 19.373 — with reasoning, because we will be asked these
   questions again by investors, insurers, and acquirers.
2. **A ratified claims-language document.** `docs/claims-language.md` is a complete draft with
   GREEN/RED lists and worked examples across marketing, App Store copy, in-app strings, and model
   output. **Ask counsel to red-line it rather than to write one from scratch** — that is the
   cheapest possible use of their time.
3. **A go/no-go on the on-device LLM's output controls** (`claims-language.md` §5, controls G1–G8).
4. **Red lines for future features**, so the roadmap has a documented gate: crisis detection, teen
   access, clinician sharing, workplace/enterprise tiers.
5. **Red-lined privacy policy and ToS.** Drafts exist at `docs/compliance/privacy-policy-draft.md`
   and `terms-of-service-draft.md`, with `[COUNSEL]` markers at every open point.
6. **A decision on entity formation and structure** (Q12).

---

## 2. Facts counsel needs — the product, precisely

**Give counsel these four files:** `planning/00-v1-scope.md`, `docs/compliance/regulatory-landscape.md`,
`docs/claims-language.md`, `pre-flight/03-privacy-posture.md`.

### What Aura v1 is

An iOS app with a **custom keyboard extension**, for adults, free at launch.

1. **The keyboard works with no permissions.** Real keys, autocorrect, globe key. Fully functional
   with Apple's "Allow Full Access" off.
2. **With Full Access on** (explicit user opt-in), the keyboard runs a **small on-device classifier**
   over the message being composed. Three classes: neutral / escalating / high-regret-risk. It reads
   the **semantic content of the words**. It does **not** measure typing speed, rhythm, or timing.
3. The text lives in an **in-memory ring buffer**, is never written to disk, never logged, never
   transmitted. The classifier emits a **derived signal** — a coarse 4-band category (`calm` /
   `watchful` / `elevated` / `high`), a coarse length bucket (`short` / `medium` / `long`), a
   timestamp **rounded to the nearest 15 minutes**, and a source tag — with no raw score, no text,
   and **no app identifier** (removed after an internal privacy audit; see
   `Shared/AuraSignalKit/AuraSignal.swift` header for why a continuous score was itself a privacy
   leak — an attacker with several samples could narrow in on what was typed). That signal crosses to
   the host app via an iOS App Group. It does not leave the device.
4. When the score crosses a **threshold the user set**, the keyboard shows a pause/breathe card.
   The user can always dismiss it and send.
5. Optionally, if the user grants **Screen Time (Family Controls)** authorization and configures it,
   apps **the user pre-selected** are shielded for a duration **the user chose**. Phone, emergency
   calling, and Maps are exempt by default. The user can lift it at any time.
6. The host app runs a **deterministic, templated response composer** (fixed copy + a small keyword
   intent classifier over the user's own reply — not a generative model) that explains why the shield
   fired and can reference the user's own past reflections. **A generative on-device model (Phi-4-mini
   via Apple MLX) is a possible Phase-3 addition, not part of v1** — see Q14 and Q21. **No cloud
   inference. No API call. Nothing transmitted**, in either version.

### What Aura v1 explicitly does not do

- Name, detect, diagnose, treat, prevent, or mitigate any disease or condition.
- Suicide, self-harm, or crisis detection — deferred permanently.
- Measure any physiological parameter.
- Produce a clinical score, or any number presented as a state measurement.
- Provide clinician-facing output or sharing.
- Send raw text anywhere. There is no server that receives user data.

### Facts that make this harder than it looks — state these up front

Counsel will be more useful if these are volunteered rather than discovered:

- **The founder has Temporal Lobe Epilepsy** and built this for personal use. The marketing wants to
  lean on that story.
- **The realistic user base overlaps with people managing bipolar disorder, anxiety, and epilepsy**,
  even though nothing in the product or copy targets them.
- **The Apple Developer account is currently an Individual account**, not an organisation. There is
  no legal entity today.
- **The generative model's output is not reviewable in advance.** No human sees a sentence before the
  user does.
- **A keyboard extension reads text the user is composing for a third party** who has not consented
  to anything.
- **The classifier is an early prototype with weak, honestly-reported accuracy** — cross-validated
  macro-F1 ≈ 0.68 with a wide confidence interval, and a small-holdout figure around 0.52
  (`classifier/README.md` — re-check the current numbers before the consult; they have already been
  revised once). **Any efficacy claim would be unsupportable today.**

### Contemplated but not committed (flag as decisions counsel's answers may kill)

- A **Twilio SMS** to a user-nominated accountability partner carrying a pre-written template plus a
  coarse signal. **We are currently minded to cut this from v1** — see Q7.
- **Opt-in aggregate usage counts** ("3 escalation events this week").
- **Anonymous crash reporting.**

---

## 3. Questions

Each question states our reading, so counsel can confirm, correct, or refuse to opine — which is
faster and cheaper than being asked to start from nothing.

### A. Washington My Health My Data Act — highest priority

**Q1. Is Aura a "regulated entity" under RCW 19.373, given that all inference happens on the user's
own device and we never receive the data?**

- *The problem:* RCW 19.373.010(5) defines "collect" as *"to buy, rent, access, retain, receive,
  acquire, **infer**, **derive**, or otherwise process consumer health data in any manner."* "Infer"
  and "derive" sit alongside — not inside — "receive" and "retain". And § 010(23)(b) defines a
  regulated entity by whether it *"determines the purpose and means"* of collecting — a
  GDPR-style controller test we appear to satisfy even touching no data.
- *Our reading:* we probably are in scope (~70%). The best counter-argument — that the verbs describe
  acts *by the entity*, and it is the user's phone doing the inferring — is not frivolous but the
  text leans against it. No Washington court has ruled; the AG has no rulemaking authority.
  *Maxwell v. Amazon* (No. 2:25-cv-00261 W.D. Wash.) — the case most likely to have tested this —
  closed 2026-06-06 on voluntary dismissal with **no motion to dismiss ever ruled on**, so it settled
  nothing. The Uncle Ike's suit (~Nov 2025) is the only live MHMDA private action being tracked; its
  current docket status is unconfirmed as of 2026-07-27.
- **Decision blocked:** whether we must publish a **standalone Consumer Health Data Privacy Policy**
  at a separate URL behind a separate link, on both the App Store listing and in-app, before launch —
  and whether the current consent flow design is adequate. **This blocks the privacy policy, which
  blocks App Store submission.**

**Q2. Does the inferred escalation score qualify as "consumer health data" under § 010(8)?**

- *Our reading:* yes, three ways over — (b)(ii) "psychological, behavioral… interventions",
  (b)(v) "symptoms", and especially (b)(xiii), *"derived or extrapolated from nonhealth information
  (such as proxy, derivative, inferred, or emergent data by any means, including algorithms or
  machine learning)."* The one argument the other way is that a transient per-message score is a
  momentary state, not health "status".
- **Decision blocked:** the scope of the consent screen and the retention design.

**Q3. What does a compliant consent flow actually look like?**

- § 010(6)(b) says consent **may not** be obtained through *"acceptance of a general or broad terms
  of use agreement"* or *"the use of deceptive designs."* Separate consent is required for
  **sharing** (§ 19.373.030(1)(b)).
- **Decision blocked:** onboarding UX. We need to know how many discrete consent screens exist and
  what each must disclose, before onboarding is built.

**Q4. Realistic litigation exposure.**

- MHMDA routes through the Consumer Protection Act (RCW 19.86.090). Under *Hangman Ridge*
  (105 Wn.2d 778), § 19.373.100 deems three of the five elements satisfied per se; the plaintiff
  still must prove **injury to business or property** and causation. There are **no statutory
  damages**; treble is capped at $25,000. But attorney's fees shift.
- **Decision blocked:** whether to carry E&O / tech-liability insurance before launch, and at what
  limit (see Q15).

**Q5. Nevada SB 370 (NRS 603A.400–.550) — does complying with Washington cover it?**

- *Our reading:* yes. Nevada is parallel but has **no private right of action** (NRS 603A.550(2)) and
  no small-business tier. One textual wrinkle: NRS 603A.465 omits "collecting" from the
  regulated-entity test.
- **Decision blocked:** whether a separate Nevada disclosure is needed.

### B. FTC

**Q6. Is Aura a "vendor of personal health records" under the amended Health Breach Notification Rule
(16 CFR Part 318, eff. 29 July 2024)?**

- *The problem:* the amended definitions bootstrap. A mobile app "that provides mechanisms to
  track… symptoms… mental health" furnishes "health care services or supplies" → is a "covered
  health care provider" → so information it creates is "PHR identifiable health information" → an
  electronic record of it drawing on "multiple sources" and "controlled by or primarily for the
  individual" is a PHR → and a "vendor of personal health records" is one who **"offers *or*
  maintains"** a PHR.
- *Our reading:* probably yes (~50%). "Offers or maintains" is disjunctive, so not holding the data
  may not help. "Controlled by or primarily for the individual" arguably cuts *against* us —
  device-only storage is the paradigm individual-controlled record. In *GoodRx*, the FTC's entire
  stated basis was that GoodRx *"lets users keep track of their personal health information."*
- **Decision blocked:** whether a breach-notification procedure must exist at launch, and whether
  §318.7 civil-penalty exposure changes the insurance answer.

**Q7. The Twilio accountability-partner SMS — in or out?**

- It would send a coarse signal about one person's emotional state **to a different human** and
  through a third-party processor. Under MHMDA that is *sharing* needing separate consent; under the
  HBNR a template that leaks more than disclosed, or a stale number, is an unauthorised disclosure.
  **Twilio appears by name in the FTC's GoodRx complaint** as a recipient of improper disclosures.
- *Our reading:* **cut it from v1.** The privacy story is worth more than the feature.
- **Decision blocked:** v1 feature scope and the privacy-label answers. **We would like counsel to
  either endorse cutting it or tell us what consent language would make it safe.**

**Q8. Review the exact wording of the privacy claim before we publish it.**

- We currently say *"Aura never stores or sends what you type."* It is absolute, it is material by
  nature (it is the thing that persuades a user to grant a keyboard **Full Access**), and it is made
  to a population that includes people managing mental-health conditions — which under the FTC's
  Deception Policy Statement is the reasonable-consumer group against which it is judged.
- *Our reading:* replace it with something precise and provable — *"Aura analyses text on your
  device. Raw text is never written to disk and never leaves your phone"* — and back it with a
  network-egress audit. Precedent: Snapchat, Zoom, Avast, GoodRx, Flo Health.
- **Decision blocked:** the exact strings in the privacy policy, the App Store description, and the
  onboarding screen. **Please red-line the actual sentences, not the concept.**

**Q9. Substantiation.** What can we say about the classifier's performance? It is an early prototype
with weak accuracy and wide confidence intervals (see §2). The FTC's Health Products Compliance Guidance
says health-benefit substantiation "will need to be in the form of randomized, controlled human
clinical testing." *Our reading:* make no efficacy claim at all — describe the mechanism ("gives you
a moment before you send"), never the outcome. **Decision blocked:** all marketing copy.

### C. FDA

**Q10. Confirm Aura v1 is not a device under 21 U.S.C. § 360j(o)(1)(B).**

- *Our reading:* yes, provided every claim stays in **Category 1** of the January 2026 General
  Wellness guidance (relaxation, stress management, mental acuity, self-esteem) and **no condition is
  ever named**. We specifically want confirmation of our understanding that **Category 2** ("may help
  living well with X") is *enforcement discretion over a device*, not a statutory exclusion — FDA's
  Section 3060 guidance says *"these products are not excluded from the definition of device"* — and
  that v1 should therefore avoid Category 2 entirely, including FDA's own sanctioned phrasing.
- **Decision blocked:** whether the word "anxiety" can appear anywhere, and whether the founder story
  can name TLE. See Q11.

**Q11. Is the automatic app shield an "alert, alarm, or prompt that recommends or requires specific
clinical action or medical management" under the January 2026 disqualifier list?**

- *Our reading:* **genuinely unresolved.** Shielding Instagram for twenty minutes is not medical
  management — but it *is* an automated intervention acting on the user without in-the-moment
  consent, and no FDA example covers an intervention of this shape. We would rather be told this is
  uncertain than be told a comfortable answer.
- **Decision blocked:** whether the shield can fire automatically, or whether it must require an
  explicit user tap on the nudge card. *(Note: an explicit-tap design would also resolve the App
  Store Guideline 4.4.1 risk in `docs/compliance/app-store-review-readiness.md` §4/RJ-1 — so if
  counsel is uncomfortable here, the fix is cheaper than it looks.)*

**Q12. The founder's TLE story — how far can we lean?**

Please rule on each rung, since these are the sentences that will actually be written:

| Phrasing | Our guess |
|---|---|
| "I built this because I needed it" | Safe |
| "I built this after years of sending messages at 3am I couldn't take back" | Safe |
| "I have a neurological condition that makes impulse control harder, and I built the tool I needed" | **Uncertain — this is the one we most want ruled on** |
| "I have temporal lobe epilepsy" | Assume no for v1 |
| "Aura helps people with TLE manage interictal irritability" | Clearly no |

The structural worry: intended use is inferred from the totality of the presentation, and founder
stories get rewritten by journalists we do not control. **We would like a one-page press FAQ of
pre-approved answers** to "why did you build this?" and "who is it for?"

**Q13. Crisis content.** We are **not** building crisis detection (FDA has never cleared a
suicide-risk detection device; its own November 2025 advisory committee listed the clinical harm as
"Death/Suicide" with the risk control unresolved). But a user in distress *will* type "I want to
die" into a wellness app with a chatbot.

- *Our plan:* a **static, identical-for-everyone keyword trigger** that routes to a fixed crisis
  resource card, **never invokes the model**, performs no assessment and assigns no score.
- **Questions:** (a) does that stay outside the device definition? (b) does having it create an
  assumption of a duty of care that not having it would avoid? (c) does including crisis-line numbers
  in the ToS help or hurt? **This is the question we are least equipped to answer and most worried
  about getting wrong.**

**Q14. Can the on-device LLM's output constitute labeling?**

- *The problem:* the January 2026 guidance disqualifies a product whose *"labeling, advertising,
  **user interface, or functionality**"* references a disease or recommends clinical action. Model
  output is user interface. We cannot review it in advance and we cannot recall it. A well-meant
  sentence like *"that pattern sounds like it could be part of a cycle worth talking to someone
  about"* contains a clinical-pattern reference, an assessment of a person, and a recommendation of
  clinical action.
- *Our plan:* the G1–G8 controls in `docs/claims-language.md` §5 — a frozen system prompt, a
  **deterministic post-generation denylist filter applied before render**, a crisis floor, turn caps,
  refusal behaviour, a red-team suite in CI, a reproducible generation path, and an AI disclosure.
- **Questions:** (a) are these adequate? (b) what is the liability posture when the filter fails
  once, as it will? (c) is there anything cheaper that works?
- **Decision blocked:** whether the conversational bot ships in v1 at all. It is scope §A-3, "the
  heart of the v1 experience" — so this answer may reshape the product.

### D. Structure, EU, and insurance

**Q15. Entity formation.** We have no legal entity and an Individual Apple Developer account. App
Store Guideline 5.1.1(ix) says apps in "highly regulated fields (such as… healthcare)… should be
submitted by a **legal entity**… and not by an individual developer." We estimate a 30–40% chance a
reviewer applies it, and there is no argument that wins it — the remedy is administrative.

- **Questions:** entity type and state; does it meaningfully limit personal liability for the claims
  in Q4/Q8/Q14; and does it need to exist before the App Store account converts (Apple requires
  membership changes at renewal, so the timing is on a clock).
- **Decision blocked:** this gates the Family Controls entitlement sequencing
  (`pre-flight/01` §0(c)) and the App Store submission. **Longest lead time of anything here.**

**Q16. E&O / tech-liability / cyber insurance** — before launch, and at what limit? Note the
combination: a consumer product, a vulnerable population, an unreviewable AI output surface, and
statutes with fee-shifting.

**Q17. EU distribution — ship to EU storefronts for v1 at all?**

- *Our reading:* the EU AI Act is manageable. Aura is **not** an emotion recognition system, because
  Art. 3(39) requires **biometric data** and the Commission's Guidelines on Prohibited AI Practices
  (¶251) use text/sentiment analysis as the paradigm *negative* example. So Art. 5(1)(f), Art. 50(3),
  and Annex III 1(c) are all out. What does apply is **Art. 50(1)** — tell the user they are talking
  to an AI — from **2 August 2026**, which is one line of UI. **Art. 50(2)** (machine-readable
  marking of generated text) is genuinely unsettled for private, on-device, never-published chat
  text; a grace period runs to 2 December 2026 for systems on the market before 2 August 2026.
- **Questions:** (a) confirm the not-an-emotion-recognition-system analysis; (b) does Art. 50(2)
  reach private on-device chat output; (c) confirm no EU representative and no registration are
  required (our reading: Art. 22 and Art. 49 are high-risk-only); (d) confirm the GDPR
  "not a controller" position for genuinely on-device-only processing, given *Fashion ID* and
  *Wirtschaftsakademie*; (e) is inferred emotional state Art. 9 special-category data?
- **Decision blocked:** App Store territory availability at launch. Shipping US-only for v1 is a
  legitimate risk-reduction option we are willing to take.

**Q18. Confirm the keystroke-timing boundary as a legal constraint.** Both the EU AI Act (Commission
Guidelines ¶251: emotion inference "from key stroke (way of typing)" *is* biometric) and Washington
(RCW 19.373.010(4)(b): biometric data includes "keystroke patterns or rhythms") treat *how* someone
types as biometric, while *what* they type is not. Several repo documents currently recommend adding
typing-speed and cadence features. **We want this written into the memo as a hard boundary** so that
it survives future engineering pressure. Please also confirm that **message length**, punctuation
density, and time-of-day are on the safe side of that line, since those are the features we do want.

**Q19. COPPA and the 18+ position.** Aura will be rated **18+** on the App Store (the tier exists
since July 2025) with an in-app age declaration. What is the actual residual COPPA exposure if minors
install it anyway? Is 18+ the right line, or does 16+ open a market without materially increasing
risk? **Decision blocked:** age rating, onboarding gate, and whether the Phase-5 teen roadmap item is
viable at all.

**Q20. Red lines for the roadmap.** Please give us a documented gate for each deferred item, so we
know the trigger rather than re-litigating it: crisis detection; teen access; clinician/accountability
sharing; any workplace, school, or enterprise tier *(note: an employer- or school-imposed deployment
is a **prohibited practice** under EU AI Act Art. 5(1)(f) if any biometric signal is ever added, and
is contractually barred in our draft ToS §5)*; and Android/EU expansion.

**Q21. Does the reflection bot meet the statutory definition of a "companion chatbot" or reach a
professional-licensing threshold, across six statutes?** We've made a product decision, not a legal
one: **v1 ships a deterministic, non-adaptive response composer** (fixed templates + a small intent
classifier over the user's reply), not a generative model. Research against the primary text of all six
statutes (2026-07-27) found **this argument does not clear uniformly — it's strong in some states, weak
in others, and one is a different kind of question entirely.** Please treat each sub-bullet as its own
question, not one question with six jurisdictions attached:

- **California SB 243, Washington HB 2225 (newly enacted, effective 2027-01-01, not yet reflected
  anywhere else in this repo before this update)** — both key on "adaptive, human-like responses,"
  undefined by statute or guidance. Our best argument sits here. Also: **CA's every-3-hours disclosure
  is minor-only** (§22602(c)) — if our 18+ gate holds, only the one-time disclosure and crisis protocol
  apply, not the repeated reminder we'd previously assumed applied generally. Please confirm this
  reading of §22602(c) and check whether WA's equivalent clause is also minor-gated.
- **New York (Article 47) and Oregon SB 1546 (also newly enacted, effective date not confirmed —
  please pull directly)** — our weakest position. Both define the covered technology **disjunctively to
  include "emotional recognition algorithms"/"algorithms that recognize emotion from input,"
  independent of whether the response generator is generative.** NY's definition of "emotional
  recognition algorithm" — AI that "detects and interprets human emotional signals in text (using
  natural language processing and sentiment analysis)" — describes our escalation classifier by name.
  The remaining argument is behavioral: does the bot ask "unprompted or unsolicited... questions that
  go beyond a direct response to a user prompt"? We checked our own code: every *reply* is triggered by
  the user's own message, but the *opening* message (sent when a rule fires, ending in a question like
  "What were you trying to say?") is triggered by our own system event, not by anything the user typed
  — on a strict reading that may itself be an "unprompted" question. We are not confident this element
  is avoided and need your read on it specifically.
- **Illinois WOPR Act and Nevada AB 406** — a different question than the other four, and one we'd
  previously mis-scoped. Both statutes' operative prohibitions (Illinois §20(b)(4)'s "detect emotions or
  mental states," Nevada §7's professional-mental-health-care bar) are gated on there being a **licensed
  professional** in the picture, or on the product constituting statutorily-defined "therapy/psychotherapy
  services" (Illinois) or "professional mental or behavioral health care" (Nevada) at all. We involve no
  licensed professional anywhere in the product. **Is there a real argument that Aura never crosses the
  threshold that triggers either Act, independent of the self-help exemptions (Illinois §35, Nevada
  §7(6)(a)) we'd previously treated as the only defense?** No case law or agency guidance exists for
  either statute as of this research. Enforcement for both is administrative-only (no private right of
  action) — materially lower exposure than the other four, which we hadn't previously distinguished.
- **This list itself may be incomplete.** A tracker (Future of Privacy Forum) counts ~98 chatbot-specific
  bills across 34 states as of mid-2026, with newly-enacted laws also in at least CT, CO, GA, HI, IA, ID,
  ME, NE, NH, RI, UT since our last pass. **Should we ask you to set up a standing watch on this rather
  than treat it as settled by this consult?**

**If in scope under any of these:** obligations include AI-status disclosure (varying cadence),
detecting suicidal ideation and referring to crisis services, publishing the crisis protocol, and (CA)
annual reports to the Office of Suicide Prevention from 2027-07-01 — the crisis-detection duty would
directly conflict with §B-1's deferral of self-harm detection out of v1, so this question and the SaMD
question (Q10-Q11) need to be answered together, not independently. Penalties range from CA/OR's private
right of action ($1,000+/violation plus fees) and WA's likely-PRA-via-CPA mechanism, to NY/Nevada's
AG-only enforcement (up to $15,000/day and $15,000/violation respectively), to Illinois's
administrative-only penalty (up to $10,000/violation, no PRA). **No published legal commentary anywhere
takes a position on the deterministic-vs-generative question our whole strategy rests on** — this is
genuinely open ground, not something we can point to a treatise or case for. **Decision blocked:**
whether the bot ships at all in its current form, and if it does, whether §B-1's deferral can stand.

---

## 4. Decisions blocked, by question

| Decision | Blocked on | Blocks |
|---|---|---|
| Standalone WA consumer health data policy — needed? | Q1, Q2 | **Privacy policy → App Store submission** |
| Consent flow design (how many screens, what each says) | Q3 | **Onboarding build** |
| Twilio SMS in or out of v1 | Q7 | v1 scope, privacy label |
| Exact wording of the privacy claim | Q8 | Privacy policy, App Store description, onboarding copy |
| Whether the shield can fire automatically | Q11 | Core interaction design; also App Store RJ-1 |
| Whether the LLM bot ships in v1 | Q14 | **Scope §A-3 — now a deterministic composer by default; Q14 covers the Phase-3 generative fallback** |
| Whether the bot triggers companion-chatbot statutes, and whether §B-1's deferral can still stand | Q21 | **Whether the deterministic composer (or any future generative fallback) can ship at all** |
| Entity formation + Apple account conversion | Q15 | **Family Controls entitlement sequencing; App Store submission. Longest lead time.** |
| EU storefront availability | Q17 | App Store territory config |
| Final claims language | Q10, Q12, Q9 | All marketing, all copy, all screenshots |
| Insurance | Q4, Q16 | Launch readiness |

---

## 5. Finding counsel

- Search terms: "digital health regulatory attorney", "consumer health data privacy counsel",
  "My Health My Data Act counsel", "FDA SaMD lawyer", "mobile health app privacy".
- **Ask specifically for someone who has advised on the Washington My Health My Data Act.** It is
  recent, it has a private right of action, and a firm that has not looked at it will bill you to
  learn it.
- Firms with digital-health practices (examples, not endorsements — vet yourself): Hyman, Phelps &
  McNamara; Hogan Lovells; King & Spalding. A boutique or solo digital-health/privacy attorney is
  usually adequate for a v1 memo and materially cheaper.
- **Ask for a fixed-fee "consumer health app regulatory and privacy memo"** covering the scope above.
  Open-ended hourly on twenty questions is how a $3,000 consult becomes $15,000.
- An ex-FDA digital-health **consultant** can draft the FDA portion more cheaply, with a lawyer
  reviewing — but a consultant cannot give you the WMHMDA/FTC/§5 answers, which are the higher-value
  ones here.

---

## 6. Acceptance criteria

- [ ] Counsel engaged with the revised scope (§0), fixed fee agreed
- [ ] Written memo received covering FDA status, WMHMDA status, HBNR status, and § 5 claim review
- [ ] `docs/claims-language.md` red-lined and ratified
- [ ] `docs/compliance/privacy-policy-draft.md` and `terms-of-service-draft.md` red-lined; all
      `[COUNSEL]` markers resolved; all `{{PLACEHOLDERS}}` filled
- [ ] Entity decision made and, if forming, filed (Q15) — **start this first, it has the longest tail**
- [ ] Roadmap red lines documented (Q20) and copied into `planning/00-v1-scope.md` §B
- [ ] Keystroke-timing boundary written into `planning/06-classifier-design.md` and
      `planning/02-architecture.md` as a hard constraint (Q18)
- [ ] Press FAQ drafted and approved (Q12)
- [ ] Insurance decision made (Q16)

---

## 7. If counsel says v1 crosses a line

**If FDA:** the fix is almost certainly claims, not functionality — our scope is already
conservative and Category 1 covers what the product actually does. Trim the words first. Only if
that fails, remove the automatic shield trigger (Q11) or the bot (Q14). Pursuing a regulatory pathway
is not an option for this product: every FDA-cleared digital mental-health product is
prescription-only, adjunct-to-clinician-care, Class II, requiring clinical validation of a
behavioural-therapy model. That is a different company.

**If Washington MHMDA:** compliance is cheap — a standalone policy, a proper consent screen, a delete
control. **Do it rather than argue about scope.** The cost of compliance is a few days of work; the
cost of being wrong is fee-shifted litigation.

**If the LLM output cannot be adequately controlled:** ship v1 without the conversational bot. The
nudge, the classifier, and the shield are a coherent product on their own. This would be a real loss
to scope §A-3 and should be a founder decision, not a default — but it is survivable, and it is
better than discovering the problem after launch.
