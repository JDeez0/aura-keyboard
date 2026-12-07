# Aura — Product Critical Review

**Date:** 2026-07-26 · **Requested:** ultra-critical, evidence-based · **Companion:** [`competitive-landscape.md`](competitive-landscape.md)

**How to read this.** Criticisms are ranked by **how much they should change the plan**, not by how
hard they hit. Findings 1–4 should change scope. 5–7 should change the schedule and the deck. §8 is
what I would actually do. §9 is the case *for* the project, which is real and which I have tried not
to shortchange.

**Epistemic labels used throughout:**
- **[VERIFIED]** — I fetched a primary source or ran the code myself. Link or command given.
- **[JUDGMENT]** — my inference from the evidence. Arguable. Argue with it.
- **[UNVERIFIED]** — I could not establish this. Treated as unknown, not as false.

**On the founder's TLE/hypergraphia motivation.** I weighed it, and I weighed it upward. Insider-motivated
products have a real track record because the founder holds a distribution of the problem that no
market research reproduces. It is the strongest asset in the deck. It is also, as §8 argues, being
used for the wrong purpose right now — as *marketing colour* for a mass-market product, when it should
be the *product definition* itself.

---

## The one-paragraph verdict

The core insight — that self-regulation tools intervene at the wrong moment, and the keyboard is the
only sensor that sees the right one — is **correct and non-obvious**, and I did not find anyone
serving it. But the chosen embodiment stacks five independent conversion cliffs (install → enable
keyboard → grant Full Access → keep it as daily driver → heed rather than dismiss the nudge), and
then places at the top of that stack a classifier whose **own acceptance criteria are arithmetically
impossible to satisfy simultaneously** (§4). Meanwhile the single closest shipped precedent, Drunk Mode
Keyboard, died on a failure mode Apple's own guidelines *require* Aura to reproduce (§1). The planning
is unusually thorough and intellectually honest — `01-critical-analysis.md` and `04-risk-register.md`
are better than most seed decks' — but the plan has been *rigorously derisked in the wrong dimension*:
it has answered "can this be built?" repeatedly and thoroughly, and has never seriously asked "will
anyone keep it installed?" **Recommendation: option (b), a 2-week validation sprint, before any more
build. §8.**

---

## 1. The globe key — the finding that should change the product

**Rank: #1. This should change scope before anything else.**

Aura's intervention lives inside the keyboard. Apple's App Store guidelines **require** every
third-party keyboard to display a next-keyboard ("globe") button — the repo already documents this as
a hard rejection criterion (`research/hurdles-deep-dive.md` H1: *"the next-keyboard button — the
latter is also a hard rejection criterion if missing"*).

So the product is structurally this:

> A person in an emotional spiral is shown a card asking them to pause. **Directly beside that card,
> mandated by Apple, is a one-tap button that removes the card and returns them to a keyboard with no
> opinions.** And separately, the microphone/dictation button bypasses the keyboard entirely.

**Every other intervention in this category is escape-resistant in a way Aura structurally cannot be.**
one sec's delay runs in a system overlay you must sit through. Screen Time shields require a Settings
trip. Aura's intervention is escapable in less time than it takes to read.

**[VERIFIED] The nearest shipped precedent died of exactly this.** Drunk Mode Keyboard — a custom iOS
keyboard that blocks texting for a user-set duration, i.e. Aura's consequence model — accumulated
**407 ratings in ~10 years** and was last updated **v4.0, 2019-11-08**. Its reviews name the cause:
users "can easily bypass the feature by switching keyboards or using voice text."
([App Store](https://apps.apple.com/us/app/drunk-mode-keyboard/id1003788209))

**Why this outranks everything else:** it is not a tuning problem, a data problem, or a UX-copy
problem. It is a property of the surface. No amount of classifier accuracy fixes it. And the
project's scope doc has an anti-goal that *forecloses the only mitigation*: `00-v1-scope.md` §A-0
correctly commits to "**never hard-block typing**," which is both an App Store requirement and
ethically right — but it means Aura's real-time layer can never be more than advisory, and advisory
interventions are the ones users dismiss.

**The partial rebuttal, stated fairly.** The Screen Time shield *is* escape-resistant, and it is
Aura's only escape-resistant component. A user who has pre-committed ("if I escalate, lock X for 30
minutes") gets a genuine Ulysses contract. **[JUDGMENT] This means the shield, not the nudge, is the
actual product** — and the plan currently treats the shield as the *deferrable* piece
(`03-build-plan-v2-realistic.md`: "Ship v1 without shields if delayed") while treating the nudge and
the bot as core. **That priority is inverted.** If Family Controls does not come through, what ships is
the dismissible half.

**What would change my mind:** beta data showing users *don't* globe-key away during a fired nudge.
That is directly measurable and should be a Phase-1 gate metric. Right now it isn't one.

---

## 2. The intervention hypothesis: the evidence exists, and it is modest

**Rank: #2. Should change the success criteria and the deck's claims.**

The good news: this is one of the few consumer-psychology hypotheses with real natural experiments.
The bad news is what they measured.

| Intervention | Measured effect | Source |
|---|---|---|
| **Twitter — "reconsider this reply" pre-post prompt** (the closest analogue that exists) | **6% fewer offensive tweets** in treatment vs. control, in a platform-run RCT | [Katsaros, Yang & Fratamico, ICWSM 2022](https://arxiv.org/abs/2112.00773) |
| Twitter — "read before you retweet" | Articles opened **40%** more often; **33%** more users opened before RT; some didn't RT at all | [Nieman Lab](https://www.niemanlab.org/2020/09/following-successful-experiments-twitter-will-prompt-all-users-to-read-the-articles-theyre-about-to-retweet/) |
| Instagram — "this may go against our guidelines" | Company-claimed **~50%** of warned comments edited or deleted (self-reported, not independently replicated) | [Instagram Blog](https://about.instagram.com/blog/announcements/introducing-new-ways-to-protect-our-community-from-abuse) |
| **one sec — friction on app open** | **36%** of interrupted attempts abandoned; **37%** fewer open attempts over 6 weeks (n=280); durability confirmed at n=1,039 over ~13.4 weeks | [PNAS 2023](https://www.pnas.org/doi/10.1073/pnas.2213114120) · [CHI 2024](https://dl.acm.org/doi/10.1145/3613904.3642370) |
| Digital self-control tools, meta-analysis | ~0.5 SD reduction in time spent — "moderate" | [systematic review & meta-analysis](https://www.researchgate.net/publication/365589107_Achieving_Digital_Wellbeing_Through_Digital_Self-Control_Tools_A_Systematic_Review_and_Meta-Analysis) |

**[VERIFIED] The number that matters most is 6%.** Katsaros et al. is Aura's mechanism, tested by
Twitter, at platform scale, with:
- a classifier trained on vastly more real data than Aura will ever have,
- **zero** permission friction,
- **zero** install friction,
- mandatory placement the user cannot globe-key away from,
- and a target population that had *already typed the offensive thing*.

Under every condition maximally more favourable than Aura's, the effect was **6%**.

**[JUDGMENT] This does not kill the idea. It resizes the claim.** A 6% reduction in regrettable
messages is genuinely worth having — it is a real public-health-scale effect if applied to a billion
users, which is why Twitter shipped it. But it is **not** a "40% reduction in regretted messages"
(the deck's headline efficacy claim, §3 below), and it is not obviously worth a user granting Full
Access and changing their daily keyboard. The value delivered has to exceed the friction charged, and
6% against five conversion cliffs is a thin margin.

### 2a. Reactance — and why the "bot explains itself" design is right

The literature is consistent: **controlling language reliably backfires.** A 2025 meta-analysis
(28 articles, 33 studies, 146 effect sizes, 2005–2024) found high freedom-threatening language increased
anger (r = .21), negative cognitions (r = .17) and reactance (r = .20) versus low-threat language;
both anger (r = −.23) and negative cognitions (r = −.18) were negatively associated with persuasion
([Human Communication Research](https://academic.oup.com/hcr/advance-article/doi/10.1093/hcr/hqaf016/8178818)).
Effects were strongest in young adults.

Now consider Aura's moment of intervention: the user is **already angry** — the classifier fired
*because* they were. Reactance research says an autonomy-threatening message lands worst on an
already-aroused subject. A nudge that reads as "you seem angry, calm down" is close to a worked
example of the failure mode.

**Credit where due:** the scope doc's design instincts here are correct and evidence-aligned, and I
want to be explicit about that. `00-v1-scope.md` §A-3 requires the bot to **explain** its
intervention; §A-1 makes the user **author their own trigger rules**; §A-2 has the user write their
own prompt text; §A-4 makes durations user-chosen. Every one of those is an autonomy-supportive
design choice, and the reactance literature predicts they will materially reduce backfire versus a
generic scold. **The personalization-as-core-differentiator thesis is not marketing — it is the
correct read of the psychology.** This is the strongest single design decision in the repo.

### 2b. Habituation — the effect that isn't in the plan at all

Every number in the table above is a **first-exposure or short-horizon** effect. Aura fires
repeatedly, daily, for months. The security-warnings literature is the direct analogue and it is
blunt: compliance with repeated warnings decays sharply with exposure. §4 shows Aura's current
classifier would fire **~11–14 times a day**, of which ~19 in 20 would be wrong. There is no
plausible world in which a user remains responsive to that.

**What would change my mind:** a within-Aura measurement of nudge-compliance rate at week 1 vs. week 4.
If compliance holds above ~20% at week 4, the thesis survives. That should be the primary beta metric,
and it currently is not one — `00-v1-scope.md` §E measures whether the *features work*, not whether
the *intervention works*.

---

## 3. The market case is not defensible as written

**Rank: #3. Should change the deck before it goes to anyone.**

### 3a. The load-bearing statistic

**"71% of Americans have sent a text they regretted."** [VERIFIED — partially] The Inc. article
(inc.com returned HTTP 403 to direct fetch; sourcing assessed from the citation chain in
`/home/jasper/aura-market-citations.md` and downstream reporting) attributes this to a
**SurveyMonkey poll of ~1,000 US mobile users, in 2017 — now nine years old**.

But the deeper problem is not the vintage or the sample. It is **the logic of the statistic**:

> **Regret is nearly universal and nearly costless. That makes it a terrible wedge signal.**

Compare the companion stats the founder's own docs collect: 88% of office workers regret work emails
(Babbel — a *language-learning company's* PR survey); 40% of UK adults regret texts (IRN-BRU and
FUNKIN — *soft-drink and cocktail brands*' PR survey). When a statistic is this high, and it is
generated by marketing departments of unrelated companies, it is measuring **how agreeable the
question is**, not how large the market is. "Have you ever sent a text you wish you hadn't?" has a
71% yes rate for the same reason "have you ever been embarrassed?" would.

The relevant funnel question is not *do you regret texts* but: **would you install a third-party
keyboard, grant it the permission Apple warns reads everything you type, keep it as your daily
driver, and tolerate a false alarm a day, to reduce that regret by ~6%?** No number in the market
docs addresses that, and no number in them can.

### 3b. The efficacy claim must be withdrawn

`aura-pitch-deck.md` Slide 5 and `aura-market-sizing.md` §II both cite: *"The 'Pause' app reports users
see 40% reduction in regretted messages within first week… Validates that real-time intervention is
effective."*

**[VERIFIED] It validates nothing.** I fetched pauseapp.space. It is a **web-only tool with no App
Store or Play Store listing**. The "40%" claim appears on a marketing page with **no study, no
methodology, no sample size, no author, and no source of any kind**. The page reads as SEO/landing
copy. ([pauseapp.space](https://pauseapp.space/blog/why-we-regret-our-messages))

This is the deck's **only** efficacy claim. Any investor who spends four minutes will find what I
found, and the damage is not to that slide — it is to the credibility of every other number. **Delete
it.** The honest replacement is stronger anyway: cite Katsaros et al. (a Twitter-run RCT, 6%) and
one sec's PNAS field experiment (36%). Real citations, smaller numbers, vastly more credible.

### 3c. TAM/SAM/SOM is top-down fantasy — and the docs know it

`aura-market-sizing.md` §I states the correct methodology, then violates it. TAM = 300M US smartphone
users × 71% regret × $60/yr = **$12.78B**. This is the "1% of a huge market" argument the same
document lists under **"Common Pitfalls to Avoid"** (§I). SAM stacks estimated multipliers with no
empirical anchor: "50% who would use keyboard intervention," "20% adoption rate (estimated)," "25%
willingness to pay." Multiplying four guesses does not produce a number; it produces the illusion of one.

The supporting stats degrade under inspection too:
- **"$800M custom keyboard market"** — sourced to `thewealthywill.wordpress.com`, a personal WordPress blog.
- **"Grammarly Keyboard: $2M/month, $24M/year, 400K downloads"** — sourced to `apprank.io`. **[JUDGMENT]**
  Grammarly's iOS revenue is subscription revenue for the Grammarly *service*, which is sold across
  web, desktop and browser. Attributing it to "the keyboard" is a category error.
- **"$3.79B global online anger management class market"** — syndicated report from a firm in the
  TBRC/Precedence/Stratistics tier. **[JUDGMENT]** These reports are generated at scale with opaque
  methodology and are widely discounted; a $3.79B market for *online anger management classes* fails
  a smell test on its face.

### 3d. What the ground truth actually looks like

The founder's Year-1 SOM assumes 500K impressions → 15% download → 30% keyboard activation → 10% paid
= 2,250 paying users, $135K. Against real benchmarks:

| Metric | Deck assumes | Reality | Source |
|---|---|---|---|
| Install → paid conversion | 10% | **2.9% median** (Health & Fitness, the *best-converting* category) | [RevenueCat, State of Subscription Apps 2026](https://www.revenuecat.com/state-of-subscription-apps) |
| App revenue at 12 months | $135K/yr | **Median subscription app: $72/month.** Top quartile >$429/mo; top 10% >$2,574/mo | ibid. |
| Reaching $1K MRR | assumed | **17.3%** of new apps do, within *two years*. Only 4.6% reach $10K MRR | ibid. |
| D30 retention | not modelled | **~3%** for health & fitness | [Business of Apps](https://www.businessofapps.com/data/health-fitness-app-benchmarks/) |
| App-store conversion | 15% | Not modelled anywhere against a benchmark | — |

**[JUDGMENT]** The deck's Year-1 number is roughly 150× the median outcome for a subscription app at
12 months, and the funnel assumes a paid-conversion rate ~3.4× the *category-leading* median — for a
product that additionally requires the highest-friction permission on the platform. The Year-1 SOM
should be treated as approximately zero, and the plan should be built to survive that. `00-v1-scope.md`
wisely makes v1 **free**, which sidesteps this entirely for now — but the deck does not, and the two
documents are telling different stories to different audiences.

**The honest market slide** is the one `01-critical-analysis.md` §10 already proposed and the deck
ignored: *"We're pre-TAM. This is a wedge driven by a founder need and a clear behavioural gap; here
is the smallest experiment that would tell us whether it generalises."* That is a fundable posture.
$12.8B built from a 2017 PR survey is not.

---

## 4. The classifier: the acceptance criteria are arithmetically impossible

**Rank: #4 by plan-impact, but #1 by how decisively it is provable.**

### 4a. The stated numbers do not reproduce [VERIFIED — I ran it]

`classifier/README.md` reports macro-F1 **0.626** and neutral false-nudge rate **28.6%**. Running the
pipeline on this machine (`python3 src/generate_dataset.py && python3 src/train.py`, Python 3.13.5):

| Run | macro-F1 | neutral false-nudge |
|---|---|---|
| README claim | 0.626 | 28.6% |
| My run, `generate_dataset.py` as of my first read (hardcoded 65-seed list) | **0.585** | **35.7%** |
| My run, after a parallel agent rewrote it to load `seed_exemplars.jsonl` (252 seeds) | **0.521** | **27.8%** |

Deterministic across three runs each, including under `PYTHONHASHSEED=0`. **The published headline
numbers are not currently reproducible from the repo.** (Caveat: the classifier is under active edit by
a parallel agent as I write, so this is a moving target — but the *documented* numbers matched none of
the three states I observed, and no run produced macro-F1 ≥ 0.60.)

**[VERIFIED] The bias audit — a declared ship-blocker — was vacuous in the state I first observed it.**
the then-existing src/bias_audit.py (deleted with the Python bias-audit pipeline) output:

```
=== Trigger rate by dialect @ prob>=0.5 ===
  mixed        n= 77  trigger_rate=0.675
  (only one dialect group — richer labeling needed for a real audit)
```

The 252-row `seed_exemplars.jsonl` carries a proper `dialect` field (`sae` / `aave` /
`internet-casual`, balanced across all three classes — genuinely good work). But
`generate_dataset.py` was not reading it; it used an internal 65-item list tagging **every** row
`dialect: "mixed"`. The ship-blocker gate declared in `00-v1-scope.md` §A was therefore **passing
vacuously against a single undifferentiated group.** This appears to be mid-repair; it needs a
regression test so it cannot silently re-break.

### 4b. The two acceptance criteria cannot both be true

`classifier/README.md` sets: **precision ≥ 0.7** at the operating point, **and** neutral false-nudge
rate **< 10%**. Take these seriously and apply Bayes.

Let *p* = share of messages a user types that are genuinely escalating. Let TPR = 0.75 (measured, for
`escalating`). Then precision = *p*·TPR / (*p*·TPR + (1−*p*)·FPR).

**Precision, at TPR = 0.75:**

| base rate *p* | FPR 35.7% (measured) | 28.6% (claimed) | 10% (their target) | 5% | 1% |
|---|---|---|---|---|---|
| 0.5% | 1.0% | 1.3% | 3.6% | 7.0% | 27.4% |
| 1% | 2.1% | 2.6% | 7.0% | 13.2% | 43.1% |
| **2%** | **4.1%** | **5.1%** | **13.3%** | 23.4% | 60.5% |
| 5% | 10.0% | 12.1% | 28.3% | 44.1% | 79.8% |

Inverting it — **what base rate would the two criteria jointly require?**

| To hit precision 0.70 at FPR… | you need this share of *all* messages to be genuinely escalating |
|---|---|
| 28.6% | **47.1%** |
| **10% (the project's own target)** | **23.7%** |
| 5% | 13.5% |
| 1% | 3.0% |

**The project's own two acceptance criteria are jointly satisfiable only if roughly one message in
four that a user types is a genuine regret-risk escalation.** That is not a hard target; it is an
incoherent one. The realistic base rate is far below 2% — the founder's own cited stat says 20% of
people sent a regretted message *in the past month*, which for a 40-message-a-day user is on the
order of **0.05%** of messages.

To reach precision 0.70 at *p* = 2%, the required neutral FPR is **0.66%** — a **43× improvement** on
the measured 28.6%. Not 3×. Not "more synthetic data." Forty-three-fold.

### 4c. What a week feels like

At 40 messages/day, 98% neutral:

| neutral FPR | false nudges/day | /week |
|---|---|---|
| 35.7% (measured) | **14.0** | **98** |
| 28.6% (claimed) | 11.2 | 78 |
| 10% (their target) | 3.9 | 27 |
| 1% | 0.4 | 3 |

Even at the project's own *target* FPR, a user is interrupted mid-typing ~27 times a week, and by §4b
roughly **19 in 20 of those interruptions are wrong**. This is not a trust-erosion risk; it is an
uninstall event in week one. `04-risk-register.md` R7 characterises false positives as "cheap"
because the intervention is a dismissible nudge. **That framing is the plan's most consequential
error.** False positives are cheap *individually* and ruinous *in aggregate* — and the aggregate is
what the user experiences.

### 4d. Is the gap closable with "more synthetic data"? No.

The README's stated path is (1) more data via LLM synthesis, (2) FastText/char-CNN, (3) threshold
tuning. Each has a ceiling well short of 43×:

- **[VERIFIED] Humans cannot do this task well.** On *Conversations Gone Awry* — literally "will this
  conversation derail into a personal attack" — **human accuracy is 72%** on a balanced binary task
  ([Zhang et al., ACL 2018](https://arxiv.org/pdf/1805.05345)). When human ceiling is 72% on a
  2-class problem with full conversational context, a 3-class classifier on a partial SMS-length
  fragment with no context is not going to reach 99.3% specificity.
- **[VERIFIED] Emotion labels from short text have a low ceiling generally.** GoEmotions BERT
  baseline macro-F1 ≈ 0.46 ([arXiv](https://arxiv.org/abs/2005.00547)) — the repo cites this
  correctly and then plans past it.
- **The evaluation is circular.** Train and test are *templated variants of the same hand-authored
  seeds*, generated by prefixing/suffixing tokens like `"fr "`, `" smh"`, `"?!"`, `"!!!"`. The held-out
  split is by seed, which is methodologically right and to the author's credit — but the test set
  still contains **zero real messages**. It measures how well NB memorises one person's intuitions
  about invented sentences. Real-world FPR will be **worse**, not better, than 28.6%.
- **The dialect-balance strategy has a subtle trap.** Balancing by sprinkling AAVE lexical markers
  (`fr`, `smh`, `finna`, `deadass`, `on god`) across all three classes is the right instinct
  (Sap et al. 2019 found AAE tweets **up to 2× more likely** to be labelled offensive —
  [ACL](https://aclanthology.org/P19-1163/); note the repo's "**2.5×**" figure appears to be a
  drift from the published "up to two times" and should be corrected). But if the *only* AAVE signal
  in the data is a fixed marker vocabulary, the model learns "these tokens are dialect-neutral," which
  will not transfer to real AAVE text with different markers. The audit will pass and the product will
  still be biased.

**[JUDGMENT] The honest conclusion: 1-in-20 precision is not a v0 artifact, it is close to the
information-theoretic reality of the task as posed.** The escape is not a better model. It is a
**different operating point**: fire on the top ~0.5% of scores rather than at *p*≥0.5, accept
catastrophic recall (you'll catch maybe 1 in 10 real escalations), and sell that honestly as "Aura
catches the worst ones." A product that nudges *twice a week* and is right *half* the time is
plausible. A product that nudges 14 times a day is not. **This is a scope decision the plan has never
framed, and it should be framed now.**

---

## 5. The build plan is not credible at 36–42 weeks

**Rank: #5. Should change the schedule, not the product.**

`03-build-plan-v2-realistic.md` (already the *conservative* rewrite) budgets **36–42 weeks** solo+AI
for: a from-scratch iOS keyboard, a content classifier, a bias audit, a SwiftUI host app, Screen Time
integration, an on-device LLM bot, **Android parity**, brand/3D onboarding polish, legal review and
App Store submission.

Specific line items that look underscoped:

- **Epic 1, "Keyboard foundation," 2–3 weeks.** This includes a usable key layout *and* autocorrect.
  **[VERIFIED]** iOS gives third-party keyboards almost nothing here: `UILexicon` contains only
  contact names and text shortcuts, so autocorrect must be built. Developers report resorting to
  Hunspell/Presage integration or commercial SDKs
  ([ios-uitextchecker-autocorrect](https://github.com/ansonl/ios-uitextchecker-autocorrect) ·
  [PredictiveSDK](https://github.com/fleksysdk/predictivetextsdk)). And note the trap: this work
  produces **zero** differentiated value — it exists solely to satisfy H1 (must function without Full
  Access). A keyboard whose typing experience is worse than Apple's will be uninstalled regardless of
  how good the classifier is. Realistically **6–10 weeks** to reach "not noticeably worse than
  stock," and that is the bar.
- **Phase 3, Android parity, 8–10 weeks.** A second platform, second language, second store, second
  keyboard, plus AccessibilityService + overlay — the two most aggressively policed permissions on
  Play. `00-v1-scope.md` §B correctly defers Android; the build plan then schedules it *before*
  launch. **These two documents contradict each other.**
- **Epic 5, Screen Time, 2–3 weeks** — gated on an entitlement Apple reviews manually with
  documented multi-week silences and rejections for non-parental-control use cases (see
  `competitive-landscape.md` §A.4). Not a schedulable task.
- **Not budgeted at all:** App Review rejection cycles (the repo's own H1 rates keyboard rejection as
  🔴 and R9 as medium-high likelihood — but zero weeks are allocated to a rejection loop), beta
  recruitment, the FDA/state-law legal loop, or the classifier's 43× improvement from §4.

**[JUDGMENT] Realistic figure: 18–30 months solo to a v1 someone would keep installed**, of which the
majority is the undifferentiated keyboard, not the interesting parts. The repo's *own*
`01-critical-analysis.md` §12 said "12–18 month, multi-engineer build" and `04-risk-register.md` R10
says the same; **the later build plans quietly walked that back to 9–10 months solo without
anything having changed to justify it.** The earlier document was right.

### 5a. The doc sprawl is a real risk, not a tidiness complaint

Three build plans and three Phase-1 task lists coexist and disagree; `00-v1-scope.md` §A-3 makes the
MLX bot v1-critical while `03-build-plan-v2-realistic.md` moves it to Phase 2; the scope doc defers
Android while the build plan schedules it pre-launch. **[JUDGMENT]** ~95% planning / ~5% code with
mutually contradictory plans is the signature of planning being used as a substitute for the scary
part — contact with users. The cure is not another planning doc (including this one). It is §8.

---

## 6. Is the keyboard the right surface, or just the only one iOS allows?

**Rank: #6 as a plan change, but it is the most important *question* in this review.**

The honest answer, from the repo's own evidence: **the team confused "the only thing possible" with
"the right product," and did so in a traceable way.**

`01-critical-analysis.md` §1 and `research/ios-rescope-investigation.md` walk 9 paths and conclude the
real-time content → app-block loop is impossible on iOS. That investigation is excellent work. But
look at what it concluded: *"The keyboard surface itself is yours… This is the only real-time surface
we own on iOS"* (`00-v1-scope.md` §A-2). The keyboard was selected by **elimination**, and no document
in the repo ever asks whether a surface that survives elimination is a surface anyone wants.

Three alternatives the repo never evaluates, all of which drop the Full Access cliff entirely:

1. **Share Extension / "send it through Aura."** User writes in their normal keyboard, hits Share →
   Aura, gets the read + a hold timer, then sends. **Costs: no Full Access, no keyboard replacement,
   no globe-key escape, no autocorrect build, days not months.** Gains: user-initiated, so it targets
   people who *already know* they're about to do something — the highest-intent segment. Loses: it
   doesn't catch the unaware, which is the deck's whole pitch. **[JUDGMENT] But "doesn't catch the
   unaware" may be the right trade, because the unaware are exactly the users who will dismiss the
   nudge and uninstall.** `iCanText` already ships approximately this, on Apple's free on-device LLM.
2. **Android-first.** The deck's actual promise — real-time content → dynamic app blocking — **is
   buildable on Android** via IME + AccessibilityService + overlay. `00-v1-scope.md` §B-2 defers
   Android as "iOS-first decision; serialize," which is a *sequencing* rationale, not a *product*
   one. **[JUDGMENT] The strategic argument deserves a real hearing: iOS is the platform where the
   product must be amputated to be legal, and Android is the platform where the deck is true.** The
   counterweights are real (Play polices AccessibilityService aggressively; monetization is worse;
   the founder has an iPhone 15 and no Android toolchain) — but the repo has never actually weighed
   them, it has only assumed iOS.
3. **A pre-send delay on one app, not all apps.** Narrow, e.g. an SMS/iMessage-adjacent flow with a
   hold-and-review. Smaller, but shippable and testable.

**I am not recommending a pivot on this evidence alone.** I am saying the surface decision was made by
elimination under a constraint, has never been revisited, and is the highest-leverage thing a 2-week
experiment could inform. See §8.

---

## 7. Two things the plan gets wrong on facts

**7a. The on-device LLM plan is obsolete.** `00-v1-scope.md` §A-3 and `research/hurdles-deep-dive.md`
H3 put a bundled **Phi-4-mini via MLX** on the v1 critical path, rated near-🔴 risk. Since **iOS 26**,
Apple's **Foundation Models framework** gives third-party apps the ~3B on-device Apple Intelligence
model in a few lines of Swift — free, offline, no download
([Apple, WWDC26](https://developer.apple.com/videos/play/wwdc2026/241/)). Phi-4-mini at Q4 is ~2.7 GB.
**This deletes an entire epic and one of the top technical risks.**

The catch, which must be tested not assumed: FM guardrails are always-on, cannot be disabled, flag
self-harm/violence content, and developers report refusals on medical topics *in educational contexts*
([limitations](https://www.natashatherobot.com/p/apple-foundation-models)). Aura's core conversation
may trip them. **A one-day pre-flight spike resolves this and should precede any MLX work.**

**7b. The legal briefing is aimed at the wrong regulator.**
`pre-flight/02-fda-lawyer-consult-briefing.md` is scoped to FDA SaMD. In 2025–26 the binding
constraint moved to **state law**: Nevada AB 406 bars AI from providing therapy services (to
$15,000/violation); Illinois' Wellness and Oversight for Psychological Resources Act prohibits AI use
to treat mental-health conditions without clinician involvement (to $10,000/use); Utah mandates
disclosure; more states pending
([Becker's](https://www.beckersbehavioralhealth.com/ai-2/3-states-regulating-ai-and-mental-health/)).
A conversational bot that discusses your emotional state during distress is squarely in scope for
these statutes in a way it is not yet for FDA. **Add a state-law section to the briefing before the
consult**, or the founder pays for an hour answering the wrong question.

---

## 8. What I would actually do

### The options, weighed honestly

**(a) Build as planned.** Rejected. It spends 9–10 months (realistically 18–30) building a keyboard
that is 80% undifferentiated autocorrect work, to deliver an intervention whose best-case measured
effect is 6%, gated behind five conversion cliffs, with a classifier whose acceptance criteria are
arithmetically impossible (§4b) and whose nearest shipped precedent died on a failure mode Apple
mandates Aura reproduce (§1). Nothing in the plan tests any of that before the money and the year
are spent.

**(c) Pivot the surface now.** Tempting — a Share Extension drops four of the five cliffs, and
Android-first makes the deck true. But pivoting on *my* analysis rather than on *data* just replaces
one unvalidated bet with another. The founder has done nine months of planning; the answer is not a
tenth month of re-planning.

**(d) Stop.** Not warranted. The insight is real, the surface question is open, the personalization
design is genuinely well-reasoned, one sec and Opal prove the category can pay, and the founder has
an authentic wedge population. Nothing here says "no." It says "you don't yet know."

### **(b) — Recommended: a 2-week validation sprint. Build nothing.**

The entire uncertainty in this project reduces to three questions, none of which requires an app:

**Week 1 — Does the intervention change behaviour, at all, for anyone?**
Wizard-of-Oz it. Recruit 15–25 people from the communities the founder already belongs to (TLE,
bipolar, anger-management subreddits and Discords — this is his structural advantage and it costs
nothing). Ask them, for one week, to text a number/bot *before* sending anything they feel heated
about. A human (the founder) replies within 60 seconds with the exact nudge copy Aura would use.
**Measure: how many actually route a message; how many don't send after the nudge; how many stop
participating by day 4.** Cost: ~$0 and the founder's attention.
- *This tests the intervention hypothesis (§2) and the reactance design at the same time.*

**Week 1, in parallel — Does the classifier work on real text?**
The single largest evidential hole is that **no real message has ever been scored**. Ask the same
cohort to paste 30–50 of their own real sent messages (anonymised, their choice) into a form. Label
them. **Run the existing NB against them and report the real FPR.** No Swift, no Xcode, no App Store.
If real-world neutral FPR is >20%, §4's arithmetic is confirmed and the operating point must be
re-scoped to "top 0.5% only" *before* anything is built.
- *This is a two-day task that answers the question the whole classifier epic is premised on.*

**Week 2 — Does anyone pay the permission cost?**
Build a **landing page and a fake door**. Describe Aura honestly, including the Full Access
requirement, quoting Apple's warning verbatim. Two CTAs: "Join the beta" and, on the next screen, a
mock of the iOS Full Access toggle with Apple's real warning text. **Measure the drop-off between
them.** This is the number nobody in the world has (`research/hurdles-deep-dive.md` H6 concedes "no
empirical enable-rate data surfaced"), it is the single biggest funnel risk in the register (R5), and
it costs a weekend and <$200 in ads.
- *This tests conversion cliffs 1–3 without writing a line of Swift.*

**Also in week 2, two one-day spikes** that delete work rather than create it: (i) does Apple's
Foundation Models framework refuse Aura's actual conversation? (§7a) — resolves the top technical
risk; (ii) submit the Family Controls entitlement request *now* (§A.4 of the landscape doc) — the
clock is Apple's, so start it before you need it.

**Total: 2 weeks, <$500, no Xcode required — which matters, because the current environment cannot
compile Swift at all.**

### Kill criteria — the thing the plan is missing

The project has phase gates but no definition of failure. Failure must be defined *before* the data
arrives, or it will be explained away. Proposed, falsifiable:

| # | Kill / pivot criterion | Threshold | Consequence if breached |
|---|---|---|---|
| **K1** | Fake-door Full Access drop-off | <25% of beta-signups proceed past the Apple warning mock | **Pivot surface** (Share Extension or Android). The keyboard thesis is dead. |
| **K2** | Wizard-of-Oz participation | <40% of cohort routes ≥1 message by day 4 | **Stop or re-scope the wedge.** People will not accept interception even when they volunteered. |
| **K3** | Wizard-of-Oz efficacy | <15% of nudged messages are not-sent or materially revised | **Stop.** Below Twitter's 6% at 100× the friction, the mechanism does not justify the product. |
| **K4** | Real-text neutral FPR | >20% at the shipping operating point after real-data training | **Re-scope to top-0.5%-only detection**, publicly accept low recall, or stop. |
| **K5** | Bias gate | any dialect group triggers >1.3× baseline at fixed precision, *on real text* | **Ship-blocker** (already correctly declared in §A — this just adds "on real text") |
| **K6** | Family Controls entitlement | not granted within 90 days of a complete request | **The shield is out of v1.** Re-decide whether nudge-only is a product at all (§1). |
| **K7** | Beta nudge-compliance decay | week-4 compliance <20% of week-1 compliance | **Habituation confirmed.** The real-time layer is not the product; pivot to post-hoc reflection. |
| **K8** | Apple ships it | iOS 27 system keyboard includes tone/appropriateness feedback | **Reassess the whole thesis within 30 days.** Aura's remaining value is framing only. |

### What would change my recommendation

- **Toward (a), build as planned:** K1 passes above 40%, and K3 shows >25% not-sent. That would mean
  the permission cliff is smaller than the evidence suggests *and* the intervention is stronger than
  Twitter's 6%. Then the keyboard is worth building and I am wrong about §1.
- **Toward (c), pivot:** K1 fails but K3 passes. People want the intervention and won't pay the
  keyboard's permission price — build the Share Extension, or go Android-first where the original
  deck is actually true.
- **Toward (d), stop:** K2 or K3 fails. If volunteers who *asked* for help won't route messages or
  don't change behaviour when a human intervenes within 60 seconds, no classifier and no amount of
  Swift will rescue it.

---

## 9. What is genuinely strong here

I have been hard on this because that is what was asked for, and because the founder has clearly
earned a real critique rather than encouragement. So, precisely and without padding:

1. **The core insight is correct and I could not find anyone serving it.** Every incumbent intervenes
   on the *app* (one sec, Opal, Screen Time) or on the *prose* (Grammarly). Nobody intervenes on the
   *emotional trajectory of the message*. The competitive scan came back genuinely thin. That is rare.
2. **The personalization thesis is not marketing — it is the correct read of the reactance
   literature.** User-authored triggers, user-written prompt copy, user-chosen durations,
   bot-explains-itself: every one of these is autonomy-supportive design, and the meta-analytic
   evidence says that is exactly what prevents the backfire that kills nudge products (§2a). The
   founder arrived at this from intuition; the literature agrees with him. **This is the best
   decision in the repo.**
3. **The founder's TLE/hypergraphia experience is a real asset and it is being underused.** It is
   currently deployed as deck colour ("we lived it") behind a mass-market pitch. It should be the
   product definition: for hypergraphia and hypomanic escalation, the trigger genuinely *is*
   sentence-shaped rather than app-shaped, which is the one case where every competitor in the
   landscape doc structurally cannot follow (§F). A small, real, reachable, underserved population
   the founder has authentic standing with beats 213M imaginary Americans — and it is the version of
   this product where the keyboard surface is actually justified.
4. **The intellectual honesty of the planning is well above average.** `01-critical-analysis.md`
   argues against the founder's own deck. `04-risk-register.md` names existential risks plainly. The
   classifier README publishes bad numbers and calls them "too high." The 9-path iOS investigation
   killed the headline feature rather than fudging it. Most founders cannot do this. **The failure
   mode here is not self-deception; it is that the honesty has been aimed exclusively at feasibility
   and never at desirability.**
5. **The privacy architecture is right and is a genuine differentiator.** Structural no-persistence,
   ring-buffer-to-derived-signal, no cloud text inference as a permanent stance. In a category where
   the product *is* a keylogger, this is the only defensible posture, and the repo treats it as
   architecture rather than policy — which is correct.
6. **The category can pay a solo founder.** Opal: ~$10M ARR, 11 people. one sec: a PNAS paper and a
   real business. This is not a category where only VC-funded incumbents survive.

**The gap between this project and a good one is not intelligence, rigour, or motivation — all three
are evidently present. It is that nine months of thinking have gone into whether it can be built and
approximately none into whether anyone will keep it. Two weeks fixes that.**

---

## Appendix: reproduction commands

```
cd /home/jasper/projects/aura/classifier
python3 src/generate_dataset.py && python3 src/train.py   # macro-F1, neutral FP rate
python3 src/bias_audit.py                                  # dialect trigger rates
```

Precision arithmetic (§4b), TPR = 0.75:

```python
def precision(p, tpr, fpr): return p*tpr / (p*tpr + (1-p)*fpr)
# base rate required for precision 0.70 at a given FPR:
def required_base_rate(fpr, tpr=0.75, target=0.70):
    return target*fpr / ((1-target)*tpr + target*fpr)
```
