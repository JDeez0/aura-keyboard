# Aura — Project Workspace

> Intelligent mobile keyboard for personal moderation. Founder: Jasper.
> Workspace created: 2026-07-23. Grounded in two July-2026 research sweeps (on-device LLMs; Flutter keyboard/extensions/background/notifications/accessibility).

This folder is the working home for Aura. Start here.

---

## ⚠️ Read this first — the one-line v1

> **Aura is a personalizable iOS keyboard that you train to your own patterns: you define what "escalating" means for *you*, which apps to lock, for how long, and what the on-device bot says to you when it steps in. When it notices you're typing something you'll regret, it pauses you — locks the apps you chose, for the duration you chose — and talks it through with you, explaining why it intervened. Everything is on-device; nothing you type ever leaves your phone.**

The core differentiator is **personalization**: Aura isn't a one-size-fits-all blocker — it's a tool you configure to *your* triggers, *your* apps, *your* cooldowns, and *your* voice. If a feature doesn't serve *that*, it's not v1. **The definitive scope — what's IN, what's OUT, and the anti-goals — is [`planning/00-v1-scope.md`](planning/00-v1-scope.md). Read it before building anything.** Default answer to "can we also add X in v1?" is *no, log it and revisit post-launch.*

---

## The verdict that got us here

**The insight is real and the origin story is gold, but the deck's headline feature ("type angry content → Aura disables your apps in real time") is not buildable on iOS with public APIs, and the suicide-detection bullet is medical-device territory. A narrower, feasible, still-differentiated Aura exists — build that.**

Full reasoning: [`planning/01-critical-analysis.md`](planning/01-critical-analysis.md).
The iOS re-scope has since been **exhaustively verified** across 9 alternative paths (Screen Time, NetworkExtension/VPN, MDM, XPC, Shortcuts, private APIs, jailbreak…): [`research/ios-rescope-investigation.md`](research/ios-rescope-investigation.md).

## ✅ Founder decisions locked (2026-07-24)

1. **Wellness-only for v1.** Suicide / self-harm detection is **dropped** (medical-device territory; revisit only with FDA counsel).
2. **iOS headline feature re-scope accepted.** Real-time keyboard→app-disable is confirmed impossible for a consumer app; the realistic loop is **real-time in-keyboard nudge + delayed (1–3 min) Screen Time shield on pre-selected apps** (the "one sec" model). See [`research/ios-rescope-investigation.md`](research/ios-rescope-investigation.md).
3. **iOS first, Android in Phase 3.** Ship the harder, more constrained iOS version first; Android (with its real overlay blocker) follows.
4. **One brand, one wedge.** Emotional-text self-regulation for adults. Second brand + other use cases deferred to Phase 5+.
5. **On-device text, signal-only cloud.** Raw text processed locally, never uploaded/persisted. Only derived signals + Twilio SMS + opt-in stats reach the cloud. This is the privacy moat.
6. **Deep-tier runtime = MLX (iOS-native); model = Phi-4-mini (Q4) to start, LFM2.5-8B-A1B as Phase-2 swap-in.** Chosen for smoothest development; the founder has a paid Apple Developer account and an iPhone 15 for testing. See [`planning/05-stack.md`](planning/05-stack.md).

> **All strategic decisions are now locked.**
> **Hurdles deep-dive (the genuine unknowns, researched July 2026):** [`research/hurdles-deep-dive.md`](research/hurdles-deep-dive.md). Two findings changed the plan: (1) the keyboard **must function without Full Access** (App Store rule → v1 now has a degraded offline mode), and (2) content-classification must be **bias-audited** — but the fix for "emotion-from-text is biased" is to engineer around it, **not** to abandon semantic detection (content-understanding is the product). See `planning/06-classifier-design.md`.
>
> **▶ Status: Pre-flight (Phase 0) is scaffolded and ready to execute.** See [`pre-flight/README.md`](pre-flight/README.md) for the day-1 sequence. The two long-lead items (Family Controls entitlement — weeks of Apple review; FDA-lawyer consult) should be kicked off **now**, in parallel with the first feasibility spike on the iPhone 15.

---

## Folder map

```
aura/
├── README.md                       ← you are here (index + verdict + one-line v1)
├── pre-flight/                     ← PHASE 0 — de-risk the killers (start here)
│   ├── README.md                   ← the queue + day-1 sequence
│   ├── 01-family-controls-entitlement-request.md   ← 🔥 do first (weeks lead time)
│   ├── 02-fda-lawyer-consult-briefing.md
│   ├── 03-privacy-posture.md       ← the moat
│   └── spike-1-keyboard-read/      ← iPhone 15 feasibility probe (copy-paste Swift)
├── planning/
│   ├── 00-v1-scope.md              ← THE v1 scope: IN / OUT / anti-goals
│   ├── 01-critical-analysis.md     ← ultra-critical read of the deck
│   ├── 02-architecture.md          ← the buildable v1 architecture
│   ├── 03-build-plan.md            ← phased, gated roadmap
│   ├── 04-risk-register.md         ← what can kill us, ranked
│   ├── 05-stack.md                 ← finalized tech stack
│   ├── 06-classifier-design.md     ← content classifier (the core IP)
│   └── 07-phase1-tasks.md          ← Phase-1 ticket backlog
├── research/                       ← research dumps (all sourced)
├── app-host/                       ← (Phase 1) Flutter host app + native keyboards
├── models/                         ← model files (gitignored; download-on-launch)
├── docs/  notes/                   ← working docs
└── .github/workflows               ← CI (Phase 1)
```

---

## Reading order (do this)

0. **`planning/00-v1-scope.md`** — the definitive v1 scope. Read before *building* anything; use §F to check every feature request.
1. **`planning/01-critical-analysis.md`** — the critical read. ~10 min. This is where you decide whether the re-scoped product is still the one you want to build.
2. **`planning/02-architecture.md`** — what the buildable v1 actually is, component by component.
3. **`planning/03-build-plan.md`** — phases, gates, and the 6 decision points to confirm with the founder.
4. **`planning/04-risk-register.md`** — the killers and their mitigations; re-read at every gate.

---

## The 6 decisions — ALL LOCKED (2026-07-24)

1. **Wellness vs medical lane** — ✅ **LOCKED: wellness-only.** Suicide feature dropped.
2. **Platform sequencing** — ✅ **LOCKED: iOS first**, Android in Phase 3.
3. **Real-time app-kill out of v1 on iOS** — ✅ **LOCKED: accepted.** Confirmed impossible via exhaustive 9-path investigation; realistic loop is real-time nudge + delayed shield.
4. **One brand / one wedge** — ✅ **LOCKED: one brand**, emotional-text regulation for adults.
5. **Privacy / inference stance** — ✅ **LOCKED: on-device text, signal-only cloud.**
6. **Deep-tier model/runtime** — ✅ **LOCKED: MLX runtime (iOS-native) + Phi-4-mini (Q4) to start; LFM2.5-8B-A1B swap-in at Phase 2.**

---

## The hardest truths, in one place

- The iOS closed loop is broken at every link (`01` §1). Real-time intervention must live **inside the keyboard view you own**, plus notifications, plus **scheduled** shields on **pre-selected** apps.
- A keyboard that reads everything you type, for a mental-health audience, is a **keylogger you're asking people to trust.** Radical, provable, structural no-persistence is the moat, not a feature (`02` §3, `04` R4).
- Suicide detection = FDA SaMD. Out of v1, full stop (`04` R2).
- This is a **12–18-month, multi-engineer** build, not an "affordable" one (`03` reality check).
- The strongest moat is **content-aware interceptive self-regulation at the keyboard layer** — nothing on the market does this. The deck underclaims it by saying "no solutions exist" (`01` §6).

---

## What's good and worth keeping

- The **core insight** (self-regulation tools miss the moment; the keyboard is the only cross-app sensor that sees it).
- The **TLE / hypergraphia origin story** — lead with the universal (84% regret-a-text stat), use TLE as proof of intensity.
- **Privacy-forward instinct** — correct; just make it radical and auditable.
- **Timing** — on-device LLMs only just made this plausible in 2026.

---

## Status

- **Phase:** Pre-flight (`03`) — awaiting founder decisions on the 6 points above + Pre-flight tasks (spikes, lawyer, entitlements).
- **Next action:** founder reads `01` and responds to the 6 decisions; then run the three Pre-flight spikes.
