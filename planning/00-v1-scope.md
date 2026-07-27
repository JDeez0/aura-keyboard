# Aura v1 — Scope (single source of truth)

**Purpose:** This is the definitive, opinionated statement of what v1 is — and is not. Every feature idea, PR, and design choice gets checked against this doc. If it's not in §A, it doesn't go in v1. **"Would be nice" is not a v1 criterion.**

**The wedge (the only thing v1 does):** *Adults who send long, emotional texts they later regret get a real-time nudge in their keyboard to pause — and a short, private, on-device reflection afterward.*

**Other locked parameters:**
- **Audience:** **18+ only** for v1 (explicit age gate). Simplest legally — no COPPA, no Kids-category review. Teen access (13+) is a Phase-5+ gated item (stricter App Store scrutiny for emotion-adjacent apps on minors).
- **Pricing:** **Free for v1.** No paid tier at launch. Pricing model decided post-launch once there are users. (This sidesteps Apple Guideline 4.10 — "don't monetize built-in capabilities like Screen Time" — entirely until a paid tier is designed.)
- **Brand name:** **Aura** (real product name, not a code name).
- **Origin story:** public positioning stays **neutral/universal** ("everyone sends texts they regret") for now; how far to lean on the founder's TLE story is deferred to the FDA-lawyer consult's claims memo.

Locked decisions behind this scope: wellness-only · iOS-first · one brand · on-device text · deterministic Tier-0 bot (MLX/Phi-4-mini demoted to an optional Phase-3 rewriter, decision recorded 2026-07-26 in issue #60). See `README.md`.

---

## A. IN v1 (the whole product)

Six user-facing capabilities. Nothing else ships. **The throughline is personalization** — the user configures their own triggers, apps, durations, and what the bot says. Aura is not a one-size-fits-all blocker; it's a tool shaped to the individual.

0. **A functional offline keyboard (no Full Access required).** *App Store submission requirement (H1).* The keyboard must be genuinely useful with `Allow Full Access` OFF — real keys, a bundled autocorrect lexicon, the next-keyboard (globe) button, and a static reflection prompt. Content-analysis is layered on top only when the user opts in. Detect via `hasFullAccess`; **never hard-block typing.** [Apple — App Store Guidelines](https://developer.apple.com/app-store/review/guidelines/)

1. **The keyboard detects escalation in real time (Full Access mode) — by user-defined rules.** A tiny on-device classifier reads the **semantic content** of what's being typed — the core product insight. **Primary signal = what the words actually say** (is this a heated / escalating / regret-prone message?). Behavioral cues (e.g. unusual length — relevant to the founder's "lengthy messages" problem) are a **secondary/contextual** input that modulates when to nudge, not the basis of detection. **Crucially, the user defines what "escalating" means for *them*** — custom trigger rules, not just a sensitivity slider on Aura's classifier. This content-awareness + per-user rules is the sensor nothing else on the market has.

2. **A real-time in-keyboard nudge.** When a trigger fires, the keyboard shows a reflect/pause card (breath timer + a prompt **the user wrote or customized**). This is the *only* real-time surface we own on iOS.

3. **A conversational on-device bot that explains its intervention.** *(Now in v1 — was Phase 2.)* When the user is paused/locked, the host app carries a **back-and-forth conversation** — not a one-shot prompt. The bot **explains why it locked the user's apps** (referencing the trigger and the user's own pre-configured rules), talks it through with them, and references their past reflections over time.

   > **Decision, 2026-07-25 (OD-1 / [#60](https://github.com/JDeez0/aura-keyboard/issues/60)): v1 ships a
   > deterministic Tier-0 composer, not a generative LLM.** Everything the bot needs to say — the rule
   > name, trigger, escalation band, shielded apps, duration, the user's own written message, their goal
   > text, their reflection history — is already a struct the app holds; the earlier framing of this as a
   > **language-modelling task** was the error. The one genuinely open-ended part (an arbitrary user reply)
   > collapses to a small **intent classifier** (`misfire` / `wantsOut` / `asksWhy` / `agrees` / `venting` /
   > `unclear`), which is simpler than the escalation classifier already in `classifier/`. This is what
   > `ScriptedReflectionEngine` (`app-host/ios/AuraHost/Core/Reflection/ScriptedReflectionEngine.swift`)
   > already implements — templated, deterministic, on-device by construction, fully unit-tested, and
   > **not a placeholder waiting for the LLM.** It is also already the effective default:
   > `AppDependencies.live()` falls through to it because no MLX runtime exists yet.
   >
   > **Phi-4-mini via MLX is demoted to an optional Phase-3 rewriter behind a kill switch** (the
   > `LanguageModelRunning` seam already exists in `MLXReflectionEngine.swift` for exactly this), gated on
   > (a) a device capable of measuring it honestly (see #8) and (b) the SB 243 / NY companion-chatbot
   > legal question in #61, which a deterministic responder has a real — not certain — argument for
   > falling outside of. Reasons this beats the generative path for v1, not just cheaper: no unguarded
   > generative surface pointed at a distressed adult; every output is enumerable and testable before
   > ship; ~85% of the experience at ~10% of the engineering cost; and it matches the one RCT-validated
   > precedent in this product category (Woebot's clinically-validated version was rule-based — its
   > generative successor shut down in 2025-06).
   >
   > Input to the composer is the *derived signal* + the user's own goal/rule text, never stored typed
   > text — that constraint is unchanged and is enforced by `PromptBuilder`'s signature either way.
   > **This is still the heart of the v1 experience**; what changed is what "the bot" means, not whether
   > it ships (see `02-architecture.md` §4, `04-risk-register.md` H3).

4. **User-customizable app shielding via Screen Time.** The user pre-selects their danger apps and sets **per-rule lockout durations, hard-capped at 24 hours regardless of configuration** (AB-3), with a **permanently non-removable critical-app exemption list — Phone, Messages, Emergency SOS, Maps, Settings** (AB-4) — so a bad day, or someone else's hand on the settings, can never lock a person out of essentials. On a trigger, the chosen apps get shielded for the user-chosen window. *Pre-selected apps only; user-overridable by design — the exemption list itself is the one thing that is not.*

   > **AB-3 / AB-4, and why the cap and the exemption list are non-negotiable in a way nothing else
   > in §A is.** `docs/audits/threat-model.md` §4 documents that Aura's exact capability set — total
   > input visibility, emotional-state inference, and app restriction — is also the capability set of
   > coercive-control software, and that a passcode holder can configure it against someone else in
   > about four minutes. A multi-day lockout of messaging apps set by someone other than the person
   > holding the phone is a safety incident, not a feature; an exemption list a passcode holder can
   > edit is not an exemption list. Both are unconditional constraints on §A.4, not tunable defaults.
   >
   > **Honest caveat (issue #48):** on iOS ≤ 26.3 the built-in exemption list is *not* a real
   > bundle-ID filter against the picker's opaque `ApplicationToken`s — Apple deliberately makes
   > tokens unreadable, so `CriticalAppPolicy.swift`'s filter only catches identifiers Aura can
   > already see. **The actual guarantee for this case is the unconditional, no-confirmation
   > `endAllLockouts()` escape hatch** (AB-2), reachable from Home, Settings, and the shield itself.
   > What §A.4 promises today is: (a) the built-in list is never user-*removable*, and (b) a total
   > escape hatch always exists regardless of what got shielded. It does not yet promise per-app
   > token-level exemption is technically enforced — that requires the
   > `family-controls.app-and-website-usage` entitlement, tracked separately in #48.

   > **Two constraints on this capability that were not written down before 2026-07-26.**
   > **(i) It is not real-time, and not for the reason previously given.** Screen Time shields *are*
   > applied by imperative runtime writes — the old claim that they only apply "on a schedule" was
   > wrong. The actual blocker is that **nothing wakes the host app when a rule fires**, so the shield
   > lands whenever the user next opens Aura. The nudge is real-time; the shield is not. R29 / KNOWN-5,
   > and it is an open decision (OD-6), not a settled property.
   > **(ii) "from minutes" is unproven.** `DeviceActivitySchedule` throws
   > `MonitoringError.intervalTooShort` below a threshold widely reported as **15 minutes** and
   > documented by Apple nowhere. The `warningTime` workaround in `LockoutScheduler.swift` is untested
   > on hardware; if it fails, the shipped minimum is 15 minutes. KNOWN-6.

5. **The bot learns the user over time.** The conversation references past reflections and the user's stated goals; the personalization deepens with use. (Storage is derived signals + the user's own goal/rule text only — never raw typed messages.)

**That's it.** Settings/onboarding/insights exist only in service of those six. Insights (§B-6) is the one borderline item — kept minimal.

> **Ship-blocker quality gate (from H2):** the content classifier must be **bias-audited** across registers before launch. The fix for "emotion-from-text is biased" is to **engineer around the bias** (curated data, debiasing, register-aware eval), **not** to abandon semantic detection. **Content-understanding is the product.** Tune **precision over recall**; every intervention is a user-dismissable nudge, never an unexplained auto-lock (the bot always explains).
>
> **Status 2026-07-26: this gate is RED.** The audit runs and **fails** — 4.29× neutral false-nudge
> disparity against a 1.3× gate, and 4/40 minimal pairs flip the nudge decision on semantically
> identical content. It fails in the direction the design did *not* anticipate: AAVE-register text
> scores **lower** risk, which means less protection, not more nudges. See `06-classifier-design.md` §4
> and KNOWN-4.
>
> **"Re-frame the task" was removed from the list of fixes.** It was an uncited plausibility argument
> doing ship-blocker-grade work; it is now a hypothesis this audit tests, and the first evidence is
> against it.
>
> **Separately: the acceptance criteria this gate sits alongside are arithmetically unsatisfiable.**
> Precision ≥ 0.70 *and* neutral false-nudge < 10% hold jointly only at a ~24% base rate; the real base
> rate is under 2%. An operating point has to be chosen explicitly. R32 / OD-8.
>
> **Decided, 2026-07-25 ([#70](https://github.com/JDeez0/aura-keyboard/issues/70)): fire on roughly the
> top ~0.5% of real message scores**, accepting an estimated ~1-in-10 recall on genuine escalations in
> exchange for a nudge rate a person can actually trust (order of ~2/week, mostly right, instead of the
> ~27/week mostly-wrong the corpus-optimal threshold implies at the real base rate). **The specific
> numeric threshold cannot be set from the 252-seed corpus** — it has to be derived from the score
> distribution of real typed messages, which is exactly what #71's validation sprint (real-text
> classifier eval) exists to produce. Until that data exists, the corpus-tuned threshold
> (`classifier/README.md`, currently 0.80) is a development stand-in, not a production value, and must
> not ship to the keyboard target unrevised. See `classifier/README.md`'s "Acceptance criteria" section
> for the full arithmetic. This also lowers the training-data bar in #37 — see below.

---

## B. OUT of v1 (deferred, not cancelled)

Each is a real future feature. None of them ship in v1. Do not implement "a little bit" of any of these to "save time later."

| # | Deferred item | Why deferred | When |
|---|---|---|---|
| 1 | **Suicide / self-harm detection** | Medical device (FDA SaMD); legal exposure | Only with FDA counsel, gated regulatory project |
| 2 | **Android** | iOS-first decision; serialize | Phase 3 |
| 3 | **Real-time content → dynamic app-disable** | Two constraints, **restated 2026-07-26**: the shieldable set must be user-**pre-selected** (opaque tokens, no app enumeration), and **no process is alive to make the call** at detection time. *Not* because shields must be scheduled — that was wrong, and it was the premise of the whole re-scope. R1 | Never for "whatever they just opened". **The pre-selected-set case is under test** — if a keyboard extension can hold the Family Controls entitlement and write `ManagedSettingsStore`, this row changes. MDM-only as a v2 vertical |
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
| 15 | **Signature onboarding: mandatory animal-avatar chosen via a 3-word prompt to a conversational brand mascot** | Concept only, not designed — founder wants v1's core wedge proven first, and this needs a dedicated founder Q&A discovery pass before any spec exists (not an autonomous build). See [#188](https://github.com/JDeez0/aura-keyboard/issues/188) for the full framing, verbatim from the founder, and the open questions (voice/tone fit with `docs/claims-language.md`, privacy treatment of the 3 input words, animal-pool scope/licensing, youth-coding risk against §C's anti-goals). | Whenever the founder wants to run that Q&A pass — pick up via #188, do not start speccing unprompted |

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
- **❌ No secret may ever gate Aura's own controls.** No PIN, password, "parent mode," "accountability lock," or any credential that one person can set and another cannot clear — **not even one the user sets for themselves.** A secret the user can set is a secret an abuser can set; this is what turns a self-binding commitment device into third-party control (AB-1, `docs/audits/threat-model.md` §4.4). **Friction is legitimate, authorisation is a weapon**: Aura may impose delays, breathing exercises, typed confirmations, a capped countdown before unlocking — it may never require a secret to do so. This is accepted as a real product cost (commitment-device users, and every competitor, want a locking PIN); the alternative is building the exact software this document exists to not build.

---

## D. The one-line v1 (the elevator pitch we build to)

> **Aura is a personalizable iOS keyboard that you train to your own patterns: you define what "escalating" means for you, which apps to lock, for how long, and what the on-device bot says when it steps in. When it notices you're typing something you'll regret, it locks the apps you chose for the duration you chose — and talks it through with you, explaining why. Everything is on-device; nothing you type ever leaves your phone.**

If a proposed feature doesn't serve *that sentence*, it's not v1.

---

## E. v1 success criteria (how we know we're done)

- A user can install Aura, grant Full Access + Screen Time Access, pick their danger apps, set a sensitivity, and **all six IN-capabilities (§A.0–A.5) work** on an iPhone 15. *(Corrected 2026-07-26: this line said "the four IN-capabilities", left over from before §A.3 and §A.5 were added. §A has always been the authority; it lists six.)*
- Memory stable under Jetsam on the lowest supported device (**<30 MB** keyboard footprint, with `os_proc_available_memory()` recorded at launch). *(Was "<50 MB". Apple publishes no keyboard memory cap; evidence spans 40–70 MB and the tightest well-attested figure is 48 MB, so a 50 MB target left no margin. See `04-risk-register.md` R6.)*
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
- The **classifier reads the semantic content** of what's being typed — that *is* the product. It does **not** do generic 27-way emotion labeling: the GoEmotions BERT baseline reaches only *"an average F1-score of .46 across our proposed taxonomy"* ([arXiv:2005.00547](https://arxiv.org/abs/2005.00547)) `[primary]`, and dialect bias in this task class is documented — Sap et al. 2019 found African-American English tweets **"more than twice as likely to be labelled as 'offensive' or 'abusive'"** in two standard abusive-language corpora ([ACL P19-1163](https://aclanthology.org/P19-1163/)) `[primary]`. Instead the task is reframed as **"escalation / regret-risk in this message"**, with length as a contextual modulator. Bias is addressed by design (curated data, debiasing, demographic eval) and **measured** by the C3 audit — the reframing is a *hypothesis being tested*, not a mitigation that can be assumed. **Never by retreating to typing-speed**, which is now a hard legal boundary (R30 / CON9). See `planning/06-classifier-design.md`.

  > **CORRECTION 2026-07-26.** This bullet used to say *"biased — AAVE → 'angry' 2.5×"* and to call the
  > reframed target "less-biased". **The 2.5× figure appears in neither source it was cited to** (see
  > `06-classifier-design.md` §1). Sap et al. replaces it — note the label is *offensive/abusive*, not
  > *angry*, and the corpora are DWMW17/FDCL18, not GoEmotions. **"Less-biased" was also removed:** the
  > repo's own bias audit has since run and **failed** (4.29× neutral false-nudge disparity against a
  > 1.3× gate), in a direction the reframing hypothesis did not predict. The ship-blocker below is
  > unchanged.
- The **intervention is conversational and personalized**: the bot explains *why* it locked your apps (per your rules), talks it through, and remembers your past reflections. Not a one-shot prompt, not a general chatbot, not a therapist, not a prose editor.
- The **personalization is the point**: the user defines their triggers, picks their apps, sets per-rule durations (minutes → **hard-capped at 24 hours, AB-3**), and shapes what the bot says. This is the core differentiator, not a settings menu — but the duration cap and the critical-app exemption list (§A.4) are the two personalization knobs that do not turn.
- The **onboarding teaches the personalization model**: install keyboard → enable Full Access → Screen Time Access → set up your first custom rule (trigger + apps + duration + bot message) → refine over time. Not a wall of toggles.
- The **shielding is user-shaped**: per-rule apps + per-rule durations, with critical apps (Phone, Messages, Emergency SOS, Maps, Settings) permanently exempt and a 24-hour hard cap. Not a fixed "1–3 min" cooldown.
- The **brand is ONE voice**: calm, private, adult, non-clinical. Not playful, not clinical.

Everything else is a Phase 5+ conversation.
