> **ARCHIVED 2026-07-26.** Superseded by [`planning/07-phase1-tasks.md`](../07-phase1-tasks.md) (v3). Kept unchanged as the historical record — do not edit. Original filename: `planning/07-phase1-tasks-updated.md`.

# Phase 1 — Task Backlog Updated (includes Flutter host app)

**Scope source:** [`00-v1-scope.md`](00-v1-scope.md) — exactly five capabilities. **Gates:** Pre-flight must pass before starting.
**Duration target:** 10–12 weeks. iOS-only. Solo founder + AI assistance.
**Updated:** 2026-07-25 — Added Flutter host app Epic E (IoTone template adoption).

> This is a ticket-able backlog, ordered by dependency. Each ticket has acceptance criteria. Anything not here is out of v1 (check against `00-v1-scope.md` §F before adding).

---

## Epic 1 — Keyboard foundation (native Swift)
*Proven feasible by spike-1.*

- **K1 · Two-mode keyboard shell.** `KeyboardViewController` + KeyboardKit. Functional offline baseline (keys, bundled autocorrect lexicon, globe button, static reflection prompt) when `hasFullAccess == false`. **AC:** types correctly without Full Access; never hard-blocks; globe switches away. *(Hurdle H1 — App Store requirement.)*
- **K2 · Full-Access text read.** Read `textDocumentProxy.documentContextBeforeInput/AfterInput` into an in-RAM ring buffer when `hasFullAccess == true`. **AC:** buffer holds last N chars; never written to disk; unit test asserts no persistence path.
- **K3 · Reflect-card UI.** Collapsible SwiftUI card region: breath timer + "This is getting intense — pause for a breath?" + dismiss/snooze. **AC:** shows/hides on signal; non-blocking; a11y-correct (VoiceOver labels).
- **K4 · App Group + Keychain Sharing.** Configure `group.io.aura` across host + keyboard targets; `flutter_secure_storage` with `accessibility: first_unlock`. **AC:** keyboard reads host-app config; secrets shared; no silent-write failures.
- **K5 · Memory hygiene.** Weak/unowned refs to `UIInputViewController`; profile on iPhone 15; **budget <50 MB sustained.** **AC:** no Jetsam kills across 30-min typing session; no growing footprint on keyboard-switch. *(Hurdle H4.)*

---

## Epic 2 — Content classifier (the core IP)
*Design: [`06-classifier-design.md`](06-classifier-design.md). Primary signal = semantic content; length is a contextual modulator.*

- **C1 · Task definition + dataset.** Frame as **escalation / regret-risk** (3-class). Assemble training data (curated, demographically balanced — esp. AAVE). **AC:** documented dataset with licenses; ≥5k labeled examples per class; bias-audit harness defined.
- **C2 · Train small classifier.** FastText or char-CNN (INT8, <30 MB, <5 ms). **AC:** precision ≥0.7 at chosen recall on held-out; subgroup F1 variance within threshold (bias gate).
- **C3 · Bias audit (ship-blocker).** Evaluate across demographics; if AAVE/specific groups trigger disproportionately, debias and re-eval. **AC:** no group triggers >X% more than baseline; results in `notes/bias-audit.md`. *(Hurdle H2.)*
- **C4 · Convert + deploy.** Export to ONNX/LiteRT; load in keyboard process; run on event-trigger (timer/length-threshold, not per-keystroke). **AC:** inference <5 ms on iPhone 15; battery impact within budget (H5).
- **C5 · Escalation score + debounce.** Combine content score with length context → single escalation score; debounce so a sustained pattern (not a single word) triggers. **AC:** user-calibratable sensitivity; one false-nudge per session max in dogfooding.

---

## Epic 3 — Signal emission + IPC
- **S1 · Derived-signal struct.** Output `{score, rule_id, ts, app_bundle_id}` only — **no text fields**, enforced by struct/type. **AC:** compiler-level guarantee no text can leak. *(Privacy posture `pre-flight/03`.)*
- **S2 · IPC to host app.** Write signals to shared App Group container (iOS). **AC:** host app reads signals; keyboard never blocks on it.

---

## Epic 4 — Flutter host app (IoTone template adoption) — NEW
*Use Approach #2 (Partial Integration) from `docs/iotone-flutter-integration-analysis.md`.*
*Follow `docs/iotone-template-usage-guide.md` Phases 1-11.*

- **E1 · Scaffold Flutter host app from IoTone template.** Clone IoTone starter to `app-host/flutter/`; remove BLE/WiFi code; keep state management patterns; rename bundle IDs to `io.aura.apphost`; update iOS `Info.plist` with Full Access + Family Controls descriptions; create `Aura.entitlements` with App Groups + Family Controls; update `pubspec.yaml` (remove BLE/WiFi deps, keep provider/go_router/localization/shared_preferences/permission_handler). **AC:** Flutter app builds and runs; clean codebase with no unused template code; bundle ID correct; entitlements configured.
- **E2 · Core controllers (Aura-specific).** Create `lib/aura/rules_controller.dart`, `lib/aura/bot_controller.dart`, `lib/aura/signal_controller.dart`, `lib/aura/shield_controller.dart`. Each extends `ChangeNotifier`, persists via `SharedPreferences`, exposes Observable state via `notifyListeners()`. **AC:** all controllers persist state; state survives app restart; `notifyListeners()` works; unit tests for each controller.
- **E3 · Navigation and shell.** Adapt `HomeShell` from template: 4 tabs (Insights | Rules | Chat | Settings) via PageView with animated transitions; quick-nav bottom sheet for accessibility. Update `app_router.dart` with routes: `/` (HomeShell), `/onboarding`, `/chat/:conversationId`. **AC:** swipe navigation works; quick-nav bottom sheet works; go_router navigation works; status indicator in app bar ("protection active").
- **E4 · First-run onboarding.** Adapt `FirstRunController` pattern: 7-step onboarding (welcome → install keyboard → Full Access → Screen Time → pick apps → sensitivity → done). Implement `AuraFirstRunIntroScreen` with multi-step flow; include privacy posture + TLE origin story; provide deep link to Settings for Full Access; instrument Full Access enable rate. **AC:** completes in <2 min; Full Access enable rate instrumented; flow respects HIG Privacy (no alert-mirroring).
- **E5 · Native bridging setup.** `AppDelegate.swift` registers App Group (`group.io.aura`); implement Pigeon contracts: `ShieldControlApi` (applyShield, liftShield, getActiveShields) and `SignalApi` (onEscalationSignal); implement `UserDefaults(suiteName:)` validation at startup. **AC:** Pigeon contracts compile; App Groups reads/writes work; validation logs errors; signal emission from Swift keyboard to Flutter host app works.
- **E6 · iOS configuration.** Update `ios/Runner/Info.plist` with `NSFullAccessUsageDescription` and `NSFamilyControlsUsageDescription`; create `ios/Runner/Aura.entitlements` with App Groups (`group.io.aura`) and Family Controls entitlements; configure App Groups in Xcode for both Runner and AuraKeyboard targets. **AC:** app builds with correct entitlements; App Groups configured in both targets; no signing errors.
- **E7 · Localization setup.** Update `lib/l10n/app_en.arb` with Aura-specific strings (welcome, onboarding, settings, claims); generate localizations with `flutter gen-l10n`; add `flutter gen-l10n` to pre-commit hook. **AC:** all Aura strings localized; `flutter gen-l10n` runs successfully; pre-commit hook updated.
- **E8 · Theme + accessibility.** Adapt `ThemeController` from template: font scale slider, reduce motion toggle, high contrast toggle; support 3 theme presets (calm, focus, relax). **AC:** all theme options work; changes persist across restart; reduce motion respected; high contrast works; a11y-correct.
- **E9 · Settings screen.** Adapt `SettingsScreen` from template: add Aura rules sections (threshold, apps, bot message, duration); keep permissions status, diagnostics link, about link. **AC:** all Aura settings configurable; changes reflected in keyboard via App Group on next keystroke; permissions status accurate.
- **E10 · Rules screen.** Create `RulesScreen`: list of rules (enabled/disabled), edit rule (trigger config, apps, duration, bot message), add new rule, import/export rules (for user backup). **AC:** rules CRUD works; changes persist; import/export validates format; rules respected by keyboard.

---

## Epic 5 — MLX + conversational bot (CRITICAL PATH)
*Why critical path: the bot that explains its interventions IS the v1 experience (scope §A-3).*

- **B1 · MLX runtime integration.** Get Phi-4-mini (Q4) running on-device in the host app via MLX. Start with `lib_mlx`; if not production-ready (H3), fall back to (a) native SwiftUI reflection screen using `mlx-swift` directly, or (b) llama.cpp FFI. **AC:** model loads, generates text, runs in a long-lived isolate; benchmarked tokens/sec on iPhone 15; *Decision point: pick the binding by end of this ticket.*
- **B2 · Conversation surface.** SwiftUI chat UI in the host app: user can converse back-and-forth with the bot. **AC:** streaming responses; works offline; no typed-message text fed to the LLM (only the derived signal + user's own goal/rule text).
- **B3 · "Explain why" grounding.** The bot's opening message explains *why* it intervened: references the trigger that fired + the user's pre-configured rule (apps, duration, custom message). **AC:** explanation is accurate to the rule, uses the user's own words where set; copy is 🟢 per claims guide.
- **B4 · Learns over time.** The conversation references past reflections and the user's stated goals (stored as derived signals + user goal text, never raw messages). **AC:** bot recalls a prior reflection in a follow-up; storage honors privacy posture.
- **B5 · Bot-message customization.** User can edit the bot's tone/opening message per rule. **AC:** changes reflected next trigger; no medical/clinical phrasing allowed (claims gate).
- **B6 · LLM input privacy enforcement.** Structurally enforce that LLM input accepts ONLY derived signals + user goal text (no raw text). Add unit tests asserting no text fields in LLM input. **AC:** compiler-level guarantee; unit tests pass; code review checklist enforced.
- **B7 · Context memory management.** Implement LRU cache for conversations (last N reflections). Summarize older reflections into derived signals. Provide "clear all reflections" button. **AC:** memory bounded; retention policy enforced; user can clear data.
- **B8 · Model download-on-first-launch.** Implement robust download for Phi-4-mini Q4 (~2.4 GB): resume support, progress indicator, timeout handling, retry with exponential backoff, storage check. Provide fallback model if download fails. **AC:** download succeeds on good network; handles failures gracefully; user informed of progress; fallback available.

---

## Epic 6 — Screen Time integration (iOS) — gated on entitlement
*Proven feasible by spike-2.*

- **R1 · FamilyControls auth + picker.** `requestAuthorization(for: .individual)`; `FamilyActivityPicker` for pre-selected apps. **AC:** user picks own apps; tokens stored in App Group.
- **R2 · User-customizable shield apply/lift.** `DeviceActivityMonitor` extension applies `ManagedSettingsStore` shield on a trigger, for the **per-rule user-chosen duration** (minutes → capped max; critical apps exempt by default), then auto-lifts. **AC:** shield applies within ~2 s; lifts reliably from background even for long (multi-hour) windows; user can override via Settings.
- **R3 · Custom shield UI.** `ShieldConfiguration` + `ShieldAction` — calm copy, "Open Aura" button. **AC:** matches `docs/claims-language.md` 🟢; non-alarming.

---

## Epic 7 — Notifications + comms
- **N1 · Local + Time Sensitive notifications.** Escalation → notification that links into the bot conversation. **AC:** respects Focus where appropriate; copy is 🟢 per claims guide.
- **N2 · (Optional) Twilio SMS.** Signal-only payload to user's own number (accountability partner is v2). **AC:** unit test rejects free-text payloads; consent flow; Twilio templates approved.

---

## Epic 8 — Hardening + submission readiness
- **Q1 · Privacy enforcement audit.** Grep/code-audit: ring buffer is the only text holder; classifier output struct is text-free; LLM input is derived-signal + user-goal-text only (never buffer contents); crash reporter scrubbed; network egress audit. **AC:** checklist in `pre-flight/03` all green.
- **Q2 · Battery pass.** Event-triggered classifier inference; LLM only on explicit user action (pause); Low Power mode respected; measure daily drain (target <5%). **AC:** `notes/battery-results.md`.
- **Q3 · a11y pass.** VoiceOver; keyboard + host app + bot conversation. **AC:** fully navigable with VoiceOver. *(2026 store mandate.)*
- **Q4 · Internal mock App Review.** Walk the submission: Full Access copy, Screen Time justification, privacy label, claims language (post-lawyer), bot copy review. **AC:** no 🟴/🔴 claims; label matches reality.
- **Q5 · TestFlight beta.** 5–10 users incl. founder, 2 weeks. **AC:** Phase-1 gate criteria met (`03-build-plan-updated.md`).

---

## Phase 1 gate (definition of done)
- [ ] Epic 1 complete (keyboard foundation works)
- [ ] Epic 2 complete (content classifier works)
- [ ] Epic 3 complete (signal emission + IPC works)
- [ ] Epic 4 complete (Flutter host app from IoTone template works)
- [ ] Epic 5 complete (conversational bot explains interventions, runs on-device) — **no longer deferrable**
- [ ] Epic 6 complete (Screen Time shielding works) — or explicitly cut to "nudge+notification+bot only" if entitlement delayed
- [ ] Epic 7 complete (notifications work)
- [ ] Epic 8 complete (hardening + submission readiness)
- [ ] Bias audit passed (C3)
- [ ] Privacy audit passed (Q1) — incl. LLM-input audit
- [ ] 2-week TestFlight beta with acceptable precision in real use
- [ ] Mock review clean
- [ ] Memory stable under Jetsam on iPhone 15 (<50 MB keyboard footprint)
- [ ] Full Access enable rate ≥40% (or redesign and re-test)

---

## Dependency Graph

```
Pre-flight (spikes)
    ↓
E1 (scaffold) → E2 (controllers) → E3 (shell) → E4 (onboarding) → E5 (bridging) → E6 (iOS config)
    ↓
K1-K5 (keyboard) ←→ E5 (bridging via App Groups)
    ↓
C1-C5 (classifier)
    ↓
S1-S2 (signals) ←→ K5 (keyboard) + E5 (bridging)
    ↓
B1 (MLX) → B2 (chat) → B3 (explain why) → B4 (learns) → B5 (customize) → B6 (privacy) → B7 (memory) → B8 (download)
    ↓
R1-R3 (Screen Time) ←→ E5 (bridging via Pigeon)
    ↓
N1-N2 (notifications)
    ↓
Q1-Q5 (hardening + beta)
    ↓
Phase 1 gate
```

---

## Epic 4 Flutter Host App — Detailed Breakdown

### E1: Scaffold Flutter host app from IoTone template

**Steps:**
1. Clone IoTone starter to `app-host/flutter/`
2. Remove `lib/scanner/` directory (BLE/WiFi domain logic)
3. Remove scanner tests: `test/scanner/`
4. Remove scanner-specific screens:
   - `lib/screens/dashboard_screen.dart`
   - `lib/screens/radar_screen.dart`
   - `lib/screens/devices_screen.dart`
   - `lib/screens/device_detail_sheet.dart`
   - `lib/screens/scan_controls.dart`
5. Remove WiFi proxy: `tools/wifi-proxy/`
6. Remove Android (Aura v1 is iOS-only): `android/`
7. Update `pubspec.yaml`:
   - name: `aura_app_host`
   - description: Aura app-host for keyboard configuration
   - version: `0.1.0+1`
   - Remove: `flutter_blue_plus`, `wifi_scan`, `network_info_plus`, `nsd`
   - Keep: `provider`, `go_router`, `flutter_localizations`, `intl`, `shared_preferences`, `permission_handler`
8. Update iOS bundle ID: `io.aura.apphost`
9. Update iOS `Info.plist`:
   - `CFBundleDisplayName`: Aura
   - `NSFullAccessUsageDescription`
   - `NSFamilyControlsUsageDescription`
10. Create `ios/Runner/Aura.entitlements`:
    - App Groups: `group.io.aura`
    - Family Controls: `true`

**Acceptance Criteria:**
- [ ] Flutter app builds: `flutter build ios`
- [ ] Flutter app runs on simulator: `flutter run`
- [ ] No BLE/WiFi code in codebase
- [ ] Bundle ID correct: `io.aura.apphost`
- [ ] Entitlements configured correctly
- [ ] No signing errors

**Estimated effort:** 1 day

---

### E2: Core controllers (Aura-specific)

**Files to create:**

#### `lib/aura/rules_controller.dart`
```dart
// Manages intervention rules
class RulesController extends ChangeNotifier {
  // Rules: {id, triggerConfig, apps, duration, botMessage, enabled}
  // Persistence: SharedPreferences
  // Validation: apps pre-selected, duration capped
}
```

#### `lib/aura/bot_controller.dart`
```dart
// Manages LLM conversation
class BotController extends ChangeNotifier {
  // Conversations: {id, startedAt, messages[], contextSignals[]}
  // MLX/llama.cpp FFI integration
  // References past reflections (stored as derived signals)
}
```

#### `lib/aura/signal_controller.dart`
```dart
// Monitors App Group for keyboard signals
class SignalController extends ChangeNotifier {
  // Escalation events: {score, rule_id, ts, app_bundle_id}
  // Debounce to avoid spam
  // Expose: currentSignal, recentEvents, weeklyTrends
}
```

#### `lib/aura/shield_controller.dart`
```dart
// Manages Screen Time shield state (iOS only)
class ShieldController extends ChangeNotifier {
  // Native bridging via MethodChannel/Pigeon
  // Expose: activeShields[], applyShield(), liftShield()
}
```

**Acceptance Criteria:**
- [ ] All 4 controllers created
- [ ] Each extends `ChangeNotifier`
- [ ] Each persists via `SharedPreferences`
- [ ] `notifyListeners()` works
- [ ] Unit tests for each controller

**Estimated effort:** 2-3 days

---

### E3: Navigation and shell

**Files to adapt:**

#### `lib/app_router.dart`
```dart
final appRouter = GoRouter(
  initialLocation: '/',
  routes: [
    GoRoute(path: '/', builder: (_, __) => const HomeShell()),
    GoRoute(path: '/onboarding', builder: (_, __) => const OnboardingScreen()),
    GoRoute(path: '/chat/:conversationId', builder: (_, __) => ChatScreen()),
  ],
);
```

#### `lib/shell/home_shell.dart`
- Adapt from IoTone template
- 4 tabs: Insights | Rules | Chat | Settings
- PageView with animated transitions
- Quick-nav bottom sheet for accessibility
- Status indicator in app bar ("protection active")

**Acceptance Criteria:**
- [ ] Swipe navigation works
- [ ] Quick-nav bottom sheet works
- [ ] go_router navigation works
- [ ] Status indicator works
- [ ] Reduce motion respected

**Estimated effort:** 1 day

---

### E4: First-run onboarding

**Files to create/adapt:**

#### `lib/screens/onboarding_screen.dart`
- Multi-step flow (7 steps)
- Privacy posture + TLE origin story
- Deep link to Settings for Full Access
- Instrument Full Access enable rate

**Steps:**
1. Welcome + privacy posture
2. Install keyboard
3. Enable Full Access
4. Screen Time Access
5. Pick danger apps
6. Set sensitivity
7. Done → enter app

**Acceptance Criteria:**
- [ ] Flow completes in <2 minutes
- [ ] Full Access enable rate instrumented
- [ ] Respects HIG Privacy (no alert-mirroring)
- [ ] Deep link to Settings works
- [ ] Progress indicator works

**Estimated effort:** 3-4 days

---

### E5: Native bridging setup

**Files to create/adapt:**

#### `ios/Runner/AppDelegate.swift`
- Register App Group (`group.io.aura`)
- Pigeon contracts registration
- UserDefaults(suiteName:) validation

#### Pigeon contracts (generate with `pigeon`)

**`ShieldControlApi`:**
```dart
@FlutterApi()
abstract class ShieldControlApi {
  Future<void> applyShield(ShieldConfig config);
  Future<void> liftShield(String appBundleId);
  Future<List<ActiveShield>> getActiveShields();
}
```

**`SignalApi`:**
```dart
@HostApi()
abstract class SignalApi {
  @TaskQueue(type: TaskQueueType.serialBackground)
  void onEscalationSignal(EscalationSignal signal);
}
```

**Acceptance Criteria:**
- [ ] Pigeon contracts compile
- [ ] App Groups reads/writes work
- [ ] Validation logs errors
- [ ] Signal emission from Swift keyboard to Flutter host app works

**Estimated effort:** 2-3 days

---

### E6: iOS configuration

**Files to update:**

#### `ios/Runner/Info.plist`
```xml
<key>NSFullAccessUsageDescription</key>
<string>Aura needs full access to read your message content and provide regret-risk interventions.</string>

<key>NSFamilyControlsUsageDescription</key>
<string>Aura uses Screen Time to temporarily lock apps when it detects high regret-risk content.</string>
```

#### `ios/Runner/Aura.entitlements`
```xml
<key>com.apple.security.application-groups</key>
<array>
  <string>group.io.aura</string>
</array>

<key>com.apple.security.family-controls</key>
<true/>
```

**In Xcode:**
1. Select Runner target
2. Signing & Capabilities → + Capability
3. Add App Groups: `group.io.aura`
4. Add Family Controls

**Acceptance Criteria:**
- [ ] App builds with correct entitlements
- [ ] App Groups configured in both targets
- [ ] No signing errors
- [ ] Family Controls entitlement present

**Estimated effort:** 1 day

---

### E7: Localization setup

**Files to update:**

#### `lib/l10n/app_en.arb`
- Add Aura-specific strings
- Update all keys

**New strings (examples):**
```json
{
  "auraWelcomeTitle": "Meet Aura",
  "auraWelcomeBody": "Aura is your keyboard companion that helps you avoid messages you might regret.",
  "auraFullAccessTitle": "Full Access Permission",
  "auraFullAccessBody": "To read your messages and provide interventions, Aura needs Full Access permission.",
  "auraScreenTimeTitle": "Screen Time Permission",
  "auraScreenTimeBody": "To temporarily lock apps when intervention is needed, Aura needs Screen Time permission."
}
```

**Steps:**
1. Update ARB files
2. Run `flutter gen-l10n`
3. Add `flutter gen-l10n` to pre-commit hook

**Acceptance Criteria:**
- [ ] All Aura strings localized
- [ ] `flutter gen-l10n` runs successfully
- [ ] Pre-commit hook updated

**Estimated effort:** 1 day

---

### E8: Theme + accessibility

**Files to adapt:**

#### `lib/theme/theme_controller.dart`
- Keep from IoTone template
- Add 3 theme presets (calm, focus, relax)

**Features:**
- Font scale slider (0.8x - 1.6x)
- Reduce motion toggle
- High contrast toggle
- Theme presets

**Acceptance Criteria:**
- [ ] All theme options work
- [ ] Changes persist across restart
- [ ] Reduce motion respected
- [ ] High contrast works
- [ ] a11y-correct

**Estimated effort:** 1 day

---

### E9: Settings screen

**Files to adapt:**

#### `lib/screens/settings_screen.dart`
- Adapt from IoTone template
- Add Aura rules sections
- Keep permissions status, diagnostics link, about link

**Sections:**
- Rules (threshold, apps, bot message, duration)
- Permissions (Full Access, Screen Time)
- Appearance (theme, font scale, reduce motion, high contrast)
- Language
- Diagnostics
- About

**Acceptance Criteria:**
- [ ] All Aura settings configurable
- [ ] Changes reflected in keyboard via App Group on next keystroke
- [ ] Permissions status accurate
- [ ] Diagnostics link works
- [ ] About link works

**Estimated effort:** 2-3 days

---

### E10: Rules screen

**Files to create:**

#### `lib/screens/rules_screen.dart`
- List of rules (enabled/disabled)
- Edit rule (trigger config, apps, duration, bot message)
- Add new rule
- Import/export rules (for user backup)

**Features:**
- Rule list with enable/disable toggles
- Rule editor with form validation
- Rule creation wizard
- Import/export (JSON format)

**Acceptance Criteria:**
- [ ] Rules CRUD works
- [ ] Changes persist
- [ ] Import/export validates format
- [ ] Rules respected by keyboard

**Estimated effort:** 3-4 days

---

## Epic 4 Total Effort Estimate

| Ticket | Effort |
|--------|--------|
| E1 | 1 day |
| E2 | 2-3 days |
| E3 | 1 day |
| E4 | 3-4 days |
| E5 | 2-3 days |
| E6 | 1 day |
| E7 | 1 day |
| E8 | 1 day |
| E9 | 2-3 days |
| E10 | 3-4 days |
| **TOTAL** | **17-22 days (~3-4 weeks)** |

---

## Explicitly NOT in Phase 1 (per `00-v1-scope.md` §B)

Android (Phase 3) · accountability partner (v2) · any deferred use case · cloud text inference (never) · games/emoji · second brand · teen (13–17) access (Phase 5+) · suicide/self-harm detection (only with FDA counsel).

---

## Next Actions

1. **Execute Pre-flight spikes** (spike-1, spike-2, spike-3, spike-4)
2. **Execute IoTone template adoption guide** Phases 1-11
3. **Begin Epic 4** (Flutter host app) in parallel with other epics
4. **Gate P0 decision** — proceed to Phase 1 only if all spikes pass + lawyer confirms wellness + entitlement requested + IoTone integrated

---

**Status:** Ready for execution. Epic 4 (Flutter host app from IoTone template) is now fully defined with 10 tickets and 3-4 week effort estimate.