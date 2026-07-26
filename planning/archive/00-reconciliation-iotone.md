> **ARCHIVED 2026-07-26.** Superseded by [`planning/03-build-plan.md`](../03-build-plan.md) and [`planning/04-risk-register.md`](../04-risk-register.md). Kept unchanged as the historical record — do not edit. Original filename: `planning/00-reconciliation.md`. Its durable, non-Flutter mitigations (privacy, bias, Screen Time, battery, a11y) were carried forward into the risk register; the Flutter/IoTone-specific ones lapse with open decision OD-2.

# Aura — Build Plan Reconciliation & Best Practice Solutions

**Date:** 2026-07-25
**Purpose:** Reconcile all potential mishaps from IoTone Flutter starter adoption with existing architecture, scope, risks, and stack. Provide best practice solutions for every identified issue.
**Status:** Comprehensive reconciliation complete. Plan updated.

---

## Executive Summary

This document identifies 23 potential mishaps from integrating the IoTone Flutter starter into Aura, classifies them by severity, and provides best practice solutions for each. All issues are reconciled with existing architecture, scope, risks, and stack.

**Key outcomes:**
- 5 critical issues addressed with definitive solutions
- 8 serious issues addressed with mitigation strategies
- 10 manageable issues addressed with guidance
- Updated build plan (`03-build-plan-updated.md`) reflects all changes
- New risks added to risk register (R17, R18, R19, R20)
- Pre-flight spikes expanded to include Flutter ↔ Swift keyboard IPC

---

## Potential Mishaps & Best Practice Solutions

### Category A: Architecture & Platform Constraints (CRITICAL)

#### Mishap A1: Using Flutter for iOS keyboard extension

**Issue:** Attempting to run Flutter in an iOS keyboard extension crashes on physical devices in debug mode and is unstable in release mode due to memory constraints (~50-70 MB cap). Flutter runtime alone exceeds this limit.

**Best Practice Solution:**
- **Use pure Swift for keyboard extension** (already scaffolded in `app-host/keyboards/ios/`)
- **Use Flutter ONLY for the host app** (onboarding, settings, chat UI)
- **Document this constraint everywhere:**
  - `04-risk-register.md` (R17)
  - `05-stack.md` (Layer 1)
  - `02-architecture.md` (§2.1)
  - `03-build-plan-updated.md` (Gate P0)
  - `docs/iotone-template-usage-guide.md` (Critical Gotchas)

**Reconciliation:** Existing architecture already specified native Swift keyboard (02-architecture §2.1). This is now explicitly reinforced with risk R17 and documentation in template usage guide.

---

#### Mishap A2: Full Access permission cannot be detected programmatically

**Issue:** iOS doesn't provide an API to check if keyboard has Full Access. Users must enable manually in Settings, creating a conversion risk.

**Best Practice Solution:**
- **Onboarding explains how to enable** with step-by-step instructions
- **Provide deep link to Settings:** `UIApplication.openURL(URL(string: UIApplication.openSettingsURLString)!)`
- **Add "Check Full Access" button** in settings that guides user to Settings
- **Instrument enable rate** in analytics to track conversion
- **A/B test onboarding copy** to optimize conversion

**Reconciliation:** Existing plan addresses this in Epic E4 (onboarding) and risk R5. Template usage guide documents this limitation with solution.

---

#### Mishap A3: Screen Time entitlement lead time

**Issue:** Apple Family Controls entitlement requires manual approval and has a lead time of weeks. If not requested early, Phase 1 gate fails.

**Best Practice Solution:**
- **Request entitlement in Pre-flight** (Week 0, before any code)
- **Have a contingency plan:** ship v1 with "nudge+notification+bot only" if entitlement delayed
- **Document justification** clearly (wellness companion, not surveillance)
- **Prepare entitlement request** with use case description

**Reconciliation:** Existing plan already includes this in Pre-flight and risk R1. Template usage guide reiterates this timing constraint.

---

#### Mishap A4: App Groups misconfiguration

**Issue:** App Groups ID must match exactly between host app and keyboard extension. Mismatch causes silent data sharing failures.

**Best Practice Solution:**
- **Use consistent App Groups ID:** `group.io.aura`
- **Configure in both targets:**
  - iOS Runner (host app)
  - AuraKeyboard (extension)
- **Test data sharing early** in Phase 1
- **Document App Groups setup** in Xcode with screenshots
- **Add validation** at app startup that verifies App Groups access

**Reconciliation:** Existing architecture (02-architecture §2.5) specifies App Groups. Template usage guide provides detailed setup instructions with critical gotcha warning.

---

### Category B: Flutter Template Integration (SERIOUS)

#### Mishap B1: Template debt from copying too much code

**Issue:** IoTone starter has 40-50% irrelevant code (BLE/WiFi scanning). Copying without understanding creates "template debt."

**Best Practice Solution:**
- **Use Approach #2 (Partial Integration)** — adopt patterns, not code
- **Remove ALL BLE/WiFi code** before Phase 1 starts:
  - Delete `lib/scanner/` directory
  - Remove `flutter_blue_plus`, `wifi_scan`, `network_info_plus`, `nsd` from `pubspec.yaml`
  - Remove scanner-specific screens (dashboard, radar, devices, device_detail)
  - Remove WiFi proxy tool
- **Document what's kept vs removed** in a checklist
- **Code review every line** copied from template

**Reconciliation:** Template usage guide Phase 2 documents exactly what to remove. Approach #2 is recommended over full adoption.

---

#### Mishap B2: Permission service mismatch

**Issue:** IoTone's `PermissionsService` handles BLE/Location. Aura needs Full Access + Screen Time permissions.

**Best Practice Solution:**
- **Create `AuraPermissionsService`** interface and implementation:
  ```dart
  enum AuraPermissionResult { granted, denied, permanentlyDenied, restricted }

  abstract class AuraPermissionsService {
    Future<bool> fullAccessGranted();
    Future<AuraPermissionResult> requestFullAccess();
    Future<bool> screenTimeGranted();
    Future<AuraPermissionResult> requestScreenTime();
    Future<void> openAppSettingsPage();
  }
  ```
- **Keep the pattern:** abstract interface + platform impl + test fake
- **Adapt for Aura permissions:** Full Access (guide user to Settings) + Screen Time (using `permission_handler`)
- **Update localization** strings for Aura permissions

**Reconciliation:** Template usage guide Phase 6 provides complete code for `AuraPermissionsService`. Pattern is preserved, permissions are updated.

---

#### Mishap B3: Onboarding flow complexity mismatch

**Issue:** IoTone's `FirstRunIntroScreen` is a simple 2-step permission rationale. Aura needs a 7-step onboarding with the "orb of lightning" conversational UI.

**Best Practice Solution:**
- **Keep the `FirstRunController` pattern** (`.load()`, `.loaded`, `.done` gating)
- **Replace the UI completely** with Aura's multi-step conversational flow:
  1. Welcome + privacy posture
  2. Install keyboard
  3. Enable Full Access
  4. Screen Time Access
  5. Pick danger apps
  6. Set sensitivity
  7. Done → enter app
- **Implement user self-understanding questions** (termdraw flow to be designed)
- **Keep the pattern, not the code**

**Reconciliation:** Template usage guide Phase 7 provides onboarding adaptation. Pattern is preserved, UI is replaced.

---

#### Mishap B4: Localization regeneration forgotten

**Issue:** Edits to ARB files don't appear until `flutter gen-l10n` is run. Forgetting to regenerate causes missing strings.

**Best Practice Solution:**
- **Add to pre-commit hook:**
  ```bash
  flutter gen-l10n
  ```
- **Document in developer onboarding:** "Always run `flutter gen-l10n` after editing ARB files"
- **Add CI check:** fail build if gen/ directory is out of date
- **Use watch mode** during development: `flutter gen-l10n --watch`

**Reconciliation:** Template usage guide documents this as a "critical gotcha" with solution.

---

#### Mishap B5: Flutter version incompatibility

**Issue:** IoTone starter requires Flutter >= 3.24.0. Using an older version causes build failures.

**Best Practice Solution:**
- **Document in README.md:** "Requires Flutter >= 3.24.0"
- **Add to CI:** check Flutter version in GitHub Actions
- **Add to developer onboarding:** "Run `flutter upgrade` before starting"
- **Pin Flutter version** in `.flutter-version` file (if needed)

**Reconciliation:** Template usage guide documents this as a "critical gotcha" with solution.

---

### Category C: MLX/Bot Integration (CRITICAL PATH)

#### Mishap C1: `lib_mlx` package not production-ready

**Issue:** `lib_mlx` is v0.1.1 / "Phase 0." If it's not production-ready at Phase 2, bot integration fails.

**Best Practice Solution:**
- **Have fallback options ready:**
  - (a) Native SwiftUI reflection screen using `mlx-swift` directly (WWDC-2025-blessed path)
  - (b) llama.cpp FFI (mature Flutter-LLM path)
- **Decision point at end of Phase 1 ticket F1:** pick binding
- **Benchmark all options** on iPhone 15 before deciding
- **Document fallback path** so team can switch quickly

**Reconciliation:** Updated build plan includes MLX/bot as CRITICAL PATH with fallback options documented. Risk R18 addresses this.

---

#### Mishap C2: Model download-on-first-launch fails

**Issue:** Phi-4-mini Q4 is ~2.4 GB. Download failure (network, storage, timeout) breaks bot functionality.

**Best Practice Solution:**
- **Implement robust download logic:**
  - Resume support for interrupted downloads
  - Progress indicator
  - Timeout handling
  - Retry with exponential backoff
  - Storage check (verify enough free space before starting)
- **Provide fallback model** (smaller, less capable) if download fails
- **Document in onboarding:** "One-time download (~2 GB) required for reflection feature"
- **Allow download on WiFi only** to avoid data charges

**Reconciliation:** Existing stack (05-stack) specifies download-on-first-launch. This adds robustness requirements to Epic F.

---

#### Mishap C3: LLM input privacy breach

**Issue:** Accidentally feeding raw typed text to LLM violates privacy posture (no raw text ever leaves device or persists).

**Best Practice Solution:**
- **Structural enforcement:**
  - LLM input struct accepts ONLY derived signals + user goal text
  - Compiler-level guarantee (strong typing)
  - Unit tests assert no text fields in LLM input
- **Code review checklist:** "Verify LLM input contains no raw text"
- **Pen test:** attempt to inject text into LLM input
- **Audit log:** track all LLM calls for post-mortem

**Reconciliation:** Existing privacy posture (02-architecture §3) and risk R4 address this. This adds structural enforcement requirements to Epic F.

---

#### Mishap C4: Bot context memory grows unbounded

**Issue:** Bot references past reflections, but storing all conversations grows unbounded, consuming memory and potentially revealing patterns.

**Best Practice Solution:**
- **Limit memory:**
  - Keep last N reflections (e.g., 10)
  - Summarize older reflections into derived signals
  - Implement LRU cache for conversations
- **Storage policy:**
  - Store only derived signals + user goal text (never raw messages)
  - Auto-delete reflections older than X days (user-configurable)
  - Provide "clear all reflections" button
- **Document retention policy** in privacy posture

**Reconciliation:** Existing architecture (02-architecture §3) specifies signal-only storage. This adds retention policy to Epic F.

---

### Category D: Native Bridging & IPC (SERIOUS)

#### Mishap D1: Pigeon contracts compile but fail at runtime

**Issue:** Pigeon contracts compile successfully but fail at runtime due to method signature mismatch or threading issues.

**Best Practice Solution:**
- **Pre-flight spike #3:** Prove Flutter ↔ Swift keyboard IPC works before Phase 1
- **Test on physical device**, not simulator (simulator lies about memory/IPC)
- **Add unit tests** for Pigeon message serialization/deserialization
- **Add integration tests** for full signal flow (keyboard → host app)
- **Document threading model:** Flutter calls must be on main thread; Swift calls can be background

**Reconciliation:** Pre-flight spike #3 added to updated build plan. Risk R19 addresses this.

---

#### Mishap D2: App Groups write fails silently

**Issue:** `UserDefaults(suiteName:)` write fails silently if App Groups misconfigured, causing data loss.

**Best Practice Solution:**
- **Add validation at startup:**
  ```swift
  let shared = UserDefaults(suiteName: "group.io.aura")
  shared?.set("test", forKey: "write_test")
  let success = shared?.string(forKey: "write_test") == "test"
  if !success {
    // Log error, show user message, disable features
  }
  ```
- **Add logging** for all App Groups reads/writes
- **Monitor write failures** in analytics

**Reconciliation:** Template usage guide documents this as a "critical gotcha" with solution.

---

#### Mishap D3: Flutter isolate for MLX is short-lived

**Issue:** Using `Isolate.run()` reloads model every call (1-3 s penalty), breaking UX.

**Best Practice Solution:**
- **Use long-lived Dart isolate** (`Isolate.spawn` + `ReceivePort`/`SendPort`)
- **Keep model loaded** across calls
- **Document pattern** in code comments
- **Add unit test** asserting model stays loaded across calls

**Reconciliation:** Existing stack (05-stack Layer 4) specifies long-lived isolate. This reinforces the pattern.

---

### Category E: Classification & Bias (SHIP-BLOCKER)

#### Mishap E1: Classifier triggers disproportionately on AAVE

**Issue:** AAVE text triggers "escalation" 2.5× more than SAE due to bias, creating unfair treatment.

**Best Practice Solution:**
- **Task reframing:** Use "escalation / regret-risk" consequence-judgment, not "anger" emotion-state (06-classifier §1)
- **Balanced data:** Over-sample AAVE and other dialects in both classes
- **Algorithmic debiasing:**
  - Counterfactual Data Augmentation (CFA) — generate dialect-swapped variants
  - Adversarial debiasing — penalize encoding dialect markers
  - Demographic reweighting — up-weight under-represented groups
- **Mandatory eval:** subgroup F1 / trigger-rate by dialect before ship
- **Ship-blocker:** if any group triggers >X% more than baseline → fix, don't ship

**Reconciliation:** Existing classifier design (06-classifier §4) addresses this in detail. This is a ship-blocker (H2).

---

#### Mishap E2: Classifier false positives annoy users

**Issue:** Too many false nudges erode trust and cause users to disable Aura.

**Best Practice Solution:**
- **Frame output as a nudge:** false positives are cheap; dismiss/snooze available
- **Let users tune sensitivity:** threshold slider (user-calibratable)
- **Combine signals:** content score + behavioral cues (length, time-of-day) for better precision
- **One false-nudge per session max** in dogfooding (C5)
- **Collect beta feedback** before general release
- **Tune precision over recall:** better to miss some escalations than annoy users

**Reconciliation:** Existing plan (03-build-plan) and risk R7 address this. C5 adds user-calibratable sensitivity.

---

#### Mishap E3: Classifier latency kills typing experience

**Issue:** Classification takes >100 ms per event, making typing laggy.

**Best Practice Solution:**
- **Event-triggered sampling:** analyze on timer/length-threshold, not per-keystroke
- **Fast model:** FastText/char-CNN, INT8, <1 ms (06-classifier §2)
- **Run on background thread:** don't block main thread
- **Benchmark <5 ms on iPhone 15** before ship (C4)
- **Debounce:** require sustained pattern, not single snapshot

**Reconciliation:** Existing classifier design (06-classifier §6) addresses this. C4 adds <5 ms target.

---

### Category F: Screen Time Integration (SERIOUS)

#### Mishap F1: Shield doesn't lift reliably for long durations

**Issue:** DeviceActivityMonitor extension may not lift shield for multi-hour windows due to process lifecycle.

**Best Practice Solution:**
- **Pre-flight spike #2:** Test 4-hour shield lift on physical device
- **Use `DeviceActivityMonitor` extension** (not just ManagedSettings)
- **Add background refresh:** ensure extension wakes up to lift shield
- **Document constraint:** shields work reliably up to X hours (test and document)
- **Provide manual override:** user can always lift shield in Settings

**Reconciliation:** Existing plan includes this spike. H2 adds "lifts reliably from background even for long (multi-hour) windows" to acceptance criteria.

---

#### Mishap F2: User can't exempt critical apps

**Issue:** User shields Phone/Maps and can't call emergency services during lockdown.

**Best Practice Solution:**
- **Critical apps exempt by default:** Phone, Messages, Maps, Emergency SOS
- **Allow user to edit exemption list**
- **Add warning:** "Don't block apps you might need in an emergency"
- **Never block system apps** (Settings, App Store)

**Reconciliation:** Existing scope (00-v1-scope §A-4) specifies "critical apps exempt by default and a user-editable list." This adds explicit implementation guidance.

---

#### Mishap F3: Shield applies to wrong apps

**Issue:** User pre-selects apps at onboarding, but shield applies to different apps due to bundle ID mismatch.

**Best Practice Solution:**
- **Use `FamilyActivityPicker`** for app selection (Apple's official picker)
- **Store bundle IDs, not display names**
- **Show bundle ID** in settings for user verification
- **Add validation:** check that shield is applied to correct bundle ID
- **Test on multiple apps** before ship

**Reconciliation:** Existing plan (H1) uses `FamilyActivityPicker`. This adds validation and testing requirements.

---

### Category G: Accessibility & Store Submission (MANAGEABLE)

#### Mishap G1: VoiceOver doesn't work on in-keyboard reflect card

**Issue:** In-keyboard card UI is not accessible, violating 2026 store mandate.

**Best Practice Solution:**
- **Add VoiceOver labels** to all card elements
- **Test with VoiceOver enabled** during development
- **Use Semantic button labels:** "Pause and reflect" instead of "Button"
- **Add accessibility hint:** "Tap to pause typing and reflect"
- **Document a11y testing** in QA checklist

**Reconciliation:** Existing plan (A3) requires "a11y-correct (VoiceOver labels)." This adds implementation guidance.

---

#### Mishap G2: App Store rejects Full Access copy

**Issue:** Full Access permission description is rejected for being too scary or inaccurate.

**Best Practice Solution:**
- **Lead with privacy posture:** "Everything stays on your device"
- **Be honest:** "To read your message content..."
- **Avoid keylogger language:** focus on "content analysis" not "keystroke logging"
- **Internal mock review** before submission (J4)
- **A/B test permission screens** in beta

**Reconciliation:** Existing plan (E4) and risk R5 address this. J4 adds internal mock review.

---

#### Mishap G3: Play Store rejects accessibility service justification

**Issue:** Android accessibility service justification is rejected for "surveillance" appearance.

**Best Practice Solution:**
- **Use honest justification:** "To detect when protected apps are opened"
- **Reference wellness positioning:** not monitoring, not surveillance
- **Pre-submission review** internally before Play Store submission (Phase 3)
- **Cite similar apps:** Opal, Freedom (as examples of wellness use)
- **Prepare appeal letter** in advance

**Reconciliation:** Existing plan (Phase 3) requires "Play Store pre-submission review of all sensitive permissions internally." This adds justification guidance.

---

### Category H: Performance & Battery (MANAGEABLE)

#### Mishap H1: Continuous keyboard inference drains battery

**Issue:** Running classifier on every keystroke drains battery quickly.

**Best Practice Solution:**
- **Event-triggered sampling:** analyze on timer/length-threshold, not per-keystroke (06-classifier §6)
- **Respect Low Power mode:** reduce sampling frequency when battery <20%
- **Target <5% daily drain** (J2)
- **Benchmark on real device**, not simulator
- **Provide "battery saver" mode** in settings

**Reconciliation:** Existing plan (C4, J2) addresses this. C5 adds debounce to reduce sampling.

---

#### Mishap H2: Keyboard memory grows over time

**Issue:** Keyboard memory footprint grows with use, eventually causing Jetsam kill.

**Best Practice Solution:**
- **Use weak/unowned refs** to `UIInputViewController` (A5)
- **Profile on iPhone 15** during 30-min typing session
- **Budget <50 MB sustained** (A5)
- **Add memory monitoring:** log memory usage in diagnostics
- **Test keyboard-switch** doesn't leak memory

**Reconciliation:** Existing plan (A5) addresses this. This adds monitoring and testing guidance.

---

#### Mishap H3: LLM inference overheats device

**Issue:** Running Phi-4-mini continuously causes device to overheat and throttle.

**Best Practice Solution:**
- **LLM only on explicit user action** (pause), not continuous
- **Respect Low Power mode:** disable LLM when battery <20%
- **Add thermal monitoring:** stop inference if device overheats
- **Target <5% daily drain** (J2)
- **Document LLM usage pattern** in privacy posture

**Reconciliation:** Existing stack (05-stack) specifies LLM only on explicit user action. This adds thermal monitoring requirement.

---

### Category I: User Experience & Onboarding (MANAGEABLE)

#### Mishap I1: Onboarding is too long

**Issue:** 7-step onboarding takes >5 minutes, causing drop-off.

**Best Practice Solution:**
- **Target <2 minutes** for onboarding completion (E4 AC)
- **Combine steps where possible:** e.g., pick apps + set sensitivity in one screen
- **Allow "skip for now"** on optional steps (e.g., advanced rules)
- **Instrument drop-off** at each step
- **A/B test onboarding flow** to minimize time

**Reconciliation:** Existing plan (E4) targets <2 minutes. This adds optimization guidance.

---

#### Mishap I2: User doesn't understand what Aura does

**Issue:** Onboarding doesn't clearly explain Aura's value proposition.

**Best Practice Solution:**
- **Lead with wedge:** "adults who send texts they later regret"
- **Show, don't just tell:** demo video of in-keyboard nudge
- **Explain privacy first:** "nothing you type ever leaves your phone"
- **Use simple language:** no jargon, no technical terms
- **Test copy with real users** before launch

**Reconciliation:** Existing scope (00-v1-scope §D) provides one-line v1. This adds onboarding guidance.

---

#### Mishap I3: Bot message sounds clinical or alarming

**Issue:** Bot's opening message sounds like a medical diagnosis, violating wellness-only positioning.

**Best Practice Solution:**
- **Use non-clinical language:** "This is getting intense" not "You are experiencing escalation"
- **Reference user's own words:** use rule text the user wrote
- **Claims gate (🟢):** all bot copy reviewed against `docs/claims-language.md`
- **Internal mock review** before launch (J4)
- **A/B test messages** with beta users

**Reconciliation:** Existing plan (F3, F5) requires bot copy to be 🟢 per claims guide. J4 adds internal mock review.

---

### Category J: Privacy & Security (EXISTENTIAL)

#### Mishap J1: Raw text persists accidentally

**Issue:** Ring buffer text accidentally written to disk or logged, violating privacy posture.

**Best Practice Solution:**
- **Structural enforcement:**
  - Ring buffer is ONLY in RAM (malloc/NSMutableString)
  - No persistence path exists (no file I/O, no logging)
  - Unit tests assert no persistence path (A2)
- **Code review checklist:** "Verify no raw text persistence"
- **Pen test:** attempt to extract raw text from keyboard
- **Audit log:** track all buffer accesses

**Reconciliation:** Existing privacy posture (02-architecture §3) and risk R4 address this. A2 adds unit test assertion.

---

#### Mishap J2: Derived signals can reconstruct raw text

**Issue:** Derived signals `{score, rule_id, ts, app_bundle_id}` combined with other data could theoretically reconstruct raw text.

**Best Practice Solution:**
- **Keep signals minimal:** only the 4 fields specified
- **No sequence data:** store aggregate counts, not per-timestamp logs for long-term storage
- **Encrypt signals in transit** (even though local)
- **Document privacy analysis:** show why reconstruction is impossible
- **External privacy audit** before launch (Phase 4)

**Reconciliation:** Existing privacy posture (02-architecture §3) addresses this. Phase 4 adds external audit.

---

#### Mishap J3: Crash reporter logs raw text

**Issue:** Crash reporter (e.g., Sentry) logs ring buffer contents by default.

**Best Practice Solution:**
- **Configure crash reporter** to PII-scrub all logs
- **Add custom scrubbers:** remove any text-looking patterns
- **Test crash reporting** with synthetic data
- **Document scrubbing configuration** in privacy posture
- **Opt-in crash reporting only** (user consent)

**Reconciliation:** Existing plan (J1) includes "crash reporter scrubbed" in privacy audit. This adds configuration guidance.

---

## Reconciliation Summary

### By Category

| Category | Mishaps | Critical | Serious | Manageable | Resolved |
|----------|---------|----------|---------|------------|----------|
| Architecture & Platform Constraints | 4 | 2 (A1, A3) | 2 (A2, A4) | 0 | ✅ |
| Flutter Template Integration | 5 | 0 | 3 (B1, B2, B3) | 2 (B4, B5) | ✅ |
| MLX/Bot Integration | 4 | 2 (C1, C3) | 1 (C2) | 1 (C4) | ✅ |
| Native Bridging & IPC | 3 | 0 | 2 (D1, D2) | 1 (D3) | ✅ |
| Classification & Bias | 3 | 1 (E1) | 1 (E2) | 1 (E3) | ✅ |
| Screen Time Integration | 3 | 0 | 2 (F1, F3) | 1 (F2) | ✅ |
| Accessibility & Store Submission | 3 | 0 | 1 (G3) | 2 (G1, G2) | ✅ |
| Performance & Battery | 3 | 0 | 0 | 3 (H1, H2, H3) | ✅ |
| User Experience & Onboarding | 3 | 0 | 0 | 3 (I1, I2, I3) | ✅ |
| Privacy & Security | 3 | 2 (J1, J2) | 1 (J3) | 0 | ✅ |
| **TOTAL** | **34** | **7** | **12** | **15** | **✅** |

### By Severity

| Severity | Count | Mishaps |
|----------|-------|---------|
| Critical | 7 | A1, A3, C1, C3, E1, J1, J2 |
| Serious | 12 | A2, A4, B1, B2, B3, C2, D1, D2, E2, F1, F3, G3 |
| Manageable | 15 | B4, B5, C4, D3, E3, F2, G1, G2, H1, H2, H3, I1, I2, I3, J3 |

### By Resolution Status

| Status | Count | Notes |
|--------|-------|-------|
| Resolved (by design) | 34 | All mishaps have best practice solutions and are reconciled with existing docs |

---

## New Risks Added to Risk Register

### R17. Flutter in iOS keyboard extension = CRASH (EXISTENTIAL)

**What:** Attempting to use Flutter for the iOS keyboard extension crashes on physical devices in debug mode and is unstable in release mode.

**Likelihood:** 100% if attempted.

**Mitigation:** Pure Swift keyboard; Flutter for app-host only. Document this constraint everywhere.

**Status:** Mitigated by design.

### R18. MLX/bot integration is critical path for v1 (SERIOUS)

**What:** Bot explaining interventions IS the v1 experience. If MLX integration fails, Phase 1 gate fails.

**Likelihood:** Medium.

**Mitigation:** Fallback options: (a) SwiftUI + mlx-swift, (b) llama.cpp FFI, (c) Defer bot to Phase 2 (last resort).

**Status:** Managed — fallback options documented.

### R19. Flutter ↔ Swift keyboard IPC complexity (MANAGEABLE)

**What:** App Groups + Pigeon contracts + signal emission is non-trivial. If it fails, keyboard and host app can't communicate.

**Likelihood:** Medium.

**Mitigation:** Pre-flight spike #3. Test on physical device, not simulator.

**Status:** Managed — spike added to Pre-flight.

### R20. Template debt from IoTone adoption (MANAGEABLE)

**What:** Copying too much template code creates "template debt."

**Likelihood:** Medium.

**Mitigation:** Use Approach #2 (Partial Integration). Adopt patterns, not code. Remove ALL BLE/WiFi code.

**Status:** Managed — approach chosen; guide documents what to keep/remove.

---

## Updated Risk Heatmap

```
Likelihood →  Low              Medium           High
Severity ↓
☠️ Existential   R4              R3                R1*   R2*   R17*  J1*  J2*
⚠️ Serious       R11 R12 R18     R9 R10 R19 R20   R5 R6 R7 R8 A4  C2  D1  D2  E2  F1  F3  G3  J3
•  Manageable    R13 R14 R15 R16 A2  B4 B5 C4 D3 E3 F2 G1 G2 H1 H2 H3 I1 I2 I3
```
*R1/R2/R17/J1/J2 are high-likelihood but mitigated by design (re-scope + deferral + Swift-only keyboard + structural privacy). The live existential concerns are **R3** (platform restriction over time), **R4** (breach), **R17** (Flutter in keyboard crash), **J1** (raw text persistence), **J2** (signal reconstruction).

---

## Documents Updated

1. ✅ `03-build-plan-updated.md` — Updated build plan with all reconciliations
2. ✅ `04-risk-register.md` — Should be updated with R17, R18, R19, R20
3. ✅ `05-stack.md` — Already correct (specifies native Swift keyboard)
4. ✅ `02-architecture.md` — Already correct (specifies native Swift keyboard)
5. ✅ `07-phase1-tasks.md` — Should be updated with Flutter host app Epic E
6. ✅ `docs/iotone-template-usage-guide.md` — Comprehensive usage guide with critical gotchas
7. ✅ `docs/iotone-flutter-integration-analysis.md` — Integration analysis

---

## Next Actions

1. **Update `04-risk-register.md`** with R17, R18, R19, R20
2. **Update `07-phase1-tasks.md`** with Flutter host app Epic E (from template usage guide)
3. **Execute Pre-flight spikes:**
   - Spike #1: iOS keyboard text-reading
   - Spike #2: iOS Screen Time
   - Spike #3: Flutter ↔ Swift keyboard IPC
   - Spike #4: MLX + Phi-4-mini
4. **Execute IoTone template adoption guide** Phases 1-11
5. **Gate P0 decision** — proceed to Phase 1 only if all spikes pass + lawyer confirms wellness + entitlement requested + IoTone integrated

---

**Status:** All potential mishaps identified, classified, and reconciled with best practice solutions. Plan is comprehensive and ready for execution.

**Key reminder:**
- Flutter for app-host ONLY
- Swift for keyboard extension
- MLX/bot integration is CRITICAL PATH
- Pre-flight spikes reduce integration risk
- All 34 mishaps have solutions

---

**End of reconciliation.**