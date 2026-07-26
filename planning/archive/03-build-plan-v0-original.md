> **ARCHIVED 2026-07-26.** Superseded by [`planning/03-build-plan.md`](../03-build-plan.md) (v3). Kept unchanged as the historical record — do not edit. Original filename: `planning/03-build-plan.md`.

# Aura — Build Plan (phased, MVP-first, gated)

**Principle:** de-risk the killers first. The biggest risks for Aura are not technical — they're *platform-permission feasibility* and *legal positioning*. So the plan front-loads "can we even do this" before any feature work. Each phase ends in a **gate**; do not proceed if the gate fails.

Companion docs: `01-critical-analysis.md` (why), `02-architecture.md` (what), `04-risk-register.md` (what can kill us).

---

## Pre-flight (Week 0, before any code) — NON-NEGOTIABLE

These remove the largest risks for almost no cost. **Do not skip.**

| Task | Why it's first |
|---|---|
| **Spikes:** build the 3 throwaway demos in §"Spikes" below | Proves the three hardest API links exist before you commit |
| **Talk to a healthcare/FDA lawyer** (1-hr consult) | Confirms wellness vs medical-device line for your feature set; decides what claims you can make |
| **Request Apple Family Controls entitlement** (paid dev acct) | Lead time is weeks; you need it for Screen Time |
| **Request Apple "Critical Alerts" entitlement?** → **NO.** You'll be rejected (wellness ≠ life/safety). Skip it; use Time Sensitive. | Avoids wasted weeks |
| **Draft the privacy posture** (raw text never persists; only derived signals) | Foundation for everything; locks in the moat |
| **Pick the wedge:** emotional-text self-regulation for adults | Founder-authentic, non-clinical, low false-positive cost |
| **Set up the project repo** (monorepo: `keyboard-ios`, `keyboard-android`, `app-flutter`, `model-server`, `docs`) | Avoids later restructuring |

**Gate P0:** spikes pass + lawyer confirms wellness-lane is defensible + entitlement requested. If any fails, **stop and re-scope before Phase 1.**

### Spikes (throwaway, 1–2 days each, prove feasibility)

These directly test the findings in `01` §1 and §2:

1. **iOS keyboard text-reading spike.** Minimal `UIInputViewController` with Full Access. Prove you can read `UITextDocumentProxy` text, run a trivial classifier, and show an in-keyboard card. **Memory check:** confirm footprint stays <50 MB on a real device (simulator lies).
2. **iOS Screen Time spike.** Minimal `FamilyControls` + `ManagedSettings` app: pick Twitter, apply shield for 5 min, lift it. Confirms shields apply to **pre-selected** apps (not dynamic).
3. **Android accessibility-blocker spike.** Minimal `AccessibilityService` + overlay FGS: detect a target app foregrounding, draw `TYPE_APPLICATION_OVERLAY` over it. Confirms the one thing Android can do that iOS can't.

Only after all three pass do you have a real product. If iOS Screen Time can't shield on a schedule/threshold to your satisfaction, the iOS "restrict apps" feature is cut and iOS ships nudge+notification only.

---

## Phase 1 — "The Keyboard Sees" (MVP, ~8–10 weeks)

**Goal:** a real, shippable keyboard on one platform that detects escalation and shows an in-keyboard reflect card. No app-blocking, no deep LLM, no host app yet. This alone is a usable product and a TestFlight beta.

**Platform order:** **iOS first.** It's the harder platform; if you can ship it, Android is easier, and the founder's network (CU Boulder, iPhone-heavy) is your first users.

| Workstream | Deliverable |
|---|---|
| Keyboard UI (SwiftUI + KeyboardKit) | Functional keyboard with a reflect-card region; Full Access onboarding |
| Fast classifier | Content classifier (3-class regret-risk) — FastText/char-CNN, INT8, <30 MB; ONNX RT or Core AI; ring buffer, no persistence. See `06-classifier-design.md` |
| Detection rules engine | User-configurable threshold on the content score (length is a contextual modulator, not the basis); fires a derived signal |
| In-keyboard intervention | Reflect card ("This is getting intense — pause for a breath?"), breath/timer widget |
| Telemetry (privacy-safe) | Derived-signal logging only; opt-in crash reporting |
| Privacy doc v1 | "What Aura stores / doesn't" page; Full Access copy reviewed by counsel |

**Gate P1 (definition of MVP done):**
- 5–10 real beta users (incl. founder) use it for ≥2 weeks.
- Detection precision acceptable (false positives tolerable; the feature *is* a nudge).
- Memory stable under Jetsam on the lowest supported device.
- Full Access copy survives App Review reading (internal mock review).

**Cut to hit the gate if needed:** drop to a simpler content classifier (e.g. keyword/lexicon-based regret-risk), drop custom card UI for a system-styled one.

---

## Phase 2 — "The App Helps" (~6–8 weeks)

**Goal:** the Flutter host app, with the deep LLM for reflection + scheduled Screen Time shields + multi-channel nudges. This is where the deck's fuller promise (minus the impossible real-time-app-kill) lands.

| Workstream | Deliverable |
|---|---|
| Flutter host app | Onboarding, rule builder, insights dashboard, settings |
| IPC keyboard↔app | App Group + Keychain (iOS); shared DataStore (Android); Pigeon contracts |
| Deep LLM runner | llama.cpp FFI (or Core AI on iOS 27); model download-on-first-launch; long-lived isolate |
| Reflection experience | User opens app post-escalation → LLM generates CBT-style reflection from the *signal* (not stored text); user re-types if they choose |
| Screen Time integration (iOS) | FamilyActivityPicker → pre-select apps; DeviceActivityMonitor → schedule shields on escalation; ShieldConfiguration/Action extensions |
| Notifications | Time Sensitive (iOS) / high-importance channel (Android); escalation → nudge |
| (Optional) SMS via Twilio | Server-side, signal-only; to user's own number or accountability partner |

**Gate P2:**
- Closed loop works *as defined in `02` §1*: type escalates → reflect card → (optional) shield on pre-selected app → notification/reflection. The loop the deck *can* deliver.
- Insights show real patterns to the user (the "self-knowledge" value).
- Security review: confirm no raw-text persistence path exists anywhere (code audit + pen test of the buffer handling).

---

## Phase 3 — "Two Platforms" (~6–8 weeks)

**Goal:** Android parity, plus the Android-only overlay pause screen.

| Workstream | Deliverable |
|---|---|
| Android keyboard (Kotlin/Compose, `InputMethodService`) | Mirror of iOS keyboard + classifier |
| Accessibility + overlay blocker | `AccessibilityService` + `SYSTEM_ALERT_WINDOW` + `specialUse` FGS; the overlay pause screen (Android's edge over iOS) |
| WorkManager / FGS background | Align with Android 14/15/17 constraints |
| Play Store readiness | Honest accessibility-service justification; specialUse `<property>`; privacy labels |

**Gate P3:**
- Feature parity on a Pixel + Samsung mid-range.
- Play Store pre-submission review of all sensitive permissions internally.
- Cross-platform insights sync (optional, signal-only).

---

## Phase 4 — "Polish, Brand, Launch" (~6 weeks)

**Goal:** public launch of the wellness wedge.

| Workstream | Deliverable |
|---|---|
| Brand | Name/voice finalized; the "trustworthy" visual + copy system; the origin-story landing page |
| Accessibility (a11y) | Full Voice-over/TalkBack; the app *about* self-regulation must itself be accessible (App Store/Play mandate in 2026) |
| Onboarding flow | The Full Access permission moment redesigned to be the *least scary possible* + honest |
| Clinical advisor review | Have a therapist/psychiatrist review the CBT-style reflection prompts (no claims, but credibility) |
| Beta → public | TestFlight → App Store; internal → Play |
| Pricing | Freemium (free keyboard + nudge; paid deep-LLM reflection + accountability partner) |

**Gate P4 (launch):**
- Privacy posture audited externally (at least a lightweight review).
- Counsel sign-off on all public claims (no medical/diagnostic language).
- 50+ beta users, retention signal.

---

## Phase 5+ — Sequenced expansion (only after v1 traction)

In order of lowest-risk → highest:
1. **Drunk-text / time-window rules** (pure rules engine, no new model risk).
2. **Accountability partner** (wellness lane deepens; the CBT/clinician angle).
3. **Prose improvement** (harmless, broadens market — this is the "youth" feature that's safe).
4. **Screen-time reduction mode** (competes with Opal/Forest but content-aware).
5. **Second brand** (only if data supports two audiences — see `01` §4).
6. **Medical-device path** (ONLY with FDA counsel; suicide detection lives here, gated behind real regulatory work).

---

## Resourcing reality check

The deck's "app development is affordable" is wrong for *this* product. Honest rough cut:
- **Solo founder + heavy AI assistance:** Phase 1 feasible (it's mostly one native keyboard + a classifier). 8–12 weeks of focused work.
- **Phases 2–4 realistically need:** ≥1 native iOS engineer, ≥1 native Android engineer, part-time designer, fractional legal/compliance, and you (Flutter + ML glue). Or ~6–9 months solo with AI assistance if you cut Android to Phase 5.
- **Non-obvious costs:** Apple dev + Family Controls entitlement lead time, Twilio usage, model hosting for download, security audit (~$5–15k), legal consults.

---

## Key decision points to revisit with the user

These are the places where the plan should pause and re-confirm with you, because they change the build materially:

1. **Wellness vs medical** — confirm wellness-only for v1 (gates the suicide feature and the legal path).
2. **iOS-first** — confirm (vs parallel). My recommendation stands: iOS first.
3. **Real-time app-kill** — confirm you accept it's out of v1 on iOS (this is the deck's headline feature; accepting its removal is the hardest pill).
4. **One brand / one wedge** — confirm (vs two-brand). Affects all positioning.
5. **On-device-only inference** — confirm (vs any cloud text processing). This is the privacy moat and the Full Access counter-narrative.
6. **Model choice for deep tier** — LFM2.5-8B-A1B vs Phi-4-mini (license vs capability tradeoff; revisit at Phase 2).

---

Next: `04-risk-register.md`.
