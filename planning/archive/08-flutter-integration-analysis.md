> **ARCHIVED 2026-07-26.** Retained as the input evidence for open decision OD-2 (Flutter vs SwiftUI host app) in [`planning/03-build-plan.md`](../03-build-plan.md). Kept unchanged as the historical record — do not edit. Original filename: `planning/08-flutter-integration-analysis.md`. Its own §"Open questions" (line ~633) shows the decision was never made.

# Flutter Template Integration Analysis for Aura

**Date:** 2026-07-25
**Purpose:** Every possible way to integrate IoTone's Flutter BLE scanner template into Aura
**Context:** Aura is still in planning phase; this analysis is for planning purposes only

---

## Executive Summary

The Flutter template (`responsive_iot_2026`) provides a well-structured scaffold that aligns well with Aura's Flutter host app needs. **Six integration approaches** are identified, from full adoption to minimal cherry-picking. The recommended approach is **Partial Host App Integration (Approach #2)** — adopt the state management pattern, first-run permission flow, and navigation shell, but replace the BLE/WiFi scanning subsystem with Aura's keyboard signal system.

---

## The Flutter Template — What It Provides

### Core Infrastructure
| Component | Implementation | Relevance to Aura |
|---|---|---|
| **State Management** | Provider (ChangeNotifier pattern) with `MultiProvider` root | ✅ Directly applicable |
| **Navigation** | `go_router` 14.6+ | ✅ Matches v1 needs |
| **Localization** | `flutter_localizations` + ARB files (EN + JA scaffold) | ✅ Internationalization ready |
| **Splash Screen** | `flutter_native_splash` with minimum elapsed gating | ✅ App polish |
| **Theme System** | `ThemeController` with font scale, reduce motion support | ✅ Accessibility critical |
| **Permissions** | `permission_handler` + `PermissionsService` + `FirstRunController` | ✅ Matches H1 onboarding |
| **Persistence** | `shared_preferences` for settings | ✅ Already in scope |

### UI Structure
| Component | Description | Relevance to Aura |
|---|---|---|
| `HomeShell` | Horizontal swipe between 4 tabs (Dashboard/Radar/Devices/Settings) | ✅ Adapt to (Insights/Rules/Chat/Settings) |
| PageView + PageController | Animated transitions between views | ✅ Better than bottom nav for swipe UX |
| Quick-nav bottom sheet | `showModalBottomSheet` for fast access | ✅ Accessibility alternative to swipe |
| ScanStatusIndicator | Always-visible state in app bar | ⚠️ Could repurpose for "Protection Active" |

### Key Packages (pubspec.yaml)
```
provider: ^6.1.2                    # State management
go_router: ^14.6.2                   # Navigation
flutter_blue_plus: ^1.34.5          # BLE scanning (NOT needed)
wifi_scan: ^0.4.1+2                # WiFi scanning (NOT needed)
nsd: ^2.3.1                        # mDNS/Bonjour (NOT needed)
permission_handler: ^11.3.1        # Permissions ✅
shared_preferences: ^2.3.3         # Persistence ✅
intl: ^0.20.2                      # Localization ✅
flutter_localizations              # ✅
```

### Controllers (State Management Pattern)
```
AppState                    # App metadata (version, name)
ThemeController            # Theme, font scale, reduce motion
LocaleController           # Language switching (EN/JA)
FirstRunController         # Onboarding gating
PermissionsService         # Runtime permission handling
ScannerController          # BLE + WiFi fusion (REPLACE with Aura's)
```

---

## Aura's Flutter Host App — What It Needs

From `02-architecture.md` and `07-phase1-tasks.md`:

### Host App Responsibilities
| Capability | Where defined | Template support |
|---|---|---|
| **Onboarding** | H1: Install keyboard → Full Access → Screen Time → pick apps → set sensitivity | ✅ FirstRunController pattern |
| **Rule builder** | User defines triggers, apps, durations, bot messages | ⚠️ New screens needed |
| **Settings** | H2: Threshold, apps, features | ✅ Settings screen pattern exists |
| **Insights** | H3: Weekly derived-signal trends | ⚠️ New dashboard needed |
| **Deep LLM runner** | B1-B5: MLX/Phi-4-mini, conversational bot | ❌ New subsystem needed |
| **IPC with keyboard** | S1-S2: App Group signal exchange | ❌ Platform channels needed |
| **Screen Time integration** | R1-R3: FamilyControls, shields | ❌ Native bridging needed |
| **Notifications** | N1-N2: Time Sensitive, optional Twilio | ⚠️ Package scaffolding exists |

### App Architecture Constraints
| Constraint | Source | Template compatibility |
|---|---|---|
| Flutter host app must talk to **native keyboard** | C1-C8 | ✅ Platform channels work |
| Keyboard ↔ host via **App Group** | 02-architecture §2.5 | ✅ `shared_preferences` works, but needs native bridge |
| Deep LLM runs on-device (MLX/llama.cpp) | B1, 04-risk-register H3 | ❌ Requires FFI/native integration (not in template) |
| Screen Time requires **entitlement + native** | R1-R3, pre-flight | ❌ Requires Swift bridging |
| No raw text ever leaves device | 02-architecture §3, Privacy posture | ✅ Template doesn't violate this |

---

## Integration Approaches

### Approach 1: FULL HOST APP REPLACEMENT

**What it is:**
- Replace the minimal native host app entirely with the Flutter template
- Adopt ALL template components, then replace BLE/WiFi with Aura subsystems
- This is the "start from their scaffold, overwrite what we don't need" approach

**What to adopt from template:**
- ✅ `main.dart` structure (MultiProvider, splash gating, locale/theme integration)
- ✅ `HomeShell` swipe navigation (relabel tabs for Aura)
- ✅ `FirstRunController` + `FirstRunIntroScreen` (repurpose for onboarding)
- ✅ `ThemeController` (accessibility features)
- ✅ `PermissionsService` (for Full Access + Screen Time)
- ✅ Localization scaffold (ARB files, `AppLocalizations` class)
- ✅ Package infrastructure (pubspec.yaml, analysis_options.yaml)
- ✅ CI/CD patterns (`.github/` if any)

**What to REMOVE from template:**
- ❌ All BLE scanning (`BleScanner`, `FlutterBlueScanner`, `flutter_blue_plus`)
- ❌ All WiFi scanning (`WifiSource`, `wifi_scan`, `nsd`)
- ❌ Radar screen (visualizes devices/APs)
- ❌ Device detail sheet (GATT connection)
- ❌ Diagnostics (BLE-specific logs)
- ❌ `ScannerController` (replace with `AuraSignalController`)

**What to BUILD for Aura:**
- 🔹 `AuraSignalController` — manages keyboard signals (from App Group), escalation state
- 🔹 `RulesController` — user's rules (triggers, apps, durations, bot messages)
- 🔹 `BotController` — manages MLX/LLM conversation, persistence of reflections
- 🔹 `ShieldController` — manages Screen Time shield state (iOS native bridging)
- 🔹 Screen wiring:
  - **Insights tab** (replaces Dashboard) — signal trends, weekly summaries
  - **Rules tab** (replaces Radar) — rule builder UI
  - **Chat tab** (replaces Devices) — bot conversation interface
  - **Settings tab** (keep) — threshold, permissions, data export
- 🔹 Native bridging:
  - `ios/Runner/AppDelegate.swift` — register App Group, setup Screen Time
  - `ios/Classes/AuraFlutterChannel.swift` — Pigeon contracts
  - Keyboard ↔ host IPC via `UserDefaults(suiteName:)` (already in code)
- 🔹 Deep LLM integration:
  - MLX Swift package or llama.cpp FFI
  - Dart isolate with FFI bindings
  - Model download-on-first-launch flow

**Pros:**
- Fast start — most scaffolding already done
- Proven patterns for permissions, first-run, theme, localization
- Clean separation of concerns (controllers pattern)
- Accessibility features built-in

**Cons:**
- Still need to rip out 40-50% of the template (BLE/WiFi)
- Template's app structure may not perfectly fit Aura's flow
- Risk of "template debt" if we keep things we don't understand

**Effort estimate:** 4–5 days to integrate, 2–3 weeks to adapt fully

---

### Approach 2: PARTIAL HOST APP INTEGRATION (RECOMMENDED)

**What it is:**
- Adopt the **patterns** from the template, not the code
- Build the Flutter host app from scratch but use template as a reference implementation
- Cherry-pick the most valuable pieces

**What to adopt (patterns only):**
- ✅ **Provider tree structure:** `MultiProvider` with controllers
- ✅ **Controller pattern:** Each subsystem has a `ChangeNotifier` controller
- ✅ **First-run gating pattern:** `FirstRunController` with `.load()` → `.done`
- ✅ **Permission abstraction:** `PermissionsService` interface + platform impl
- ✅ **HomeShell swipe navigation:** Adapt the PageView + indicator pattern
- ✅ **Theme controller pattern:** Font scale, reduce motion, theme loading
- ✅ **Localization scaffold:** ARB files, code generation, `AppLocalizations`
- ✅ **Splash screen minimum-elapsed gating:** 1.8s before showing first screen

**What to build from scratch:**
- 🔹 Aura-specific controllers (no copying template code)
- 🔹 Aura-specific screens (insights, rules, chat, settings)
- 🔹 Native bridging for Screen Time and MLX (template doesn't have this)
- 🔹 LLM conversation UI (template has no chat interface)

**Pros:**
- No BLE/WiFi code to rip out
- Full understanding of every line of code
- Can adapt patterns to Aura's specific needs
- Less "template debt" risk

**Cons:**
- Slower start — more code to write from scratch
- Need to be careful with Provider wiring (template shows working pattern)
- Accessibility implementation needs to be built (but template is reference)

**Effort estimate:** 1 week to scaffold, 3–4 weeks to build full host app

---

### Approach 3: CONTROLLER PATTERN ADOPTION ONLY

**What it is:**
- Keep the native host app minimal (maybe even Swift-only)
- Use Flutter ONLY for the user-facing UI
- Adopt ONLY the controller pattern for Flutter state management

**What to adopt:**
- ✅ `AppState` (or skip — it's just app metadata)
- ✅ Controller pattern: `AuraSignalController`, `RulesController`, `BotController`
- ✅ Provider tree at Flutter root

**What to build:**
- 🔹 All Flutter UI from scratch
- 🔹 Native host app handles:
  - App Group setup
  - Screen Time integration
  - MLX/LLM (in Swift directly)
  - Background tasks
- 🔹 Flutter is just a "view layer" with controllers for state

**Pros:**
- Clean separation: native does the work, Flutter just renders UI
- Less Flutter code overall
- Screen Time and MLX stay in native (their natural home)

**Cons:**
- More native code to write (Swift for host app)
- MLX in Swift + chat UI in Flutter = more context switching
- Duplicate state management (native + Flutter controllers)
- Template is less useful (only controller pattern to learn)

**Effort estimate:** 2–3 weeks for native host, 2–3 weeks for Flutter UI

---

### Approach 4: FIRST-RUN FLOW ADOPTION ONLY

**What it is:**
- Use the template's `FirstRunController` and `FirstRunIntroScreen` as the basis for Aura's onboarding
- Build everything else from scratch

**What to adopt:**
- ✅ `FirstRunController` pattern: `.load()`, `.loaded`, `.done` gating
- ✅ `FirstRunIntroScreen` slide-based onboarding
- ✅ `PermissionsService` abstraction for Full Access + Screen Time

**What to build:**
- 🔹 Adapt onboarding content to Aura's flow:
  - Install keyboard
  - Enable Full Access (with privacy posture)
  - Enable Screen Time Access
  - Pick danger apps (FamilyActivityPicker → native)
  - Set sensitivity slider
  - Write first rule (trigger + apps + duration + bot message)
- 🔹 **New:** User self-understanding questions flow (the termdraw flow user mentioned)

**Pros:**
- First-run is a critical path; getting it right early saves time
- Template handles permission complexity well
- Can iterate on onboarding independently

**Cons:**
- First-run depends on other subsystems (rules, Screen Time) being ready
- Need to adapt the template's UX to Aura's multi-step flow
- Template's first-run is simple; Aura's is complex

**Effort estimate:** 1 week to adapt, 3–4 weeks total for onboarding flow

---

### Approach 5: MINIMAL INFRASTRUCTURE CHERRY-PICK

**What it is:**
- Use the template ONLY for infrastructure scaffolding, not code
- Adopt: folder structure, build config, CI patterns

**What to adopt:**
- ✅ `pubspec.yaml` structure (dependency groups, l10n config)
- ✅ `analysis_options.yaml` (linting rules)
- ✅ Folder structure (`lib/screens/`, `lib/shell/`, `lib/perms/`, `lib/theme/`)
- ✅ Localization config (`l10n.yaml`, ARB files)
- ✅ CI/CD patterns (`.github/workflows/` if any)
- ✅ Hooks (`.githooks/`)

**What to build:**
- 🔹 ALL app code from scratch

**Pros:**
- Clean project structure from day one
- Good linting and CI habits
- Localization ready without effort
- Zero template code debt

**Cons:**
- Still need to build everything
- Less useful than other approaches
- Might as well use `flutter create` for scaffolding

**Effort estimate:** 2 days for setup, 4–6 weeks for full host app

---

### Approach 6: TEMPLATE AS REFERENCE ONLY

**What it is:**
- Don't adopt any code from the template
- Use it as a learning resource and reference implementation
- Build Aura's Flutter host app completely independently

**What to reference:**
- 📖 How to structure controllers
- 📖 Provider tree wiring
- 📖 Splash screen gating
- 📖 First-run permission handling
- 📖 Localization setup
- 📖 Theme controller pattern
- 📖 Navigation with go_router

**What to build:**
- 🔹 EVERYTHING from scratch, using template as guide

**Pros:**
- No template constraints or assumptions
- Full understanding of all code
- Can optimize for Aura's specific needs
- No risk of carrying template-specific patterns

**Cons:**
- Slowest approach
- More room for mistakes (no reference implementation)
- Need to re-learn patterns template already solved

**Effort estimate:** 5–6 weeks for full host app

---

## Recommended Approach: #2 (PARTIAL HOST APP INTEGRATION)

### Rationale

1. **Template's patterns align with Aura's needs:**
   - Provider state management ✅
   - First-run permission gating ✅
   - Theme/accessibility support ✅
   - Localization scaffold ✅

2. **Template's domain is wrong for Aura:**
   - BLE/WiFi scanning → Keyboard signal detection
   - Device detail → Rules builder
   - Radar → Insights dashboard
   - Diagnostics → Shield state viewer

3. **Adopting patterns, not code, gives:**
   - Clean codebase (no unused template code)
   - Ability to adapt patterns to Aura's specific needs
   - Full understanding of every component

### Implementation Plan for Approach #2

#### Step 1: Scaffold the Flutter host app (Day 1-2)
```bash
cd /home/jasper/projects/aura/app-host
flutter create --org com.jasper --platforms ios,android host
cd host
# Copy useful patterns from template as reference
```

**Files to create:**
```
lib/
├── main.dart                      # MultiProvider root
├── app_router.dart                # go_router config
├── l10n/
│   ├── locale_controller.dart    # From template pattern
│   └── *.arb                     # Localization files
├── theme/
│   ├── theme_controller.dart     # From template pattern
│   └── tokens.dart               # Design tokens
├── perms/
│   ├── permissions_service.dart  # From template pattern
│   └── first_run_controller.dart # From template pattern
├── screens/
│   ├── onboarding_screen.dart    # First-run flow
│   ├── insights_screen.dart      # Dashboard equivalent
│   ├── rules_screen.dart         # Rule builder
│   ├── chat_screen.dart          # Bot conversation
│   └── settings_screen.dart      # Settings
├── controllers/
│   ├── signal_controller.dart    # NEW: Aura keyboard signals
│   ├── rules_controller.dart     # NEW: User rules
│   ├── bot_controller.dart       # NEW: LLM conversation
│   └── shield_controller.dart    # NEW: Screen Time state
└── shell/
    └── home_shell.dart           # Adapted from template
```

#### Step 2: Core controllers (Week 1)

**SignalController** (replaces template's `ScannerController`):
```dart
// Monitors App Group for keyboard signals
// - Escalation events: {score, rule_id, ts, app_bundle_id}
// - Debounce to avoid spam
// - Expose: currentSignal, recentEvents, weeklyTrends
```

**RulesController**:
```dart
// Manages user's rules
// - Rules: {id, triggerConfig, apps, duration, botMessage, enabled}
// - Persistence: shared_preferences
// - Validation: apps pre-selected, duration capped, no medical claims
```

**BotController**:
```dart
// Manages LLM conversation
// - Conversations: {id, startedAt, messages[], contextSignals[]}
// - MLX/llama.cpp FFI integration
// - References past reflections (stored as derived signals)
```

**ShieldController**:
```dart
// Manages Screen Time shield state (iOS only)
// - Native bridging via MethodChannel/Pigeon
// - Expose: activeShields[], applyShield(), liftShield()
```

#### Step 3: Navigation and shell (Week 2)

**Adapt `HomeShell` from template:**
- 4 tabs: Insights | Rules | Chat | Settings
- PageView with animated transitions
- Swipe navigation + quick-nav bottom sheet
- Status indicator in app bar (replace "scan status" with "protection active")

**go_router config:**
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

#### Step 4: First-run onboarding (Week 3-4)

**Adapt `FirstRunController` pattern:**
```dart
class FirstRunController extends ChangeNotifier {
  bool loaded = false;
  bool done = false;
  int step = 0;

  // Steps: 0=welcome, 1=keyboard, 2=fullAccess, 3=screenTime,
  //         4=apps, 5=sensitivity, 6=firstRule, 7=done

  Future<void> load() async {
    // Check if onboarding completed
    final prefs = await SharedPreferences.getInstance();
    done = prefs.getBool('onboarding_done') ?? false;
    loaded = true;
    notifyListeners();
  }

  Future<void> complete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('onboarding_done', true);
    done = true;
    notifyListeners();
  }
}
```

**Onboarding screens:**
1. Welcome + privacy posture (TLE origin story)
2. Install keyboard (instructions + deep link to Settings)
3. Enable Full Access (explain why + privacy reassurance)
4. Screen Time Access (entitlement gating)
5. Pick danger apps (FamilyActivityPicker native bridge)
6. Set sensitivity slider (classifier threshold)
7. Create first rule (trigger + apps + duration + bot message)
8. Done → enter app

**User self-understanding questions flow** (to be designed by user via termdraw):
- Where in onboarding? Likely between step 1 and step 2, or as a separate "get to know you" phase
- What questions? (User will design)
- Where stored? `shared_preferences` or local SQLite
- How used? To personalize bot messages, default rules, suggested triggers

#### Step 5: Screen building (Week 5-6)

**InsightsScreen** (Dashboard equivalent):
- Weekly escalation count
- Time-of-day heat map
- App-specific patterns (which apps trigger most)
- Reflection trends (how often user pauses and reflects)
- No raw text ever shown

**RulesScreen** (Rule builder):
- List of rules (enabled/disabled)
- Edit rule: trigger config, apps, duration, bot message
- Add new rule
- Import/export rules (for user backup)

**ChatScreen** (Bot conversation):
- Chat UI: messages from bot (left) and user (right)
- Bot's opening message explains WHY it intervened
- References past reflections and user goals
- Streaming responses (if MLX supports)
- Context: shows current rule that triggered

**SettingsScreen**:
- Classifier sensitivity slider
- Enable/disable features
- Permissions status
- Data export/delete
- Privacy policy
- About

#### Step 6: Native bridging (Week 7-8)

**iOS AppDelegate setup:**
```swift
// Register App Group
// Setup FamilyControls entitlement
// Register DeviceActivityMonitor extension
// Initialize ManagedSettingsStore
// Handle incoming notifications → open chat screen
```

**Pigeon contracts (type-safe Flutter↔native):**
```dart
// Signal reception from keyboard
@HostApi()
abstract class AuraHostApi {
  @TaskQueue(type: TaskQueueType.serialBackground)
  void onEscalationSignal(EscalationSignal signal);
}

// Screen Time shield control
@FlutterApi()
abstract class ShieldControlApi {
  Future<void> applyShield(ShieldConfig config);
  Future<void> liftShield(String appBundleId);
  Future<List<ActiveShield>> getActiveShields();
}
```

**App Group integration:**
```dart
// Read signals from keyboard
final appGroup = UserDefaults(suiteName: 'group.com.jasper.aura');
final signalJson = appGroup.string(forKey: 'latest_signal') ?? '{}';
final signal = EscalationSignal.fromJson(jsonDecode(signalJson));
```

#### Step 7: LLM integration (Week 9-10)

**MLX Swift package:**
- Add MLX to iOS project via SwiftPM
- Create native Swift controller to load Phi-4-mini Q4
- Expose via Pigeon/MethodChannel

**llama.cpp FFI (fallback):**
- `dart:ffi` bindings to llama.cpp
- Long-lived Dart isolate for model
- Model download-on-first-launch

**Bot conversation flow:**
1. Keyboard emits signal to host app
2. User opens host app (or notification taps)
3. BotController loads conversation (new or resume)
4. Bot generates opening message (references rule + user goals)
5. User responds
6. Bot responds (streaming, references past reflections)
7. Store as derived signal + conversation summary

#### Step 8: Testing and polish (Week 11-12)

- Unit tests for controllers
- Integration tests for keyboard ↔ host IPC
- Accessibility audit (VoiceOver)
- Privacy audit (no raw text leaks)
- Battery testing
- Mock App Review

---

## Comparison Table

| Approach | Time to build | Code debt | Risk | Recommended? |
|---|---|---|---|---|
| 1: Full replacement | 4-5 days scaffold, 2-3 weeks adapt | Medium (BLE/WiFi cleanup) | Medium | ✅ If time-pressed |
| 2: Partial integration | 1 week scaffold, 3-4 weeks build | Low | Low | ✅✅ **RECOMMENDED** |
| 3: Controllers only | 2-3 weeks native + 2-3 weeks UI | Low | Medium | ⚠️ Native-heavy |
| 4: First-run only | 1 week adapt, 3-4 weeks total | Low | Low | ⚠️ Too narrow |
| 5: Infra cherry-pick | 2 days scaffold, 4-6 weeks build | None | Medium | ⚠️ Overkill |
| 6: Reference only | 5-6 weeks build | None | Highest | ❌ Too slow |

---

## Decision Factors

### When to choose Approach #1 (Full replacement):
- You need to ship very quickly (under 4 weeks for host app)
- You're comfortable doing a big "rip and replace" early
- You value fast start over clean code

### When to choose Approach #2 (Partial integration):
- You have 4-6 weeks for the host app
- You want a clean codebase with no unused code
- You want full understanding of every component
- **You want to adapt patterns to Aura's specific needs**

### When to choose Approach #3 (Controllers only):
- You want most logic in native (Swift)
- Flutter is just a view layer
- You're already comfortable with Swift for MLX/Screen Time

### When to choose Approach #4 (First-run only):
- Onboarding is your biggest concern
- Everything else is already decided
- You want to iterate on onboarding independently

### When to choose Approach #5 (Infra cherry-pick):
- You want good project hygiene (linting, CI, localization)
- You don't need any template code patterns
- You're building a very different kind of app

### When to choose Approach #6 (Reference only):
- You have time (6+ weeks for host app)
- You want total control
- You're comfortable building everything from scratch

---

## Open Questions for Founder

1. **Timeline pressure:** Do you need the host app built in <4 weeks, or do you have 4-6 weeks?

2. **Native vs Flutter split:** Do you want MLX/Screen Time in native (Swift) and Flutter just for UI, or do you want Flutter to orchestrate everything?

3. **First-run complexity:** Should the user self-understanding questions be:
   - A separate phase before the rest of onboarding?
   - Integrated into the onboarding flow?
   - Optional vs mandatory?

4. **Localization priority:** Do you need multi-language support from day 1, or can EN-only ship first?

5. **Accessibility priority:** How critical is VoiceOver/reduce motion/font scale for v1?

---

## Next Steps

1. **Founder confirms approach:** Which integration path? (#2 recommended)
2. **Founder provides termdraw onboarding flow:** User self-understanding questions
3. **Update `07-phase1-tasks.md`:** Add Flutter host app tickets (Epic 4 needs expansion)
4. **Update `02-architecture.md`:** Add Flutter host app details to §2.2
5. **Create planning doc:** `08-flutter-host-app-design.md` (if Approach #2 chosen)
6. **Begin Phase 1 host app work:** Once pre-flight gates pass

---

**Status:** Planning phase. No code changes yet.
**Next action:** Awaiting founder confirmation on integration approach.