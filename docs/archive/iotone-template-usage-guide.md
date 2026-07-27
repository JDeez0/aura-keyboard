> # ⛔ SUPERSEDED — 2026-07-26
>
> **Do not use anything in this file to plan or build Aura's host app.**
> This document is a step-by-step guide for adapting the IoTone Flutter starter into Aura's
> **host / config app**, on the assumption that the host app would be built in Flutter. That app was
> never built. The host app that actually ships is **100% native** — SwiftUI on iOS
> (`app-host/ios/AuraHost/`), Kotlin + Jetpack Compose on Android (`android/app/`) — with no shared UI
> codebase between platforms and no Flutter dependency anywhere in the repo.
>
> **Decision reference:** OD-2 / [GitHub issue #36](https://github.com/JDeez0/aura-keyboard/issues/36).
> See `planning/02-architecture.md` §2.2 and `planning/05-stack.md` §"Host / config app" for the
> current, correct architecture.
>
> **Kept only for historical reference.** Nothing below should be treated as current or actionable.

# IoTone Flutter Starter — Ultra-Critical Template Usage Guide

**Repository:** `https://github.com/IoTone/flutter-responsive-mobile-app-starter-iotj`
**Local clone:** `/home/jasper/flutter-iot-starter`
**For Aura:** App-host template only (NOT keyboard extension)

---

## Table of Contents

1. [Repository Structure](#repository-structure)
2. [Critical Usage Decision](#critical-usage-decision)
3. [Step-by-Step Template Adaptation](#step-by-step-template-adaptation)
4. [File-by-File Adaptation Checklist](#file-by-file-adaptation-checklist)
5. [Platform-Specific Configuration](#platform-specific-configuration)
6. [Development Workflow](#development-workflow)
7. [Testing Strategy](#testing-strategy)
8. [Build & Deployment](#build--deployment)
9. [Critical Gotchas & Warnings](#critical-gotchas--warnings)
10. [Adaptation Reference Mapping](#adaptation-reference-mapping)

---

## Repository Structure

```
flutter-iot-starter/
├── .github/workflows/ci.yml              # CI: flutter analyze + test
├── README.md                              # Project overview
├── tools/wifi-proxy/                      # OPTIONAL: Mac/Linux WiFi proxy (not for Aura)
└── responsive_starter_app/                # ← MAIN APP (use this)
    ├── .githooks/pre-commit              # Git hook: dart format + analyze
    ├── android/                           # Android configuration
    │   ├── app/
    │   │   └── src/main/
    │   │       ├── AndroidManifest.xml    # BLE/WiFi permissions
    │   │       └── kotlin/                # MainActivity.kt
    │   ├── build.gradle                   # App-level gradle config
    │   └── settings.gradle
    ├── ios/                               # iOS configuration
    │   ├── Runner/
    │   │   ├── Info.plist                # iOS permissions + metadata
    │   │   └── Assets.xcassets/
    │   ├── Runner.xcodeproj/              # Xcode project
    │   ├── Runner.xcworkspace/            # Xcode workspace
    │   └── Podfile                        # CocoaPods dependencies
    ├── lib/                               # DART SOURCE CODE
    │   ├── app_router.dart                # go_router navigation
    │   ├── app_state_model.dart           # Simple state wrapper
    │   ├── gen/                           # Generated localizations
    │   ├── l10n/                          # Localization (ARB files)
    │   │   ├── app_en.arb                 # English strings
    │   │   ├── app_ja.arb                 # Japanese strings
    │   │   └── locale_controller.dart     # Locale management
    │   ├── main.dart                      # App entry point + MultiProvider setup
    │   ├── perms/                         # Permissions + first-run flow
    │   │   ├── first_run_controller.dart  # Tracks onboarding completion
    │   │   └── permissions_service.dart   # Permission abstraction + fakes
    │   ├── scanner/                       # ← DOMAIN LOGIC (REPLACE FOR AURA)
    │   │   ├── ble_scanner.dart           # BLE scanner abstraction
    │   │   ├── scan_event.dart            # Event log model
    │   │   ├── scanned_access_point.dart  # WiFi AP model
    │   │   ├── scanned_device.dart        # BLE device model
    │   │   ├── scanner_controller.dart    # Main controller (injectable)
    │   │   ├── signal_distance.dart       # RSSI → distance math
    │   │   ├── vendor_lookup.dart         # BT company ID → vendor
    │   │   └── wifi_sources.dart          # WiFi source abstraction
    │   ├── screens/                       # UI SCREENS (ADAPT FOR AURA)
    │   │   ├── about_screen.dart
    │   │   ├── dashboard_screen.dart
    │   │   ├── device_detail_sheet.dart
    │   │   ├── devices_screen.dart
    │   │   ├── diagnostics_screen.dart
    │   │   ├── first_run_intro_screen.dart  # ← ADAPT FOR AURA ONBOARDING
    │   │   ├── radar_screen.dart
    │   │   ├── scan_controls.dart
    │   │   └── settings_screen.dart        # ← ADAPT FOR AURA SETTINGS
    │   ├── shell/                         # Navigation shell
    │   │   └── home_shell.dart            # PageView-based tab navigation
    │   ├── splash/                        # Splash screen
    │   │   └── branded_splash_screen.dart
    │   └── theme/                         # Theming
    │       ├── theme_controller.dart      # Theme + font scale + accessibility
    │       └── tokens.dart                # Design tokens
    ├── test/                              # Unit + widget tests
    │   └── scanner/
    │       ├── fake_ble_scanner.dart      # Test double
    │       ├── models_test.dart
    │       ├── scanner_controller_test.dart
    │       └── signal_distance_test.dart
    ├── analysis_options.yaml              # Dart analyzer config
    ├── l10n.yaml                          # Localization generation config
    ├── pubspec.lock                       # Locked dependencies
    ├── pubspec.yaml                       # ← DEPENDENCIES (ADAPT FOR AURA)
    └── README.md                          # App-specific README
```

---

## Critical Usage Decision

### ✅ USE THIS FOR:

1. **App-host only** — the main Flutter app that users interact with for:
   - Onboarding with "orb of lightning" conversational UI
   - Settings configuration (rules, apps, durations, bot messages)
   - Training data collection
   - Keyboard extension lifecycle management

2. **Patterns to keep:**
   - `MultiProvider` state management setup
   - `go_router` navigation
   - `ChangeNotifier` controller pattern with dependency injection
   - First-run onboarding flow (`FirstRunController`)
   - Settings persistence via `SharedPreferences`
   - Localization (ARB + `flutter_localizations`)
   - Theme customization with accessibility (reduce motion, high contrast, font scale)
   - Permission abstraction with testable fakes
   - Pre-commit git hooks for code quality

### ❌ DO NOT USE FOR:

1. **iOS keyboard extension** — IoTone starter has NO keyboard extension scaffolding
   - iOS keyboard extensions have strict memory limits (~50MB)
   - Flutter runtime in keyboard extension crashes on physical devices in debug mode
   - **Solution:** Use pure Swift for keyboard (already scaffolded in `app-host/keyboards/ios/`)

2. **Domain logic** — The `scanner/` directory is BLE/WiFi-specific
   - Keep the **pattern** (injectable, testable controller)
   - Replace the **logic** with Aura's classifier + rules engine

3. **WiFi proxy tool** — `tools/wifi-proxy/` is for iOS WiFi scanning workaround
   - Not needed for Aura (no WiFi scanning)

---

## Step-by-Step Template Adaptation

### Phase 1: Clone & Initial Setup

```bash
# 1. Clone IoTone starter into Aura project
cd /home/jasper/projects/aura
git clone https://github.com/IoTone/flutter-responsive-mobile-app-starter-iotj flutter-iot-starter

# 2. Verify Flutter version
cd flutter-iot-starter/responsive_starter_app
flutter --version  # Should be >= 3.24.0

# 3. Get dependencies
flutter pub get

# 4. Generate localizations
flutter gen-l10n

# 5. Run initial tests
flutter test

# 6. Analyze code
flutter analyze

# 7. Run on device/simulator to verify it works
flutter run
```

### Phase 2: Clean Up IoTone-Specific Code

```bash
# 1. Remove scanner directory (domain logic)
cd /home/jasper/flutter-iot-starter/responsive_starter_app
rm -rf lib/scanner

# 2. Remove scanner tests
rm -rf test/scanner

# 3. Remove WiFi proxy (not needed)
rm -rf ../../tools/wifi-proxy

# 4. Remove scanner-specific screens (keep dashboard, settings, about, diagnostics for reference)
# We'll adapt them later
```

### Phase 3: Rename & Rebrand

```bash
# 1. Update pubspec.yaml
# - name: responsive_iot_2026 → aura_app_host
# - description: Aura app-host for keyboard configuration
# - version: 0.1.0+1 (initial build)

# 2. Update iOS bundle ID
# Open ios/Runner.xcworkspace in Xcode
# - Change bundle identifier from "io.iotone.responsiveiot2026" to "io.aura.apphost"

# 3. Update Android package name
# Update android/app/build.gradle:
# - namespace "io.aura.apphost"
# - applicationId "io.aura.apphost"

# 4. Update app display name
# - iOS: ios/Runner/Info.plist → CFBundleDisplayName = "Aura"
# - Android: android/app/src/main/AndroidManifest.xml → android:label="Aura"
```

### Phase 4: Adapt Dependencies

**Edit `pubspec.yaml`:**

```yaml
name: aura_app_host
description: Aura app-host — configuration and onboarding for Aura keyboard extension
publish_to: 'none'
version: 0.1.0+1

environment:
  sdk: ^3.5.0
  flutter: ">=3.24.0"

dependencies:
  flutter:
    sdk: flutter
  flutter_localizations:
    sdk: flutter

  # --- Core / UI ---
  cupertino_icons: ^1.0.8
  flutter_native_splash: ^2.4.3

  # --- App metadata ---
  package_info_plus: ^8.1.0
  device_info_plus: ^11.2.0

  # --- State management ---
  provider: ^6.1.2

  # --- Navigation ---
  go_router: ^14.6.2

  # --- Localization (EN + JA, add more later) ---
  intl: ^0.20.2

  # --- Settings persistence ---
  shared_preferences: ^2.3.3

  # --- Permission handling (adapt for Aura permissions) ---
  permission_handler: ^11.3.1

  # --- REMOVE THESE (IoTone-specific) ---
  # flutter_blue_plus: ^1.34.5  # BLE scanning
  # wifi_scan: ^0.4.1+2         # WiFi scanning (Android)
  # network_info_plus: ^6.1.1   # WiFi info (iOS)
  # nsd: ^2.3.1                 # mDNS discovery

dev_dependencies:
  flutter_test:
    sdk: flutter
  flutter_launcher_icons: ^0.14.3
  flutter_lints: ^5.0.0

flutter:
  uses-material-design: true
  generate: true  # For localization

  assets:
    - assets/images/icon-192.png  # Replace with Aura orb icon
```

### Phase 5: Create Aura Controllers

**Create `lib/aura/` directory:**

```bash
mkdir -p lib/aura
```

**Create `lib/aura/rules_controller.dart`:**

```dart
// lib/aura/rules_controller.dart
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Manages Aura's intervention rules:
/// - Apps to lock
/// - Lockout duration
/// - Regret-risk threshold
/// - Trigger rules (e.g., only in messaging apps)
class RulesController extends ChangeNotifier {
  RulesController({bool? initialLoaded})
      : _loaded = initialLoaded ?? false {
    if (initialLoaded != null) load();
  }

  static const String _keyAppsToLock = 'aura.rules.appsToLock';
  static const String _keyLockDurationMinutes = 'aura.rules.lockDurationMinutes';
  static const String _keyRiskThreshold = 'aura.rules.riskThreshold';

  bool _loaded = false;
  Set<String> _appsToLock = <String>{};
  int _lockDurationMinutes = 5;
  double _riskThreshold = 0.7;  // 0.0 - 1.0

  bool get loaded => _loaded;
  Set<String> get appsToLock => Set<String>.unmodifiable(_appsToLock);
  int get lockDurationMinutes => _lockDurationMinutes;
  Duration get lockDuration => Duration(minutes: _lockDurationMinutes);
  double get riskThreshold => _riskThreshold;

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    final appsList = prefs.getStringList(_keyAppsToLock) ?? <String>[];
    _appsToLock = appsList.toSet();
    _lockDurationMinutes = prefs.getInt(_keyLockDurationMinutes) ?? 5;
    _riskThreshold = prefs.getDouble(_keyRiskThreshold) ?? 0.7;
    _loaded = true;
    notifyListeners();
  }

  Future<void> setAppsToLock(Set<String> apps) async {
    _appsToLock = apps;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_keyAppsToLock, apps.toList());
    notifyListeners();
  }

  Future<void> setLockDurationMinutes(int minutes) async {
    _lockDurationMinutes = minutes.clamp(1, 60);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_keyLockDurationMinutes, _lockDurationMinutes);
    notifyListeners();
  }

  Future<void> setRiskThreshold(double threshold) async {
    _riskThreshold = threshold.clamp(0.0, 1.0);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_keyRiskThreshold, _riskThreshold);
    notifyListeners();
  }

  bool isAppLocked(String appId) => _appsToLock.contains(appId);
}
```

**Create `lib/aura/bot_message_controller.dart`:**

```dart
// lib/aura/bot_message_controller.dart
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Manages the conversational bot's intervention messages.
class BotMessageController extends ChangeNotifier {
  BotMessageController({bool? initialLoaded})
      : _loaded = initialLoaded ?? false {
    if (initialLoaded != null) load();
  }

  static const String _keyDefaultMessage = 'aura.bot.defaultMessage';

  bool _loaded = false;
  String _defaultMessage = "Hey! I noticed you're typing something that might not end well. Let's take a moment and reconsider.";

  bool get loaded => _loaded;
  String get defaultMessage => _defaultMessage;

  Future<void> load() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    _defaultMessage = prefs.getString(_keyDefaultMessage) ??
        "Hey! I noticed you're typing something that might not end well. Let's take a moment and reconsider.";
    _loaded = true;
    notifyListeners();
  }

  Future<void> setDefaultMessage(String message) async {
    _defaultMessage = message;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyDefaultMessage, message);
    notifyListeners();
  }
}
```

### Phase 6: Adapt Permissions Service

**Create `lib/perms/aura_permissions_service.dart`:**

```dart
// lib/perms/aura_permissions_service.dart
import 'package:permission_handler/permission_handler.dart' as ph;

/// Aura-specific permissions:
/// - Full Access for keyboard extension
/// - Screen Time / Family Controls for app lockout
enum AuraPermissionResult {
  granted,
  denied,
  permanentlyDenied,
  restricted,
}

abstract class AuraPermissionsService {
  Future<bool> fullAccessGranted();
  Future<AuraPermissionResult> requestFullAccess();
  Future<bool> screenTimeGranted();
  Future<AuraPermissionResult> requestScreenTime();
  Future<void> openAppSettingsPage();
}

/// Real implementation for Aura.
class AuraPlatformPermissionsService implements AuraPermissionsService {
  const AuraPlatformPermissionsService();

  @override
  Future<bool> fullAccessGranted() async {
    // Full Access for keyboard is managed by iOS Settings
    // No programmatic check available - user must enable manually
    // We can only prompt them to go to Settings
    return false; // Always false - we can't detect this programmatically
  }

  @override
  Future<AuraPermissionResult> requestFullAccess() async {
    // Can't request Full Access programmatically
    // Must guide user to iOS Settings → General → Keyboard → Keyboards → Aura
    return AuraPermissionResult.denied;
  }

  @override
  Future<bool> screenTimeGranted() async {
    final status = await ph.Permission.screenTime.status;
    return status == ph.PermissionStatus.granted;
  }

  @override
  Future<AuraPermissionResult> requestScreenTime() async {
    final status = await ph.Permission.screenTime.request();
    if (status == ph.PermissionStatus.granted) {
      return AuraPermissionResult.granted;
    } else if (status == ph.PermissionStatus.permanentlyDenied) {
      return AuraPermissionResult.permanentlyDenied;
    } else if (status == ph.PermissionStatus.restricted) {
      return AuraPermissionResult.restricted;
    }
    return AuraPermissionResult.denied;
  }

  @override
  Future<void> openAppSettingsPage() async {
    await ph.openAppSettings();
  }
}

/// Fake for tests.
class NoopAuraPermissionsService implements AuraPermissionsService {
  NoopAuraPermissionsService({this.fullAccess = false, this.screenTime = false});

  bool fullAccess;
  bool screenTime;

  @override
  Future<bool> fullAccessGranted() async => fullAccess;
  @override
  Future<AuraPermissionResult> requestFullAccess() async =>
      fullAccess ? AuraPermissionResult.granted : AuraPermissionResult.denied;
  @override
  Future<bool> screenTimeGranted() async => screenTime;
  @override
  Future<AuraPermissionResult> requestScreenTime() async =>
      screenTime ? AuraPermissionResult.granted : AuraPermissionResult.denied;
  @override
  Future<void> openAppSettingsPage() async {}
}
```

### Phase 7: Adapt First-Run Onboarding

**Replace `lib/screens/first_run_intro_screen.dart`:**

```dart
// lib/screens/first_run_intro_screen.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../gen/app_localizations.dart';
import '../perms/first_run_controller.dart';
import '../perms/aura_permissions_service.dart';

/// Aura first-run onboarding:
/// - Conversational, multi-step flow with orb + 3D platform
/// - Explain Full Access permission
/// - Explain Screen Time / Family Controls permission
/// - Collect initial user preferences
class AuraFirstRunIntroScreen extends StatefulWidget {
  const AuraFirstRunIntroScreen({super.key});

  @override
  State<AuraFirstRunIntroScreen> createState() => _AuraFirstRunIntroScreenState();
}

class _AuraFirstRunIntroScreenState extends State<AuraFirstRunIntroScreen> {
  int _step = 0;

  void _nextStep() {
    if (_step < 2) {
      setState(() => _step++);
    } else {
      _complete();
    }
  }

  Future<void> _complete() async {
    final fr = context.read<FirstRunController>();
    await fr.markDone();
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    final ColorScheme cs = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              // TODO: Add 3D platform + orb visualization
              const Expanded(child: SizedBox()),
              _buildStepContent(context, cs),
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _nextStep,
                  child: Text(_step == 2 ? l.firstRunDone : l.firstRunContinue),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepContent(BuildContext context, ColorScheme cs) {
    switch (_step) {
      case 0:
        return _WelcomeStep(cs: cs);
      case 1:
        return _FullAccessStep(cs: cs);
      case 2:
        return _ScreenTimeStep(cs: cs);
      default:
        return const SizedBox.shrink();
    }
  }
}

class _WelcomeStep extends StatelessWidget {
  const _WelcomeStep({required this.cs});
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.auto_awesome, size: 64, color: cs.primary),
        const SizedBox(height: 24),
        Text(
          l.auraWelcomeTitle,
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 16),
        Text(
          l.auraWelcomeBody,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: cs.onSurfaceVariant,
              ),
        ),
      ],
    );
  }
}

class _FullAccessStep extends StatelessWidget {
  const _FullAccessStep({required this.cs});
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.keyboard, size: 48, color: cs.primary),
        const SizedBox(height: 16),
        Text(
          l.auraFullAccessTitle,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 12),
        Text(
          l.auraFullAccessBody,
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _ScreenTimeStep extends StatelessWidget {
  const _ScreenTimeStep({required this.cs});
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.lock_clock, size: 48, color: cs.primary),
        const SizedBox(height: 16),
        Text(
          l.auraScreenTimeTitle,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
        ),
        const SizedBox(height: 12),
        Text(
          l.auraScreenTimeBody,
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}
```

### Phase 8: Update Localization Files

**Update `lib/l10n/app_en.arb`:**

```json
{
  "@@locale": "en",

  "appTitle": "Aura",
  "aboutSubtitle": "Regret-aware keyboard companion",
  "aboutVersion": "Version {version}",
  "@aboutVersion": { "placeholders": { "version": { "type": "String" } } },
  "aboutDescription": "A personalizable iOS keyboard that notices when you're typing something you'll regret.",
  "aboutCopyright": "© 2026 Aura Project",
  "aboutLicense": "Private",
  "aboutMadeWith": "Built with Flutter.",

  "tabDashboard": "Home",
  "tabSettings": "Settings",
  "quickNav": "Quick navigation",

  "commonCancel": "Cancel",
  "commonClose": "Close",
  "commonRetry": "Retry",
  "commonCopy": "Copy",
  "commonCopied": "Copied",

  "settingsAppearance": "Appearance",
  "settingsTheme": "Theme",
  "settingsFontScale": "Text size",
  "settingsReduceMotion": "Reduce motion",
  "settingsHighContrast": "High contrast",
  "settingsLanguage": "Language",
  "settingsLanguageSystem": "System default",

  "settingsRules": "Intervention Rules",
  "settingsAppsToLock": "Apps to lock",
  "settingsLockDuration": "Lock duration",
  "settingsRiskThreshold": "Regret-risk threshold",
  "settingsBotMessage": "Bot message",

  "settingsPermissions": "Permissions",
  "settingsDiagnostics": "Diagnostics",
  "settingsAbout": "About",

  "permFullAccess": "Full Access",
  "permScreenTime": "Screen Time",
  "permGranted": "Granted",
  "permDenied": "Denied",
  "permRequest": "Request",
  "permOpenSettings": "Open settings",

  "diagEmpty": "No activity yet.",
  "diagClear": "Clear",
  "diagCopy": "Copy log",

  "firstRunTitle": "Welcome to Aura",
  "firstRunContinue": "Continue",
  "firstRunDone": "Get started",

  "auraWelcomeTitle": "Meet Aura",
  "auraWelcomeBody": "Aura is your keyboard companion that helps you avoid messages you might regret. Everything happens on your device — nothing leaves your phone.",

  "auraFullAccessTitle": "Full Access Permission",
  "auraFullAccessBody": "To read your messages and provide interventions, Aura needs Full Access permission. Go to Settings → General → Keyboard → Keyboards → Aura and enable 'Full Access'.",

  "auraScreenTimeTitle": "Screen Time Permission",
  "auraScreenTimeBody": "To temporarily lock apps when intervention is needed, Aura needs Screen Time permission. This allows Aura to pause specific apps for a short duration.",

  "langEnglish": "English",
  "langJapanese": "日本語"
}
```

**Regenerate localizations:**

```bash
cd /home/jasper/flutter-iot-starter/responsive_starter_app
flutter gen-l10n
```

### Phase 9: Update iOS Permissions (Info.plist)

**Edit `ios/Runner/Info.plist`:**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
  <dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>$(DEVELOPMENT_LANGUAGE)</string>
    <key>CFBundleDisplayName</key>
    <string>Aura</string>
    <key>CFBundleExecutable</key>
    <string>$(EXECUTABLE_NAME)</string>
    <key>CFBundleIdentifier</key>
    <string>$(PRODUCT_BUNDLE_IDENTIFIER)</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>aura_app_host</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>$(FLUTTER_BUILD_NAME)</string>
    <key>CFBundleSignature</key>
    <string>????</string>
    <key>CFBundleVersion</key>
    <string>$(FLUTTER_BUILD_NUMBER)</string>
    <key>LSRequiresIPhoneOS</key>
    <true/>

    <!-- Full Access for keyboard extension -->
    <key>NSFullAccessUsageDescription</key>
    <string>Aura needs full access to read your message content and provide regret-risk interventions.</string>

    <!-- Screen Time / Family Controls for app lockout -->
    <key>NSFamilyControlsUsageDescription</key>
    <string>Aura uses Screen Time to temporarily lock apps when it detects high regret-risk content.</string>

    <!-- App Groups for data sharing between app and keyboard extension -->
    <key>com.apple.security.application-groups</key>
    <array>
      <string>group.io.aura</string>
    </array>
  </dict>
</plist>
```

### Phase 10: Add App Groups Entitlement

**Create `ios/Runner/Aura.entitlements`:**

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.application-groups</key>
  <array>
    <string>group.io.aura</string>
  </array>
  <key>com.apple.security.family-controls</key>
  <true/>
</dict>
</plist>
```

**In Xcode:**
1. Open `ios/Runner.xcworkspace`
2. Select Runner target
3. Signing & Capabilities → + Capability → App Groups
4. Add `group.io.aura`
5. + Capability → Family Controls

### Phase 11: Clean Up Android (Aura is iOS-Only for v1)

**Remove Android configuration** (Aura v1 is iOS-only):

```bash
# Optional: remove if you want to keep repo clean
# But keep it if you might add Android later
cd /home/jasper/flutter-iot-starter/responsive_starter_app
rm -rf android/
```

If keeping Android, update `android/app/src/main/AndroidManifest.xml` to remove BLE/WiFi permissions.

---

## File-by-File Adaptation Checklist

### ✅ KEEP (Adapt as needed)

| File | Action | Notes |
|------|--------|-------|
| `lib/main.dart` | Adapt | Remove `ScannerController`; add Aura controllers |
| `lib/app_router.dart` | Adapt | Keep router; update routes for Aura screens |
| `lib/app_state_model.dart` | Keep | No changes needed |
| `lib/perms/first_run_controller.dart` | Keep | No changes needed |
| `lib/perms/permissions_service.dart` | Replace | Create `aura_permissions_service.dart` |
| `lib/l10n/locale_controller.dart` | Keep | No changes needed |
| `lib/l10n/app_en.arb` | Replace | Add Aura-specific strings |
| `lib/l10n/app_ja.arb` | Replace | Add Aura-specific strings |
| `lib/theme/theme_controller.dart` | Keep | No changes needed |
| `lib/theme/tokens.dart` | Adapt | Add Aura theme presets |
| `lib/splash/branded_splash_screen.dart` | Adapt | Add Aura branding |
| `lib/shell/home_shell.dart` | Adapt | Simplify for Aura (remove radar, devices tabs) |
| `lib/screens/settings_screen.dart` | Adapt | Add Aura rules sections |
| `lib/screens/about_screen.dart` | Adapt | Update Aura info |
| `lib/screens/diagnostics_screen.dart` | Keep | No changes needed |
| `ios/Runner/Info.plist` | Replace | Add Aura permissions |
| `ios/Podfile` | Keep | No changes needed |
| `analysis_options.yaml` | Keep | No changes needed |
| `l10n.yaml` | Keep | No changes needed |
| `pubspec.yaml` | Replace | Remove BLE/WiFi deps |
| `.githooks/pre-commit` | Keep | No changes needed |
| `.github/workflows/ci.yml` | Adapt | Remove scanner tests |

### ❌ DELETE (IoTone-specific)

| Path | Reason |
|------|--------|
| `lib/scanner/` | BLE/WiFi scanning — not needed for Aura |
| `lib/screens/dashboard_screen.dart` | Scanner-specific UI |
| `lib/screens/radar_screen.dart` | Scanner-specific UI |
| `lib/screens/devices_screen.dart` | Scanner-specific UI |
| `lib/screens/device_detail_sheet.dart` | Scanner-specific UI |
| `lib/screens/scan_controls.dart` | Scanner-specific UI |
| `lib/screens/first_run_intro_screen.dart` | Replace with Aura version |
| `test/scanner/` | Scanner-specific tests |
| `tools/wifi-proxy/` | iOS WiFi workaround — not needed |
| `android/` | Aura v1 is iOS-only |

### ➕ CREATE (Aura-specific)

| Path | Purpose |
|------|---------|
| `lib/aura/rules_controller.dart` | Manages intervention rules |
| `lib/aura/bot_message_controller.dart` | Manages bot messages |
| `lib/aura/classifier_training_controller.dart` | Collects training data |
| `lib/screens/aura_first_run_intro_screen.dart` | Conversational onboarding |
| `lib/screens/aura_onboarding_step_1.dart` | Welcome step |
| `lib/screens/aura_onboarding_step_2.dart` | Full Access step |
| `lib/screens/aura_onboarding_step_3.dart` | Screen Time step |
| `lib/screens/3d_platform_widget.dart` | 3D platform visualization |
| `lib/screens/orb_widget.dart` | Orb icon widget |
| `lib/perms/aura_permissions_service.dart` | Aura permission abstraction |
| `ios/Runner/Aura.entitlements` | App Groups + Family Controls |
| `lib/screens/rules_settings_screen.dart` | Rules configuration UI |
| `lib/screens/bot_message_settings_screen.dart` | Bot message UI |

---

## Platform-Specific Configuration

### iOS Configuration

#### Bundle ID

```bash
# Open Xcode
open ios/Runner.xcworkspace

# In Xcode:
# 1. Select Runner target
# 2. General → Bundle Identifier
# 3. Change to: io.aura.apphost
```

#### App Groups (for data sharing)

```bash
# In Xcode:
# 1. Select Runner target
# 2. Signing & Capabilities → + Capability
# 3. Add "App Groups"
# 4. Add: group.io.aura
```

#### Family Controls (for app lockout)

```bash
# In Xcode:
# 1. Select Runner target
# 2. Signing & Capabilities → + Capability
# 3. Add "Family Controls"
# 4. This requires Apple approval - coordinate with legal
```

#### Keyboard Extension Target (TODO later)

```bash
# In Xcode:
# 1. File → New → Target
# 2. iOS → Application Extension → Custom Keyboard Extension
# 3. Name: AuraKeyboard
# 4. Bundle ID: io.aura.apphost.AuraKeyboard
# 5. Enable App Groups: group.io.aura
# 6. Enable Family Controls
```

### Android Configuration (Optional - v2)

**Since Aura v1 is iOS-only, Android can be ignored for now.**

If adding Android later, update:
- `android/app/build.gradle` → namespace, applicationId
- `android/app/src/main/AndroidManifest.xml` → remove BLE/WiFi permissions

---

## Development Workflow

### Initial Setup

```bash
# 1. Navigate to app
cd /home/jasper/flutter-iot-starter/responsive_starter_app

# 2. Get dependencies
flutter pub get

# 3. Generate localizations
flutter gen-l10n

# 4. Run on iOS simulator
flutter run

# 5. Run on physical device
flutter run -d <device-id>
```

### Development Cycle

```bash
# 1. Make changes to Dart files

# 2. Format code
dart format -l 80 lib/

# 3. Analyze
flutter analyze

# 4. Run tests
flutter test

# 5. Hot reload during development
# Press 'r' in terminal or use IDE hot reload
```

### Git Workflow

```bash
# Pre-commit hook automatically runs:
# - dart format check
# - flutter analyze

# If it fails, fix issues:
dart format -l 80 lib/
flutter analyze

# Then commit
git add .
git commit -m "feat: add Aura rules controller"
```

---

## Testing Strategy

### Unit Tests

```dart
// Example: test/aura/rules_controller_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:aura_app_host/aura/rules_controller.dart';

void main() {
  group('RulesController', () {
    test('initial values are defaults', () {
      final controller = RulesController.preloaded(loaded: true);
      expect(controller.lockDurationMinutes, 5);
      expect(controller.riskThreshold, 0.7);
    });

    test('setLockDurationMinutes clamps values', () async {
      final controller = RulesController.preloaded(loaded: true);
      await controller.setLockDurationMinutes(0);
      expect(controller.lockDurationMinutes, 1);

      await controller.setLockDurationMinutes(100);
      expect(controller.lockDurationMinutes, 60);
    });

    test('setRiskThreshold clamps values', () async {
      final controller = RulesController.preloaded(loaded: true);
      await controller.setRiskThreshold(-0.5);
      expect(controller.riskThreshold, 0.0);

      await controller.setRiskThreshold(1.5);
      expect(controller.riskThreshold, 1.0);
    });
  });
}
```

### Widget Tests

```dart
// Example: test/screens/rules_settings_screen_test.dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:aura_app_host/aura/rules_controller.dart';
import 'package:aura_app_host/screens/rules_settings_screen.dart';

void main() {
  testWidgets('RulesScreen displays current values', (tester) async {
    final controller = RulesController.preloaded(loaded: true);

    await tester.pumpWidget(
      MaterialApp(
        home: ChangeNotifierProvider.value(
          value: controller,
          child: const RulesSettingsScreen(),
        ),
      ),
    );

    expect(find.text('Lock duration'), findsOneWidget);
    expect(find.text('5 min'), findsOneWidget);
    expect(find.text('Regret-risk threshold'), findsOneWidget);
    expect(find.text('70%'), findsOneWidget);
  });
}
```

### Run Tests

```bash
# Run all tests
flutter test

# Run with coverage
flutter test --coverage

# Run specific test file
flutter test test/aura/rules_controller_test.dart
```

---

## Build & Deployment

### Debug Build

```bash
# iOS debug
flutter build ios --debug

# Run on device
flutter run --debug
```

### Release Build

```bash
# iOS release
flutter build ios --release

# This creates an .app bundle in:
# build/ios/iphoneos/Runner.app
```

### Archive for App Store

```bash
# 1. Open Xcode
open ios/Runner.xcworkspace

# 2. In Xcode:
# - Select Runner scheme
# - Product → Archive
# - Follow App Store upload flow
```

### TestFlight Distribution

```bash
# 1. Archive in Xcode (see above)
# 2. In Organizer window:
# - Select archive
# - "Distribute App"
# - Select "TestFlight & App Store"
# - Follow prompts
```

---

## Critical Gotchas & Warnings

### 🔴 CRITICAL: Flutter in iOS Keyboard Extension

**DO NOT use Flutter for the keyboard extension.**

**Why:**
- iOS app extensions have strict memory limits (~50MB)
- Flutter runtime adds ~20-30MB overhead
- Running Flutter in keyboard extension crashes on physical devices in debug mode
- Even in release mode, it's unstable and performance is poor

**Solution:**
- Use pure Swift for keyboard extension (already scaffolded in `app-host/keyboards/ios/`)
- Use Flutter ONLY for the app-host (onboarding, settings, etc.)
- Communicate between Swift keyboard and Flutter app via App Groups

### 🟡 HIGH: Full Access Permission Detection

**You CANNOT detect Full Access permission programmatically.**

**Why:**
- iOS doesn't provide an API to check if keyboard has Full Access
- User must manually enable in Settings → General → Keyboard → Keyboards → Aura

**Solution:**
- Onboarding explains how to enable Full Access
- Provide a deep link to Settings: `UIApplication.openURL(URL(string: UIApplication.openSettingsURLString)!)`
- Add a "Check Full Access" button in settings that guides user to Settings

### 🟡 HIGH: Family Controls Entitlement

**Family Controls requires Apple approval.**

**Why:**
- This is a restricted entitlement for wellness apps
- Apple reviews the use case carefully
- Must demonstrate "wellness-only" positioning

**Solution:**
- Already documented in `planning/04-risk-register.md`
- Work with FDA lawyer early
- Position clearly as "wellness companion" not "surveillance tool"

### 🟡 HIGH: App Groups for Data Sharing

**App Groups must be configured identically in both targets.**

**Why:**
- App Groups ID must match exactly
- If mismatched, data sharing fails silently

**Solution:**
- Use consistent App Groups ID: `group.io.aura`
- Configure in both Runner (app-host) and AuraKeyboard (extension) targets
- Test data sharing early

### 🟡 MEDIUM: Localization Regeneration

**You must regenerate localizations after editing ARB files.**

**Command:**
```bash
flutter gen-l10n
```

**Why:**
- The `gen/` directory contains generated code
- Edits to ARB files won't appear until regenerated

### 🟡 MEDIUM: Pre-commit Hook

**The pre-commit hook enforces code quality.**

**What it checks:**
- `dart format -l 80` — code formatting
- `flutter analyze` — static analysis

**If it fails:**
```bash
# Fix formatting
dart format -l 80 lib/

# Fix analysis issues
flutter analyze

# Then commit
```

### 🟢 LOW: Flutter Version

**IoTone starter requires Flutter >= 3.24.0.**

**Check version:**
```bash
flutter --version
```

**If too old:**
```bash
# Upgrade Flutter
flutter upgrade
```

### 🟢 LOW: Simulator vs Physical Device

**Some features only work on physical device:**
- Full Access permission (simulator always grants)
- Family Controls (simulator doesn't support)
- Bluetooth (not needed for Aura, but FYI)

**Test on physical device before release.**

---

## Adaptation Reference Mapping

### IoTone → Aura Concept Mapping

| IoTone Concept | Aura Concept | Adaptation |
|----------------|--------------|------------|
| `ScannerController` | `RulesController` + `BotMessageController` | Replace domain logic, keep pattern |
| `BleScanner` | Not needed | Remove |
| `WifiSource` | Not needed | Remove |
| `FirstRunIntroScreen` | `AuraFirstRunIntroScreen` | Keep flow, replace content |
| `PermissionsService` | `AuraPermissionsService` | Keep abstraction, update permissions |
| `ThemeController` | `ThemeController` | Keep as-is (supports accessibility) |
| `LocaleController` | `LocaleController` | Keep as-is |
| `HomeShell` | Simplified shell | Remove radar/devices tabs, keep dashboard/settings |
| `DashboardScreen` | `HomeScreen` | Replace scanner summary with Aura status |
| `SettingsScreen` | `SettingsScreen` | Add Aura rules sections |
| `DiagnosticsScreen` | `DiagnosticsScreen` | Keep as-is, adapt for Aura events |
| `AboutScreen` | `AboutScreen` | Update Aura info |
| BLE/WiFi permissions | Full Access + Family Controls | Update Info.plist |
| NSBluetoothAlwaysUsageDescription | NSFullAccessUsageDescription | Update Info.plist |
| NSLocationWhenInUseUsageDescription | NSFamilyControlsUsageDescription | Update Info.plist |

---

## Next Steps

1. **Execute Phase 1-4** (Clone, clean up, rename, adapt dependencies)
2. **Create Aura controllers** (Phase 5)
3. **Adapt permissions service** (Phase 6)
4. **Build first-run onboarding** (Phase 7)
5. **Update localization** (Phase 8)
6. **Configure iOS permissions** (Phase 9-10)
7. **Test on iOS simulator**
8. **Test on physical device**
9. **Integrate with Swift keyboard extension** (separate workstream)

---

**Status:** Ready for execution. This template provides a solid foundation for Aura's app-host. Follow the phases in order, testing at each step.

**Key reminder:** Flutter for app-host ONLY. Swift for keyboard extension.