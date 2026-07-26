# Aura — Critical Analysis of the Deck

**Context:** This document is an ultra-critical, research-grounded read of the Aura pitch deck. It is deliberately harsh. The goal is not to kill the project — the core insight is real and valuable — but to expose where the deck's vision collides with platform, legal, and technical reality *before* you spend months building the wrong thing.

The research this draws on:
- On-device LLM landscape (LFM2.5-8B-A1B, runtimes, NPU/quant, small VLMs) — July 2026
- Flutter keyboard / extension / background / notification / accessibility APIs — July 2026
- **iOS re-scope exhaustive investigation (9 paths)** — July 2026 → [`../research/ios-rescope-investigation.md`](../research/ios-rescope-investigation.md)

## ✅ Founder decisions locked (2026-07-24)
- **Wellness-only for v1. Suicide / self-harm detection dropped.** (Resolves §3 below.)
- **iOS headline feature re-scope accepted.** §1's "broken loop" is now **exhaustively confirmed** across 9 alternative paths — see the investigation doc. The realistic iOS loop is real-time in-keyboard nudge + delayed (1–3 min) Screen Time shield (the "one sec" model), plus an optional VPN-domain-block complement.

---

## TL;DR verdict

The **insight is strong** (content-aware self-regulation at the moment it matters). The **narrative is excellent** (the TLE/hypergraphia origin story is the best asset in the deck). But the **product as described is not buildable as described**, primarily because of three collisions:

1. **iOS real-time content → app-blocking closed loop is not achievable** with current public APIs. Each link in the chain (infer in keyboard → signal host → dynamically block an app) is independently broken on iOS.
2. **"Suicide / mental-health detection" is medical-device territory** and cannot be a marketing bullet without legal exposure that can kill the company.
3. **Trust is the entire value proposition, and iOS "Allow Full Access" is engineered by Apple to feel terrifying.** That conflict must be the first design problem you solve, not a footnote.

The good news: a **narrower, feasible Aura** exists (see `02-architecture.md`), and it's still differentiated.

---

## The 12 hardest problems, ranked

### 1. The iOS closed-loop is broken at every link (EXISTENTIAL — re-scope before building)

The deck's core promise: *"Aura understands the content of what someone is typing … and will disable a user's apps according to pre-configured rules."*

Walk the loop on iOS against the research:

| Link | What you need | What iOS gives you | Verdict |
|---|---|---|---|
| See what's typed | Keyboard extension reads `UITextDocumentProxy` | ✅ Works | OK |
| Infer intent/emotion in real-time | Run an **LLM** in the keyboard process | ❌ Memory-capped and jetsam-killed; Apple publishes no figure, evidence spans 40–70 MB. An LLM is orders of magnitude over it | **Broken for an LLM; a ~1 MB classifier fits** |
| If not in keyboard, run in host app | Host app is foregrounded or background-executes | ⚠️ Host is backgrounded while keyboard is up; `BGProcessingTask` runs **only when device idle** and is killed when user returns | **Broken** |
| Trigger app-blocking in real time | Dynamically disable the app the user just switched to | ❌ No `SYSTEM_ALERT_WINDOW` equivalent. Screen Time shields **are** applied by imperative runtime writes, but only to a **user-pre-selected set** (opaque tokens, no app enumeration) — so never "whatever they just opened". *(Corrected 2026-07-26: this cell said shields apply "on schedules". Wrong; see `04-risk-register.md` R1.)* | **Broken for "whatever they opened"; the pre-selected set is a different question — see CON4** |

**Implication:** "Type angry content → Aura instantly disables Twitter" **cannot work on iOS today.** Not a matter of effort — the APIs don't permit it. This is the single most important finding in this analysis and it must change the product definition before any code is written.

What *is* feasible on iOS:
- The **keyboard surface itself** is yours. You can show a reflect/pause overlay *within the keyboard* in real time (you own that view).
- **Pre-configured Screen Time shields** on apps the user picked at onboarding (Twitter, Snapchat, etc.), triggered by a schedule or a manual "I need help" press — not by real-time content detection of a not-yet-opened app.
- A **notification** fired the moment content crosses a threshold.

So the iOS product is *"real-time nudge inside the keyboard + notification + scheduled shield on apps you pre-chose,"* not *"real-time content → real-time app kill."* That is still useful and differentiated. It is just not what the deck says.

### 2. "Allow Full Access" vs. "trustworthy brand" — the defining tension

To see typed content across apps on iOS, the user must enable **Allow Full Access**. Apple's own warning text tells them the keyboard can transmit everything they type. For a mental-health product whose pitch literally says *"Requires a trustworthy brand character,"* this is the central UX/positioning problem:

- The OS is telling your users, in Apple's voice, that you might be a keylogger. No amount of brand copy fully overrides that.
- Apple's **networked-keyboard guidelines** then constrain what you can do with the data (don't retain beyond need, no non-obvious reuse). But the *entire product* is analyzing keystrokes.
- Android is friendlier here (IME + accessibility are both accepted patterns for screen-time apps), but Google Play scrutinizes both heavily.

**This is solvable but only with a radical privacy stance as a *feature***: 100% on-device inference, zero keystroke retention (process-and-discard with a verifiable buffer limit), open-source the inference path, possibly a third-party audit. "Aura never sees, stores, or transmits your words" has to be literally true and provable — and it becomes the marketing.

### 3. Mental-health / suicide detection = medical device (LEGAL — get counsel before shipping)

The deck lists: *"Mental health alerts if an at-risk patient types suicide content (even if they don't send it to anyone)."*

This single line is the highest-risk sentence in the deck:
- **FDA (US):** software that identifies suicide risk based on user data and alerts is very likely a **Software as a Medical Device (SaMD)** — regulated, requiring 510(k) or De Novo in many interpretations. The "wellness exception" does not cover diagnosis/risk-detection of a life-threatening condition.
- **EU MDR / UK UKCA:** similar or stricter; mental-health SaMD is class IIa+.
- **False-negative liability:** if you market suicide detection and miss one, you have a wrongful-death exposure that no startup can carry. False positives are merely annoying; false negatives are catastrophic and asymmetric.
- **HIPAA:** not directly (you're not a covered entity), but the moment an "accountability partner" or clinician is involved, PHI handling starts.

**Decision needed before building:** is Aura a wellness tool (no clinical claims, no suicide feature, "helps you reflect") or a medical device (regulated, slow, expensive, reimbursable)? The deck tries to be both. **Pick wellness for v1.** Strip the suicide bullet. The TLE/anger/frustration framing is plenty for a launch and keeps you in the wellness lane.

### 4. The two-brands-one-product strategy is internally contradictory

- **Youth/viral market** wants: low friction, fun, games, "assistant," instant gratification, anonymous.
- **Wellness/CBT market** wants: high friction by design (the *point* is friction), accountability partner, clinical credibility, CBT fidelity, slow reflection.

These are **opposite design imperatives.** A product that tries to be frictionless fun *and* high-friction clinical tool will satisfy neither. Brand separation helps at the marketing layer but the *core loop* is shared and will be pulled apart.
Also: a youth brand that touches mental health triggers **App Store "high-risk user" review** (Apple has specific guidance for apps whose users may be in crisis) and age-gating/COPPA issues.

**Recommendation:** ship ONE product, ONE brand, for the founder's original wedge (emotional-text self-regulation for adults). Add the second brand only after v1 has users. The "two brands" slide is a distraction from the core.

### 5. The seven use cases are five different products

Anger · mania · drunk-texting · parental controls · quitting porn · suicide alerts · writing prose. Each has:
- Different **detection signals** (linguistic vs behavioral vs temporal).
- Different **latency budgets** (prose = lazy; drunk-text = seconds; suicide = no latency budget you can afford).
- Different **false-positive/negative costs** (see #3).
- Different **legal exposure**.

A single engine cannot responsibly serve all of these. The deck lists them as a *market-expansion menu*, which is fine for vision, but **MVP must be exactly one.** The founder's own use case (lengthy emotional texts / hypergraphia-adjacent compulsion) is the right one: it's authentic, the false-positive cost is low (an unwanted nudge is fine), and it's non-clinical.

### 6. "Solutions do not exist" is false — and undersells your real moat

Existing competitors that overlap:
- **Screen-time/blockers:** Opal, Freedom, one sec, Jomo, Forest. Rigid, app-level, easy to bypass, **not content-aware.**
- **CBT/therapy-adjacent:** Woebot, Wysa, Noom (behavioral). Conversational, not interceptive.
- **Keyboards with AI:** Grammarly, Microsoft SwiftKey. Prose-focused, no self-regulation.

**What does NOT exist:** content-aware, in-the-moment, self-regulatory intervention at the keyboard layer. **That is your actual moat and the deck barely names it.** Saying "no solutions exist" reads as naive; saying "every existing solution is either rigid (blockers) or after-the-fact (journaling); Aura is the first content-aware interceptive tool" is accurate and stronger.

### 7. Platform-policy risk is existential and underestimated

- Apple and Google have **repeatedly restricted or killed** keyboard-analysis apps, screen-time apps (Apple's own Screen Time ate third parties), and accessibility-based blockers. Google Play periodically purges `SYSTEM_ALERT_WINDOW`/accessibility abusers.
- Your entire moat sits on the two platforms most likely to regulate it away.
- **Mitigation:** (a) be a model citizen (justify every permission, don't abuse accessibility), (b) keep a server-side fallback path (the nudge-as-notification works even if the overlay is killed), (c) diversify distribution (web/PWA companion, desktop), (d) build the brand/clinical relationship so that even if the interceptive layer is restricted, the accountability/CBT layer survives.

### 8. Security: this is a keylogger you're asking people to install

Even on-device, even process-and-discard, you are building software that reads everything typed in every app. A breach, a bug, or a rogue employee is a **catastrophic** event for a mental-health-adjacent brand. This constrains architecture:
- **No keystroke persistence, ever.** Process in a ring buffer, emit only derived signals (escalation score, triggered rule), discard the text. The signals are stored; the words are not.
- **No cloud inference of raw text.** Only derived, non-reconstructable signals leave the device (if anything does).
- **Open-source or auditable inference path** so the "we don't store your words" claim is verifiable.
- **Bug bounty + pen test** before any wellness/clinical features.

### 9. Real-time inference latency vs. keyboard responsiveness

Keyboards must feel instant (<16 ms to not drop frames). An LLM is **far too slow** for a real-time classification path — seconds against a millisecond budget — and its weights are orders of magnitude over any keyboard memory figure. *(This sentence used to quote "11–15 tok/s" and "60–70 MB". Both numbers are withdrawn — see `research/litert-and-small-llm-benchmarks.md` §2 and `04-risk-register.md` R6. The conclusion does not depend on either: the margins are ~1000× on latency and ~40× on memory.)*

You need a **two-tier model architecture**:
- **Fast tier (in-keyboard):** a tiny classifier (FastText, a quantized distilled BERT, or logistic regression over sentence embeddings) — <1 ms, <10 MB — for the real-time "is this escalating?" signal.
- **Deep tier (in host app, when foregrounded or in a BG task):** a small LLM (LFM2.5-8B-A1B or Phi-4-mini, Q4) for reflection, summaries, CBT-style responses. Latency-tolerant.

This is feasible and is the right architecture — but the deck implicitly assumes one model does both, which is wrong.

### 10. The market sizing is weak (fixable, not fatal)

- The "$525B intelligent apps by 2034" number is **enterprise AI** and irrelevant to a consumer keyboard. Including it reads as padding.
- The "$18B mental health apps by 2030" is real but saturated (Calm/Headspace/Woebot etc.).
- The **strongest** stat — 84% of heavy texters regret a text — is a self-report survey from Inc., soft sourcing.
- The deck's own question *"Is market sizing even worth [it] right now?"* then answering with loosely-related numbers signals low confidence.

**Fix:** one tight TAM built bottom-up (addressable heavy-texters × willingness to pay × take rate) beats four mismatched top-down numbers. Or honestly defer it: "we're pre-TAM; this is a wedge driven by founder need + a clear behavioral gap."

### 11. The TLE origin story is your best asset — and a positioning trap

The hypergraphia/TLE narrative is the most memorable, authentic thing in the deck. Use it. But:
- "I have a rare neurological compulsion" is a narrow wedge; the mass-market pivot dilutes it.
- Investors may read "founder built a tool for their own condition, now searching for customers" — a common, often-fatal pattern.
- **Reframe:** lead with the *universal* insight (everyone sends texts they regret; 84% stat) and use the TLE story as the *proof of intensity* — "I experience an extreme version of a universal problem, so I built the tool that should exist for everyone." That ordering converts a niche origin into credibility for a mass product.

### 12. "Affordable app development" is a dangerous understatement

The deck says "App development is affordable." For this product it is **not**:
- Native keyboard on two platforms (Flutter can't do the iOS keyboard surface — see research).
- Two inference tiers, one of them quantized on-device LLM work.
- Screen Time + accessibility + FGS integration, each platform-specific and under policy scrutiny.
- Legal/compliance review (FDA-adjacent, privacy labels, accessibility-service justification).
- Security hardening + audit.

This is a **12–18 month, multi-engineer** build for a quality v1, even with AI assistance. Budget for it. The "affordable" line will make an investor discount your realism.

---

## What the deck gets right

To be balanced:
- **The core insight** — that self-regulation tools miss the *moment* it matters, and the keyboard is the only sensor that sees that moment across all apps — is genuinely novel and defensible.
- **The origin story** is gold. Keep it central.
- **Privacy-forward positioning** is the correct instinct; just realize it has to be radical and provable, not cosmetic.
- **Personalization + accountability partner** for the wellness lane is the right feature set (it's what clinicians actually want).
- **Timing** is genuinely good: on-device LLMs (LFM2.5 etc.) only just made content-aware interception plausible on a phone in 2026.

---

## What changes between the deck and a buildable product

| Deck says | Buildable reality | Change |
|---|---|---|
| Real-time content → disable apps | Real-time nudge in keyboard + notification + **pre-selected** scheduled Screen Time shields | Narrow the claim |
| Scans "at every moment" in all apps | Scans in non-secure fields where keyboard is active; iOS swaps keyboard for password fields | Accept the secure-field limit |
| Suicide detection as a feature | **Out of scope for v1** (medical device) | Remove from launch |
| Two brands, viral + wellness | One brand, one wedge (emotional-text regulation) | Defer second brand |
| 7 use cases | 1 use case for MVP (founder's) | Sequence, don't bundle |
| "Solutions don't exist" | "Content-aware interceptive tools don't exist; rigid blockers do" | Sharpen the moat |
| AI does everything | Tiny classifier (fast path) + small LLM (deep path) | Two-tier models |
| Affordable to build | 12–18 mo, 2–4 eng, legal review | Re-budget |

---

Next: `02-architecture.md` defines the buildable version; `03-build-plan.md` phases it; `04-risk-register.md` tracks the killers.
