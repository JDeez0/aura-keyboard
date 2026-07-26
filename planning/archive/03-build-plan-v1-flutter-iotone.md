> **ARCHIVED 2026-07-26.** Superseded by [`planning/03-build-plan.md`](../03-build-plan.md) (v3). Kept unchanged as the historical record — do not edit. Original filename: `planning/03-build-plan-updated.md`. This version assumed the IoTone Flutter host app, which is now an open decision (see v3 §"Open decisions" OD-2).

# Aura — Updated Build Plan (Reconciled, Ultra-Critical)

**Status:** Updated 2026-07-25. Reconciles IoTone Flutter starter integration with existing architecture, scope, and risk register.
**Principle:** de-risk the killers first. Front-load "can we even do this" before feature work. Each phase ends in a **gate**; do not proceed if the gate fails.

**Companion docs:**
- `00-v1-scope.md` — definitive v1 scope
- `02-architecture.md` — target architecture
- `04-risk-register.md` — risks + mitigations
- `05-stack.md` — finalized tech stack
- `06-classifier-design.md` — content classifier design
- `07-phase1-tasks.md` — ticket-able backlog
- `docs/iotone-template-usage-guide.md` — Flutter template adoption guide
- `docs/iotone-flutter-integration-analysis.md` — integration analysis

---

## Executive Summary of Changes

### What Changed Based on IoTone Flutter Starter Analysis

| Change | Why | Impact |
|--------|-----|--------|
| **Flutter host app scaffolding** using IoTone template | Proven patterns for state management, permissions, localization, accessibility | Reduces Phase 1 Flutter work by 2–3 weeks; lowers implementation risk |
| **Clarified Flutter ↔ Swift keyboard split** | Flutter in keyboard = crashes (memory cap) | Architecture unchanged (already correct), but now documented with stronger warning |
| **New explicit constraint**: Flutter for app-host ONLY | Critical gate: iOS keyboard must be pure Swift | Added to risk register as R17 (new) |
| **Phase 1 re-prioritized**: MLX/bot integration now CRITICAL PATH | Bot explaining interventions IS the v1 experience | Moved from Phase 2 to Phase 1; affects all timelines |
| **Updated dependency list** for Flutter app-host | Remove BLE/WiFi packages; keep state management, navigation, localization | Clear guidance on what to adopt/remove |
| **New pre-flight spike**: Flutter host app ↔ Swift keyboard IPC | Prove App Groups + Pigeon contracts work before Phase 1 | Added to Pre-flight; reduces integration risk |
| **Updated build timeline**: +2 weeks for MLX/bot, -2 weeks for Flutter scaffolding | Net timeline unchanged, but risk redistributed | More realistic allocation |

### Critical Constraints Confirmed

| # | Constraint | Status | Mitigation |
|---|-----------|--------|------------|
| C1 | iOS keyboard memory cap (~60–70 MB) | ✅ Confirmed | Pure Swift keyboard; MLX in host app only |
| C2 | Full Access required for text reading | ✅ Confirmed | Two-mode keyboard (baseline + full-access); privacy-first onboarding |
| C3 | No real-time app-disable on iOS (Screen Time only) | ✅ Confirmed | Pre-selected apps + scheduled shields only; in-keyboard nudge as real-time surface |
| C4 | No iOS keyboard background execution | ✅ Confirmed | All background work in host app via BGProcessingTask |
| C17 | **Flutter in iOS keyboard extension = CRASH** | 🔴 NEW | Pure Swift keyboard; Flutter for app-host only |
| C18 | **MLX/bot integration is critical path for v1** | 🔴 NEW | Front-load in Phase 1; fallback to SwiftUI if lib_mlx not ready |

---

## Pre-flight (Week 0, before any code) — NON-NEGOTIABLE

These remove the largest risks for almost no cost. **Do not skip.**

| Task | Why it's first |
|---|---|
| **Spikes:** build the 4 throwaway demos in §"Spikes" below | Proves the four hardest API links exist before you commit |
| **Talk to a healthcare/FDA lawyer** (1-hr consult) | Confirms wellness vs medical-device line; decides what claims you can make |
| **Request Apple Family Controls entitlement** (paid dev acct) | Lead time is weeks; you need it for Screen Time |
| **Request Apple "Critical Alerts" entitlement?** → **NO.** You'll be rejected (wellness ≠ life/safety). Skip it; use Time Sensitive. | Avoids wasted weeks |
| **Draft the privacy posture** (raw text never persists; only derived signals) | Foundation for everything; locks in the moat |
| **Pick the wedge:** emotional-text self-regulation for adults | Founder-authentic, non-clinical, low false-positive cost |
| **Set up the project repo** (monorepo structure below) | Avoids later restructuring |
| **Clone IoTone Flutter starter** and **execute template adoption guide** | Proves Flutter host app patterns work; reduces Phase 1 risk |
| **Define user self-understanding onboarding questions** (termdraw flow) | User will design this; needed for conversational bot personalization |

**Gate P0:** spikes pass + lawyer confirms wellness-lane is defensible + entitlement requested + IoTone template integrated. If any fails, **stop and re-scope before Phase 1.**

### Spikes (throwaway, 1–2 days each, prove feasibility)

These directly test the constraints and risks:

1. **iOS keyboard text-reading spike.** Minimal `UIInputViewController` with Full Access. Prove you can read `UITextDocumentProxy` text, run a trivial classifier, and show an in-keyboard card. **Memory check:** confirm footprint stays <50 MB on a real device (simulator lies). **ALSO prove:** Full Access detection works for two-mode keyboard baseline.

2. **iOS Screen Time spike.** Minimal `FamilyControls` + `ManagedSettings` app: pick Twitter, apply shield for 5 min, lift it. Confirm shields apply to **pre-selected** apps (not dynamic); confirm shield lifts reliably from background for multi-hour windows (critical test).

3. **Flutter ↔ Swift keyboard IPC spike.** Prove App Groups + UserDefaults(suiteName:) works; prove Pigeon contracts compile; prove signal emission from Swift keyboard to Flutter host app is reliable. **NEW — reduces Phase 1 integration risk.**

4. **MLX + Phi-4-mini spike.** Get Phi-4-mini (Q4) running on-device via MLX; benchmark tokens/sec on iPhone 15; test generating a reflection prompt. **NEW — critical path for v1 bot.**

5. **(Skipped)** Android accessibility-blocker spike — Android is Phase 3.

Only after all four pass do you have a real product.

### Monorepo Structure

```
aura/
├── app-host/                      # Flutter host app (from IoTone template)
│   ├── lib/
│   │   ├── main.dart              # MultiProvider root (IoTone pattern)
│   │   ├── app_router.dart        # go_router (IoTone pattern)
│   │   ├── l10n/                  # Localization (IoTone pattern)
│   │   ├── theme/                 # Theme + accessibility (IoTone pattern)
│   │   ├── perms/                 # Permissions + FirstRun (IoTone pattern)
│   │   ├── aura/                  # NEW: Aura-specific controllers
│   │   │   ├── rules_controller.dart
│   │   │   ├── bot_controller.dart
│   │   │   ├── signal_controller.dart
│   │   │   └── shield_controller.dart
│   │   ├── screens/               # NEW: Aura screens
│   │   │   ├── onboarding_screen.dart
│   │   │   ├── insights_screen.dart
│   │   │   ├── rules_screen.dart
│   │   │   ├── chat_screen.dart   # NEW: Bot conversation
│   │   │   └── settings_screen.dart
│   │   └── shell/                 # Navigation shell (IoTone pattern)
│   ├── ios/Runner/                # iOS host app
│   │   ├── Info.plist             # Full Access + Family Controls
│   │   ├── Aura.entitlements      # App Groups + Family Controls
│   │   └── AppDelegate.swift      # App Group setup + Pigeon registration
│   ├── pubspec.yaml               # Dependencies (IoTone + MLX/llama.cpp)
│   └── README.md
├── keyboard-ios/                  # Native Swift keyboard
│   ├── AuraKeyboardViewController.swift
│   ├── AuraClassifier.swift       # FastText/char-CNN classifier
│   ├── AuraKeyboardController.swift
│   ├── Info.plist                 # Full Access description
│   ├── AuraKeyboard.entitlements  # App Groups
│   └── AuraKeyboard.xcodeproj/    # Keyboard extension target
├── classifier/                    # Content classifier training
│   ├── train.py                   # Training script
│   ├── data/                      # Training data
│   ├── models/                    # Trained models (.onnx, .tflite)
│   └── nb_v0.json                 # Naive Bayes baseline
├── models/                        # Deep LLM files (download-on-first-launch)
│   └── phi-4-mini-q4.gguf         # Phi-4-mini Q4_K_M
├── pre-flight/                    # Pre-flight de-risk tasks
│   ├── 00-spikes.md               # Spike results
│   ├── 01-entitlement.md          # Family Controls entitlement request
│   ├── 02-legal-consult.md        # Lawyer consult notes
│   └── 03-privacy-posture.md      # Privacy posture document
├── planning/                      # Planning docs (this folder)
├── research/                      # Research dumps
├── docs/                          # User-facing docs
└── README.md
```

---

## Phase 1 — "The Keyboard Sees + The Bot Speaks" (MVP, ~10–12 weeks)

**Goal:** a real, shippable keyboard on one platform that detects escalation, shows an in-keyboard reflect card, and has a **conversational on-device bot** that explains its interventions. The bot explaining its interventions IS the v1 experience (scope §A-3). This alone is a usable product and a TestFlight beta.

**Platform order:** **iOS first.** It's the harder platform; if you can ship it, Android is easier, and the founder's network (CU Boulder, iPhone-heavy) is your first users.

**Critical path change:** MLX/bot integration is NOW in Phase 1, not Phase 2. This is because the bot explaining its interventions is the heart of the v1 experience (scope §A-3).

**Workstreams:**

| Workstream | Deliverable | Dependencies |
|---|---|---|
| **A. Keyboard UI (SwiftUI + KeyboardKit)** | Functional keyboard with reflect-card region; Full Access onboarding | None |
| **B. Fast classifier** | Content classifier (3-class regret-risk) — FastText/char-CNN, INT8, <30 MB | None |
| **C. Detection rules engine** | User-configurable threshold; fires derived signal | B |
| **D. In-keyboard intervention** | Reflect card ("This is getting intense — pause for a breath?") | A + C |
| **E. Flutter host app (IoTone template)** | Onboarding, rule builder, insights, settings, chat UI | None (parallel) |
| **F. MLX + conversational bot** | Phi-4-mini on-device; chat UI; bot explains interventions | E |
| **G. IPC keyboard↔app** | App Groups + Pigeon; signal emission | C + E |
| **H. Screen Time integration** | FamilyActivityPicker → pre-select apps; shield apply/lift | None (parallel) |
| **I. Notifications** | Time Sensitive; link to bot conversation | F + H |
| **J. Telemetry (privacy-safe)** | Derived-signal logging only; opt-in crash reporting | G |

**Detailed tasks (see `07-phase1-tasks.md` for ticket-able backlog):**

### Epic A — Keyboard foundation (native Swift)
- **A1 · Two-mode keyboard shell.** `KeyboardViewController` + KeyboardKit. Functional offline baseline (keys, bundled autocorrect lexicon, globe button, static reflection prompt) when `hasFullAccess == false`. **AC:** types correctly without Full Access; never hard-blocks; globe switches away. *(Hurdle H1 — App Store requirement.)*
- **A2 · Full-Access text read.** Read `textDocumentProxy.documentContextBeforeInput/AfterInput` into an in-RAM ring buffer when `hasFullAccess == true`. **AC:** buffer holds last N chars; never written to disk; unit test asserts no persistence path.
- **A3 · Reflect-card UI.** Collapsible SwiftUI card region: breath timer + "This is getting intense — pause for a breath?" + dismiss/snooze. **AC:** shows/hides on signal; non-blocking; a11y-correct (VoiceOver labels).
- **A4 · App Group + Keychain Sharing.** Configure `group.io.aura` across host + keyboard targets; `flutter_secure_storage` with `accessibility: first_unlock`. **AC:** keyboard reads host-app config; secrets shared; no silent-write failures.
- **A5 · Memory hygiene.** Weak/unowned refs to `UIInputViewController`; profile on iPhone 15; **budget <50 MB sustained.** **AC:** no Jetsam kills across 30-min typing session; no growing footprint on keyboard-switch. *(Hurdle H4.)*

### Epic B — Content classifier (the core IP)
- **B1 · Task definition + dataset.** Frame as **escalation / regret-risk** (3-class). Assemble training data (curated, demographically balanced — esp. AAVE). **AC:** documented dataset with licenses; ≥5k labeled examples per class; bias-audit harness defined.
- **B2 · Train small classifier.** FastText or char-CNN (INT8, <30 MB, <5 ms). **AC:** precision ≥0.7 at chosen recall on held-out; subgroup F1 variance within threshold (bias gate).
- **B3 · Bias audit (ship-blocker).** Evaluate across demographics; if AAVE/specific groups trigger disproportionately, debias and re-eval. **AC:** no group triggers >X% more than baseline; results in `notes/bias-audit.md`. *(Hurdle H2.)*
- **B4 · Convert + deploy.** Export to ONNX/LiteRT; load in keyboard process; run on event-trigger (timer/length-threshold, not per-keystroke). **AC:** inference <5 ms on iPhone 15; battery impact within budget (H5).
- **B5 · Escalation score + debounce.** Combine content score with length context → single escalation score; debounce so a sustained pattern triggers. **AC:** user-calibratable sensitivity; one false-nudge per session max in dogfooding.

### Epic C — Signal emission + IPC
- **C1 · Derived-signal struct.** Output `{score, rule_id, ts, app_bundle_id}` only — **no text fields**, enforced by struct/type. **AC:** compiler-level guarantee no text can leak. *(Privacy posture `pre-flight/03`.)*
- **C2 · IPC to host app.** Write signals to shared App Group container (iOS) + Pigeon contracts. **AC:** host app reads signals; keyboard never blocks on it.

### Epic E — Flutter host app (IoTone template adoption)
**Use Approach #2 (Partial Integration) from `docs/iotone-flutter-integration-analysis.md`.**

- **E1 · Scaffold Flutter host app from IoTone template.** Clone IoTone starter; remove BLE/WiFi code; keep state management patterns; rename bundle IDs. **AC:** Flutter app builds and runs; clean codebase with no unused template code.
- **E2 · Core controllers (Aura-specific).** `RulesController` (user rules), `BotController` (LLM conversation), `SignalController` (keyboard signals), `ShieldController` (Screen Time state). **AC:** all controllers persist via SharedPreferences; notifyListeners works.
- **E3 · Navigation and shell.** Adapt `HomeShell` from template: 4 tabs (Insights | Rules | Chat | Settings). PageView with animated transitions. **AC:** swipe navigation works; quick-nav bottom sheet works.
- **E4 · First-run onboarding.** Adapt `FirstRunController` pattern: 7-step onboarding (welcome → install keyboard → Full Access → Screen Time → pick apps → sensitivity → done). **AC:** completes in <2 min; Full Access enable-rate instrumented.
- **E5 · Native bridging setup.** `AppDelegate.swift` registers App Group; Pigeon contracts for ShieldControlApi; Pigeon contracts for SignalApi. **AC:** contracts compile; App Group reads/writes work.
- **E6 · iOS configuration.** Update `Info.plist` with Full Access + Family Controls descriptions; create `Aura.entitlements` with App Groups + Family Controls. **AC:** app builds with correct entitlements.

### Epic F — MLX + conversational bot (CRITICAL PATH)
- **F1 · MLX runtime integration.** Get Phi-4-mini (Q4) running on-device in the host app via MLX. Start with `lib_mlx`; if not production-ready (H3), fall back to (a) native SwiftUI reflection screen using `mlx-swift` directly, or (b) llama.cpp FFI. **AC:** model loads, generates text, runs in a long-lived isolate; benchmarked tokens/sec on iPhone 15. *Decision point: pick binding by end of this ticket.*
- **F2 · Conversation surface.** SwiftUI chat UI in the host app: user can converse back-and-forth with the bot. **AC:** streaming responses; works offline; no typed-message text fed to the LLM (only derived signal + user goal text).
- **F3 · "Explain why" grounding.** The bot's opening message explains *why* it intervened: references the trigger that fired + the user's pre-configured rule (apps, duration, custom message). **AC:** explanation is accurate to the rule, uses user's own words; copy is 🟢 per claims guide.
- **F4 · Learns over time.** The conversation references past reflections and the user's stated goals (stored as derived signals + user goal text). **AC:** bot recalls a prior reflection in a follow-up; storage honors privacy posture.
- **F5 · Bot-message customization.** User can edit the bot's tone/opening message per rule. **AC:** changes reflected next trigger; no medical/clinical phrasing.

### Epic H — Screen Time integration
- **H1 · FamilyControls auth + picker.** `requestAuthorization(for: .individual)`; `FamilyActivityPicker` for pre-selected apps. **AC:** user picks own apps; tokens stored in App Group.
- **H2 · User-customizable shield apply/lift.** `DeviceActivityMonitor` extension applies `ManagedSettingsStore` shield on a trigger, for the per-rule duration (minutes → capped max; critical apps exempt). **AC:** shield applies within ~2 s; lifts reliably from background even for long (multi-hour) windows; user can override.
- **H3 · Custom shield UI.** `ShieldConfiguration` + `ShieldAction` — calm copy, "Open Aura" button. **AC:** matches `docs/claims-language.md` 🟢; non-alarming.

### Epic I — Notifications + comms
- **I1 · Local + Time Sensitive notifications.** Escalation → notification that links into the bot conversation. **AC:** respects Focus where appropriate; copy is 🟢 per claims guide.
- **I2 · (Optional) Twilio SMS.** Signal-only payload to user's own number. **AC:** unit test rejects free-text payloads; consent flow; Twilio templates approved.

### Epic J — Hardening + submission readiness
- **J1 · Privacy enforcement audit.** Grep/code-audit: ring buffer is only text holder; classifier output struct is text-free; LLM input is derived-signal + user-goal-text only (never buffer contents); crash reporter scrubbed; network egress audit. **AC:** checklist in `pre-flight/03` all green.
- **J2 · Battery pass.** Event-triggered classifier inference; LLM only on explicit user action (pause); Low Power mode respected; measure daily drain (target <5%). **AC:** `notes/battery-results.md`.
- **J3 · a11y pass.** VoiceOver; keyboard + host app + bot conversation. **AC:** fully navigable with VoiceOver. *(2026 store mandate.)*
- **J4 · Internal mock App Review.** Walk the submission: Full Access copy, Screen Time justification, privacy label, claims language (post-lawyer), bot copy review. **AC:** no 🟴/🔴 claims; label matches reality.
- **J5 · TestFlight beta.** 5–10 users incl. founder, 2 weeks. **AC:** Phase-1 gate criteria met (below).

**Gate P1 (definition of MVP done):**
- [ ] Epics A-E complete (keyboard + content classifier + signals + Flutter host app all work)
- [ ] Epic F complete (conversational bot explains interventions, runs on-device) — **no longer deferrable**
- [ ] Epic H complete (Screen Time shielding works) — or explicitly cut to "nudge+notification+bot only" if entitlement delayed
- [ ] Bias audit passed (B3)
- [ ] Privacy audit passed (J1) — incl. LLM-input audit
- [ ] 2-week TestFlight beta with acceptable precision in real use
- [ ] Mock review clean
- [ ] Memory stable under Jetsam on iPhone 15 (<50 MB keyboard footprint)

**Cut to hit the gate if needed:**
- Drop to a simpler content classifier (keyword/lexicon-based regret-risk)
- Drop custom card UI for a system-styled one
- Cut Screen Time if entitlement delayed (ship nudge+notification+bot only)
- Cut Twilio SMS if not needed for initial beta

---

## Phase 2 — "The App Helps" (~6–8 weeks)

**Goal:** richer insights, scheduled shields, deeper personalization. Now that the core works, layer in the features that make it a sustainable product.

**Workstreams:**

| Workstream | Deliverable |
|---|---|
| **Richer insights** | Weekly derived-signal trends; time-of-day heat map; app-specific patterns |
| **Scheduled shields** | Time-window rules (e.g., "shield Twitter after 10 PM on weekends") |
| **Deeper personalization** | User self-understanding questions from onboarding inform bot responses |
| **Advanced rules** | Multi-condition triggers (app + time-of-day + content) |
| **Model refinement** | Collect training data from real use; re-train classifier |
| **Cross-platform sync prep** | Signal-only cloud sync (optional, opt-in) — defer to Phase 3 |

**Gate P2:**
- Insights show real patterns to the user (the "self-knowledge" value).
- Scheduled shields work reliably.
- Advanced rules are configurable without overwhelming users.
- Cross-platform sync infrastructure is ready (if needed for Phase 3).

---

## Phase 3 — "Two Platforms" (~8–10 weeks)

**Goal:** Android parity, plus the Android-only overlay pause screen.

**Workstreams:**

| Workstream | Deliverable |
|---|---|
| **Android keyboard** | Kotlin + Compose, `InputMethodService` (mirrors iOS) |
| **Fast classifier on Android** | Same LiteRT model file (Vulkan delegate) |
| **Host app** | Same Flutter codebase |
| **Deep LLM on Android** | llama.cpp (Vulkan) instead of MLX; same model file |
| **Accessibility + overlay blocker** | `AccessibilityService` + `SYSTEM_ALERT_WINDOW` + `FOREGROUND_SERVICE_SPECIAL_USE` |
| **Background** | WorkManager + `specialUse` FGS |
| **Play Store readiness** | Honest accessibility-service justification; privacy labels; pre-submission review |
| **Cross-platform insights sync** | Signal-only cloud sync (optional, opt-in) |

**Gate P3:**
- Feature parity on a Pixel + Samsung mid-range.
- Play Store pre-submission review of all sensitive permissions internally.
- Cross-platform insights sync works (if enabled).

---

## Phase 4 — "Polish, Brand, Launch" (~6 weeks)

**Goal:** public launch of the wellness wedge.

**Workstreams:**

| Workstream | Deliverable |
|---|---|
| **Brand** | Name/voice finalized; "trustworthy" visual + copy system; origin-story landing page |
| **Accessibility (a11y)** | Full VoiceOver/TalkBack; the app *about* self-regulation must itself be accessible |
| **Onboarding flow** | The Full Access permission moment redesigned to be the *least scary possible* + honest |
| **Clinical advisor review** | Have a therapist/psychiatrist review the CBT-style reflection prompts (no claims, but credibility) |
| **Beta → public** | TestFlight → App Store; internal → Play |
| **Pricing** | Freemium (free keyboard + nudge; paid deep-LLM reflection + insights) — **NOT monetizing Screen Time itself** (Guideline 4.10) |

**Gate P4 (launch):**
- Privacy posture audited externally (at least a lightweight review).
- Counsel sign-off on all public claims (no medical/diagnostic language).
- 50+ beta users, retention signal.

---

## Phase 5+ — Sequenced expansion (only after v1 traction)

In order of lowest-risk → highest:
1. **Accountability partner** — wellness lane deepens; the CBT/clinician angle.
2. **Drunk-text / time-window rules** — pure rules engine, no new model risk.
3. **Prose improvement** — harmless, broadens market (this is the "youth" feature that's safe).
4. **Screen-time reduction mode** — competes with Opal/Forest but content-aware.
5. **Second brand** — only if data supports two audiences.
6. **Medical-device path** — ONLY with FDA counsel; suicide detection lives here.
7. **Teen (13–17) access** — with its own legal gate.

---

## Resourcing Reality Check (Updated)

**Honest rough cut:**
- **Solo founder + heavy AI assistance:** Phase 1 feasible (iOS keyboard + classifier + Flutter host app + MLX/bot). 10–12 weeks of focused work.
- **Phases 2–4 realistically need:** ≥1 native iOS engineer, ≥1 native Android engineer, part-time designer, fractional legal/compliance, and you (Flutter + ML glue). Or ~9–12 months solo with AI assistance if you cut Android to Phase 5.
- **Non-obvious costs:** Apple dev + Family Controls entitlement lead time, Twilio usage, model hosting for download, security audit (~$5–15k), legal consults.

**Updated timeline:**
| Phase | Duration | Key output |
|-------|----------|------------|
| Pre-flight | 1 week | Spikes, lawyer consult, entitlement request, IoTone integration |
| Phase 1 | 10–12 weeks | iOS keyboard + classifier + Flutter host app + MLX/bot + Screen Time |
| Phase 2 | 6–8 weeks | Richer insights, scheduled shields, deeper personalization |
| Phase 3 | 8–10 weeks | Android parity |
| Phase 4 | 6 weeks | Polish, brand, launch |
| **Total to v1 launch** | **31–37 weeks** (~8–9 months) |

---

## Key Decision Points to Revisit

These are the places where the plan should pause and re-confirm, because they change the build materially:

1. **Wellness vs medical** — confirm wellness-only for v1 (gates suicide feature and legal path).
2. **iOS-first** — confirm (vs parallel). Recommendation stands: iOS first.
3. **Real-time app-kill** — confirm you accept it's out of v1 on iOS (this is the deck's headline feature; accepting removal is the hardest pill).
4. **One brand / one wedge** — confirm (vs two-brand). Affects all positioning.
5. **On-device-only inference** — confirm (vs any cloud text processing). This is the privacy moat.
6. **Model choice for deep tier** — Phi-4-mini vs LFM2.5-8B-A1B (license vs capability tradeoff; revisit at Phase 2).
7. **Flutter host app approach** — confirm Approach #2 (Partial Integration) from IoTone analysis.
8. **MLX/bot critical path** — confirm bot explaining interventions IS the v1 experience (not deferred).
9. **User self-understanding questions** — define the termdraw flow before onboarding implementation.
10. **Pricing** — confirm freemium model (free keyboard + nudge; paid deep-LLM + insights). **NOT monetizing Screen Time** (Guideline 4.10).

---

## Risk Register Updates (New Risks from IoTone Analysis)

### R17. Flutter in iOS keyboard extension = CRASH (EXISTENTIAL)

**What:** Attempting to use Flutter for the iOS keyboard extension will crash on physical devices in debug mode and is unstable in release mode due to memory constraints.

**Likelihood:** 100% if attempted — it's a platform fact.

**Mitigation:** Pure Swift keyboard extension (already scaffolded in `app-host/keyboards/ios/`). Use Flutter ONLY for the host app. Document this constraint everywhere (`04-risk-register.md`, `05-stack.md`, `02-architecture.md`, `03-build-plan.md`).

**Status:** Mitigated by design — **if** no one tries to put Flutter in the keyboard extension.

### R18. MLX/bot integration is critical path for v1 (SERIOUS)

**What:** The bot explaining its interventions IS the v1 experience (scope §A-3). If MLX integration fails or `lib_mlx` is not production-ready, Phase 1 gate fails.

**Likelihood:** Medium — `lib_mlx` is v0.1.1 / "Phase 0."

**Mitigation:** Have fallback options ready:
- (a) Native SwiftUI reflection screen using `mlx-swift` directly (WWDC-2025-blessed path)
- (b) llama.cpp FFI (the mature Flutter-LLM path)
- (c) Defer bot to Phase 2 and ship v1 with nudge+notification+Screen Time only (last resort)

**Status:** Managed — fallback options documented; decision point in Phase 1 ticket F1.

### R19. Flutter ↔ Swift keyboard IPC complexity (MANAGEABLE)

**What:** App Groups + Pigeon contracts + signal emission is a non-trivial integration point. If it fails, keyboard and host app can't communicate.

**Likelihood:** Medium — no reference implementation exists.

**Mitigation:** Pre-flight spike #3 (Flutter ↔ Swift keyboard IPC). Prove it works before Phase 1. Test on physical device, not simulator.

**Status:** Managed — spike added to Pre-flight.

### R20. Template debt from IoTone adoption (MANAGEABLE)

**What:** Copying too much IoTone template code without understanding it creates "template debt" — code that exists but no one knows why.

**Likelihood:** Medium — template is 40-50% irrelevant (BLE/WiFi scanning).

**Mitigation:** Use Approach #2 (Partial Integration) — adopt patterns, not code. Cherry-pick the most valuable pieces. Remove ALL BLE/WiFi code before Phase 1 starts.

**Status:** Managed — approach chosen; guide documents what to keep/remove.

---

## Updated Risk Heatmap

```
Likelihood →  Low              Medium           High
Severity ↓
☠️ Existential   R4              R3                R1*   R2*   R17*
⚠️ Serious       R11 R12 R18     R9 R10 R19        R5 R6 R7 R8 R20
•  Manageable    R13 R14 R15 R16
```
*R1/R2/R17 are high-likelihood but mitigated by design (re-scope + deferral + Swift-only keyboard). The live existential concerns are **R3** (platform restriction over time), **R4** (breach), and **R17** (Flutter in keyboard crash).

---

## Top 6 Things to Watch Weekly (Updated)

1. **R1 acceptance** — founder has internalized that the iOS headline feature is re-scoped.
2. **R2 legal lane** — wellness-only confirmed by counsel; no medical claims anywhere.
3. **R3 platform signals** — iOS/Android beta release notes touching keyboard/accessibility/Screen Time.
4. **R5 conversion** — Full Access enable rate in beta; redesign if <40%.
5. **R4/R7 trust** — zero raw-text persistence (code review every PR); classifier precision trending up.
6. **R17/R18 technical** — NO Flutter in keyboard extension; MLX/bot integration on track (fallback options ready).

---

## Next Immediate Actions

1. **Execute Pre-flight spikes:**
   - Spike #1: iOS keyboard text-reading
   - Spike #2: iOS Screen Time
   - Spike #3: Flutter ↔ Swift keyboard IPC
   - Spike #4: MLX + Phi-4-mini

2. **Talk to healthcare/FDA lawyer** (1-hr consult) — confirm wellness lane.

3. **Request Apple Family Controls entitlement** (paid dev account).

4. **Draft privacy posture** — raw text never persists; only derived signals.

5. **Define user self-understanding onboarding questions** (termdraw flow).

6. **Clone IoTone Flutter starter** and execute template adoption guide (`docs/iotone-template-usage-guide.md` Phase 1-11).

7. **Set up monorepo structure** (as above).

8. **Gate P0 decision** — proceed to Phase 1 only if all spikes pass + lawyer confirms wellness + entitlement requested + IoTone integrated.

---

**Status:** Ready for execution. This plan reconciles all known constraints, risks, and integration decisions. Follow the phases in order, testing at each gate.

**Key reminder:** Flutter for app-host ONLY. Swift for keyboard extension. MLX/bot integration is CRITICAL PATH for v1.

---

**Next:** Execute Pre-flight spikes and template adoption guide.