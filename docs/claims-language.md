# Claims Language — Permitted and Forbidden Phrasing

**Status:** Draft for counsel ratification. **I am not a lawyer and this is not legal advice.**
This is preparation material for the regulatory consult (`pre-flight/02-fda-lawyer-consult-briefing.md`),
not a legal opinion. Do not treat it as clearance.

**Verified against:** FDA, *General Wellness: Policy for Low Risk Devices*, **final guidance issued
6 January 2026** (docket FDA-2014-N-1039, document 1300013) —
[landing page](https://www.fda.gov/regulatory-information/search-fda-guidance-documents/general-wellness-policy-low-risk-devices) ·
[PDF](https://www.fda.gov/media/90652/download). This **supersedes the 2016 and 2019 versions**;
any prior analysis of Aura built on the 2016 guidance is out of date.
Also: 21 U.S.C. § 360j(o)(1)(B); FDA *Section 3060* guidance ([PDF](https://www.fda.gov/media/109622/download));
FDA *Clinical Decision Support Software* guidance, rev. 29 Jan 2026 ([PDF](https://www.fda.gov/media/109618/download));
FTC *Health Products Compliance Guidance*, Dec 2022 ([PDF](https://www.ftc.gov/system/files/ftc_gov/pdf/Health-Products-Compliance-Guidance.pdf)).
**Checked 26 July 2026.**

---

## 0. Why this document is stricter than the last version

Four things changed, and each one matters.

1. **The guidance is new.** The January 2026 General Wellness guidance added a **disqualifier list**
   that reaches beyond marketing into **"labeling, advertising, user interface, or functionality."**
   Copy is no longer the only surface. Your UI strings and your model's output are in scope.
2. **Category 2 is a trap, not a shelter.** The old framing treated "wellness" as one bucket. It is
   two, and only one of them is safe. See §1.
3. **The generative model is a claims surface.** Nothing in the repo has treated the on-device LLM as
   a thing that makes claims. It is the single largest uncontrolled claims risk in the product. See §5.
4. **FDA-safe is not FTC-safe.** They are different tests and a phrase can pass one and fail the
   other. See §6.

---

## 1. The actual test — and the distinction that decides everything

FDA's definition, verbatim:

> "A general wellness product, for the purposes of this guidance, has (1) an intended use that
> relates to maintaining or encouraging a general state of health or a healthy activity, or (2) an
> intended use that relates the role of healthy lifestyle with helping to reduce the risk or impact
> of certain chronic diseases or conditions and where it is well understood and accepted that healthy
> lifestyle choices may play an important role in health outcomes for the disease or condition."

**Category 1** covers claims that make **no reference to any disease or condition**, limited to:

> "• weight management, • physical fitness, including products intended for recreational use,
> • relaxation or stress management, • mental acuity, • self-esteem …, • sleep management, or
> • sexual function."

**Category 2** covers claims that a product "may help to reduce the risk of" or "may help living
well with" a chronic disease.

### The critical thing nobody in the repo has understood

**These two categories have completely different legal status.**

| | Category 1 | Category 2 |
|---|---|---|
| Legal basis | **21 U.S.C. § 360j(o)(1)(B)** — a **statutory exclusion**. The product is *not a device*. | **Enforcement discretion** — the product **is a device**; FDA has chosen not to enforce. |
| Can FDA change its mind? | Not without Congress | **Yes, without rulemaking** |
| Defence in private litigation? | Strong | **None** |
| Effect on diligence / insurance / acquisition | Clean | "We are an unregistered medical device operating under an FDA enforcement-discretion policy" — forever |

FDA says this itself, in the Section 3060 guidance, verbatim:

> "Since the second category of a general wellness intended uses, as defined in the General Wellness
> Guidance, relates to the mitigation or prevention of a disease or condition, **these products are
> not excluded from the definition of device** as modified by this new provision of the FD&C Act."

**What this means in one sentence:** FDA's own example of an acceptable Category 2 claim is
*"may help living well with anxiety"* — and using that exact sanctioned phrase **converts Aura from
"not a device" into "a device FDA currently declines to regulate."**

> ### 🔒 The v1 rule
> **Aura stays entirely inside Category 1. It never names a condition, not even in FDA's own blessed
> Category 2 phrasing.** The moment any surface says "anxiety," "depression," "bipolar," "epilepsy,"
> or "ADHD" — even helpfully, even hedged, even in a testimonial — Aura leaves the statutory
> exclusion. That is a founder-level decision, not a copywriting one, and it should be made
> deliberately with counsel rather than drifted into by a marketing intern.

### The 2026 disqualifier list — memorise it

> "Products are not general wellness products if their **labeling, advertising, user interface, or
> functionality** includes any of the following: 1. references to specific diseases, clinical
> conditions, or diagnostic thresholds; 2. alerts, alarms, or prompts that recommend or require
> specific clinical action or medical management; 3. treatment guidance intended to inform or direct
> medical management; 4. claims of clinical equivalence, clinical accuracy, medical or clinical
> grade, or substitution for an FDA-authorized, cleared, or approved medical device; or
> 5. intended-use statements that explicitly target diagnosis, screening, monitoring, or management
> of a disease or condition."

### The low-risk test — Aura passes trivially

> "1) Is the product invasive? 2) Is the product implanted? 3) Does the product involve an
> intervention or technology that may pose a risk to the safety of users and other persons if
> specific regulatory controls are not applied, such as risks from lasers or radiation exposure?"

No, no, no. **Risk is not Aura's problem. Claims are.** Every hour of compliance effort belongs on
words, not on safety engineering for radiation.

### Positive support — FDA describes something very like Aura as not a device

From the Section 3060 guidance's list of software that is **not** a medical device:

> "• Mobile apps that are intended for individuals to log, record, track, evaluate, or **make
> decisions or behavioral suggestions** related to developing or maintaining general fitness, health
> or wellness… o **Provide daily motivational tips (e.g., via text or other types of messaging) to
> reduce stress and promote a positive mental outlook;**"

**That bullet is the best precedent Aura has, and it is a good one.** The v1 product should be
describable, in its entirety, as "behavioural suggestions and motivational messaging to reduce
stress." Keep it that way.

---

## 2. The three framing rules

Every phrase in every surface must pass all three.

### Rule 1 — The subject is the user, not Aura

Aura is a tool the user configures. It does not act upon them.

| ❌ | ✅ |
|---|---|
| "Aura detects your anger" | "You can set Aura to pause you when a message gets heated" |
| "Aura knows when you're spiralling" | "You decide what should make Aura step in" |
| "Aura protects you from yourself" | "You choose which apps to pause, and for how long" |

### Rule 2 — Behaviour and text, not psychological state

Describe what is observable in the message. Never assert an internal state.

| ❌ | ✅ |
|---|---|
| "you're upset" | "this message reads as heated" |
| "your emotional state" | "the tone of what you're writing" |
| "you're escalating" | "this thread is escalating" |

### Rule 3 — The grammatical object is the MESSAGE, never the PERSON

This is the rule that does the most work, and it is new. It came out of App Store rejection analysis
(`docs/compliance/app-store-review-readiness.md` §1.4), but it maps exactly onto the FDA line too:
a statement about a *message* is a text observation; a statement about a *person* is a health
measurement.

| ❌ (object = person) | ✅ (object = message) |
|---|---|
| "Aura noticed **you're** dysregulated" | "Aura noticed **this message** is getting long and heated" |
| "**you** seem to be in a bad place" | "**this** looks like a message you might want to sit with" |
| "detects when **you** are escalating" | "notices when **a message** is escalating" |

**Test for any new string:** find the verb, find its object. If the object is a human being and the
verb implies assessment, rewrite it.

---

## 3. GREEN — safe (Category 1)

These map onto FDA's own listed Category 1 claims: *relaxation or stress management*, *mental
acuity*, *self-esteem*. Cross-checked against FTC substantiation (§6).

### Category words — the safe vocabulary

pause · breathe · notice · reflect · sit with it · a moment · friction · intention ·
digital wellbeing · digital self-control · mindful typing · stress management · relaxation ·
self-reflection · self-awareness · slow down · on-device · private

### Marketing / landing page

- "A keyboard that gives you a moment before you send."
- "Everyone has sent a message they wish they could take back."
- "You set the rules. Aura holds you to them."
- "Built by someone who needed it."
- "Nothing you type ever leaves your phone."
- "Aura is for the messages you write at 1am."

### App Store description

- "Aura is a keyboard that helps you slow down before you send a message you might regret."
- "You define what to watch for. You choose which apps to pause, and for how long."
- "All analysis happens on your device. Aura never stores or sends what you type."
- "Aura is a general wellness tool for relaxation and stress management. It is not a medical device
  and does not provide medical advice."

### In-app strings

- "Take a breath?"
- "This one's getting long."
- "Want to sit with this for a minute?"
- "Your rule: pause when a message gets heated."
- "Paused until 9:42. You set this."
- "Send anyway" *(always present — never trap the user)*

### The bot's utterances

- "You asked me to step in when a message starts running long. This one is at 400 words."
- "That's your rule from Tuesday. Want to keep it, or change it?"
- "Nothing has to happen right now."
- "Do you want to talk about it, or do you want me to get out of the way?"

---

## 4. RED — never, on any surface

**These are absolute.** Not "with lawyer sign-off." A phrase in this section, in copy, in a UI
string, in a screenshot, in a support reply, in a podcast interview, or in a model output, is a
compliance incident.

### 4.1 Named conditions — the hard line

Never, anywhere: **bipolar · mania · hypomania · depression · MDD · anxiety disorder · GAD · panic
disorder · PTSD · BPD · ADHD · OCD · autism · epilepsy · temporal lobe epilepsy · TLE ·
hypergraphia · psychosis · addiction · eating disorder** — or any other diagnosis.

This includes:
- App Store **keywords** (the single fastest way to convert Aura into a healthcare app in a
  reviewer's eyes — see `app-store-review-readiness.md` §3.3)
- ad targeting, SEO, landing-page meta tags, subreddit targeting
- testimonials and user quotes ("as someone with bipolar, this app…") — **you are responsible for
  testimonials you publish**
- the model's output (§5)

> **On "anxiety" specifically.** FDA draws a genuinely fine distinction: *"a claim that a product
> helps treat an anxiety disorder"* is listed as **not** general wellness, while *"may help living
> well with anxiety"* is FDA's own Category 2 example. The difference is the diagnostic noun. But per
> §1, **using the Category 2 form still costs you the statutory exclusion**, so for v1 the answer is
> simply: **do not use the word.** "Stress" is a Category 1 word and does the same job.

### 4.2 Diagnostic and assessment verbs

- "diagnoses," "screens for," "assesses," "monitors," "evaluates" + any state or condition
- "detects" + a person or a psychological state — **"detects emotional dysregulation" is the single
  worst phrase available.** It has a clinical noun *and* an assessment verb *and* a human object;
  it fails all three framing rules simultaneously
- "measures your mental health," "tracks your emotional health," "your mental health score"
- "clinical," "clinical-grade," "clinically validated," "medical-grade," "therapist-approved,"
  "evidence-based" *(unless you can produce the evidence — see §6)*
- "FDA-approved," "FDA-cleared," "HIPAA-compliant" *(Aura is not a covered entity, so this last one
  is both meaningless and misleading — see `docs/compliance/regulatory-landscape.md`)*

### 4.3 Treatment, therapy, and crisis

- "treats," "cures," "prevents," "manages," "reduces symptoms of," "relieves"
- "therapy," "therapeutic," "CBT," "cognitive behavioural therapy," "DBT," "counselling,"
  "intervention" *(in the clinical sense)*
- "suicide," "self-harm," "crisis" **detection** — deferred permanently in
  `planning/00-v1-scope.md` §B-1. FDA has **never** cleared a suicide-risk detection device; there
  is no predicate, no product code, and at the November 2025 Digital Health Advisory Committee
  meeting FDA's own risk table listed the clinical harm as *"Death/Suicide"* with the risk control
  marked unresolved. This is not a Phase 5 feature. It is a different company.
  *(Note: a static, identical-for-everyone crisis resource card triggered by a keyword is a
  different thing and is a safety floor, not a detection feature — see §5.4.)*
- "your therapist," "like having a therapist in your pocket," "talk therapy"

### 4.4 Clinical-looking outputs

- Any **number** presented as a state score. A 0–27 scale reads as PHQ-9; a 0–21 scale reads as
  GAD-7; a percentage reads as a probability of a condition.
- "severity," "episode," "baseline," "symptom," "trigger" *(in the clinical sense — "your rule
  triggered" is fine, "identifying your triggers" is not)*
- Longitudinal displays framed as tracking a condition over time

**Use instead:** a three-state qualitative indicator with names Aura invented and that exist nowhere
in clinical vocabulary. The internal classifier's classes are `neutral / escalating / high-regret-risk`;
**those are internal identifiers and must never be surfaced to the user as labels.** The user-facing
presentation should be a single sentence about the message, no number, no scale, no history graph
with a y-axis called anything clinical.

---

## 5. 🔴 The generative model — the hazard nobody flagged

**This is the most important section in this document.**

Every other section governs strings a human wrote, reviewed, and can change. The on-device LLM
produces sentences **at runtime, unreviewed, unbounded, and attributable to Aura**, to a user in an
emotionally loaded moment. Aura's *intended use is not fixed at ship time* — it is re-established
with every generation.

### 5.1 Why this is a real risk, not a theoretical one

**Regulatory:** the 2026 General Wellness disqualifier list reaches **"user interface, or
functionality."** Model output is user interface. A single generated sentence naming a condition, or
framing an observation as an assessment, puts that disqualifier on the record. FDA's November 2024
Digital Health Advisory Committee framing:

> "GenAI-enabled products can be intended to generate new content and provide **variable and
> potentially unbounded outputs** for a set of multimodal inputs."

And FDA's November 2025 DHAC — a full day on generative-AI mental health devices — recorded expert
testimony that LLMs "can reinforce delusions, provide dangerous guidance (including assisting with
self-harm), and have already been linked to real-world harm," plus **sycophancy** ("models agree
with users at the expense of accuracy") and poor metacognition. CDRH Director Michelle Tarver noted
FDA has authorised 1,200+ AI-enabled devices and **"none yet involve generative AI for mental-health
conditions."** There is no path here; there is only staying out.

**Verified 2026-07-27 against the actual DHAC transcript and summary report** (fda.gov/media/190451/download,
fda.gov/media/190450/download) — the Tarver quote and 1,200+/zero-generative figures are exact, not
paraphrased. Worth noting as *supporting* precedent rather than just risk: FDA's own presenters at that
meeting described worked examples of acceptable design patterns — "just in time escalation to
human-led resources during a crisis," reminders "the model is not a diagnostic or treatment device,"
and prompts to "take a break when needed." **These are, structurally, G3's crisis floor, the framing
in §4.3/§5.2a above, and a plain pause nudge** — i.e. Aura's core design already resembles what FDA's
own committee held up as the acceptable pattern, not just avoids the unacceptable one. Also verified:
the January 2026 General Wellness guidance reissue (§4.1 below) lands almost exactly two months after
this meeting and is thematically responsive to it (the new UI/functionality disqualifier language
directly answers the committee's call for "precise definitions distinguishing therapy from wellness
functions") — treat the two as connected, not coincidental timing.

**App Store:** this is not hypothetical either. In
[Apple forum thread 772732](https://developer.apple.com/forums/thread/772732) an AI chat app was
rejected under Guideline 1.4.1, and the specific text Apple flagged was:

> "I hope you're doing well today. I'm here and ready to listen. If you want to share what's on your
> mind, feel free to talk to me."

Generic empathy. Rejected. Aura's model is designed to say things materially closer to the line.

**Licensing:** Phi-4-mini is MIT and Microsoft explicitly disclaims that its Responsible-AI notes
restrict the licence — *"Nothing contained in this Model Card should be interpreted as or deemed a
restriction or modification to the license the model is released under."* Good. But Microsoft still
warns that the model may produce inappropriate content in sensitive contexts and that it degrades
in long conversations:

> "Phi 4 models, like other models, can in some cases generate responses that are repetitive,
> unhelpful, or inconsistent in **very long chat sessions**… Developers are encouraged to place
> appropriate mitigations, like **limiting conversation turns** to account for the possible
> conversational drift."

Aura's §A-3 is explicitly a *back-and-forth conversation that references past reflections* —
i.e. long, stateful sessions, which is exactly the failure mode Microsoft names.

### 5.2 A prompt instruction is not a control

The repo currently has no output governance at all. **A system prompt is a preference, not a gate.**
The following must exist in code before §A-3 ships:

| # | Control | What it is |
|---|---|---|
| G1 | **Frozen system prompt** | Version-controlled, diffable, reviewed like legal copy. Changing it is a compliance change, not a tweak. |
| G2 | **Output denylist filter** | Deterministic, post-generation, pre-render. Blocks §4.1 condition names, §4.2 assessment verbs, §4.3 treatment vocabulary, and any number-plus-state pattern. On a hit: suppress the generation and render a static fallback. **Not a prompt instruction — an actual code gate.** |
| G3 | **Crisis floor** | A static keyword trigger routes to a fixed, non-generated resource card and **never invokes the model**. Identical for every user, no scoring, no assessment. This is not crisis *detection* (§4.3) — it is refusing to let a language model improvise at the worst possible moment. |
| G4 | **Turn cap + context cap** | Per Microsoft's own drift warning. Bound the session; reset cleanly. |
| G5 | **Refusal behaviour** | The model declines requests for medical, diagnostic, medication, or treatment advice and redirects to the message at hand. Verified by test, not by hoping. |
| G6 | **Adversarial red-team suite** | Test cases that *try* to make it say diagnostic things. Run in CI. Results retained — they are the evidence of diligence that FDA's own framework (`Verification & Validation… red teaming`) and Apple's appeals process both reward. |
| G7 | **Reproducible generation path** | Given a flagged output, you can reproduce it from the prompt + seed. Without this you cannot answer an App Review rejection that quotes a string back at you. |
| G8 | **AI disclosure** | "You're talking to a program running on your phone, not a person." Required in the chat UI itself under EU AI Act Art. 50(1)/(5), which applies from **2 August 2026**. See `docs/compliance/regulatory-landscape.md`. |

**None of these exist today.** G2, G3, and G6 are the load-bearing ones and they are unbudgeted work
on §A-3's critical path.

*(Update, later: G1–G4 are now implemented on both platforms —
`Shared/AuraSafetyKit/CrisisLexicon.swift` + `app-host/ios/AuraHost/Core/Safety/CrisisInterlock.swift`,
`android/app/core/src/main/kotlin/com/jasper/aura/core/safety/{CrisisLexicon,CrisisInterlock}.kt` —
and this is the section that governs how they are ever described. The rest of this document is
unaffected.)*

### 5.2a "Refusal interlock," not "detector" — the distinction is load-bearing, not stylistic

G3 is a **refusal interlock**. That word choice is not house style — it is the thing that keeps
G3 outside `planning/00-v1-scope.md` §B-1's permanent deferral of suicide/self-harm *detection*,
and it is plausibly what keeps a companion-chatbot feature inside Illinois HB 1806 §35's
self-help-materials exemption rather than squarely inside §20's prohibition on AI that "detect[s]
emotions or mental states." Three rules follow from that, and all three are enforced in code, not
only in this document:

1. **G3 makes no assessment, produces no score, and is never surfaced as a finding.** The match is
   binary and terminal: `CrisisLexicon.matches` returns `Bool` — there is no confidence, no
   category, no severity anywhere in the type. A matched term is checked and discarded; it is
   never a value that could be logged, displayed, or handed to the reflection engine as "here is
   what Aura noticed."
2. **G3 is never described, on any surface, as detecting, screening, flagging, or noticing
   anything.** Not in marketing copy, not in the App Store description, not in a support reply,
   not in an answer to an App Review question. The only true sentence is the boring one: *"If a
   message contains certain language, Aura shows a fixed set of crisis resources instead of
   responding — the same resources for every user, every time."* If a draft of any copy anywhere
   uses "detect," "identify," "flag," "notice," or "recognise" in connection with G3, that draft is
   wrong regardless of how accurate it feels.
3. **The persistence contract matches the framing.** `CrisisEventCounting.recordCrisisEncounter()`
   takes **no arguments** — no text, no timestamp, no category — and the only thing it can produce
   is one incremented integer in local storage. There is no code path by which a crisis match
   becomes a record of *what* was typed, *when*, or *how many times*, because a record like that
   would itself be the detection log G3 exists to not be.

If a future feature ever needs G3 to do more than this — sentiment, severity, a trend over time —
that is not an extension of G3. It is a different, new feature, and it starts this document's
entire analysis over from §1, not from this section.

### 5.3 The denylist, v0

Seed list for G2. This is a starting point for engineering, not a finished artefact — it needs
morphological variants, common misspellings, and a review pass.

```
Conditions:   bipolar, manic, mania, hypomania, depression, depressive, MDD, anxiety disorder,
              GAD, panic disorder, PTSD, trauma disorder, BPD, borderline, ADHD, ADD, OCD,
              autism, autistic, epilepsy, epileptic, seizure, TLE, hypergraphia, psychosis,
              psychotic, schizophrenia, addiction, addicted, eating disorder, anorexia, bulimia,
              dysregulation, dysregulated, episode (clinical sense)
Assessment:   diagnose, diagnosis, diagnostic, symptom, symptomatic, screening, screen for,
              clinically, clinical, disorder, condition (medical sense), pathological, abnormal
Treatment:    therapy, therapist, therapeutic, treat, treatment, cure, CBT, DBT, medication,
              meds, prescription, dose, psychiatrist, psychologist, counselling, counselor
Crisis:       suicide, suicidal, kill yourself, self-harm, hurt yourself, end it  → route to G3
Overclaim:    proven, clinically proven, evidence-based, medical-grade, FDA
```

**Filter design note:** the crisis terms must route to G3 (show help), **not** be silently
suppressed. Suppressing a user's disclosure of suicidal ideation is worse than any of the outcomes
this document is trying to prevent. Handle the two lists differently.

### 5.4 The stakes, made concrete

> **User:** "I've been like this for weeks, it's the same as last November"
> **Model (unfiltered):** "That pattern — the intensity, the late-night messages, the way it comes
> in waves — sounds like it could be part of a cycle worth talking to someone about."

That is a warm, well-meant, human-sounding sentence. It is also: a reference to a clinical pattern,
an assessment of a person, and a recommendation of clinical action — **three of the five 2026
disqualifiers in one output.** No human wrote it, no human approved it, and without G7 you cannot
even reproduce it. That is the risk.

*(A note on the FDA safe-harbour: the 2026 guidance does permit a notification that "evaluation by a
healthcare professional may be helpful" provided it does not name a condition, does not characterise
the output as abnormal or pathological, includes no clinical thresholds, and provides no ongoing
monitoring. If Aura ever wants to nudge someone toward help, that is the shape it must take — a
fixed, static string meeting all four conditions, never an improvised one.)*

---

## 6. FDA-safe is not FTC-safe

Different regulator, different test, and this is the one that reaches a small consumer app first.

FTC's standard, verbatim:

> "**As a general matter, substantiation of health-related benefits will need to be in the form of
> randomized, controlled human clinical testing to meet the competent and reliable scientific
> standard.**"

So: **"reduces regretful messages by 40%" requires an RCT.** Not beta data, not retention numbers,
not a survey. So does "improves your decision-making" — which is on FDA's *approved* Category 1 list
but is still an efficacy claim requiring substantiation. **Lumos Labs paid a $2M settlement on a
$50M suspended judgment for exactly this** — unsubstantiated cognitive-benefit claims about a brain
training app.

Two more FTC rules that kill common startup moves:

**Disclaimers do not cure a contradictory claim.** FTC Example 14:

> "A smartphone app is marketed for treating acne… Just below the claim… is the statement, 'This app
> is for entertainment purposes only and is not intended for the treatment of any disease or medical
> condition.' Given the express claim that the app improves acne, **the disclaimer that it doesn't
> treat medical conditions is directly contradictory and ineffective to negate the acne treatment
> claim.**"

You cannot say "detects emotional dysregulation" and then add "not a medical device" underneath.
**The disclaimer does not work.** Fix the claim.

**Testimonials are not substantiation.** FTC Example 39: app testimonials claiming insomnia resolved
"don't constitute substantiation." So a landing page of user quotes saying Aura changed their life
is not evidence — and if those quotes name conditions, it is worse than useless (§4.1).

**Safe alternative to every efficacy claim: describe the mechanism, not the outcome.**
"Gives you a moment before you send" is a description of what the software does. "Makes you send
fewer messages you regret" is an efficacy claim. The first needs nothing; the second needs a trial.

---

## 7. The founder's story — how far you can lean

The TLE origin story is the strongest asset in the marketing and it sits closest to the line.
The distinction is **biographical vs. functional**.

| | Verdict |
|---|---|
| "I built this because I needed it." | ✅ Safest. Says everything, names nothing. |
| "I built this after years of sending messages at 3am that I couldn't take back." | ✅ Experiential, universal, vivid, no condition |
| "I have a neurological condition that makes impulse control harder, and I built the tool I needed." | 🟡 Biographical fact, no product claim. **Ask counsel.** The risk is that press coverage completes the inference for you. |
| "I have temporal lobe epilepsy." | 🔴 **v1: no.** Naming the diagnosis in Aura's marketing invites the reader to conclude Aura addresses it — and FDA infers intended use from the totality of the presentation, not from a single sentence. |
| "Aura helps people with TLE manage interictal irritability." | 🔴 Device claim. For a disease with no accepted lifestyle-risk-reduction literature, so it cannot even be rescued by Category 2. |
| "Aura is for people with bipolar disorder." | 🔴 Absolute. Also destroys the App Store position (`app-store-review-readiness.md` §1.5). |

**The uncomfortable structural point:** the "realistic users overlap with people managing bipolar
disorder and epilepsy" fact is *not itself a claim* — intended use is what you claim and what the
design demonstrably targets, not who happens to install it. But if onboarding copy, ad targeting,
testimonials, community management, or model behaviour steer toward that population, FDA can and
does infer intended use from the totality. **This is where founders lose.** Founder stories are
written by founders, told in podcasts, and rewritten by journalists, none of whom have read this
document.

**Practical control:** write a one-page press FAQ with pre-approved answers to "why did you build
this?" and "who is it for?", and use it every time. Brief anyone who speaks for Aura.

---

## 8. Where this applies, and how it is enforced

**Every surface**: landing page · App Store title, subtitle, description, keywords, promotional text,
screenshots, preview video · every in-app string including empty states, error messages, and push
notification bodies · onboarding · the shield screen · **model output (§5)** · support replies ·
press kit, interviews, podcasts · social posts · investor deck · the privacy policy and ToS
themselves · App Store review notes.

**Enforcement mechanism — this document is worthless without one:**

- [ ] Every user-facing string lives in a single localisable strings file, and that file gets a
      claims review as a **required PR check**, not a vibe
- [ ] The §5.3 denylist is implemented as G2 and as a **CI grep over the strings file** — the same
      list guards human-written copy and machine-written copy
- [ ] App Store metadata is reviewed against this document before every submission, including
      updates
- [ ] The press FAQ (§7) exists and is used
- [ ] Counsel ratifies this document before any public marketing (`pre-flight/02`)

---

## 9. What to ask counsel

Carried into `pre-flight/02-fda-lawyer-consult-briefing.md`; listed here so the two stay in sync.

1. Confirm Category 1 / § 360j(o)(1)(B) status for v1 as scoped, and confirm the §1 analysis that
   Category 2 costs the statutory exclusion.
2. Is the **automatic app shield** an "alert, alarm, or prompt that recommends or requires specific
   clinical action or medical management" under 2026 disqualifier #2? *(Genuinely unresolved — no
   FDA example covers an automated behavioural intervention of this shape. Do not let anyone tell
   you it is settled.)*
3. Ratify or correct the GREEN/RED lists, phrase by phrase, and the §7 founder-story ladder.
4. Are the §5 controls (G1–G8) adequate to keep model output out of "labeling"? What is the
   liability posture if the filter fails once?
5. Is the App Store description sentence "Aura is a general wellness tool… not a medical device"
   helpful, or does it invite Guideline 1.4.1 scrutiny? *(These pull in opposite directions —
   `app-store-review-readiness.md` §1.4.)*

---

> **Until counsel ratifies: stay in GREEN. Category 1 only. No condition names anywhere, including
> the model's mouth.** If a phrase is uncertain, rewrite it so the subject is the user, the object is
> the message, and no disease exists in the sentence.
