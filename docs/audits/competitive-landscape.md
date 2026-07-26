# Aura — Competitive Landscape

**Date:** 2026-07-26 · **Author:** critical-review pass · **Status:** research output, not a decision

**Scope of this doc.** Who else occupies the ground Aura wants, what they actually ship *today* (verified,
not remembered), and — the question that matters — **how many sprints would it take them to add Aura's
feature?** Companion to `product-critical-review.md`, which draws the conclusions.

**Method note.** Every claim below is linked. Where I could not verify a number I say so. I have flagged
where the repo's existing docs are **factually out of date** — that matters more than the competitor list,
because scope decisions in `00-v1-scope.md` and `01-critical-analysis.md` rest on those stale claims.

---

## 0. Correction to the repo's current competitive claim

`planning/01-critical-analysis.md` §6 states the moat as:

> **Keyboards with AI:** Grammarly, Microsoft SwiftKey. **Prose-focused, no self-regulation.**
> … **What does NOT exist:** content-aware, in-the-moment, self-regulatory intervention at the
> keyboard layer. **That is your actual moat.**

**That claim is no longer accurate, and the repo should stop relying on it.** As of this writing:

- **Grammarly's iOS keyboard ships "Tone detection" and "Tone transformations"** as listed features
  on its own App Store page — a keyboard, reading your content, telling you how you come across.
  ([App Store — Grammarly: AI Keyboard & Notes](https://apps.apple.com/us/app/grammarly-ai-keyboard-notes/id1158877342), v13.1.1, 4.7★ / **220,000 ratings**)
- **Apple's Writing Tools** (iOS 18.1+) already rewrite text to be "Friendly, Professional, or Concise"
  and work in third-party apps including Messenger, Instagram, Reddit, Signal, Slack and Threads.
  ([Apple Support — Use Writing Tools](https://support.apple.com/guide/iphone/find-the-right-words-with-writing-tools-iph6f08da1d2/ios))
- **Apple is reportedly building a Grammarly-class checker into the system keyboard for iOS 27**
  (Gurman/Bloomberg): expanded autocorrect that "suggests alternative words," a "Write With Siri" row
  **directly above the keyboard**, and upgraded Writing Tools that "flag sections of text."
  ([9to5Mac](https://9to5mac.com/2026/03/31/ios-27-might-give-iphones-keyboard-a-new-autocorrect-feature/) ·
  [MacRumors, 2026-05-18](https://www.macrumors.com/2026/05/18/ios-27-writing-tools-grammar-checker/))

The honest version of the moat is much narrower: *nobody ships content-aware intervention framed as
**emotional self-regulation with a user-configured consequence**.* The **sensor** is not the moat — the
sensor is commodity and Apple is shipping it. Only the **framing and the consequence** are unclaimed.
That is a real but thin differentiator, and it is a positioning asset rather than a technical one.

---

## A. Apple (the existential threat — R3)

### A.1 What Apple ships today

| Capability | Ships in | Relevance to Aura |
|---|---|---|
| Screen Time: Downtime, App Limits, Communication Limits | iOS 12+ | The consequence layer Aura wants to drive. Apple owns it. |
| `FamilyControls` / `ManagedSettings` / `DeviceActivity` | iOS 15+ | The *only* API by which Aura can shield apps. Gated by a manually-reviewed entitlement. |
| **Sensitive Content Warning** + `SensitiveContentAnalysis` framework | iOS 17+ | Proof Apple will ship on-device content classification *and* expose it. Nudity only. Requires the `com.apple.developer.sensitivecontentanalysis.client` entitlement; returns a boolean, no probabilities, no fine-tuning ([framework notes](https://github.com/doppeltilde/sensitive_content_analysis)) |
| Communication Safety (minors) | iOS 15.2+ | Occupies the "intervene before a regrettable send" concept — for children. |
| Writing Tools incl. tone rewrite (Friendly/Professional/Concise) | iOS 18.1+ | Content-aware rewriting, system-wide, free, in third-party apps. |
| **Foundation Models framework — the ~3B on-device Apple Intelligence LLM, free to third-party apps** | **iOS 26** | **Directly obsoletes Aura's bundled-Phi-4-mini plan. See A.2.** |
| Foundation Models opened to *any* LLM provider | WWDC 2026 | ([Apple — WWDC26 session 339](https://developer.apple.com/videos/play/wwdc2026/339/)) |
| State of Mind logging (Health app) | iOS 17+ | Apple's own emotional-state surface. |
| Reduce Interruptions Focus | iOS 18 | On-device inference deciding what deserves your attention. |
| System keyboard grammar/alternatives + "Write With Siri" above the keyboard | **rumored iOS 27** | Apple walking directly onto the keyboard-assistance surface. |

### A.2 The Foundation Models finding — this changes the build plan

`00-v1-scope.md` §A-3 puts a bundled **Phi-4-mini via MLX** on the v1 critical path, and
`research/hurdles-deep-dive.md` H3 rates `lib_mlx` risk as near-🔴. **Both are now arguing about a
solved problem.** Since iOS 26, `FoundationModels` gives any third-party app the ~3B on-device
Apple Intelligence model in a few lines of Swift, offline, **free**, with no download and no
inference cost. ([Cult of Mac](https://www.cultofmac.com/news/apple-foundation-models-framework) ·
[Apple — WWDC26 session 241](https://developer.apple.com/videos/play/wwdc2026/241/))

Compare with the plan's own approach: Phi-4-mini at Q4 is **~2.7 GB** on disk and needs 8 GB+ RAM,
running at ~13–18 tok/s on an iPhone 17 Pro
([mobile LLM comparison](https://www.promptquorum.com/power-local-llm/mobile-llm-models-phi4-gemma-smollm)).
A 2.7 GB download to deliver what the OS now provides for free is not a defensible engineering choice.

**But there is a catch that cuts the other way, and it is important.** Foundation Models guardrails
"flag sensitive content, such as self-harm, violence, and adult sexual material," they are **always on
and cannot be disabled**, and developers report the model "refused to discuss certain medical topics
even in a strictly educational context"
([createwithswift](https://www.createwithswift.com/exploring-the-foundation-models-framework/) ·
[Natasha the Robot — limitations](https://www.natashatherobot.com/p/apple-foundation-models)).

So Aura faces a genuine fork, and the plan currently acknowledges neither branch:

- **Use Apple's model** → free, tiny, fast, zero risk of the MLX integration failing — but the
  guardrails may refuse precisely the conversation Aura exists to have ("you were about to send
  something furious to your ex"). This must be **empirically tested in pre-flight**, not assumed.
- **Bundle your own** → full control, but a 2.7 GB asset, and you are hand-rolling what the OS
  gives away, which reviewers and users will both notice.

This is a cheap experiment (a day) with a large scope consequence. It should happen before any
MLX work.

### A.3 Why Apple is the existential threat, concretely

Apple has already done this once, to this exact category. After shipping Screen Time in iOS 12,
**11 of the 17 most-downloaded screen-time and parental-control apps were removed or restricted**
([CNN](https://www.cnn.com/2019/04/27/tech/apple-screen-time-app-store-banned-report/index.html) ·
[TechCrunch](https://techcrunch.com/2019/04/28/apple-defends-its-takedown-of-some-apps-monitoring-screen-time)).
Apple justified it on privacy grounds (MDM abuse), partially reversed under antitrust pressure
([TechCrunch, 2019-06](https://techcrunch.com/2019/06/04/with-antitrust-investigations-looming-apple-reverses-course-on-bans-of-parental-control-apps)),
and Tim Cook was questioned about it in the House antitrust hearing
([MacRumors](https://www.macrumors.com/2020/07/29/tim-cook-parental-control-app-mdm-ban/)).

The pattern to note is not malice, it is **sequence**: Apple ships the primitive → third parties
build on it → Apple absorbs the layer above → the permission that made third parties possible gets
re-scoped. Aura's entire product sits on two permissions Apple controls and has already re-scoped
once each (keyboard Full Access, Family Controls).

**Verdict: highest-severity competitor. Not because Apple will build Aura — because Apple will make
Aura's three ingredients (content classification, tone feedback, on-device LLM) into free OS
features, leaving Aura selling only the framing.**

### A.4 The Family Controls entitlement is an unowned dependency

Aura cannot shield apps without the **Family Controls (Distribution)** entitlement, which Apple
reviews **manually**. Current developer-forum reports: commonly ~4 business days to a few weeks, but
with real failures — one developer at **13 days with no response** on a request filed 2026-05-01
([forum 820811](https://developer.apple.com/forums/thread/820811)), another at **10+ days of silence
after 4 follow-up emails and a phone call**
([forum 821964](https://developer.apple.com/forums/thread/821964)), and rejections for "insufficient
detail" or "lack of clarity on genuine parental control use cases"
([Newly — how to get the entitlement](https://newly.app/how-to/family-controls-entitlement)).

That last rejection reason is a live risk for Aura specifically: **Aura is not a parental control
app.** It is an adult self-regulation app. Reviewers rejecting for "no genuine parental control use
case" is a plausible outcome that the repo has not planned for. `03-build-plan-v2-realistic.md`
correctly de-risks this ("Ship v1 without shields if delayed") — but if shields never arrive, v1 is
just a nudge, and the nudge is the weakest part of the value proposition (see the main review §2).

---

## B. Grammarly / Superhuman — the closest analogue, and the most instructive

**What it is today.** Grammarly's iOS app is listed as **"Grammarly: AI Keyboard & Notes"** — the
keyboard is still the headline surface — with **Tone detection** and premium **Tone transformations**.
4.7★ from **220,000 ratings**, actively shipped (v13.1.1, updated within days of this writing).
([App Store](https://apps.apple.com/us/app/grammarly-ai-keyboard-notes/id1158877342))

**The corporate story.** Grammarly acquired Coda (end of 2023, Coda's CEO Shishir Mehrotra became CEO
of the combined company), acquired **Superhuman** (July 2025), then **rebranded the entire company to
Superhuman**, demoting "Grammarly" to a sub-brand inside a four-product suite (writing partner,
workspace, mail, and "Superhuman Go" — a proactive cross-app AI assistant). Coda became "Superhuman
Docs" on 2026-07-08.
([Grammarly — announcing the rebrand](https://www.grammarly.com/blog/company/announcing-company-rebrand-to-superhuman/) ·
[AI Business](https://aibusiness.com/language-models/grammarly-rebrands-as-superhuman) ·
[Superhuman help centre](https://help.superhuman.com/hc/en-us/articles/46210093285773-What-s-changing-Coda-becomes-Superhuman-Docs))

**What the founder should take from this — three things, and they conflict:**

1. **The keyboard did not die.** I found no evidence Grammarly sunset the iOS keyboard, and 220K
   ratings is real scale. The repo's H1 note that Grammarly solves the Full-Access problem via a
   degraded offline baseline is correct and remains the right pattern to copy. *A third-party iOS
   keyboard that reads your text can be a viable product.* That is genuinely encouraging for Aura.
2. **But the keyboard did not become the company.** A company with ~$700M revenue, 40M DAU and a
   $13B valuation spent two acquisitions and its own brand name moving **away** from the keyboard
   toward desktop, email, docs and a cross-app agent. The most successful text-reading keyboard on
   earth concluded the keyboard was not where the value compounded. That is a strong prior about
   surface choice, and the repo does not engage with it anywhere.
3. **Tone detection is already commoditised at Grammarly's scale.** The repo's differentiator claim
   ("keyboards with AI are prose-focused, no self-regulation") needs rewriting.

**Could they add Aura's feature?** Grammarly could ship "this reads as hostile — want a moment?" in
**one sprint**. They have the keyboard, the Full Access grant, the tone classifier, the distribution
and the brand permission. They have not, which is informative in both directions: it may mean they
judge the demand to be small, or it may mean nobody has framed it as wellness rather than editing.

**Verdict: the single most dangerous competitor, because the gap is one feature flag wide.** Aura's
only defence is that Grammarly is a *productivity* brand and "calm down" is a *wellness* act — a
brand-permission moat, not a technology moat. Brand-permission moats are real but they do not survive
a competitor deciding to try.

---

## C. Digital self-control / friction apps

These are the closest thing to proven demand in the category, and they are the strongest evidence
*for* Aura's thesis — with one crucial difference (they gate the **app**, not the **message**).

| App | Mechanism | Content-aware? | Scale / notes |
|---|---|---|---|
| **one sec** | Breath-in delay + deliberation message on app open; option to dismiss | No — app-level | **The best-evidenced product in the category.** PNAS 2023 field experiment, n=280 over 6 weeks: users closed the target app **36% of the times** the friction fired, and target-app open attempts fell **37%** over 6 weeks ([PNAS](https://www.pnas.org/doi/10.1073/pnas.2213114120)). CHI 2024 follow-up, **1,039 users over ~13.4 weeks**, confirms durability ([CHI 2024](https://dl.acm.org/doi/10.1145/3613904.3642370)) |
| **Opal** | App blocking, sessions, focus scores | No | ~**$10M ARR** with 11 people, 200k+ users, ~$11.8M raised ([Speedinvest](https://www.speedinvest.com/knowledge/scaling-smart-how-opal-built-a-10m-arr-business-in-just-2-years)) — **the existence proof that this category can be a real business solo/small** |
| **Freedom** | Cross-device blocklists, scheduled sessions | No | Long-lived, VPN/DNS-based |
| **ScreenZen / Clearspace / Jomo** | Friction on app open, intention prompts | No | Small indie, same primitive |
| **Forest** | Gamified timer | No | Large, gamification not friction |
| **Brick** | Physical NFC tag to unlock | No | Hardware friction |

**What this cohort tells Aura, honestly:**

- **The friction mechanic works and the market pays for it.** one sec's 36% dismissal rate and Opal's
  $10M ARR on 11 people are the two best pieces of evidence in this entire document *supporting* the
  project. A solo/tiny team can win here.
- **But every one of them intervenes on an act the user consciously initiated with a free hand** —
  opening Instagram. Aura intervenes **mid-sentence, on the keyboard, during an emotional episode**.
  That is a harder moment and a more intrusive interruption, and no one in this cohort has evidence
  transferring to it.
- **None of them needs Full Access to a keyboard.** They get their entire product from Screen Time.
  Aura is paying the single most expensive permission on iOS for the *sensor* — and then using the
  same Screen Time consequence everyone else already has.

**Could they add Aura's feature?** Opal or one sec adding message-content awareness would require them
to ship a keyboard and win Full Access — **the same cliff Aura faces**. This is Aura's *real* moat:
not that the classifier is hard, but that **nobody wants to ship a keyboard.** Whether that is a moat
or a warning is the central question of the main review.

---

## D. Mood tracking & journaling — the retention cautionary tale

| App | What it does | Note |
|---|---|---|
| Daylio | Tap-based mood + activity log | Large, minimal-friction logging |
| Bearable | Symptom/mood/med correlation tracking | Chronic-illness audience, high intent |
| How We Feel | Emotion-vocabulary check-ins | Free, Yale-affiliated non-profit |
| Jour / Reflectly | AI-guided journaling prompts | Reflectly peaked ~2018-2020; category has consolidated |
| **Apple Journal** | First-party journaling + Journaling Suggestions API | iOS 17.2+ — Apple already absorbed this category too |

**The relevant fact is retention, not features.** Health & fitness apps retain roughly **3% at day 30**
(AppsFlyer via [Business of Apps](https://www.businessofapps.com/data/health-fitness-app-benchmarks/));
broader surveys put health-app D30 at ~6–8% at the optimistic end
([UXCam](https://uxcam.com/blog/mobile-app-retention-benchmarks/)). Aura's §B-6 "minimal insights"
feature lives in exactly this category. It should be understood as decoration, not retention.

Aura's structural disadvantage vs. these apps: **they are self-initiated** (you open them when you
want to). Aura is **imposed** (it fires when you didn't ask). Imposed interactions have a much lower
ceiling on tolerance.

---

## E. Conversational mental health — read this section before scoping the bot

`00-v1-scope.md` §A-3 makes a conversational on-device bot **"the heart of the v1 experience."** The
2025–26 record in this category argues hard against that choice.

| Player | Status (verified) |
|---|---|
| **Woebot** | **Consumer app shut down 2025-06-30.** ~1.5M users left without a replacement; pivoted to enterprise/payer licensing. Notably this was *not* an efficacy failure — Woebot was the most clinically-validated product in the category ([MobiHealthNews](https://www.mobihealthnews.com/news/woebot-health-shutting-down-its-app) · [HLTH](https://hlth.com/insights/news/woebot-health-is-shutting-down-its-app-2025-04-28)) |
| **Wysa / Youper** | Alive; hold FDA **Breakthrough Device designations** — which is *not* clearance, and is routinely misrepresented as such |
| **Slingshot AI / "Ash"** | Launched 2025-07-22 on **$93M** (a16z, Radical, Forerunner, Felicis, Menlo) after a 50k-user beta. Its own safety study met public skepticism ([BHB](https://bhbusiness.com/2025/07/22/with-93m-raised-slingshot-slingshot-ai-debuts-ai-powered-therapy-service/) · [STAT](https://www.statnews.com/2025/11/24/slingshot-ai-mental-health-chatbot-safety-study-results/)) |
| **Replika** | Companion, not therapy; recurring regulatory friction |
| **Earkick / Sonia** | Small, on-device-leaning |

**The two facts that should change the plan:**

1. **The best-validated conversational mental-health product in the world could not sustain a
   consumer subscription business** and exited to enterprise. Aura's plan makes a *less* validated
   conversational bot the heart of v1, built solo, as a free product.
2. **The regulatory floor moved underneath this category in 2025–26.** **Nevada (AB 406)** bars AI from
   providing therapy services (fines to $15,000/violation); **Illinois'** Wellness and Oversight for
   Psychological Resources Act prohibits AI use to treat mental-health conditions without a
   clinician's direct participation (fines to $10,000/use); **Utah** mandates AI disclosure; California,
   New Jersey and Pennsylvania have been considering limits
   ([DeepLearning.AI](https://www.deeplearning.ai/the-batch/illinois-follows-nevada-prohibiting-certain-uses-of-chatbots-unless-used-by-licensed-therapists/) ·
   [Becker's](https://www.beckersbehavioralhealth.com/ai-2/3-states-regulating-ai-and-mental-health/) ·
   [Blueprint](https://www.blueprint.ai/blog/breaking-down-current-legislation-regulating-ai-in-mental-health-care)).

`pre-flight/02-fda-lawyer-consult-briefing.md` is scoped to **FDA SaMD**. That is now the *smaller*
half of the legal question. A bot that discusses your emotional state during a distress episode, in a
state with an AI-therapy statute, is a **state-law** problem that arrives sooner and cheaper than FDA
ever will. **The lawyer briefing needs a state-law section added.**

**Could they add Aura's feature?** No — none of them wants a keyboard. This is not the threat axis.
The threat here is **regulatory contagion**: Aura's bot inherits this category's rules whether or not
Aura wants the label.

---

## F. Direct competitors — content-aware send-intervention

This is the ground Aura claims. It is emptier than a competitive scan usually finds, which is
simultaneously the best and worst news in this document.

| Player | Verified status | Read |
|---|---|---|
| **Drunk Mode Keyboard** | **The most important entry in this table.** Custom keyboard that blocks texting for a set duration. **407 ratings** in ~10 years; last update **v4.0, 2019-11-08** — abandoned. Reviews report the fatal flaw plainly: users "can easily bypass the feature by switching keyboards or using voice text" ([App Store](https://apps.apple.com/us/app/drunk-mode-keyboard/id1003788209)) | **Aura's nearest structural precedent, and it failed — on the bypass problem, not the classifier problem.** See main review §1. |
| **"Pause" (pauseapp.space)** | Web-only text-analysis tool. **No App Store or Play listing.** Its "40% drop in regretted messages within the first week" has **no study, source, or methodology** attached and reads as landing-page copy. | **The founder's market docs cite this as validation ("validates that real-time intervention is effective"). It cannot bear that weight and must be removed.** |
| **iCanText** | Ships AI edit-before-send, explicitly using **Apple's iOS 26 on-device LLM** to proofread texts | A shipping app already doing the "check before you send" loop *without* a keyboard, on free OS infrastructure |
| **On Second Thought** | Android SMS send-delay; long dormant | Send-delay as a standalone product has no traction record |
| **Acti** | **Verified real.** Singapore; **$5.3M seed led by BITKRAFT**, announced 2026-06-30. Founder Young Wang grew Baidu's Facemoji Keyboard to 300M+ DAU. "Agentic keyboard": an Acti Bar + Skill Keys running routines. Uses **Google Gemini** with on-device context storage ([TechCrunch](https://techcrunch.com/2026/06/30/acti-puts-ai-agents-directly-into-your-smartphone-keyboard/) · [TNGlobal](https://technode.global/2026/07/01/singapores-acti-raises-5-3m-seed-round-to-build-ai-powered-keyboard-as-personal-context-layer/)) | **Not a competitor** — productivity/agentic, not self-regulation. The market docs cite Acti as proof that "AI keyboards are getting funded"; the fairer read is that a *300M-DAU-keyboard veteran* raised only $5.3M seed for the keyboard-as-platform thesis. Andriod-first, and note the deliberate choice **not** to fight for on-device inference. |
| Gboard / SwiftKey | No tone or sentiment intervention feature found | The surface is available to them; they have not taken it |

**Nobody is doing exactly what Aura proposes.** Two readings, and the founder must pick one honestly:

- *Blue ocean.* The framing (self-regulation, not editing) is genuinely unclaimed.
- *Dead sea.* The one company that shipped closest (Drunk Mode Keyboard) accumulated 407 ratings in a
  decade and quit, and the reason its reviewers give is the reason the main review ranks as finding #1.

The evidence in this document leans toward the second reading, but not conclusively — Drunk Mode
Keyboard was a low-effort app with a paywalled core feature and no classifier, so it is a weak test of
Aura's actual thesis.

---

## G. Ranked verdict

### The three that most threaten Aura's existence

1. **Apple.** Not as a competitor but as a landlord. It owns both required permissions, has already
   purged this category once, gives away the on-device LLM Aura planned to bundle (iOS 26 Foundation
   Models), already ships system-wide tone rewriting, and is reportedly putting a Grammarly-class
   assistant **directly above the keyboard** in iOS 27. Every quarter Apple ships, Aura's technical
   differentiation shrinks and its remaining value concentrates in brand framing.
2. **Grammarly / Superhuman.** Already a text-reading iOS keyboard with tone detection, 220K ratings,
   Full Access long since granted by its users. One sprint from Aura's feature. Its own strategic
   retreat *away* from the keyboard is separately a warning about the surface.
3. **one sec + Opal.** Not because they will add content awareness — they won't ship a keyboard — but
   because they **already capture most of Aura's realisable value at a fraction of the cost**. If a
   user's actual goal is "stop me doing the impulsive digital thing," one sec delivers a measured
   36% interruption-compliance with no Full Access, no keyboard switch, no classifier, and a
   published PNAS field experiment behind it. They set the bar Aura must clear, and they set it
   without paying Aura's costs.

### Which single competitor makes Aura unnecessary?

**one sec** — for the *majority* of Aura's stated audience, and this is the uncomfortable finding.

Aura's wedge (`00-v1-scope.md`) is "adults who send long, emotional texts they later regret." For most
such people the trigger is *app-shaped* before it is *sentence-shaped*: you open the messaging app
already angry. one sec intercepts at that moment, with published evidence, for a few dollars, with
zero permission friction and no keyboard change. Aura's incremental value over one sec is confined to
the narrow case where the user was **already inside the app for a benign reason and escalated
mid-composition**. That case is real — it is the founder's own case, and hypergraphia makes it acute —
but it is a fraction of the market the deck sizes, and it is precisely the fraction where the
classifier must be most accurate and where §1 of the main review shows it is weakest.

**The exception worth protecting.** For the founder's own clinical population — TLE/hypergraphia,
bipolar hypomania, where escalation genuinely emerges mid-composition rather than pre-existing app
launch — app-level friction is useless and Aura's approach is the only thing that could work. That
population is small, underserved, and reachable through communities the founder already belongs to.
It is a worse *market* and a much better *wedge* than the deck's 213M Americans, and it is the one
place where none of the competitors in this document can follow.

---

## Sources

Apple: [App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) ·
[Writing Tools](https://support.apple.com/guide/iphone/find-the-right-words-with-writing-tools-iph6f08da1d2/ios) ·
[WWDC26 — Foundation Models year two](https://developer.apple.com/videos/play/wwdc2026/241/) ·
[WWDC26 — bring an LLM provider](https://developer.apple.com/videos/play/wwdc2026/339/) ·
[Foundation Models limitations](https://www.natashatherobot.com/p/apple-foundation-models) ·
[Exploring Foundation Models](https://www.createwithswift.com/exploring-the-foundation-models-framework/) ·
[Cult of Mac — FM framework](https://www.cultofmac.com/news/apple-foundation-models-framework) ·
[SensitiveContentAnalysis notes](https://github.com/doppeltilde/sensitive_content_analysis) ·
[Family Controls entitlement guide](https://newly.app/how-to/family-controls-entitlement) ·
[forum 820811](https://developer.apple.com/forums/thread/820811) ·
[forum 821964](https://developer.apple.com/forums/thread/821964)

Screen-time purge: [CNN](https://www.cnn.com/2019/04/27/tech/apple-screen-time-app-store-banned-report/index.html) ·
[TechCrunch — Apple defends](https://techcrunch.com/2019/04/28/apple-defends-its-takedown-of-some-apps-monitoring-screen-time) ·
[TechCrunch — reversal](https://techcrunch.com/2019/06/04/with-antitrust-investigations-looming-apple-reverses-course-on-bans-of-parental-control-apps) ·
[MacRumors — Cook testimony](https://www.macrumors.com/2020/07/29/tim-cook-parental-control-app-mdm-ban/)

iOS 27 keyboard: [9to5Mac](https://9to5mac.com/2026/03/31/ios-27-might-give-iphones-keyboard-a-new-autocorrect-feature/) ·
[MacRumors](https://www.macrumors.com/2026/05/18/ios-27-writing-tools-grammar-checker/) ·
[TechRadar](https://www.techradar.com/phones/iphone/your-iphone-could-be-getting-a-grammarly-style-upgrade-for-its-keyboard-when-ios-27-launches)

Grammarly/Superhuman: [App Store listing](https://apps.apple.com/us/app/grammarly-ai-keyboard-notes/id1158877342) ·
[rebrand announcement](https://www.grammarly.com/blog/company/announcing-company-rebrand-to-superhuman/) ·
[AI Business](https://aibusiness.com/language-models/grammarly-rebrands-as-superhuman) ·
[Coda → Superhuman Docs](https://help.superhuman.com/hc/en-us/articles/46210093285773-What-s-changing-Coda-becomes-Superhuman-Docs)

Friction apps: [one sec — PNAS 2023](https://www.pnas.org/doi/10.1073/pnas.2213114120) ·
[one sec — CHI 2024](https://dl.acm.org/doi/10.1145/3613904.3642370) ·
[Opal — Speedinvest](https://www.speedinvest.com/knowledge/scaling-smart-how-opal-built-a-10m-arr-business-in-just-2-years)

Mental health: [Woebot shutdown — MobiHealthNews](https://www.mobihealthnews.com/news/woebot-health-shutting-down-its-app) ·
[HLTH](https://hlth.com/insights/news/woebot-health-is-shutting-down-its-app-2025-04-28) ·
[Slingshot/Ash — BHB](https://bhbusiness.com/2025/07/22/with-93m-raised-slingshot-slingshot-ai-debuts-ai-powered-therapy-service/) ·
[STAT — safety study skepticism](https://www.statnews.com/2025/11/24/slingshot-ai-mental-health-chatbot-safety-study-results/) ·
[Illinois/Nevada](https://www.deeplearning.ai/the-batch/illinois-follows-nevada-prohibiting-certain-uses-of-chatbots-unless-used-by-licensed-therapists/) ·
[Becker's — 6 states](https://www.beckersbehavioralhealth.com/ai-2/3-states-regulating-ai-and-mental-health/) ·
[Blueprint — legislation](https://www.blueprint.ai/blog/breaking-down-current-legislation-regulating-ai-in-mental-health-care)

Direct: [Drunk Mode Keyboard](https://apps.apple.com/us/app/drunk-mode-keyboard/id1003788209) ·
[Pause](https://pauseapp.space/blog/why-we-regret-our-messages) ·
[Acti — TechCrunch](https://techcrunch.com/2026/06/30/acti-puts-ai-agents-directly-into-your-smartphone-keyboard/) ·
[Acti — TNGlobal](https://technode.global/2026/07/01/singapores-acti-raises-5-3m-seed-round-to-build-ai-powered-keyboard-as-personal-context-layer/)

Retention: [Business of Apps — health & fitness](https://www.businessofapps.com/data/health-fitness-app-benchmarks/) ·
[UXCam](https://uxcam.com/blog/mobile-app-retention-benchmarks/)
