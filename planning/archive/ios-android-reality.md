> **ARCHIVED 2026-07-26.** Retained as the input evidence for open decision OD-4 (Android timing) in [`planning/03-build-plan.md`](../03-build-plan.md). Kept unchanged as the historical record — do not edit. Original filename: `ios-android-reality.md` (repo root).

# iOS + Android: What This Actually Means

**Date:** 2026-07-25
**Purpose:** Explain the reality of cross-platform development for Aura and provide options.

---

## The Hard Truth

**"iOS and Android" sounds good, but it means one of two things:**

### Option A: True Cross-Platform (Flutter for everything)
- Keyboard extension: Flutter
- Host app: Flutter
- Result: **WILL CRASH on iOS** (Flutter in keyboard extension = memory cap exceeded)

**This is a non-starter.** R17 (Flutter in iOS keyboard = CRASH) is an existential risk.

---

### Option B: Platform-Specific + Shared UI (Flutter for host app only)
- iOS keyboard: Swift + KeyboardKit
- Android keyboard: Kotlin + Compose
- iOS host app: Flutter
- Android host app: Flutter

**This is what the original plan assumed.**

---

## What's Cross-Platform vs Platform-Specific

### Cross-Platform (Flutter handles this)

| Component | iOS | Android | Shared? |
|-----------|-----|---------|---------|
| Settings screens | ✅ | ✅ | Yes (Flutter) |
| Onboarding flows | ✅ | ✅ | Yes (Flutter) |
| Insights dashboard | ✅ | ✅ | Yes (Flutter) |
| Rules builder | ✅ | ✅ | Yes (Flutter) |
| Chat UI (bot) | ✅ | ✅ | Yes (Flutter) |
| Theme + accessibility | ✅ | ✅ | Yes (Flutter) |

### Platform-Specific (Must write for each platform)

| Component | iOS | Android | Shared? |
|-----------|-----|---------|---------|
| **Keyboard surface** | Swift + KeyboardKit | Kotlin + Compose + InputMethodService | ❌ NO |
| **Fast classifier runtime** | LiteRT (Metal) | LiteRT (Vulkan) | ⚠️ Model file only |
| **Fast classifier integration** | Swift | Kotlin | ❌ NO |
| **App blocking** | Screen Time (Family Controls) | AccessibilityService + overlay | ❌ NO |
| **Background execution** | BGProcessingTask | WorkManager + specialUse FGS | ❌ NO |
| **IPC (keyboard ↔ host)** | App Groups (iOS) | SharedPreferences/DataStore (Android) | ❌ NO |
| **Permissions** | Full Access + Screen Time | Accessibility + SYSTEM_ALERT_WINDOW | ❌ NO |
| **Notifications** | Time Sensitive | CallStyle + high-importance channel | ⚠️ Concept only |

---

## The Complexity Reality

### v1 with iOS Only (v2 plan)

| Workstream | Effort | Complexity |
|------------|--------|------------|
| iOS keyboard (Swift) | 2-3 weeks | High |
| Content classifier | 3-4 weeks | Medium |
| Signal emission | 1 week | Low |
| Host app (SwiftUI) | 2-3 weeks | Medium |
| Screen Time (optional) | 2-3 weeks | High |
| Notifications | 1 week | Low |
| Hardening | 2-3 weeks | Medium |
| **TOTAL** | **12-14 weeks** | — |

### v1 with iOS + Android (True Cross-Platform)

| Workstream | Effort | Complexity |
|------------|--------|------------|
| iOS keyboard (Swift) | 2-3 weeks | High |
| Android keyboard (Kotlin) | 3-4 weeks | **VERY HIGH** |
| Content classifier | 3-4 weeks | Medium |
| iOS signal emission | 1 week | Low |
| Android signal emission | 1 week | Low |
| Host app (Flutter) | 3-4 weeks | Medium |
| iOS Screen Time (optional) | 2-3 weeks | High |
| Android app blocking | 3-4 weeks | **VERY HIGH** |
| iOS notifications | 1 week | Low |
| Android notifications | 1 week | Low |
| iOS hardening | 2-3 weeks | Medium |
| Android hardening | 2-3 weeks | Medium |
| **TOTAL** | **22-28 weeks** (~6-7 months) | — |

**Key difference:** Android keyboard + app blocking adds 8-10 weeks of work.

---

## What Android Requires (That iOS Doesn't)

### 1. Android Keyboard (Kotlin + Compose + InputMethodService)

**Why it's harder than iOS:**
- `InputMethodService` lifecycle is more complex than `UIInputViewController`
- Must handle `onStartInput()`, `onFinishInput()`, `onKeyDown()`, `onKeyUp()`, `onText()`
- Must adapt to different input field types (password, email, number, etc.)
- Must handle imeOptions (actionDone, actionGo, actionSearch, etc.)
- Must handle multiple languages/IMEs
- Must handle hardware keyboard events
- Must handle predictive text bar
- **Total effort: 3-4 weeks** (vs 2-3 weeks for iOS)

### 2. Android App Blocking (AccessibilityService + SYSTEM_ALERT_WINDOW)

**Why it's harder than iOS Screen Time:**
- `AccessibilityService` requires complex XML configuration
- Must detect app foreground events reliably
- Must handle `AccessibilityNodeInfo` traversal
- Must handle service lifecycle (can be killed by system)
- `SYSTEM_ALERT_WINDOW` requires user permission and is heavily scrutinized by Play Store
- `FOREGROUND_SERVICE_SPECIAL_USE` requires honest `<property>` justification
- **Total effort: 3-4 weeks** (vs 2-3 weeks for iOS)

### 3. Android Permissions

**What Android needs:**
- `BIND_ACCESSIBILITY_SERVICE` (AccessibilityService)
- `SYSTEM_ALERT_WINDOW` (overlay)
- `PACKAGE_USAGE_STATS` (app usage)
- `FOREGROUND_SERVICE_SPECIAL_USE` (FGS)
- `READ_PHONE_STATE` (optional, for app detection)
- **Total effort: 1 week** (vs 0.5 weeks for iOS)

### 4. Android Testing

**What Android needs:**
- Test on Pixel (stock Android)
- Test on Samsung (OneUI)
- Test on other OEM devices (if possible)
- Test on different Android versions (14, 15, 17)
- **Total effort: 1 week** (vs 0.5 weeks for iOS)

---

## What Flutter Actually Saves You

### Flutter Host App

| What | Without Flutter | With Flutter | Savings |
|------|-----------------|--------------|---------|
| Settings screens | Write twice (SwiftUI + Jetpack Compose) | Write once (Flutter) | ~2 weeks |
| Onboarding flow | Write twice | Write once | ~1 week |
| Insights dashboard | Write twice | Write once | ~1 week |
| Rules builder | Write twice | Write once | ~1 week |
| Chat UI (bot) | Write twice | Write once | ~1 week |
| **Total savings** | **~10-12 weeks** | **~6-7 weeks** | **~4-5 weeks** |

**But:** Flutter host app is 3-4 weeks (not 6-7), so actual savings is 1-2 weeks.

---

## The Solo Founder + AI Reality

### v2 (iOS only): 12-14 weeks for Phase 1

**Solo + AI can do this:**
- 7 epics, ~26 tickets
- 2-3 epics in parallel (Epic 6 can be parallel)
- Clear critical path
- Realistic timeline

### v2 (iOS + Android): 22-28 weeks for Phase 1

**Solo + AI CANNOT do this:**
- 12 epics, ~45 tickets
- 4-5 platforms (iOS keyboard, iOS host, Android keyboard, Android host)
- Multiple complex integrations (Screen Time, AccessibilityService, SYSTEM_ALERT_WINDOW)
- No clear critical path (too many parallel dependencies)

**Realistically requires:**
- 1 native iOS engineer (keyboard)
- 1 native Android engineer (keyboard + app blocking)
- 1 Flutter engineer (host app) OR founder handles Flutter
- **Total: 2-3 engineers**

---

## Options

### Option 1: iOS-First, Android in Phase 3 (v2 plan)

**Pros:**
- Achievable for solo + AI
- Proves the concept on one platform
- Learn from iOS users before building Android
- Clear decision gates

**Cons:**
- Delayed Android launch
- Can't test Android market

**Timeline:**
- Phase 1: 12-14 weeks (iOS)
- Phase 2: 8-10 weeks (MLX/bot)
- Phase 3: 8-10 weeks (Android)
- Phase 4: 6 weeks (polish, brand, launch)
- **Total: 36-42 weeks (~9-10 months)**

---

### Option 2: iOS + Android from Day 1 (True Cross-Platform)

**Pros:**
- Launch on both platforms together
- Cross-platform code reuse (Flutter host app)
- Larger TAM

**Cons:**
- NOT achievable for solo + AI
- Requires 2-3 engineers
- Significantly higher risk
- Significantly longer timeline

**Timeline:**
- Phase 1: 22-28 weeks (iOS + Android)
- Phase 2: 8-10 weeks (MLX/bot)
- Phase 3: (already done)
- Phase 4: 6 weeks (polish, brand, launch)
- **Total: 36-44 weeks (~9-11 months)**

**BUT:** This assumes you have 2-3 engineers. If solo + AI, it's more like 52-60 weeks (~12-15 months).

---

### Option 3: Swift UI for iOS, Flutter for Android Host Only

**Hybrid approach:**
- iOS keyboard: Swift + KeyboardKit
- iOS host app: SwiftUI
- Android keyboard: Kotlin + Compose
- Android host app: Flutter

**Pros:**
- iOS is simpler (native)
- Android gets Flutter benefits (code reuse if you add more platforms later)
- No Flutter in iOS keyboard (avoids R17)

**Cons:**
- Two different host app codebases (SwiftUI vs Flutter)
- Confusing for maintenance
- No actual cross-platform savings

**Timeline:** Same as Option 1 (no savings)

**Not recommended.**

---

## What I Recommend

### If you're solo founder + AI:

**Option 1: iOS-First, Android in Phase 3**

**Why:**
- Achievable
- Proves the concept
- Learn from iOS users
- Clear decision gates

**Timeline:** 9-10 months to v1 launch (both platforms)

---

### If you can hire 1-2 engineers:

**Option 2: iOS + Android from Day 1**

**Hiring plan:**
- 1 native iOS engineer (keyboard + Screen Time)
- 1 native Android engineer (keyboard + app blocking)
- Founder handles Flutter host app

**Why:**
- Launch on both platforms together
- Cross-platform code reuse (Flutter host app)
- Larger TAM

**Timeline:** 9-11 months to v1 launch (both platforms)

---

## What You Need to Decide

### Question 1: What's your resource reality?

- **Solo + AI only:** Must do Option 1 (iOS-First)
- **Solo + AI + 1-2 engineers:** Can do Option 2 (iOS + Android)
- **Solo + AI + 3+ engineers:** Can do Option 2 (iOS + Android) with more parallel work

### Question 2: What's your timeline tolerance?

- **9-10 months:** Option 1 (iOS-First) or Option 2 (with engineers)
- **12+ months:** Option 2 (solo + AI, but risky)

### Question 3: What's your risk tolerance?

- **Low risk tolerance:** Option 1 (iOS-First) — prove concept first
- **Medium risk tolerance:** Option 2 (with engineers) — balance risk and speed
- **High risk tolerance:** Option 2 (solo + AI) — but expect delays

---

## The Bottom Line

**"iOS and Android" means:**

| For solo + AI | Not achievable in v1 (12-14 weeks) |
|---------------|------------------------------------|
| With 1-2 engineers | Achievable in v1 (22-28 weeks) |
| Cross-platform UI savings | Minimal (1-2 weeks) |
| Platform-specific work | Cannot be shared (80-90% of work) |

**The hard truth:** 80-90% of the work is platform-specific (keyboards, app blocking, permissions). Cross-platform UI saves only 10-20%.

**My recommendation:** Start with iOS-First (Option 1), prove the concept, then add Android in Phase 3. If you can hire engineers, reconsider Option 2.

---

**End of analysis.**