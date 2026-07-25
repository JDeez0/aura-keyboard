# Aura v1 — Scope (single source of truth)

**Purpose:** This is the definitive, opinionated statement of what v1 is — and is not. Every feature idea, PR, and design choice gets checked against this doc. If it's not in §A, it doesn't go in v1. **"Would be nice" is not a v1 criterion.**

**The wedge (the only thing v1 does):** *Adults who send long, emotional texts they later regret get a real-time nudge in their keyboard to pause — and a short, private, on-device reflection afterward.*

**Other locked parameters:**
- **Audience:** **18+ only** for v1 (explicit age gate). Simplest legally — no COPPA, no Kids-category review. Teen access (13+) is a Phase-5+ gated item (stricter App Store scrutiny for emotion-adjacent apps on minors).
- **Pricing:** **Free for v1.** No paid tier at launch. Pricing model decided post-launch once there are users. (This sidesteps Apple Guideline 4.10 — "don't monetize built-in capabilities like Screen Time" — entirely until a paid tier is designed.)
- **Brand name:** **Aura** (real product name, not a code name).
- **Origin story:** public positioning stays **neutral/universal** ("everyone sends texts they regret") for now; how far to lean on the founder's TLE story is deferred to the FDA-lawyer consult's claims memo.

Locked decisions behind this scope: wellness-only · iOS-first · one brand · on-device text · MLX/Phi-4-mini. See `README.md`.

---

## A. IN v1 (the whole product)

Exactly five user-facing capabilities. Nothing else ships.

0. **A functional offline keyboard (no Full Access required).** *App Store submission requirement (H1).* The keyboard must be genuinely useful with `Allow Full Access` OFF — real keys, a bundled autocorrect lexicon, the next-keyboard (globe) button, and a static reflection prompt. Content-analysis is layered on top only when the user opts in. Detect via `hasFullAccess`; **never hard-block typing.** [Apple — App Store Guidelines](https://developer.apple.com/app-store/review/guidelines/)

1. **The keyboard detects escalation in real time (Full Access mode).** A tiny on-device classifier reads the **semantic content** of what's being typed — the core product insight. **Primary signal = what the words actually say** (is this a heated / escalating / regret-prone message?). Behavioral cues (e.g. unusual length — relevant to the founder's "lengthy messages" problem) are a **secondary/contextual** input that modulates when to nudge, not the basis of detection. This content-awareness is the sensor that nothing else on the market has.

2. **A real-time in-keyboard nudge.** When escalation crosses the user's threshold, the keyboard shows a reflect/pause card (a breath timer, a "This is getting intense — pause for a breath?" prompt). This is the core intervention — and it's the *only* real-time surface we own on iOS.

3. **A short on-device reflection.** When the user chooses to pause, the host app (Phi-4-mini via MLX) generates a brief, private, CBT-flavored reflection prompt from the *derived signal* (not stored text). User can journal a response if they want. This is the paid-tier value. *(Phase 2 — not required for the Phase-1 MVP keyboard.)*

4. **Delayed app shielding (optional, user-configured).** Via Screen Time, the user pre-selects their danger apps at onboarding; on escalation, those apps get shielded for a cooldown window (1–3 min, the "one sec" model). *Pre-selected apps only; not real-time; user-overridable by design.*

**That's it.** Settings/onboarding/insights exist only in service of those five. Insights (§B-6) is the one borderline item — kept minimal.

> **Ship-blocker quality gate (from H2):** the content classifier must be **bias-audited** across demographics (esp. AAVE) before launch — but the fix for "emotion-from-text is biased" is to **engineer around the bias** (re-frame the task, curated data, debiasing, demographic-aware eval), **not** to abandon semantic detection. **Content-understanding is the product.** Tune **precision over recall**; every intervention is a user-dismissable nudge, never an auto-lock.

---

## B. OUT of v1 (deferred, not cancelled)

Each is a real future feature. None of them ship in v1. Do not implement "a little bit" of any of these to "save time later."

| # | Deferred item | Why deferred | When |
|---|---|---|---|
| 1 | **Suicide / self-harm detection** | Medical device (FDA SaMD); legal exposure | Only with FDA counsel, gated regulatory project |
| 2 | **Android** | iOS-first decision; serialize | Phase 3 |
| 3 | **Real-time content → dynamic app-disable** | Impossible on iOS consumer APIs (9-path investigation) | Never (consumer); MDM-only as a v2 vertical |
| 4 | **Two-brand strategy (viral + wellness)** | Opposite friction imperatives; needs user data first | Phase 5+, evidence-driven |
| 5 | **Drunk-text / time-window / parental / porn / prose use cases** | Each is a different product with different signals/latency/legal | Sequenced after core wedge proves out |
| 6 | **Rich insights dashboard** | Useful but not the wedge; minimal version only in v1 | Phase 2 (minimal) → richer later |
| 7 | **Accountability partner / clinician sharing** | Wellness-deepening, not wedge-defining | Phase 5+ |
| 8 | **Games / custom emoji / "fun" features** | Youth-brand feature; wrong wedge for v1 | Only if/when second brand is built |
| 9 | **Network-layer (VPN) blocking complement** | App Review risk (Guideline 5.4); not needed for the wedge | Phase 3+ |
| 10 | **Vision / screenshot analysis** | Scope creep | v-later |
| 11 | **Cross-device sync** | Needs cloud; v1 is single-device | Post-v1 |
| 12 | **Cloud inference of any text** | Permanent privacy stance (the moat) | Never |
| 13 | **Teen (13–17) access** | v1 is 18+ only (simplest legal/review posture); under-18 on an emotion-adjacent app triggers COPPA + stricter App Store review | Phase 5+, with its own legal gate |
| 14 | **Paid tier / monetization** | v1 is entirely free; Guideline 4.10 (don't monetize Screen Time) makes paid design non-trivial | Decide post-launch with usage data |

---

## C. Anti-goals (things v1 must NOT do)

These are more important than the IN list — they're the failure modes.

- **❌ No medical or diagnostic claims.** No "detects mania/bipolar/crisis." Language is always "helps you notice / pause / reflect." (FDA SaMD risk, R2.)
- **❌ No marketing to or for minors.** v1 is 18+ with an age gate; no Kids-category, no under-18 targeting until the Phase-5 teen gate clears legal review.
- **❌ No persistence of raw typed text.** Anywhere. Ring buffer in RAM → derived signal → discard. This is structural, enforced in code review, not policy. (R4.)
- **❌ No raw text leaves the device.** Cloud carries only derived signals + Twilio SMS + opt-in aggregate counts. (Decision #5.)
- **❌ No monetizing the Screen Time blocking primitive itself.** Charge for the reflection/insights/accountability layer. (Guideline 4.10.)
- **❌ No "while we're at it" features.** Drunk-text mode, emoji, prose suggestions, parental controls — each is a distraction from proving the one wedge.
- **❌ No trying to defeat the iOS sandbox.** No private APIs, no jailbreak paths, no "real-time app kill" hacks. (R1 accepted; R3.)
- **❌ No second surface for v1.** One product, one brand, one audience (adults who regret texts). No youth variant, no B2B/parental fork yet.
- **❌ No Critical Alert notifications.** Apple won't grant them for wellness; don't apply. Use Time Sensitive.

---

## D. The one-line v1 (the elevator pitch we build to)

> **Aura is an iOS keyboard that notices when you're typing something you'll regret, nudges you to pause in the moment, and gives you a private on-device reflection right after — keeping your dangerous apps at bay for a few minutes while you cool down.**

If a proposed feature doesn't serve *that sentence*, it's not v1.

---

## E. v1 success criteria (how we know we're done)

- A user can install Aura, grant Full Access + Screen Time Access, pick their danger apps, set a sensitivity, and **the four IN-capabilities all work** on an iPhone 15.
- Memory stable under Jetsam on the lowest supported device (<50 MB keyboard footprint).
- Detection false-positive rate is tolerable in 2 weeks of real beta use (the feature is a nudge, so FPs are cheap — but chronic misfires erode trust).
- Privacy posture verified: no code path persists or uploads raw text (audited before launch).
- App Store submission survives internal mock review (Full Access copy, Screen Time entitlement, no medical claims).

---

## F. The scope-check rule (use this on every feature request)

When any feature is proposed for v1, answer:

1. **Does it serve the one-line v1 (§D)?** If no → defer.
2. **Is it in §A?** If no → defer.
3. **Does it violate an anti-goal (§C)?** If yes → reject.
4. **Does it add a new model signal, permission, or platform API?** If yes → high bar; default defer unless it's core to §A.

Default answer to "can we also add X in v1?" is **no, log it in §B and revisit post-launch.**

---

## G. What "streamlined on the main use case" means in practice

- The **keyboard has TWO modes**: a functional offline baseline (no Full Access — required by Apple) and the full content-aware mode (with Full Access). The offline mode is real typing, not a "please enable Full Access" wall.
- The **classifier reads the semantic content** of what's being typed — that *is* the product. It does **not** do generic 27-way emotion labeling (that's inaccurate, GoEmotions F1≈0.46, and biased — AAVE → "angry" 2.5×). Instead the task is reframed as **"escalation / regret-risk in this message"**, a narrower, less-biased target, with length as a contextual modulator. Bias is addressed by design (task framing, curated data, debiasing, demographic eval) — not by retreating to typing-speed. See `planning/06-classifier-design.md`.
- The **reflection prompts are ONE family**: "pause and notice what you're feeling" CBT-style. Not a general chatbot, not a prose editor, not a therapist.
- The **onboarding asks for the minimum**: install keyboard → (optional) enable Full Access → Screen Time Access → pick ≤5 danger apps → set sensitivity. No 12-screen setup.
- The **shielding is ONE mode**: time-bounded cooldown on pre-selected apps. Not per-app rules engines, not schedules, not categories.
- The **brand is ONE voice**: calm, private, adult, non-clinical. Not playful, not clinical.

Everything else is a Phase 5+ conversation.
