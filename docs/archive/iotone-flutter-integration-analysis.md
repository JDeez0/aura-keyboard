> # ⛔ SUPERSEDED — 2026-07-26
>
> **Do not use anything in this file to plan or build Aura's host app.**
> This document analyzed the IoTone Flutter starter as scaffolding for Aura's **host / config app**,
> on the assumption that the host app would be built in Flutter. That app was never built. The host
> app that actually ships is **100% native** — SwiftUI on iOS (`app-host/ios/AuraHost/`), Kotlin +
> Jetpack Compose on Android (`android/app/`) — with no shared UI codebase between platforms and no
> Flutter dependency anywhere in the repo.
>
> **Decision reference:** OD-2 / [GitHub issue #36](https://github.com/JDeez0/aura-keyboard/issues/36).
> See `planning/02-architecture.md` §2.2 and `planning/05-stack.md` §"Host / config app" for the
> current, correct architecture.
>
> **Kept only for historical reference** — e.g. to see what was considered and why a Flutter
> scaffold once looked attractive. Nothing below should be treated as current.

# IoTone Flutter Starter — Integration Analysis for Aura Build

**Repository:** `IoTone/flutter-responsive-mobile-app-starter-iotj` (local: `/home/jasper/flutter-iot-starter`)

**Analyzed:** July 25, 2026

---

## Executive Summary

The IoTone Flutter starter provides a production-ready scaffolding that can accelerate Aura's app-host development. It delivers battle-tested patterns for:

- Permission management and first-run onboarding
- Settings persistence and user preferences
- Multi-language localization (EN + JA)
- Theme customization with accessibility features
- Clean architecture with testable controllers
- iOS/Android configuration with Info.plist entitlements

**However, significant concerns exist** around using Flutter for an iOS keyboard extension, memory constraints, and the architectural mismatch between the starter's BLE/WiFi scanner focus and Aura's on-device ML + keyboard intervention needs.

---

## How IoTone Flutter Starter Will Be Used in Aura Build

### 1. App-Host Scaffolding

**Use Case:** Aura needs a main app (app-host) for:
- Initial onboarding with the "orb of lightning" conversational UI
- Settings configuration (rules, durations, apps to lock)
- Training data collection and user preferences
- Keyboard extension lifecycle management

**IoTone Starter Value:** Provides a complete, working Flutter app with:
- `MultiProvider` state management setup
- `go_router` navigation
- Material theme with token-based customization
- First-run onboarding flow ( Aura can adapt for its onboarding)
- Settings screen with persistence

**Direct Mapping:**

| Aura Need | IoTone Component | Adaptation Required |
|-----------|------------------|---------------------|
| Onboarding UI (orb + 3D platform) | `FirstRunIntroScreen` | Yes — replace permission rationale with conversational flow |
| Settings (rules, apps, durations) | `SettingsScreen` | Yes — add Aura-specific sections |
| Theme customization (accessibility) | `ThemeController` | Minimal — already supports reduce motion, high contrast, font scaling |
| Language support | `LocaleController` + ARB files | Minimal — add Aura-specific strings |
| Permission handling | `PermissionsService` | Yes — replace BLE/Location with Full Access + Screen Time (Family Controls) |

### 2. Permission & Onboarding Patterns

**IoTone Implementation:**

```dart
// First-run flow with permission rationale
class FirstRunIntroScreen extends StatelessWidget {
  Future<void> grant() async {
    final PermissionsService p = context.read<PermissionsService>();
    await p.requestBle();
    await p.requestLocation();
    await fr.markDone();
  }
}
```

**Aura Adaptation:** Replace BLE/Location with:
- **Full Access** permission for keyboard extension
- **Screen Time / Family Controls** entitlement for app lockout
- Conversational UI (orb prompting user) vs. static permission list

### 3. Settings Persistence

**IoTone Implementation:**

```dart
// Theme controller loads/saves preferences
class ThemeController extends ChangeNotifier {
  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    _preset = AppThemePreset.values[prefs.getInt('theme_preset') ?? 0];
    // ...
  }

  Future<void> setPreset(AppThemePreset v) async {
    _preset = v;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('theme_preset', v.index);
    notifyListeners();
  }
}
```

**Aura Adaptation:** Add controllers for:
- `RulesController` — trigger rules, thresholds, apps to lock
- `BotMessageController` — custom intervention messages
- `OnboardingProgressController` — track user's onboarding completion state

### 4. Localization Infrastructure

**IoTone Implementation:**

- `lib/l10n/` directory with ARB files
- `flutter_localizations` + `AppLocalizations.delegate`
- English + Japanese support

**Aura Adaptation:** Keep infrastructure, add:
- Aura-specific onboarding strings
- Conversational bot messages
- Settings labels for regret-risk scoring, app lockout, etc.

### 5. Theme & Accessibility

**IoTone Implementation:**

```dart
// Token-based dark theme with presets
class AppThemePreset { ... }
class ThemeController {
  bool reduceMotion;
  bool highContrast;
  double fontScale;
  // Persists to SharedPreferences
}
```

**Aura Adaptation:** Minimal changes — already supports:
- Reduce motion (important for 3D platform animations)
- High contrast (accessibility)
- Font scaling

Aura may want to add a "calm mode" preset for lower visual stimulation.

### 6. iOS Configuration (Info.plist)

**IoTone Implementation:**

```xml
<!-- Bluetooth permissions -->
<key>NSBluetoothAlwaysUsageDescription</key>
<string>This app uses Bluetooth to scan for and connect to nearby devices.</string>

<!-- Location (required for BLE scanning on iOS) -->
<key>NSLocationWhenInUseUsageDescription</key>
<string>This app uses your location to identify the connected WiFi network and to scan for nearby devices.</string>

<!-- Local network + Bonjour for WiFi proxy -->
<key>NSLocalNetworkUsageDescription</key>
<string>This app discovers a WiFi relay proxy on your local network to show nearby WiFi networks.</string>
```

**Aura Adaptation:** Replace with:

```xml
<!-- Full Access for keyboard extension -->
<key>NSFullAccessUsageDescription</key>
<string>Aura needs full access to read your message content and provide regret-risk interventions.</string>

<!-- Screen Time / Family Controls for app lockout -->
<!-- Requires Family Controls entitlement in .entitlements file -->
<key>NSFamilyControlsUsageDescription</key>
<string>Aura uses Screen Time to temporarily lock apps when it detects high regret-risk content.</string>
```

---

## Critical Concerns & Architectural Mismatches

### 1. iOS Keyboard Extension + Flutter = **HIGH RISK**

**Concern:** IoTone starter is a standard Flutter app. Aura needs a **Flutter app + iOS keyboard extension** where the keyboard does on-device ML classification.

**Knowledge Store Finding:**

> "To render Flutter content within an extension (e.g., a keyboard), you typically use a `FlutterViewController`. Key concerns identified include memory constraints—iOS app extensions have limited memory, and running a Flutter view in an extension on a physical device in debug mode may run out of memory."

**Implications:**

| Issue | Impact | Mitigation |
|-------|--------|------------|
| Memory constraints in extensions | Flutter runtime + ML model may exceed iOS extension memory limits (~50MB in practice) | Use native Swift for keyboard; keep Flutter in app-host only |
| Debug mode crashes | Flutter view in extension crashes in debug on physical devices | Test in release builds only; use native Swift for keyboard |
| `FlutterViewController` complexity | Significant native bridge code required | Consider pure Swift keyboard extension, communicate with Flutter app via UserDefaults or App Groups |

**Recommendation:** **Do NOT use Flutter for the keyboard extension itself.** Use the IoTone starter for the app-host only, and implement the keyboard in pure Swift (as currently scaffolded in `app-host/keyboards/ios/`).

### 2. Scanner Architecture Mismatch

**Concern:** IoTone starter is architected around a `ScannerController` that fuses BLE + WiFi scanning. Aura needs a content classifier that scores message regret-risk.

**IoTone Architecture:**

```dart
class ScannerController extends ChangeNotifier {
  final BleScanner _ble;
  WifiSource _wifi;

  // Fuses BLE + WiFi into observable surface
  List<ScannedDevice> get devices { ... }
  List<ScannedAccessPoint> get accessPoints { ... }
}
```

**Aura Needs:**

```dart
class AuraClassifierController extends ChangeNotifier {
  final OnDeviceClassifier _classifier;

  // Scores message regret-risk
  RegretScore score(String text) { ... }

  // Manages intervention rules
  bool shouldIntervene(RegretScore score) { ... }

  // Triggers app lockout
  Future<void> lockApps(Set<String> appIds, Duration duration) { ... }
}
```

**Recommendation:** Keep the **pattern** (injectable sources, testable controller, Provider state management) but **replace the domain logic** with Aura's classifier + rules engine. The architecture is solid; adapt, don't copy-paste.

### 3. Onboarding UI Mismatch

**Concern:** IoTone's `FirstRunIntroScreen` is a static permission rationale list. Aura needs a conversational, multi-step onboarding with an orb icon and 3D platform visuals.

**IoTone UI:**

```dart
// Static permission list with bullet points
_Bullet(icon: Icons.bluetooth, text: l.firstRunPermBle, cs: cs),
_Bullet(icon: Icons.location_on_outlined, text: l.firstRunPermLocation, cs: cs),
```

**Aura UI Requirement:**

- 3D platform with faint curved lines (background)
- Orb of lightning icon (center, projects dialogue)
- Floating dialogue panel with multi-choice options
- Conversational, multi-step flow

**Recommendation:** Keep the `FirstRunController` pattern (tracks completion), but **completely replace** the UI implementation. Consider a custom Flutter widget using `CustomPaint` for the 3D lines and `Transform` for the floating panel effect.

### 4. Missing App Extension Configuration

**Concern:** IoTone starter has no app extension scaffolding. Aura needs a keyboard extension target in Xcode.

**IoTone Structure:**

```
ios/
  Runner/
    Info.plist          <-- Main app only
  Runner.xcodeproj/     <-- Single target
```

**Aura Required Structure:**

```
ios/
  Runner/
    Info.plist          <-- Main app
  AuraKeyboard/
    Info.plist          <-- Keyboard extension
  Runner.xcodeproj/
    AuraKeyboard.xcodeproj/  <-- Separate target
```

**Recommendation:** Manually add the keyboard extension target in Xcode following Apple's "Creating a Custom Keyboard" guide. Do NOT expect the IoTone starter to provide this.

### 5. No ML/On-Device Inference Infrastructure

**Concern:** IoTone starter has no ML, no on-device inference, no model loading. Aura needs to run a Naive Bayes classifier on-device.

**IoTone ML Support:** None.

**Aura ML Needs:**

```dart
// Load model from bundle
final classifier = OnDeviceClassifier.fromBundle('nb_v0.json');

// Score in real-time
final score = classifier.score(userTypedText);

// Decision logic
if (score.risk > userThreshold && userEnabledInterventions) {
  triggerIntervention();
}
```

**Recommendation:** Implement classifier in Swift for the keyboard extension (faster, lower memory). Communicate scores to Flutter app-host via App Groups shared container if needed for analytics/training.

---

## Package Dependencies Analysis

### IoTone Packages in `pubspec.yaml`:

| Package | Purpose | Aura Use Case? |
|---------|---------|----------------|
| `provider: ^6.1.2` | State management | **Yes** — keep for Aura controllers |
| `go_router: ^14.6.2` | Navigation | **Yes** — keep for app-host screens |
| `flutter_localizations` + `intl` | Localization | **Yes** — keep for EN + JA support |
| `shared_preferences: ^2.3.3` | Settings persistence | **Yes** — keep for rules, bot messages |
| `package_info_plus` | App metadata | **Maybe** — useful for version checks |
| `device_info_plus` | Device info | **No** — not needed for v1 |
| `flutter_blue_plus: ^1.34.5` | BLE scanning | **No** — remove |
| `permission_handler: ^11.3.1` | Permissions | **Yes** — adapt for Full Access + Family Controls |
| `wifi_scan: ^0.4.1+2` | WiFi scanning (Android) | **No** — remove |
| `network_info_plus: ^6.1.1` | WiFi info (iOS) | **No** — remove |
| `nsd: ^2.3.1` | mDNS discovery | **No** — remove |

**Recommendation:** Remove BLE/WiFi packages to reduce bloat. Keep state management, navigation, localization, and persistence packages.

---

## Memory & Performance Concerns

### iOS App Extension Memory Limits

**Concern:** iOS app extensions (including keyboards) have strict memory limits. Running Flutter + ML model may exceed them.

**Knowledge Store Finding:**

> "iOS app extensions have limited memory, and running a Flutter view in an extension on a physical device in debug mode may run out of memory."

**Practical Limits:**
- iOS app extensions: ~50MB typical limit (varies by device)
- Flutter runtime: ~20-30MB base overhead
- On-device ML model (NB v0): Small (~1-2MB), but could grow

**Recommendation:** **Do not use Flutter in the keyboard extension.** Implement the keyboard in pure Swift to minimize memory footprint. Use Flutter only for the app-host.

### On-Device Inference Latency

**Concern:** Real-time regret-risk scoring as user types must be fast (<50ms per keystroke to avoid lag).

**IoTone Pattern:** Not applicable (scanner is event-based, not real-time).

**Aura Considerations:**
- Naive Bayes classification: Fast enough (~1-5ms)
- If using larger models (e.g., CoreML): May need debouncing/async scoring

**Recommendation:** Implement NB classifier in Swift for maximum speed. Add a "debounce" mechanism: score after user stops typing for 200ms, not on every keystroke.

---

## Security & Privacy Concerns

### 1. Full Access Permission

**Concern:** Aura requires "Full Access" permission for the keyboard to read message content. This is a high-trust permission; users may be hesitant.

**IoTone Starter:** No equivalent (BLE/Location are lower-trust).

**Mitigation:**
- Emphasize on-device-only processing in onboarding
- Show clear, honest privacy messaging
- Allow users to review/limit what apps can be locked
- Consider transparency features (e.g., "What I've Seen" dashboard)

### 2. Screen Time / Family Controls Entitlement

**Concern:** App lockout requires the **Family Controls** entitlement, which requires Apple approval and is restricted to "wellness" use cases.

**IoTone Starter:** No entitlement scaffolding.

**Mitigation:** Already documented in `planning/04-risk-register.md`. Work with FDA lawyer early to ensure compliance with wellness-only positioning.

### 3. App Groups for Data Sharing

**Concern:** If the Swift keyboard extension needs to share data with the Flutter app-host (e.g., training data, analytics), use App Groups.

**IoTone Starter:** No App Groups configuration.

**Implementation:**

1. Enable App Groups in both targets (Runner + AuraKeyboard)
2. Share data via `NSUserDefaults(suiteName: "group.io.aura")` or shared container

---

## Recommended Integration Strategy

### Phase 1: App-Host Setup (Use IoTone Starter)

1. **Clone IoTone starter** into `app-host/flutter/`
2. **Remove BLE/WiFi packages** from `pubspec.yaml`
3. **Adapt onboarding flow:**
   - Keep `FirstRunController` pattern
   - Replace `FirstRunIntroScreen` with Aura's conversational UI
   - Add steps for Full Access + Family Controls permissions
4. **Build Aura-specific controllers:**
   - `RulesController` (apps, durations, thresholds)
   - `BotMessageController` (intervention messages)
   - `ClassifierTrainingController` (collect training data)
5. **Adapt settings screen:**
   - Replace scanner settings with Aura rules
   - Keep theme/accessibility sections
6. **Update iOS Info.plist:**
   - Add `NSFullAccessUsageDescription`
   - Add `NSFamilyControlsUsageDescription`
   - Enable App Groups entitlement

### Phase 2: Keyboard Extension (Pure Swift, Not Flutter)

1. **Keep existing Swift keyboard scaffold** in `app-host/keyboards/ios/`
2. **Implement NB classifier** in Swift (or load JSON model)
3. **Add real-time scoring** in `textDidChange` callback
4. **Integrate with Family Controls** API for app lockout
5. **Communicate with app-host** via App Groups if needed

### Phase 3: Conversational Onboarding UI

1. **Design 3D platform widget:**
   - `CustomPaint` for curved lines
   - `Transform` for perspective/depth
2. **Build floating panel widget:**
   - `AnimatedContainer` for smooth transitions
   - Multi-choice chip widgets
3. **Implement multi-step flow:**
   - State machine for onboarding progress
   - Persist to `FirstRunController`

---

## Unresolved Questions for Further Investigation

1. **3D Platform Implementation:** Should Aura use Flutter CustomPaint, a Flutter 3D package (e.g., `flutter_3d`), or native SceneKit for the onboarding visuals?

2. **Keyboard-App Communication:** Does the keyboard extension need to send analytics/training data to the app-host? If so, use App Groups or XPC?

3. **ML Model Format:** Should Aura's NB classifier be:
   - Hand-coded in Swift (fastest, smallest)?
   - JSON model loaded at runtime (more flexible)?
   - CoreML model (overkill for NB, but future-proof)?

4. **Conversational Bot Logic:** Should the "orb of lightning" use:
   - Pre-scripted questions (easier, v1)?
   - On-device LLM (complex, later versions)?

5. **Animation Performance:** Will Flutter's 3D platform animations impact keyboard extension performance if they share the same process? (Likely not, since they're separate processes, but worth profiling.)

---

## Conclusion

**The IoTone Flutter starter is a solid foundation for Aura's app-host**, providing battle-tested patterns for state management, onboarding, settings, and localization. However:

**Critical path adjustments needed:**
- **Do NOT use Flutter for the keyboard extension** — use pure Swift
- **Remove BLE/WiFi packages** — they're not needed for Aura
- **Adapt the onboarding UI** — replace static permission list with conversational 3D platform
- **Add iOS keyboard extension target** — not present in IoTone starter
- **Implement ML classifier in Swift** — not in Flutter, for performance and memory reasons

**Overall recommendation:** Use IoTone starter as a template for the app-host, but treat the keyboard extension as a separate, native Swift component. The architectural patterns (Provider controllers, go_router, localization) are valuable; the domain logic (BLE/WiFi scanning) is not.

**Risk level:** Medium — the IoTone starter accelerates app-host development but introduces complexity around Flutter + keyboard extension coexistence. The recommended approach (Swift-only keyboard) mitigates the highest risks.

---

**Next Steps:**

1. Review `planning/03-build-plan.md` to confirm integration approach
2. Update `planning/05-stack.md` to reflect IoTone starter dependencies
3. Add iOS keyboard extension target to Xcode project
4. Begin Phase 1: Clone and adapt IoTone starter for Aura app-host