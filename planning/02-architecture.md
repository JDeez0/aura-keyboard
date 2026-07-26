# Aura — Target Architecture (buildable v1)

**Goal of this doc:** define a v1 of Aura that delivers the deck's *spirit* (content-aware, in-the-moment self-regulation) while staying inside what the July-2026 platform APIs actually permit. Every constraint below is sourced from the two research sweeps.

This is **architecture**, not system design — the stack, the components, the boundaries. Sequencing lives in `03-build-plan.md`.

---

## 0. The hard constraints we design around (non-negotiable)

From the research, these cannot be engineered around — they shape everything:

> **ID note (2026-07-26):** these platform constraints were previously numbered `C1–C8`, which collided with the classifier tickets `C1–C5` in `07-phase1-tasks.md`. They are now `CON1–CON8`. See `07-phase1-tasks.md` §"ID namespaces".

| # | Constraint | Source |
|---|---|---|
| CON1 | iOS keyboard extension has **~60–70 MB memory cap** → no LLM, no Flutter engine in the keyboard process. | KeyboardKit memory mgmt |
| CON2 | iOS keyboard needs **Allow Full Access** to read typed text across apps; Apple warns user it's a keylogger. | App Extension PG |
| CON3 | iOS has **no `SYSTEM_ALERT_WINDOW`** for 3rd-party apps; only Screen Time shields can block apps, and only on **pre-selected apps + schedules**, not real-time-content-driven. | Screen Time API docs |
| CON4 | iOS keyboard can't be launched as a foreground service; background work only in the **host app** via `BGProcessingTask` (idle-only). | BGProcessingTask docs |
| CON5 | Android IME + `AccessibilityService` + `SYSTEM_ALERT_WINDOW` are real but under **heavy Play scrutiny**; misuse = suspension. | Android accessibility guide |
| CON6 | Real-time classification can't wait for an LLM (11–15 tok/s, >1 s). | Flutter LLM benchmarks |
| CON7 | **No keystroke persistence.** A mental-health-adjacent keylogger is an existential security risk. | (derived, §1) |
| CON8 | **No medical claims in v1.** Wellness-only; suicide-detection deferred. | FDA SaMD risk |

---

## 1. The product loop we can actually ship (revised from the deck)

```
USER TYPES IN ANY APP
        │
        ▼
┌─────────────────────────────────────────────────────────┐
│ KEYBOARD SURFACE (native, on-device)                     │
│  • reads UITextDocumentProxy / InputConnection           │
│  • runs FAST CLASSIFIER on a ring buffer (no storage)    │
│  • if score crosses threshold →                           │
│       (a) show in-keyboard reflect/pause card (you own   │
│           this view — this is the real-time intervention)│
│       (b) post a derived SIGNAL to host app              │
└──────────────────────┬────────────────────────────────────┘
                       │ derived signal only (score, rule id, ts) via
                       │ App Group (iOS) / shared prefs (Android)
┌──────────────────────▼───────────────────────────────────┐
│ HOST / CONFIG APP (Flutter)                               │
│  • holds the DEEP LLM (small, Q4) for reflection/CBT     │
│  • logs derived SIGNALS (not text) → user's insights     │
│  • schedules Screen Time shields on PRE-SELECTED apps    │
│  • fires notifications / SMS / accountability-partner    │
│  • onboarding, rules, model download, billing            │
└───────────────────────────────────────────────────────────┘
```

**What's intentionally gone vs the deck:** real-time app-disabling driven by content (CON3 makes it impossible on iOS; deferred on Android for v1 safety). Real-time intervention is delivered **inside the keyboard view itself**, which you fully own on both platforms.

**What's preserved:** content-aware, in-the-moment detection; multi-channel nudges; app restriction (just **scheduled/pre-selected**, not real-time-content-driven); personalization; accountability partner.

---

## 2. Component map

### 2.1 Keyboard surface (NATIVE on both platforms — Flutter cannot live here)

**iOS — SwiftUI + KeyboardKit**
- `UIInputViewController` subclass; `RequestsOpenAccess = YES`.
- **TWO MODES (App Store requirement, hurdle H1):** the keyboard must be **functional with Full Access OFF** (real keys, bundled autocorrect lexicon, next-keyboard/globe button, static reflection prompt) and **content-aware with Full Access ON**. Detect at runtime via `hasFullAccess`; **never hard-block typing.** A keyboard that does nothing until Full Access is enabled is rejected.
- Reads via `UITextDocumentProxy` (text before/after cursor). Cannot see `secureTextEntry` fields (system swaps keyboard) — accept this.
- UI: the standard key layout + a collapsible **reflect card** region that we control. This card is the real-time intervention surface.
- Memory budget: keep total footprint <50 MB to stay safe under CON1. Use **weak/unowned** refs to `UIInputViewController` to avoid leaks (hurdle H4).

**Android — Kotlin + Jetpack Compose, `InputMethodService`**
- `onCreateInputView()` returns a Compose view; reads via `InputConnection`.
- `onStartInput(EditorInfo)` to adapt per field type.
- Can additionally host a **floating overlay** via `SYSTEM_ALERT_WINDOW` + `TYPE_APPLICATION_OVERLAY` (Android-only feature; iOS has no equivalent) for a richer pause screen. Gate behind the FGS below.

**In-keyboard ML — the FAST tier (cross-platform core)**
- A **tiny classifier**, not an LLM (~10–30 MB). **Primary signal = semantic content of what's typed** — the core product insight ("understands the content of what someone is typing"). The task is framed as **escalation / regret-risk in a message**, **not** generic emotion labeling (which is inaccurate and biased — see `06-classifier-design.md`). **Length is a contextual modulator** (the founder's "lengthy messages" problem), not the detection basis; behavioral cues modulate *when* to nudge, not *whether* content is escalating.
- **Event-triggered sampling** (analyze the current message buffer on a timer / length-threshold), not per-keystroke — battery (H5) and accuracy both favor batching.
- Runs in-process via **ONNX Runtime Mobile** or **LiteRT** (both support the constrained extension process; Core AI on iOS 27 is the Apple-native path).
- **Ring buffer of last N characters / last M seconds; process → emit score → discard text.** No persistence in the keyboard (CON7).

### 2.2 Host / config app (FLUTTER)

This is where Flutter earns its keep — full memory budget, normal app lifecycle, one codebase for iOS+Android UI.

- **Onboarding & rule builder** ("if I type X-feeling stuff for Y seconds, do Z").
- **Model manager:** downloads the deep LLM on first launch to documents dir (not bundled — keep IPA/APK small).
- **Deep-tier LLM runner:** long-lived Dart isolate + `dart:ffi` to llama.cpp, OR Core AI on iOS 27+. Model: **LFM2.5-8B-A1B** (best on-device agent/reasoning MoE, ~30 tok/s phone) or **Phi-4-mini** (MIT, strong reasoning) — Q4_K_M. Used for reflection prompts, CBT-style responses, daily summaries — never in the real-time path.
- **Insights:** aggregates derived *signals* (not text) into trends ("you escalated 3× this week, mostly late at night").
- **Notifications & comms:** triggers local notifications, optional SMS via Twilio, optional accountability-partner ping.
- **Screen Time scheduling (iOS) / app blocking (Android):** see §2.3.

### 2.3 Restriction / blocking layer (platform-specific)

**iOS — Screen Time framework suite**
- `FamilyControls` (entitlement required — apply early, paid dev account) → `FamilyActivityPicker` lets user pre-select apps at onboarding.
- `DeviceActivity` + **`DeviceActivityMonitor` extension** → apply/lift shields on schedules or thresholds.
- `ManagedSettings` → applies the **shield**.
- `ShieldConfiguration` + `ShieldAction` extensions → custom blocking UI.
- **Crucial limitation (CON3):** shields are applied to the **pre-selected set**, not dynamically to "whatever they opened." Real-time content cannot trigger a shield on a new app. The user picks their danger apps at onboarding; Aura schedules shields when escalation is detected (e.g., "Twitter is shielded for the next 30 min because you escalated").

**Android — Accessibility + UsageStats + Overlay**
- `AccessibilityService` detects when a pre-selected app foregrounds.
- `UsageStatsManager` (`PACKAGE_USAGE_STATS`) for usage signal.
- `SYSTEM_ALERT_WINDOW` + `TYPE_APPLICATION_OVERLAY` foreground service shows the pause screen over the app.
- `FOREGROUND_SERVICE_SPECIAL_USE` (Android 14+) with honest `<property>` justification.
- This is the one place **Android can do something iOS cannot**: a genuine overlay pause screen over the triggered app.

### 2.4 Background execution
- **iOS host app:** `BGProcessingTask` (idle-only) for nightly model warm-up + insights aggregation. Real-time work stays in the keyboard.
- **Android host app:** WorkManager for deferrable; `specialUse` foreground service for the overlay/blocker while active. Mind Android 15's `BOOT_COMPLETED` restriction on `dataSync` and Android 17's BAL tightening.

### 2.5 IPC & shared storage
- **iOS:** App Groups + shared container for settings; Keychain Sharing (with App Group in `keychain-access-groups`) for any secrets. `NSXPCConnection` (iOS 17.4+) if live IPC is needed.
- **Android:** shared `SharedPreferences` (or `DataStore`) for keyboard↔app config.
- **Pigeon** for type-safe Flutter↔native contracts.
- **`flutter_secure_storage`** for anything sensitive (set `accessibility: first_unlock` so the keyboard can read; disable `allowBackup` on Android).

### 2.6 Communications (the "context-aware messages")
- Local notifications (free, instant).
- Time Sensitive (iOS) / `CallStyle`-style high-priority channels (Android) — but **not** Critical Alert (Apple won't grant it for a wellness app).
- **SMS / phone call** to the user (their own pre-set number) or accountability partner: via a server-side **Twilio** integration. This is the one justified cloud dependency — and it carries only the *derived* signal ("Jasper is having a hard moment, here's their pre-written reminder"), never raw text.

---

## 3. Data & privacy architecture (this is the moat, not a feature)

The deck says "trustworthy brand." The architecture must *prove* trust:

1. **Raw keystrokes are never persisted.** The keyboard holds a ring buffer in RAM; the classifier emits a derived signal; the buffer is overwritten. This is enforced structurally, not by policy.
2. **Only derived signals leave the keyboard:** `{timestamp, rule_id, intensity_score, app_bundle_id}`. Reconstructing the user's words from these is impossible.
3. **The deep LLM runs on-device.** When the user opens the reflect screen, their current text snippet is processed locally and discarded after the response. Nothing typed is uploaded.
4. **Cloud is minimal and signal-only:** Twilio for SMS, anonymous crash reporting, opt-in aggregate stats. No text ever leaves the device.
5. **Auditable:** open-source the keyboard inference path, or commission a third-party privacy audit. Make "Aura never sees your words" a verifiable claim.
6. **Privacy labels & Full Access copy** reviewed by counsel before submission.

---

## 4. Model choices (concrete, from the on-device LLM research)

| Tier | Where | Model | Why |
|---|---|---|---|
| Fast classifier | In keyboard (both platforms) | Distilled/quantized emotion-intensity classifier (~10–30 MB) via ONNX/LiteRT (Core AI on iOS 27) | Fits memory, sub-ms, real-time |
| Deep LLM | Host app | **LFM2.5-8B-A1B** (Q4) or **Phi-4-mini** (Q4) via llama.cpp FFI / MLX / Core AI | LFM: best on-device agent + ~30 tok/s, reasoning-first; Phi-4-mini: MIT license, strong reasoning |
| (Optional) Vision | Host app | FastVLM (iOS) or Moondream 0.5B (cross-platform) | Only if a v-later feature (e.g., screenshot reflection) is added — not v1 |

**Quantization:** Q4_K_M GGUF (llama.cpp path). For the classifier, int8. For the deep LLM on Apple Silicon, prefer Core AI / MLX; on Android, LiteRT or llama.cpp Vulkan.

**Why two tiers:** the research is unambiguous — an 11–15 tok/s LLM can't serve a real-time keyboard path (CON6), and it won't fit the iOS keyboard memory (CON1). The split is mandatory, not optional.

---

## 5. What's explicitly OUT of v1 (and why)

| Deferred item | Reason |
|---|---|
| Real-time content → dynamic app disable | CON3 (iOS impossible); Android deferred for safety/policy |
| Suicide / self-harm detection | CON8 (medical device); revisit only with regulatory counsel |
| Vision / screenshot analysis | Scope creep; v-later |
| Two-brand strategy | Ship one wedge first (`01` §4) |
| Parental controls / drunk-text / porn / prose | Sequence after core wedge proves out |
| Cloud-based inference of any text | Permanent privacy stance (§3) |

---

## 6. Tech stack summary (one screen)

| Layer | iOS | Android |
|---|---|---|
| Keyboard UI | SwiftUI + KeyboardKit | Kotlin + Compose, `InputMethodService` |
| Fast classifier runtime | ONNX RT Mobile / LiteRT / **Core AI (iOS 27)** | ONNX RT Mobile / LiteRT |
| Host app | **Flutter** | **Flutter** |
| Deep LLM | llama.cpp FFI or **Core AI / MLX** | llama.cpp FFI (Vulkan) or LiteRT |
| App restriction | Screen Time suite (FamilyControls/DeviceActivity/ManagedSettings/Shield) | AccessibilityService + UsageStats + SYSTEM_ALERT_WINDOW + specialUse FGS |
| Background | BGProcessingTask | WorkManager + specialUse FGS |
| IPC | App Group + Keychain (+ XPC) | shared DataStore |
| Comms | Local + Time Sensitive notif | Local + high-importance channel / CallStyle |
| Cloud (minimal) | Twilio (SMS), crash reporting | Twilio (SMS), crash reporting |

---

Next: `03-build-plan.md` sequences this into phases with decision gates.

---

## Addendum (2026-07-24) — iOS findings now exhaustively verified

The iOS loop above was originally inferred from the API surface. It has since been **confirmed across 9 alternative paths** in [`../research/ios-rescope-investigation.md`](../research/ios-rescope-investigation.md). Net additions to this architecture:

1. **The "delayed shield" is now a feature, not a compromise.** The competitor **one sec** ships exactly this — "Delayed Interventions" (1–3 min) — and it's *more* effective behaviorally than instant blocking. Aura's real-time nudge (in-keyboard) + 1–3 min shield (Screen Time) is a proven pattern, not a workaround.

2. **Optional network-layer complement (VPN).** Following **Freedom's** dual architecture, a local `NetworkExtension` VPN profile can block a danger app's *domains* while it's shielded (so even if the user un-shields, the app is still neutered). Caveats: `NEFilterProvider` is sandboxed (keyboard can't signal it real-time — same wall), **Per-App VPN requires MDM** (can't self-serve per-app), and **Guideline 5.4** scrutinizes VPN apps. Treat as a Phase-3+ complement, not v1.

3. **New monetization constraint — Guideline 4.10.** Apple prohibits monetizing built-in capabilities like Screen Time. **Charge for the AI/reflection/accountability layer, not for blocking itself.** Blocking is the free substrate; the paid tier is insights + deep-LLM reflection + accountability partner. This is already aligned with §3's freemium framing but is now a *requirement*, not a preference.

4. **Alternative product: supervised-device / parental B2B.** The *only* way to get true OS-level, non-bypassable "disable apps" on iOS (`blockedAppBundleIDs` etc.) is MDM-supervised distribution (ABM/ASM + Configurator) under **Guideline 5.5**'s enterprise/education/parental exception. This is a different go-to-market (not App Store C2C) and is the strongest *technical* blocking. Realistic as a v2 vertical or parallel business, not consumer v1.

5. **iOS 27 changes nothing material.** 250 new features + Screen Time upgrades + Core AI, but Core AI is on-device ML only (no app-control/lifecycle APIs to extensions), and keyboard↔app-control isolation is unchanged.

**Net effect on this doc:** §2.3's iOS Screen Time section is vindicated and now the single production path; the delayed-shield timing (1–3 min) is endorsed; VPN complement and MDM-vertical are added as sequenced options; monetization must avoid 4.10.
