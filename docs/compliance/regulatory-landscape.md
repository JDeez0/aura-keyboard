# Regulatory Landscape

**Status:** Research summary and preparation material for counsel. **I am not a lawyer and this is
not legal advice.** Nothing here is clearance to ship anything. Its purpose is to make the lawyer
consult (`pre-flight/02-fda-lawyer-consult-briefing.md`) cheaper and sharper, and to stop the same
questions being re-asked.

**Researched 26 July 2026.** Several items below are days old and one is genuinely unsettled;
where that is true it says so rather than picking a side.

---

## 0. Executive summary

**The repo's regulatory model was one-dimensional — FDA only — and it was working from a superseded
version of the guidance. There are six live regimes, and the two highest-probability ones were not
mentioned anywhere in the repo before this document.**

### Top risks, ranked by expected cost

| # | Risk | Probability | Severity | Why |
|---|---|---|---|---|
| **1** | **Washington My Health My Data Act** applies, and the on-device architecture does **not** clearly escape it | **High (~70%)** | Serious | "Collect" is statutorily defined to include **"infer"** and **"derive"**. Inferred emotional state is expressly covered as data "derived or extrapolated from nonhealth information… by algorithms or machine learning". Private right of action with fee-shifting. §6.1 |
| **2** | **FTC Section 5 deception** if "we never store what you type" is not literally true | Medium-high | ☠️ Existential | Absolute privacy claim, material by nature, made to a vulnerable population, to unlock a **Full Access** grant. An iOS keyboard has many places text can leak. Precedent: Snapchat, Zoom, Avast, GoodRx, Flo Health. §7.2 |
| **3** | **On-device LLM emits a claims violation** | Medium-high, and rising with usage | Serious | FDA's Jan-2026 disqualifier list reaches **"user interface, or functionality"**. Model output is UI. Aura has no output filter today. §2.4, `docs/claims-language.md` §5 |
| **4** | **FTC Health Breach Notification Rule** applies via the 2024 amendments | Medium (~50%) | Serious | The definitional chain closes around health apps, and "vendor of PHR" turns on "offers **or** maintains". Carries **civil penalties**, unlike a first §5 count. §7.1 |
| **5** | **FDA — Category 2 drift** (naming a condition) | Medium | Serious | Naming any condition costs the **statutory exclusion** and drops Aura into enforcement discretion. §2.2 |
| **6** | **Keystroke-dynamics features** get added to the classifier | Medium — **it is currently recommended in the repo** | Serious | Flips Aura into EU AI Act *emotion recognition system* (prohibited-practice adjacency, Art. 50(3), Annex III) **and** into Washington biometric data. §9.1 |
| 7 | **EU AI Act Art. 50(1)** AI-disclosure obligation | Certain if shipping to the EU | Low (cheap fix) | Applies **2 August 2026 — one week away.** One line of UI. §3.4 |
| 8 | California CIPA | Low, but non-trivial | Serious if it lands | $5,000/violation, no actual damages required. Aura is a third party interposed in a two-party conversation. §6.5 |
| 9 | Illinois BIPA | **Very low** | — | Text is a "writing sample", expressly excluded. §6.4 |
| 10 | HIPAA | **Zero** | — | Not a covered entity or business associate. §5 |

### What surprised me

- **"Wellness, not medical" is a marketing label, not a legal shield**, for either FDA or FTC. It
  does not lower the substantiation bar for any claim implying a health benefit, and the FTC has
  said explicitly that a disclaimer cannot cure a contradictory claim.
- **Being outside HIPAA is precisely *why* the WMHMDA and the HBNR reach you.** Both were built to
  close the non-HIPAA gap. Escaping one drops you into the others.
- **The EU AI Act is much less dangerous than expected** — text-based emotion inference is *not* an
  emotion recognition system, and the Commission says so in a worked example. But it is one product
  decision away from being one.

---

## 1. Jurisdiction × obligation × status

| Jurisdiction | Regime | Applies? | Obligation if it applies | Status / action |
|---|---|---|---|---|
| **US federal** | FDA — device definition, 21 U.S.C. § 360j(o)(1)(B) | **Not a device** if Category-1 claims only | None | **Hold the line.** `docs/claims-language.md`. Counsel to confirm |
| US federal | FDA — General Wellness Category 2 | Only if a condition is named | Device under enforcement discretion | **Avoid entirely in v1** |
| US federal | FDA — Clinical Decision Support | **No** | — | CDS exemption is HCP-only; unavailable. Not a route |
| US federal | HIPAA | **No** | — | Closed. §5 |
| US federal | FTC Health Breach Notification Rule, 16 CFR 318 | **Probably yes (~50%)** | Breach/unauthorised-disclosure notification within 60 days; civil penalties | **Open — counsel.** Scrub crash reports; cut or gate Twilio. §7.1 |
| US federal | FTC Act § 5 (deception / unfairness) | **Yes, certainly** | Claims must be true and substantiated | **Audit the privacy claim adversarially before launch.** §7.2 |
| US federal | COPPA | No, if 18+ genuinely | — | Rated 18+ + no child-directed marketing. Counsel to confirm |
| **Washington** | My Health My Data Act, RCW 19.373 | **Probably yes (~70%)** | Standalone Consumer Health Data Privacy Policy + separate homepage link + discrete opt-in consent + separate consent to share + access/delete rights + security | **Highest-priority open item.** §6.1 |
| **Nevada** | SB 370, NRS 603A.400–.550 | Probably yes | Similar; **no private right of action** (AG only) | Follows from WA compliance. §6.2 |
| **Illinois** | BIPA, 740 ILCS 14 | **No** | — | Text = "writing sample", expressly excluded. §6.4 |
| **California** | CCPA/CPRA | **No** — thresholds not met | — | Revisit only if revenue > $26.625M or an ad SDK is added. §6.3 |
| California | CIPA, Penal Code § 631 | **Unlikely but novel** | $5,000/violation, no damages required | Watch SB 690 (Aug 2026). Never transmit text. §6.5 |
| **EU** | AI Act Art. 5(1)(f) prohibition | **No** | — | Not biometric; not workplace/education. §3.2–3.3 |
| EU | AI Act Art. 50(1) — AI interaction disclosure | **Yes**, if shipping to EU | Tell the user they're talking to an AI | **Applies 2 Aug 2026.** One line of UI. §3.4 |
| EU | AI Act Art. 50(2) — synthetic-text marking | **Genuinely unsettled** | Machine-readable marking of generated text | Grace to 2 Dec 2026 if on market before 2 Aug. §3.5 |
| EU | AI Act Art. 50(3) / Annex III | **No** | — | Not an emotion recognition system. §3.2 |
| EU | GDPR | **Probably not a controller** | — | On-device only, no receipt. Unsettled but low risk. §4 |
| EU | DSA trader identification | Yes, for EU distribution | Trader details in App Store Connect | Blocks EU distribution if missing |
| **Licensing** | Phi-4-mini (MIT), MLX (MIT) | Yes | Ship the notices | Easy, and currently not done. §8 |

---

## 2. FDA

**Primary source:** *General Wellness: Policy for Low Risk Devices*, **final guidance issued
6 January 2026**, docket FDA-2014-N-1039 —
[landing](https://www.fda.gov/regulatory-information/search-fda-guidance-documents/general-wellness-policy-low-risk-devices) ·
[PDF](https://www.fda.gov/media/90652/download).

> ⚠️ **The repo was working from the 2016 guidance.** It has been superseded twice — 2019, then
> January 2026. Any prior analysis based on the 2016 text is out of date.

### 2.1 Is Aura a medical device?

**As scoped, no — and not by grace, by statute.** 21 U.S.C. § 360j(o)(1)(B) excludes from the device
definition a software function intended:

> "for maintaining or encouraging a healthy lifestyle and is unrelated to the diagnosis, cure,
> mitigation, prevention, or treatment of a disease or condition"

Aura's low-risk status is trivial — FDA's three disqualifying questions are *invasive? implanted?
lasers or radiation?* All no. **Risk is not the issue. Claims are.**

The strongest positive precedent is FDA's own list of software that is **not** a device, in the
Section 3060 guidance ([PDF](https://www.fda.gov/media/109622/download)):

> "Mobile apps that are intended for individuals to log, record, track, evaluate, or **make decisions
> or behavioral suggestions** related to developing or maintaining general fitness, health or
> wellness… o **Provide daily motivational tips (e.g., via text or other types of messaging) to
> reduce stress and promote a positive mental outlook**"

That describes Aura's nudge and its bot almost exactly. **Keep it describable that way.**

### 2.2 The exact words that move Aura across the line

Fully worked in `docs/claims-language.md`. The one structural point that belongs here:

**FDA's "general wellness" has two categories with completely different legal status.** Category 1
(no disease reference) is a **statutory exclusion — not a device**. Category 2 ("may help living
well with X") is **enforcement discretion — it IS a device**. FDA says so:

> "Since the second category of a general wellness intended uses… relates to the mitigation or
> prevention of a disease or condition, **these products are not excluded from the definition of
> device**"

So even FDA's own sanctioned phrase *"may help living well with anxiety"* converts Aura from
"not a device" to "an unregistered device FDA currently declines to enforce against." That is a
permanent answer on every diligence questionnaire thereafter. **v1 stays in Category 1.**

### 2.3 What the January 2026 guidance added — and why it matters here

A **disqualifier list** that reaches past marketing:

> "Products are not general wellness products if their **labeling, advertising, user interface, or
> functionality** includes any of the following: 1. references to specific diseases, clinical
> conditions, or diagnostic thresholds; 2. alerts, alarms, or prompts that recommend or require
> specific clinical action or medical management; …"

Two consequences the repo has not absorbed:

1. **"User interface" means the LLM's output is in scope.** §2.4.
2. **Disqualifier #2 is a live, genuinely unresolved question about the app shield.** Is an
   automatic app restriction an "alert, alarm, or prompt that recommends or requires specific
   clinical action"? Shielding Instagram for 20 minutes is not medical management — but it *is* an
   automated intervention acting on the user without in-the-moment consent, and no FDA example
   covers it. **Do not let anyone tell you this is settled. It is Q2 for counsel.**

### 2.4 Generative AI — FDA's position

There is no FDA guidance answering this. What exists:

- The **January 2025 draft guidance** on AI-enabled device software functions is still draft as of
  July 2026 and **contains zero occurrences of "generative", "GenAI", or "large language model."**
  It will not answer the question.
- **DHAC, 20–21 Nov 2024** — generative AI devices generally. FDA's framing:
  > "GenAI-enabled products can be intended to generate new content and provide **variable and
  > potentially unbounded outputs**"
- **DHAC, 6 Nov 2025 — generative AI-enabled *digital mental health* devices.** This is Aura's exact
  space. CDRH Director Michelle Tarver noted FDA has authorised 1,200+ AI-enabled devices and
  **"none yet involve generative AI for mental-health conditions."** Expert testimony recorded that
  LLMs "can reinforce delusions, provide dangerous guidance (including assisting with self-harm),"
  plus **sycophancy** and poor metacognition. The Committee's conclusion called for "**precise
  definitions distinguishing therapy from wellness functions**."

**Read that last point honestly: FDA convened an advisory committee because it does not yet know
where this line is, and the direction of travel is toward more oversight, not less.** Aura is in a
space actively being defined. Build the output controls (`claims-language.md` §5) now, not when the
line moves.

### 2.5 Crisis detection — permanent no

FDA has **never** cleared or authorised a suicide-risk detection device. No predicate, no product
code, no classification regulation. FDA's own November 2025 risk table listed clinical harm
"**Death/Suicide**" against this hazard with the risk-control column marked unresolved.

Every FDA-cleared digital mental-health product (reSET, Somryst, Daylight, Rejoyn, EndeavorRx) is
**prescription-only, adjunct-to-clinician-care, Class II under 21 CFR 882.5801/.5803**, requiring
clinical data validating a behavioural-therapy model and a label warning it is not standalone
therapy. Every one of those attributes is incompatible with a consumer keyboard extension.

`planning/00-v1-scope.md` §B-1 defers this feature. **The correct framing is not "deferred to Phase
5+" — it is "a different company."** Delete the Phase-5 aspiration or budget it as a funded,
multi-year regulatory programme; do not leave it on a roadmap as if it were a feature.

*(Separately: a **static, identical-for-everyone crisis resource card** triggered by a keyword is
not detection and not a device. It is a safety floor under a chatbot, and Aura needs one —
`claims-language.md` §5.2 control G3.)*

---

## 3. EU AI Act — Regulation (EU) 2024/1689

**The repo never mentions the AI Act. Good news: it is much less dangerous than it looks. Bad news:
one tempting feature would change that completely.**

### 3.1 What is in force as of 26 July 2026

| Provision | Status |
|---|---|
| Art. 5 prohibitions | **In force** since 2 Feb 2025 |
| Art. 4 AI literacy | In force since 2 Feb 2025 (softened to an effort-based duty) |
| GPAI, governance, penalties (Art. 99) | In force since 2 Aug 2025 |
| **Art. 50 transparency** | **Applies 2 August 2026 — one week from now** |
| Art. 50(2) machine-readable marking | Grace to **2 Dec 2026** for systems on the market before 2 Aug 2026 |
| Annex III high-risk | **Deferred to 2 December 2027** by the Digital Omnibus |

> ✅ **Sourcing caveat resolved, 2026-07-27.** The Digital Omnibus deferral is now confirmed against a
> primary Commission document, not just secondary reporting: the European Commission's own
> *Guidelines on the implementation of the transparency obligations for certain AI systems under
> Article 50 of Regulation (EU) 2024/1689*, C(2026) 5054 final, Brussels, 20.7.2026
> (https://ec.europa.eu/newsroom/dae/redirection/document/131215), states at §8.4 ¶153: *"[The AI
> Omnibus]… envisages a targeted grandfathering rule only with regard to the marking and detection
> obligations under Article 50(2) AI Act for generative AI systems placed on the market… before 2
> August 2026. It gives providers… a transitional period to bring their systems in conformity by 2
> December 2026."* Same conclusion the secondary sources reported, now on a citable Commission
> document. The Art. 50 date of 2 Aug 2026 is confirmed unaffected — same guidelines, ¶153: *"Article
> 50 AI Act will apply as from 2 August 2026."* Note: these Guidelines are explicitly non-binding
> (¶5 — "any authoritative interpretation… may ultimately only be given by the [CJEU]"), but are the
> Commission's own first interpretive document and the most authoritative thing that will exist
> before enforcement begins.

### 3.2 Is Aura an "emotion recognition system"? — No

Art. 3(39):

> "'emotion recognition system' means an AI system for the purpose of identifying or inferring
> emotions or intentions of natural persons **on the basis of their biometric data**"

The Commission's *Guidelines on Prohibited AI Practices* (Feb 2025) settle this with a worked
example at ¶251 that is directly on point:

> "**An AI system inferring emotions from written text (content/sentiment analyses) to define the
> style or the tone of a certain article is not based on biometric data and therefore does not fall
> within the scope of the prohibition.**
>
> **An AI system inferring emotions from key stroke (way of typing), facial expressions, body
> postures or movements is based on biometric data and falls within the scope of the prohibition.**"

**Aura reads *what* is typed, not *how*. Not an emotion recognition system.** That single fact
knocks out Art. 5(1)(f), Art. 50(3), and Annex III 1(c) simultaneously.

**Residual uncertainty:** Commission guidelines are not binding on national market surveillance
authorities or the CJEU. But contradicting the Commission's own published paradigm example would be
an extraordinary step. This is about as settled as EU AI Act questions get.

**See §9.1 — this conclusion is one product decision away from reversing.**

### 3.3 Art. 5(1)(f) workplace/education prohibition — does not reach Aura

Doubly inapplicable: no emotion recognition system, and consumer self-use is not workplace or
education deployment. The Guidelines' analogous education example (¶255):

> "An AI-based application using emotion recognition for learning a language online **outside an
> education institution is not prohibited**… By contrast, **if students are required to use the
> application by an education institution**, the use of such emotion recognition system is
> prohibited."

The organising principle is the **power imbalance** of an institution imposing the system.

**But this is under Aura's control and can be lost.** Do **not**: market to employers, HR, or
schools; offer team/enterprise/admin tiers; build MDM or managed deployment; add any admin
visibility into another person's scores; or advertise "reduce workplace conflict." Any of those
could recharacterise Aura as placed on the market for workplace use. `docs/compliance/terms-of-service-draft.md`
§5 carries the contractual backstop.

### 3.4 Art. 50(1) — the one obligation that does apply

> "**Providers** shall ensure that AI systems intended to interact directly with natural persons are
> designed and developed in such a way that the natural persons concerned are informed that they are
> interacting with an AI system, **unless this is obvious**…"

Art. 50(5): the information must be given "in a clear and distinguishable manner **at the latest at
the time of the first interaction or exposure**" and must "conform to the applicable accessibility
requirements."

This is a **provider** obligation — Aura's, not the user's. It applies from **2 August 2026**.

The "unless obvious" carve-out probably covers a chat feature inside a keyboard app. **Do the
disclosure anyway** — it costs one line of UI and moots the argument. Put it **in the chat UI**, not
only in the ToS; the ToS alone does not satisfy Art. 50(5)'s first-interaction timing.

**Update, 2026-07-27 — the Commission's own Art. 50 implementation Guidelines (C(2026) 5054 final,
20 July 2026, cited above) push this past a single onboarding notice, with three findings not
previously in this document:**

1. **The "obvious" exception likely does not cover Aura's users specifically.** ¶45: *"if the AI
   system may be accessed by the general public or consumers that include also vulnerable persons
   (e.g. such as children, the elderly, persons with cognitive, physical or mental disabilities, or
   persons with lower AI literacy) for whom the interaction is less obvious, the exception cannot be
   relied upon in order to protect those vulnerable users efficiently."* A wellness product whose
   user base is, by design, people in a heightened emotional state weakens any "it's obviously an AI"
   argument. **Do the disclosure regardless — this removes the fallback of skipping it.**
2. **A single first-interaction notice may not be enough.** ¶40: *"in certain riskier contexts,
   periodic reminders and context-aware disclosures are likely to be necessary… This is in particular
   the case… [for] sustained and evolving interactions in sensitive or immersive contexts (e.g. where
   users may express or experience emotional distress or vulnerability…)."* This describes Aura's
   reflection conversation precisely. **Design implication: the chat UI should carry a persistent or
   periodically-repeated "this is Aura, an on-device program, not a person" indicator, not just an
   onboarding-screen mention.**
3. **What does not satisfy the obligation** (¶38, explicit): disclosure only in ToS/URLs/external docs
   is insufficient (may supplement, not replace, an in-product disclosure); vague labels like
   "assistant" are insufficient; and **"statements solely referring to underlying technologies (e.g.
   'this system uses LLMs') without explaining the function… is insufficient."** Whatever copy ships
   must plainly say the counterpart is an AI, near the input/output field, not buried in Settings, and
   must explain what that means functionally, not just name a technology.
4. A separate, independent hook worth knowing about: ¶50 names *"a subscription-based chatbot, an AI
   companion application, or a virtual coaching service"* as cases where AI functionality "may qualify
   as an essential characteristic that must be disclosed before the consumer is bound by a contract"
   under EU consumer-protection law (UCPD/Consumer Rights Directive), **independent of Art. 50(1) and
   irrespective of whether the interaction is considered obvious.** A second disclosure duty, not just
   a restatement of the first.

Filed as a GitHub issue: [#180](https://github.com/JDeez0/aura-keyboard/issues/180) (originally scoped
as a single onboarding-adjacent disclosure; needs re-scoping to a persistent in-chat design per the
above).

Territorial scope reaches a non-EU developer: Art. 2(1)(a) covers providers "placing on the market…
AI systems… in the Union, **irrespective of whether those providers are established or located
within the Union or in a third country**." **No EU authorised representative is required** — Art. 22
applies only to high-risk providers. No registration is required either; Art. 49 is high-risk only.

### 3.5 Art. 50(2) — genuinely unsettled

> "Providers of AI systems… generating synthetic audio, image, video or **text** content, shall
> ensure that the outputs… are **marked in a machine-readable format and detectable as artificially
> generated or manipulated**… This obligation shall not apply to the extent the AI systems perform an
> assistive function for standard editing or do not substantially alter the input data…"

Read literally, Phi-4-mini generating chat replies is caught. Read purposively, it is not: Recital
133 grounds Art. 50(2) in "**integrity and trust in the information ecosystem**," and private 1:1
chat text that never leaves the device and that the user knows is AI-generated does nothing to the
information ecosystem. Note the asymmetry with Art. 50(4), which *does* carry an explicit publication
limiter ("published with the purpose of informing the public on matters of public interest") — which
is exactly what makes 50(2)'s silence awkward.

**This is genuinely unresolved and I am not going to pick a side.** Three things to do:
1. The Commission committed to Art. 50 implementation guidelines **before 2 August 2026** — watch for
   them; they are the single thing most likely to change this answer.
2. If shipping to the EU, **shipping before 2 August 2026 captures the grace period to 2 Dec 2026.**
3. Write down the reasoning for whichever position is taken, and date it. Art. 99(7) rewards
   demonstrable diligence.

### 3.6 Penalties, and why they are less alarming than they look

Art. 99(3): Art. 5 breaches — up to €35M or **7%** of worldwide turnover, whichever is **higher**.
Art. 99(4)(g): Art. 50 breaches — up to €15M or **3%**, whichever is **higher**.

But Art. 99(6):

> "In the case of **SMEs, including start-ups**, each fine referred to in this Article shall be up to
> the percentages or amount referred to in paragraphs 3, 4 and 5, **whichever thereof is lower**."

For a solo developer this inverts the formula: exposure becomes **3% of turnover**, not €15M.
Art. 99(1) also requires penalties to "take into account the interests of SMEs… and their economic
viability" and permits "warnings and non-monetary measures." The realistic first contact is a
warning letter.

**The genuinely expensive outcome is an Art. 5 finding (7% + reputational toxicity) — which is
exactly the keystroke-biometrics trap in §9.1.**

---

## 4. GDPR — brief

**Probably not a controller at all.** Art. 4(7) defines a controller as one who "determines the
purposes and means of the processing of personal data." If processing happens entirely on the user's
device and the developer never receives, transmits, or can access the data, the strong argument is
that there is no processing *by Aura* to control.

**Honest caveat:** the CJEU has stretched joint controllership where a party *benefits* from
processing it does not itself perform (*Fashion ID* C-40/17; *Wirtschaftsakademie* C-210/16). Those
cases all involved data actually flowing to someone. No case squarely holds a pure on-device vendor
with zero receipt is a controller, and the better view is that it is not. **Unsettled, low risk, and
the correct architecture regardless.**

**Is inferred emotional state Art. 9 special category data?** Probably not — the Art. 9(1) list is
exhaustive and emotion is not on it. The biometric route fails because GDPR's Art. 4(14) definition
is *narrower* than the AI Act's (it requires "which allow or confirm the unique identification"). The
"data concerning health" route (Art. 4(15), "mental health") is the live one and is **genuinely
unsettled** — academic consensus places text-derived emotion outside Art. 9, but a *persistent,
longitudinal* profile of emotional dysregulation marketed as a wellness product starts to look like
it "reveals information about mental health status." **Mitigation: keep scores ephemeral and
per-message; do not compute long-term mental-state trend metrics.** (This aligns exactly with the FDA
advice against clinical-looking longitudinal displays — §2.3.)

**The household exemption (Art. 2(2)(c)) helps the user, not the developer** — *Lindqvist*, *Ryneš*
read it narrowly. Don't lean on it.

**Practical:** the realistic GDPR risk is not the emotion inference — it is a **mismatch between the
privacy claim and reality** (an SDK phoning home, a crash log carrying text). Same root cause as §7.2.

---

## 5. HIPAA — closed, and here is why, so it stops being asked

**Aura is neither a covered entity nor a business associate, and there is no path by which it
becomes one while selling direct to consumers.** Under 45 CFR 160.103, a covered entity is a health
plan, a health care clearinghouse, or a health care provider *"who transmits any health information
in electronic form in connection with a transaction covered by this subchapter"* — i.e. the standard
claims/eligibility/remittance transactions under 45 CFR Parts 160/162. Aura is not a plan or a
clearinghouse; it does not furnish, bill, or get paid for health care in the Medicare-defined sense;
and it conducts no standard transactions with any payer, so even the provider prong fails twice
over. Business-associate status is definitionally derivative — 45 CFR 160.103 requires creating,
receiving, maintaining, or transmitting PHI *"on behalf of"* a covered entity — and Aura has no
covered-entity relationship at all, so the chain never starts. HHS OCR's own
[health apps guidance](https://www.hhs.gov/hipaa/for-professionals/special-topics/health-apps/index.html)
and the joint OCR/FTC/FDA
[Mobile Health Apps Interactive Tool](https://www.ftc.gov/business-guidance/resources/mobile-health-apps-interactive-tool)
make exactly this point for consumer-downloaded apps. **The important inversion: being outside HIPAA
is precisely why the Washington MHMDA and the FTC Health Breach Notification Rule reach Aura — both
were written to close the non-HIPAA gap. And never claim "HIPAA compliant"; GoodRx was charged in
part for a seal "falsely suggesting to consumers that it complied with" HIPAA.**

---

## 6. State law

### 6.1 🔴 Washington My Health My Data Act (RCW 19.373) — the real one

[Session law PDF](https://lawfilesext.leg.wa.gov/biennium/2023-24/Pdf/Bills/Session%20Laws/House/1155-S.SL.pdf) ·
[RCW ch. 19.373](https://app.leg.wa.gov/RCW/default.aspx?cite=19.373) ·
[WA AG guidance](https://www.atg.wa.gov/protecting-washingtonians-personal-health-data-and-privacy)

**Does inferred emotional state qualify as "consumer health data"? Almost certainly yes.**
RCW 19.373.010(8)(b) is non-exhaustive and reaches Aura three separate ways:

> "(ii) **Social, psychological, behavioral, and medical interventions**;
> …(v) Bodily functions, vital signs, **symptoms**, or measurements…
> …(xiii) **Any information that a regulated entity… processes to associate or identify a consumer
> with the data described in (b)(i) through (xii)… that is derived or extrapolated from nonhealth
> information (such as proxy, derivative, inferred, or emergent data by any means, including
> algorithms or machine learning).**"

Clause (xiii) is not a marginal catch-all. It is the clause written for exactly this: an ML
classifier deriving a mental-state signal from non-health input.

**Does the on-device architecture escape it? No — not cleanly, and this is the finding that matters.**
RCW 19.373.010(5):

> "'**Collect**' means to buy, rent, access, retain, receive, acquire, **infer**, **derive**, or
> otherwise process consumer health data in any manner."

"Infer" and "derive" sit alongside — not inside — "receive" and "retain". The drafters plainly did
not intend inference to require receipt. And RCW 19.373.010(23) defines a regulated entity by
whether it *"determines the purpose and means of collecting, processing, sharing, or selling"* — a
deliberate GDPR-style controller test satisfied by an entity that never touches a byte. Aura wrote
the classifier, chose the thresholds, and defined what is stored.

**The best available counter-argument** — that the verbs describe acts *by the entity*, and it is the
user's own phone performing the inference — is not frivolous, but the text leans against it. **No
Washington court has ruled on this, the AG has no rulemaking authority, and neither filed case
reaches it. Genuinely unsettled, but do not plan around winning it.**

**"Small business" is not an exemption.** RCW 19.373.010(28) — fewer than 100,000 consumers — buys a
91-day compliance delay that expired **30 June 2024**. There is no revenue floor and no minimum user
count. **If the Act applies, Aura is already non-compliant today.**

**Obligations:**

| Obligation | What it actually requires |
|---|---|
| **Standalone Consumer Health Data Privacy Policy** (§ 19.373.020) | A **separate document behind a separate, distinct link**, containing *only* MHMDA-required content. The AG's guidance says it "may not contain additional information not required under the Act." **You cannot satisfy this with a health section in the general privacy policy.** For an app, "homepage" is defined to mean **both** the App Store listing **and** an in-app link (Settings/About). |
| **Consent to collect** (§ 19.373.030(1)(a)) | Discrete, specific opt-in. § 010(6)(b) expressly says consent **may not** be obtained via "acceptance of a general or broad terms of use agreement" or "deceptive designs." A bundled "I agree to the Terms" is worthless. |
| **Separate consent to share** (§ 19.373.030(1)(b)) | "**separate and distinct** from the consent obtained to collect." **The Twilio accountability-partner SMS is sharing** and needs its own consent screen. |
| **Authorization to sell** (§ 19.373.080) | A signed instrument with nine enumerated elements, 1-year expiry, 6-year retention by both parties. Designed to be unusable at consumer scale. **Never sell. Ever.** |
| **Consumer rights** (§ 19.373.040) | Confirm/access, withdraw consent, delete. Cannot require account creation. → build an in-app "delete all my data" control. |
| **Security** (§ 19.373.050) | Reasonable industry-standard safeguards. |
| **Geofencing ban** (§ 19.373.090) | N/A — Aura collects no location. **Keep it that way**; adding location makes this a strict-liability trap (2,000 ft around any health facility). |

**Private right of action** — via the Consumer Protection Act, RCW 19.86.090. § 19.373.100 deems an
MHMDA violation per se "unfair or deceptive," which under *Hangman Ridge* (105 Wn.2d 778) satisfies
three of the five CPA elements. **The plaintiff still must prove injury to business or property and
causation, and there are no statutory damages** — treble damages are capped at $25,000 and require
actual damages to multiply. "My emotional state was inferred on my own phone and never left it" is a
hard injury to plead. **The real exposure is the fee-shifting clause**, which makes small claims
economically viable for plaintiffs' firms, plus class aggregation.

**Litigation to date — read the pattern:**

| Case | Filed | Theory | Status (verified 2026-07-27) |
|---|---|---|---|
| *Maxwell v. Amazon.com*, No. 2:25-cv-00261 (W.D. Wash.) | Feb 2025 | First MHMDA private action. Amazon ad SDKs in third-party apps collecting biometric/location data, monetised for targeting | **Closed.** Consolidated 2025-04-14 into *In re Amazon Ads SDK Litigation*, No. 2:25-cv-00252, with two other related suits. Every plaintiff filed a voluntary dismissal 2025-05-29–06-05; case closed 2026-06-06. **No motion to dismiss was ever filed or ruled on.** This produced zero substantive law on MHMDA's scope — no court has interpreted "collect," "infer," or addressed on-device/transmitted-data boundaries. Do not describe this case as pending going forward. Reason for dismissal unconfirmed (possibly an arbitration clause, possibly settlement) — not found in available sources. |
| Uncle Ike's (Seattle cannabis retailer), W.D. Wash. | ~Nov 2025 | Website tracking pixels transmitting medical-marijuana purchase data to Google | Current docket status **could not be verified** (court-filing search tools were blocked in this pass). Now the only live MHMDA private-action case being tracked. Uncle Ike's has since published a standalone "Washington Consumer Health Data Privacy Policy" (ikes.com/consumer-health-data), apparently as remediation. |

**Every MHMDA theory filed so far is an *adtech disclosure* theory — "your data left the app and went
to Google/Meta."** Nobody has sued over inference-without-disclosure, and the one case that might have
tested that theory (Maxwell) closed without a ruling. Aura's architecture avoids the fact pattern
actually being litigated **but this is an absence of adverse precedent, not validation** — the
on-device-only defense remains completely untested by any court or AG guidance. **The corollary is the
warning: adding any third-party SDK — analytics, ads, attribution, or a badly-configured crash
reporter — moves Aura from "novel theory nobody has tried" straight into "the exact fact pattern being
sued on."**

**Correction, verified 2026-07-27:** the "small business exemption expired 30 June 2024" framing used
elsewhere in this document is imprecise. RCW 19.373.100 does not contain an exemption that expired —
what happened is a staggered *compliance deadline*: obligations took effect 2024-03-31 for regulated
entities generally and 2024-06-30 for the defined "small business" category. After that date small
businesses became fully subject to the Act; there was never a permanent carve-out to lose. Same
practical conclusion, more precise framing.

**Watch list addition:** New York's Health Information Privacy Act (NY HIPA) — a 2025 version was
vetoed by the Governor; a revised 2026 version was reported "sent to the Governor for signature" as of
this research, with **signature status unconfirmed.** If enacted with infer/derive language similar to
MHMDA's, this becomes a second state to track for the same architecture question. Needs a dedicated
follow-up check.

### 6.2 Nevada SB 370 (NRS 603A.400–.550)

Substantively parallel — and it expressly covers inferences (NRS 603A.430(1)(d)). **Materially less
dangerous for one dispositive reason**, NRS 603A.550(2):

> "The provisions of NRS 603A.400 to 603A.550, inclusive: (a) **Do not create a private right of
> action**"

AG enforcement only. No plaintiffs' bar, no fee-shifting, no class actions. Note two differences:
Nevada has **no small-business tier at all**, and its regulated-entity test (NRS 603A.465) keys on
"processing, sharing or selling" — conspicuously **omitting "collecting"**, which is a marginally
better textual footing for the on-device argument. Complying with Washington covers Nevada.
No enforcement actions found through July 2026.

### 6.3 California CCPA/CPRA — does not apply

Cal. Civ. Code § 1798.140(d) thresholds are disjunctive; Aura fails all three:

- **(A) revenue** — current threshold is **$26,625,000** (CPI-adjusted, effective 1 Jan 2025, per the
  [CPPA adjustment page](https://www.cppa.ca.gov/regulations/cpi_adjustment.html); the $25M in the
  code text is stale). Not close.
- **(B) 100,000+ consumers** — counts consumers whose PI is **"buys, sells, or shares"**, not merely
  collected (narrowed by the CPRA). Aura is at zero regardless of user count.
- **(C) 50% of revenue from selling/sharing** — zero.

**If it ever did apply**, two subsections would bite:

> "(ae)(2)(B) **Personal information collected and analyzed concerning a consumer's health.**"

"Health" is unqualified, so it reaches mental health, and "collected and analyzed" is a precise
description of what the classifier does. And the one nobody thinks about:

> "(ae)(1)(E) The contents of a consumer's mail, email, and text messages **unless the business is
> the intended recipient of the communication**."

**A keyboard extension reads text the user is composing for someone else — Aura is definitionally
not the intended recipient.** The raw text passing through would be sensitive personal information on
its face, before the health analysis is even reached. **The "never persist, never transmit" design is
what keeps this theoretical. Preserve it.**

Useful defensive note: **"neural data"** under § 1798.140(ae)(1)(G) (added by SB 1223) expressly
excludes information "inferred from nonneural information." Aura's score is inferred entirely from
text. Cite this if anyone tries to frame emotion inference as neurotech.

**Watch:** threshold (B) turns on *sharing* for cross-context behavioural advertising. **Adding an ad
SDK makes 100,000 users a hard ceiling.**

### 6.4 Illinois BIPA — not a risk

740 ILCS 14/10 defines "biometric identifier" as a **closed** list — retina/iris scan, fingerprint,
voiceprint, or scan of hand or face geometry — and then:

> "Biometric identifiers do **not** include **writing samples**, written signatures, photographs…"

And the derivative backstop: "Biometric information does not include information derived from items
or procedures excluded under the definition of biometric identifiers."

Typed text is the paradigm writing sample, and the exclusion propagates to anything derived from it.
Courts have also declined to extend BIPA past the five modalities and have added an independent
requirement that the identifier actually *identify* a person (*Martell v. X Corp.*, N.D. Ill. 2024).
Aura's classifier characterises a message; it does not identify anyone. **Two independent grounds
fail for a plaintiff. Confidence: high.**

*(Damages context, academic here: P.A. 103-769 (eff. 2 Aug 2024) ended per-scan accumulation; the
Seventh Circuit held on 1 April 2026 that the amendment applies retroactively.)*

**But note where the biometric question is answered the other way** — RCW 19.373.010(4)(b) expressly
enumerates "**Keystroke patterns or rhythms**… that contain identifying information" as biometric
data, which is automatically consumer health data under § 010(8)(b)(ix). See §9.1.

### 6.5 California CIPA (Penal Code § 631) — low probability, high creativity

The remedy is what makes this worth a paragraph. Penal Code § 637.2: **$5,000 per violation**, and
"(c) It is **not a necessary prerequisite**… that the plaintiff has suffered, or be threatened with,
actual damages." That structure — the inverse of MHMDA's — has driven the 2024–2026 CIPA wave.

**Why Aura is probably safe:** § 631(a)'s second clause requires reading contents *"while the same is
in transit or passing over any wire, line, or cable."* Text sitting in a compose field has not
entered any wire; it is not in transit and is not yet a message. The user consents. Nothing is
retained, used, or communicated. No court has applied CIPA to a keyboard or input-method app.

**Why it is not zero:** "without the consent of **all parties**" is a two-party test. When a user
composes a message to a friend, the friend never consented. **An iOS keyboard extension is not a
party to the conversation it sits inside** — it is a third party interposed between a user and a
different app entirely. The "vendor is just a tool of the first party" defence (*Graham v. Noom*)
only works if there is a first party you are a tool of. Aura is not a tool of WhatsApp. That is a
genuinely novel and uncomfortable posture.

**The facts that would make it live:** any transmission of typed text off-device; any server-side
classification; any crash log or analytics payload containing message content; any feature reading
*incoming* messages.

**Watch:** **SB 690** would add a commercial-business-purpose exception and — as amended on 1 July
2026 in the Assembly Privacy Committee — **remove such conduct from CIPA's private right of action**,
leaving AG-only enforcement. It must clear both floors by **31 August 2026**. If it passes in that
form it largely defuses this for mobile apps. **Track it through August.**

---

## 7. FTC

### 7.1 Health Breach Notification Rule (16 CFR Part 318)

Amended final rule at **89 FR 47028 (30 May 2024)**, **effective 29 July 2024**
([Federal Register](https://www.federalregister.gov/documents/2024/05/30/2024-10855/health-breach-notification-rule) ·
[eCFR](https://www.ecfr.gov/current/title-16/part-318)). § 318.1 applies "**irrespective of any
jurisdictional tests in the FTC Act**" — no size floor, no revenue threshold.

**Does it apply to an app that stores data only on device? Probably yes.** Trace the definitional
bootstrap the FTC built in 2024:

1. § 318.2 "**Health care services or supplies**" = "any online service such as a website, **mobile
   application**… that provides mechanisms to track diseases, health conditions… **symptoms**…
   **mental health**…" → Aura qualifies.
2. "**Covered health care provider**" = "any other entity furnishing health care services or
   supplies" → Aura is now one.
3. "**PHR identifiable health information**" requires information relating to mental health that is
   "created or received by a covered health care provider" → **satisfied by Aura itself.**
4. "**Personal health record**" = an electronic record of that, "that has the technical capacity to
   draw information from multiple sources and that is managed, shared, and controlled **by or
   primarily for the individual**."
5. "**Vendor of personal health records**" = an entity that "**offers or maintains**" a PHR.

**Three uncomfortable points:**

- **"Offers *or* maintains" is disjunctive.** Vendor status does not require holding the data.
  § 318.3(a) triggers on a breach of a PHR "maintained **or offered** by such vendor." The
  "we never receive it" argument runs straight into "offers."
- **"Controlled by or primarily for the individual" cuts *against* Aura.** Device-only storage under
  the user's exclusive control is the *paradigm* of an individual-controlled record. "It's on their
  phone, not our server" reads as a concession, not a defence.
- **"Multiple sources"** is the best remaining argument and it is weak. The FTC's
  [Sept 2021 policy statement](https://www.ftc.gov/system/files/documents/public_statements/1596364/statement_of_the_commission_on_breaches_by_health_apps_and_other_connected_devices.pdf)
  reads it expansively — consumer inputs plus APIs suffices. Aura combines classifier output
  (a derived category, not text), a rounded timestamp, and user config. *(Corrected 2026-07-26: an
  earlier draft of this list included `app_bundle_id` as a combined "OS API" source — that field
  was removed from the wire signal by a subsequent privacy fix, see `Shared/AuraSignalKit/AuraSignal.swift`.
  This narrows, not widens, the multiple-sources argument; still ask counsel whether the remaining
  combination is enough to trigger it.)*

**The GoodRx holding is the one to internalise.** From the
[FTC press release](https://www.ftc.gov/news-events/news/press-releases/2023/02/ftc-enforcement-action-bar-goodrx-sharing-consumers-sensitive-health-info-advertising):

> "as a vendor of personal health records, GoodRx is subject to the Health Breach Notification Rule.
> GoodRx **lets users keep track of their personal health information**"

That is the whole analysis. GoodRx is a prescription-discount company. **If that bar catches GoodRx,
it catches an app that lets users keep track of escalation events, timestamps, and their own
reflections.**

**"Breach of security" expressly includes unauthorised *disclosure*, not just hacking** — the 2024
amendment says so in terms: "as a result of a data breach **or an unauthorized disclosure**."

**Aura's actual exposure is therefore not a hack. It is two features:**

- **Crash reporting is the highest-probability failure mode in the entire product.** If any crash
  log, `os_log` entry, stack trace, or breadcrumb ever carries typed or reflection text to a
  third-party service, that is simultaneously (i) an unauthorised disclosure triggering 60-day
  notification duties and (ii) a flat contradiction of "we never store what you type" — §7.2.
- **The Twilio accountability SMS.** Note pointedly that **Twilio appears by name in the FTC's GoodRx
  complaint** as one of the third parties GoodRx improperly disclosed to. If the template leaks more
  than the consent described, or goes to a stale number, that is a reportable disclosure. Get the
  consent exactly right or cut the feature — `app-store-review-readiness.md` §3.5 recommends cutting.

**Penalties:** § 318.7 makes a violation a rule violation under FTC Act § 18, which **carries civil
penalties** (unlike a first-time § 5 deception count). The per-violation-per-day figure is
inflation-adjusted annually under 16 CFR 1.98 — verify the current figure before relying on any
number.

**Enforcement history:** GoodRx (Feb 2023, first-ever HBNR action, $1.5M civil penalty);
BetterHelp (Mar 2023, **§ 5 only**, $7.8M redress — note the FTC did not need PHR-vendor status to
reach mental-health data misconduct); Premom (May 2023, HBNR + § 5, $100K); Monument (Apr 2024);
Cerebral (Apr 2024, including a first-of-its-kind ban on using health information for most
advertising).

### 7.2 🔴 FTC Act § 5 — the largest practical risk

15 U.S.C. § 45(a)(2) reaches "persons, partnerships, or corporations" — **a sole proprietor is
squarely covered. There is no small-business exemption.**

The [FTC Deception Policy Statement](https://www.ftc.gov/legal-library/browse/ftc-policy-statement-deception)
three-element test, applied to **"Aura never stores what you type"**:

| Element | Verdict |
|---|---|
| Materiality | **Automatic.** A privacy claim that is the app's central selling point, made to users deciding whether to grant a keyboard **Full Access**, is material by nature |
| Reasonable consumer | **Cuts against Aura.** The standard is a reasonable consumer *of the targeted group*; Aura's realistic base includes people managing bipolar disorder, anxiety, and epilepsy — a population treated as particularly reliant on the promise |
| Likely to mislead | **Pure question of technical fact: is it literally true?** |

**Everything turns on the third element, and an iOS keyboard has an unusual number of places text
can leak.** Audit every one before shipping the claim:

- the iOS keyboard cache / user lexicon / autocorrect learning store
- crash reports, stack traces, breadcrumbs, `os_log` / unified logging
- any analytics, attribution, or SDK telemetry
- ML telemetry, on-device training artefacts, or feature vectors reversible to text
- `UIPasteboard` interactions, App Group shared containers, iCloud/Keychain sync of anything derived
  from text
- debug builds, TestFlight builds, anything behind a feature flag

**Precedents are all flat factual claims about non-collection that proved false:** Snapchat (2014,
messages that "disappear" did not), Zoom (2020, "end-to-end encryption" that was not), Avast (2024),
GoodRx ("deceptively promised its users that it would never share personal health information"), and
— closest on subject matter — **Flo Health (2021)**, a period tracker that promised health data would
stay private and sent it to Facebook and Google.

**Recommendation, and this is a genuine tension with the marketing:** replace the absolute claim with
a precise, verifiable one — *"Aura analyses text on your device. Raw text is never written to disk
and never leaves your phone."* Then **make it true and be prepared to prove it with an architecture
diagram and a network capture.** A claim you can substantiate is worth more than a punchier claim you
cannot. `pre-flight/03-privacy-posture.md` already specifies the egress audit; it is not optional.

**Two further § 5 exposures beyond privacy:**

- **Substantiation.** "Reduces regretful messages by 40%" requires *"competent and reliable
  scientific evidence"*, which the
  [Health Products Compliance Guidance](https://www.ftc.gov/system/files/ftc_gov/pdf/Health-Products-Compliance-Guidance.pdf)
  says "will need to be in the form of randomized, controlled human clinical testing." **Lumos Labs
  paid $2M on a $50M suspended judgment for unsubstantiated cognitive-benefit claims** — directly on
  point for a "mental acuity" framing. And disclaimers do not cure a contradictory claim (Example 14);
  testimonials are not substantiation (Example 39). Details in `docs/claims-language.md` §6.
- **AI hype.** [Operation AI Comply](https://www.ftc.gov/news-events/news/press-releases/2024/09/ftc-announces-crackdown-deceptive-ai-claims-schemes)
  (Sept 2024) brought five actions over deceptive AI claims. In September 2025 the FTC issued 6(b)
  orders to seven companies over **AI companion chatbots**, seeking information on how they measure
  and monitor negative impacts. Aura is thematically inside that inquiry even though it is not a
  companion app and serves adults.

---

## 8. Licensing — Phi-4-mini, MLX, and the model-download question

### 8.1 Phi-4-mini-instruct — MIT, and unusually clean

[huggingface.co/microsoft/Phi-4-mini-instruct](https://huggingface.co/microsoft/Phi-4-mini-instruct) ·
[LICENSE](https://huggingface.co/microsoft/Phi-4-mini-instruct/resolve/main/LICENSE) — standard MIT,
`Copyright (c) Microsoft Corporation`, not gated. Model card: *"The model is licensed under the MIT
license."*

**Commercial use, redistribution inside a shipped closed-source app, and sublicensing: all
permitted.** Required attribution: the copyright notice + permission notice, shipped in the app.
Nothing else — no "Built with Phi", no naming constraint, no MAU cap.

**The single most important line for Aura**, from the model card's Use Case Considerations:

> "***Nothing contained in this Model Card should be interpreted as or deemed a restriction or
> modification to the license the model is released under.***"

Microsoft's Responsible-AI notes — including the High-Risk Scenarios warning about "providing advice
in sensitive or expert domains… (ex: legal or health advice)" — are **advisory engineering guidance,
not licence terms.** This contrasts sharply with Llama and Gemma (§8.4).

Two model-card warnings that are engineering requirements for Aura regardless of licensing:

> "Phi 4 models… can in some cases generate responses that are repetitive, unhelpful, or inconsistent
> in **very long chat sessions**… Developers are encouraged to place appropriate mitigations, like
> **limiting conversation turns** to account for the possible conversational drift."

> "English language varieties with less representation in the training data might experience worse
> performance than standard American English."

The first directly undercuts scope §A-3's "back-and-forth conversation that references past
reflections." The second compounds the AAVE bias problem the repo already tracks (§A-1 ship-blocker).

**Trademark:** the model card restricts use of Microsoft trademarks/logos. Naming the model in an
acknowledgements screen is nominative use and fine; putting a Microsoft or Phi logo in marketing is
not. **Do not put "Phi" or "Microsoft" in the app name, subtitle, or keywords** — that is Guideline
5.2.1 territory.

### 8.2 MLX-community quantized variants — a real compliance gotcha

`mlx-community/Phi-4-mini-instruct-{4bit,6bit,8bit}` all declare `license: mit` and carry
`base_model: microsoft/Phi-4-mini-instruct`. Quantization is a permitted MIT modification and cannot
add restrictions.

**But those repos ship no `LICENSE` file** — only a `license_link` in YAML front-matter. **If you
vendor weights from mlx-community, you must fetch the MIT text from Microsoft's repo yourself and
put it in the acknowledgements**, or you are technically non-compliant with "shall be included in all
copies." Also: pin to a specific revision SHA rather than `main`, so the shipped notice matches the
shipped weights. And strip the bundled `.py` files (`modeling_phi3.py` etc.) — they are Microsoft
MIT-licensed *source code* you do not execute in a Swift app.

### 8.3 MLX / mlx-swift — MIT, three distinct copyright holders

| Repo | Copyright line |
|---|---|
| [ml-explore/mlx](https://github.com/ml-explore/mlx) | `Copyright © 2023 Apple Inc.` |
| [ml-explore/mlx-swift](https://github.com/ml-explore/mlx-swift) | `Copyright (c) 2023 ml-explore` |
| [ml-explore/mlx-swift-examples](https://github.com/ml-explore/mlx-swift-examples) | `Copyright (c) 2024 ml-explore` |

All canonical MIT. **The holder strings differ, so list all three separately** rather than collapsing
them into one "MLX" entry. `mlx-swift-examples` is where `MLXLLM`/`MLXLMCommon` live — it is a real
dependency, not sample code.

**What MIT requires shipped:** the copyright notice *and* the full permission notice, for each
holder. A "Uses MLX" line or a GitHub link is **not** compliance — the text must be in the artefact
you distribute. An **in-app Settings → Acknowledgements screen containing the full text is
sufficient** and is the near-universal iOS convention (Apple does the same under Settings → General →
Legal & Regulatory). **Bundle the text; never fetch notices from a server.**

**Action:** four MIT entries minimum (Microsoft, Apple/mlx, ml-explore 2023, ml-explore 2024), plus
every transitive SwiftPM dependency — audit `Package.resolved`. **This screen does not exist today.**

### 8.4 Alternatives — for the record, and the reason not to switch

| Model | Licence | Gated | Attribution | Conflicts with an emotional-wellness app |
|---|---|---|---|---|
| **Phi-4-mini-instruct** | MIT | No | MIT notice | **None binding** |
| Qwen3-1.7B | Apache 2.0 | No | Apache text | None |
| Qwen2.5-1.5B-Instruct | Apache 2.0 | No | Apache text | None *(⚠️ Qwen2.5-**3B** is research-only — verify per repo, not per family)* |
| SmolLM2/3 | Apache 2.0 | No | Apache text | None |
| Llama 3.2 1B | Llama Community | **Yes** | **"Built with Llama" prominently** + Notice file | **Yes** — the AUP is *binding* and prohibits "unauthorized or unlicensed practice of… medical/health… practices", **"infer private or sensitive information about individuals, including information about individuals' … health"**, and content relating to "self-harm" |
| Gemma 3 1B | Gemma Terms | **Yes** | Notice + **use restrictions written into your own EULA** | **Yes** — the Prohibited Use Policy names inferring sensitive information and decisions affecting healthcare/well-being |

**Llama's AUP clause on *inferring* health information about individuals is a direct hit on Aura's
core function**, and Gemma's §3.1 requires flowing its use restrictions through into Aura's own
enforceable terms — a real drafting task. **Phi-4-mini's MIT licence, with Microsoft's explicit
disclaimer that the RAI text is non-binding, is the correct choice and it is not close.** The repo's
R11 preference for MIT/Apache was right for a better reason than it knew.

### 8.5 Guideline 2.5.2 and downloading model weights

> "**2.5.2** Apps should be self-contained in their bundles… nor may they download, install, or
> execute **code** which introduces or changes features or functionality of the app"

**The prohibition is on code; weights are data.** The best available evidence is a DTS engineer on
[Apple forum thread 793131](https://developer.apple.com/forums/thread/793131) (July 2025), answering
this exact question about downloading `.mlmodel` files:

> "As far as DTS is aware updating your app's ML models after installation isn't in conflict with App
> Store guidelines. There are existing apps that depend on this behavior.
>
> We recommend cross-posting this question in the App Store Distribution & Marketing topic area and
> requesting confirmation from App Review."

**Note the hedging — DTS does not speak for App Review.** Structurally the answer is clearly yes
(Apple ships `MLModel.compileModel(at:)` and Background Assets specifically for runtime model
delivery), but there is no written carve-out, so the residual risk is a misapplied-2.5.2 rejection,
not a real prohibition.

**One MLX-specific wrinkle worth knowing:** in the MLX LLM stack, behaviour is driven by
`config.json` and a **Jinja chat template** in `tokenizer_config.json`. A Jinja template is arguably
closer to "code" than safetensors are. **Bundle the config and tokenizer/chat template in the binary
and download only the `.safetensors` weights** — that makes the downloaded payload unambiguously
inert numeric data.

**Size, which forces the decision anyway:** max uncompressed app size is **4 GB** (iOS 9+ deployment
target); the App Store **cellular download prompt threshold is 200 MB**. A 4-bit Phi-4-mini is
~2.1–2.4 GB — it fits the cap but would show a 2 GB+ download and destroy install conversion.

**Recommendation: Background Assets with Apple-hosted asset packs** (up to 200 GB per app, included
in the Developer Program). Small binary, Apple's CDN, no third-party server, and the 2.5.2 argument
becomes essentially moot because the delivery path is Apple's own. If that is not viable, a smaller
model (Qwen3-1.7B at ~1 GB) is the fallback — **and note this may force the model decision, which
belongs to the architecture owner, not to this document.**

**Also add to the review notes:** *"On first launch the app downloads model weight data
(.safetensors) used for on-device inference. No executable code is downloaded; app functionality is
fixed at build time."*

---

## 9. The two design decisions that determine most of the above

### 9.1 🔴 Never let keystroke timing into the classifier

**This is the single highest-leverage compliance decision in the product, and the repo currently
recommends the opposite.**

Two independent regimes classify *how* someone types — as distinct from *what* they type — as
biometric data:

- **EU AI Act**, Commission Guidelines ¶251: "An AI system inferring emotions from **key stroke (way
  of typing)**… is based on biometric data and **falls within the scope of the prohibition**."
  ¶251 also defines behavioural biometrics to include "**finger contact with a keyboard
  (keystrokes)**… and associated **rhythmic timings/pressures**."
- **Washington MHMDA**, RCW 19.373.010(4)(b): biometric data "includes… **Keystroke patterns or
  rhythms**… that contain identifying information" — and biometric data is enumerated consumer health
  data at § 010(8)(b)(ix).

**If Aura's classifier ingests inter-key intervals, typing speed, cadence, pause distribution,
backspace rhythm, or touch pressure, then in one step Aura becomes:** an *emotion recognition system*
under AI Act Art. 3(39) → Art. 50(3) transparency, Annex III 1(c) high-risk classification, and
Art. 5(1)(f) exposure with the 7%-of-turnover penalty tier; **and** a processor of biometric consumer
health data under Washington law with all of § 19.373.030's consent machinery attaching independently.

**This is not hypothetical. It is the current recommendation in four places in the repo:**

| File | What it says |
|---|---|
| `planning/04-risk-register.md` R7 | mitigation: "combine linguistic score with behavioral signals (**typing speed**, length, time-of-day)" |
| `research/hurdles-deep-dive.md:38` | "Combine a weaker linguistic signal with **behavioral signals (typing speed, length, cadence, time-of-day)**" |
| `research/hurdles-deep-dive.md:142` | "behavioral signals (**typing speed/length/cadence**) must be a **first-class part of the trigger**" |
| `research/behavioral-signals-raw-research.md` | an entire research document advocating keystroke dynamics, citing IJCB (International Joint Conference on **Biometrics**) papers, and describing the approach as "**behavioural biometrics as a proxy for internal states**" |

The founder already corrected this once on *product* grounds — `docs/DEVELOPMENT.md` records the
"behavioral-primary drift" and the correction to content-primary, and
`planning/06-classifier-design.md` is explicit: *"by **reading the words**, not by timing the
keystrokes."* **That correction now has a second, much harder justification, and it needs to be
recorded as a compliance boundary rather than a design preference.**

**The precise line, and it is a fine one:**

| Feature | Verdict |
|---|---|
| Token/word content, n-grams, embeddings | ✅ Text content. Safe. |
| **Message length, word count, punctuation density, capitalisation** | ✅ **Safe** — derivable from the text itself, not from timing. Scope §A-1's "unusual length" modulator is fine. |
| Time of day | ✅ Safe — not a bodily characteristic |
| The fixed **sampling schedule** and the event `timestamp` on the emitted signal (`AuraKeyboardController.swift`) | ✅ **Safe as currently written** — a scheduling policy and an event stamp, not per-keystroke timing features. Re-verify if the sampler is ever made adaptive to typing rate |
| **Inter-key interval, typing speed/WPM, cadence, pause distribution, backspace rhythm, touch force** | 🔴 **Biometric. Never.** |

**Actions:** state this boundary in `planning/06-classifier-design.md` and `planning/02-architecture.md`
as a hard constraint; add a CI check that no timing delta between keystrokes is ever computed or
stored; and treat "add typing-rhythm signals" as a decision requiring legal re-review, not a sprint
task. **This is outside my file-ownership boundary — filed as an issue.**

### 9.2 Never add a third-party SDK to a Full Access keyboard

Every MHMDA case filed to date is an adtech-disclosure theory. Every FTC health-privacy action
(GoodRx, BetterHelp, Premom, Cerebral, Flo) turned on data leaving to third parties. Aura's entire
regulatory position — WMHMDA, HBNR, § 5, CCPA threshold (B), CIPA, GDPR controller status — rests on
the single fact that **nothing leaves the device.**

An analytics SDK, an attribution SDK, an ad SDK, or a badly-configured crash reporter converts Aura
from "novel theory nobody has tried" into "the exact fact pattern currently being litigated," in
every one of those regimes at once. **Treat adding any networked third-party SDK to the keyboard or
the host app as a decision requiring the same scrutiny as a claims change.**

---

## 10. Open questions for counsel

Carried into `pre-flight/02-fda-lawyer-consult-briefing.md`; listed here so the two stay in sync.

1. **WMHMDA scope** — does on-device-only inference make Aura a "regulated entity" given that
   "collect" includes "infer" and "derive"? If yes, is a standalone Consumer Health Data Privacy
   Policy required before launch? *(§6.1 — highest priority.)*
2. **HBNR** — is Aura a "vendor of personal health records" under the 2024 amendments given
   "offers **or** maintains"? *(§7.1.)*
3. **FDA** — confirm Category-1 / § 360j(o)(1)(B) status; and is the automatic app shield an "alert,
   alarm, or prompt that recommends or requires specific clinical action"? *(§2.3 — genuinely
   unresolved.)*
4. **Generative output** — can an LLM utterance constitute labeling? Are the G1–G8 controls adequate?
   *(§2.4.)*
5. **EU** — ship to the EU at all for v1? *(§3, and `app-store-review-readiness.md` §3.3.)*
6. **Entity formation** — required for App Store Guideline 5.1.1(ix), and it also determines who
   bears liability. *(`app-store-review-readiness.md` §1.5.)*
7. **The privacy claim** — review the exact wording against § 5 before it is published. *(§7.2.)*

---

**Reminder: not legal advice.** Every conclusion above is research for counsel to confirm or correct.
