# Aura — Finalized Tech Stack

**Status:** Locked 2026-07-24. Reflects all six founder decisions. iOS-first v1; Android in Phase 3.
**Context docs:** [`02-architecture.md`](02-architecture.md) (architecture), [`research/ios-rescope-investigation.md`](../research/ios-rescope-investigation.md) (iOS constraints), [`research/litert-and-small-llm-benchmarks.md`](../research/litert-and-small-llm-benchmarks.md) (runtime/benchmark notes).

> **One-line summary:** Native iOS keyboard (Swift + KeyboardKit) running a tiny on-device classifier → Flutter host app running a Q4 small LLM via **MLX** (the conversational bot that explains its interventions) → Screen Time for user-customizable app shielding (minutes → capped days) → signal-only cloud (Twilio). **Raw text never leaves the device.**

---

## The two tiers (why the stack splits here)

| | Fast tier (real-time, in keyboard) | Deep tier (reflection, in host app) |
|---|---|---|
| **Where it runs** | Keyboard extension process | Host app (foreground or BG task) |
| **Hard constraint** | iOS keyboard **~60–70 MB memory cap** | Host app has the full memory budget |
| **Model** | Tiny classifier (~10–30 MB) | Phi-4-mini Q4 (→ LFM2.5-8B-A1B Phase 2) |
| **Latency budget** | <1 ms per event | ~1 s for a short reflection is fine |
| **Runtime** | LiteRT (GPU/Metal) or Core AI (iOS 27) | **MLX / `mlx_lm`** |

This split is **mandatory**, not optional — a 360M+ model blows the keyboard memory cap, and an 11–80 tok/s LLM can't serve a real-time typing path.

---

## Layer-by-layer stack (v1 = iOS)

### 1. Keyboard surface — **NATIVE Swift**
- **Language:** Swift
- **UI:** SwiftUI
- **Library:** [**KeyboardKit**](https://keyboardkit.com) — handles `UIInputViewController`, Full Access, next-keyboard switching, the iOS-18 SwiftUI `Link` workaround for opening the host app.
- **Config:** `RequestsOpenAccess = YES`.
- **Memory budget:** keep total footprint **<50 MB** to stay safely under the ~60–70 MB Jetsam cap. Test on the **iPhone 15** (physical device — simulator lies about memory).
- **Why not Flutter:** the Flutter engine alone exceeds the keyboard memory cap and is not supported in keyboard extensions (Flutter issue #59753).

### 2. Fast classifier tier (in-keyboard, real-time)
- **Model:** a **content classifier** (3-class: neutral / escalating / high-regret-risk), ~10–30 MB. The task is **regret-risk from semantic content**, not generic emotion labeling. Architectures that fit the keyboard budget: **FastText** or **char-CNN** (INT8). See `06-classifier-design.md` for why transformers don't fit the keyboard process and why content — not typing-speed — is the signal.
- **Runtime:** **LiteRT** with the **GPU delegate (Metal)** — genuinely cross-platform so the same model file runs on Android later.
  - *Q8 caveat:* int8 models run on the GPU delegate but **cannot use the iOS Core ML / Neural Engine delegate** (Core ML is float-only). For a tiny classifier this is irrelevant. If you ever want Neural Engine acceleration, use fp16.
  - *iOS 27+:* consider **Core AI** as the Apple-native alternative runtime.
- **Data handling:** in-RAM **ring buffer**; process → emit derived signal → **discard text**. No persistence, ever (privacy moat, risk R4).

### 3. Host / config app — **FLUTTER**
- **Framework:** Flutter (iOS now, Android reuses the codebase in Phase 3).
- **Flutter↔native bridge:** [**Pigeon**](https://pub.dev/packages/pigeon) for type-safe contracts (not hand-rolled `MethodChannel`).
- **Secure storage:** [**flutter_secure_storage**](https://pub.dev/packages/flutter_secure_storage) — Keychain on iOS with `accessibility: first_unlock` (so the keyboard can read config). Add **Keychain Sharing + App Group** to both targets' entitlements or writes silently fail.

### 4. Deep LLM tier (in host app) — **MLX**
- **Runtime:** **MLX** + [`mlx_lm`](https://mlx-framework.org/) — Apple-native, Swift bindings, Metal/ANE-accelerated, one-line model loading. Chosen for smoothest development on iOS + iPhone 15 testing.
- **Flutter binding risk (hurdle H3):** the `lib_mlx` Flutter package is v0.1.1 / "Phase 0." If it's not production-ready at Phase 2, fall back to (a) a **native SwiftUI reflection screen** using `mlx-swift` directly (the WWDC-2025-blessed path), or (b) **llama.cpp via FFI** (the mature Flutter-LLM path). Keep options open; the deep LLM is Phase 2, not Phase 1.
- **Build gotcha:** SwiftPM can't compile Metal shaders → the final MLX build must go through **Xcode** (not `swift build`).
- **Model (v1):** **Phi-4-mini** (3.8B, **MIT license**) at **Q4**. Strong reasoning/reflection, ship-no-legal-review.
- **Model (Phase 2 swap-in):** **LFM2.5-8B-A1B** — best on-device agent (~30 tok/s, reasoning-first MoE). Swap once you can benchmark on the iPhone 15 and after reviewing Liquid's license. Swapping is a model-file + prompt-template change, not an architecture change.
- **Format:** GGUF Q4_K_M (or MLX's native `.mlmodel` / safetensors if staying on the MLX path).
- **Runner pattern:** long-lived Dart **isolate** (`Isolate.spawn` + `ReceivePort`/`SendPort`) bridging to MLX via FFI. **Keep the model loaded** across calls — don't use `Isolate.run()`, which reloads every call (1–3 s penalty).
- **Where it physically runs:** the **host app process** — never the keyboard.

### 5. App restriction layer (iOS) — **Screen Time suite**
- **FamilyControls** (entitlement required — request early via paid dev account) → `FamilyActivityPicker` for the user to **pre-select** danger apps at onboarding.
- **DeviceActivity** + **`DeviceActivityMonitor` extension** → apply/lift shields on a **user-customizable duration per rule** (minutes → a sane max cap, with critical apps exempt). The "delayed shield" pattern (proven by competitors like *one sec*) is the model; Aura extends it to user-chosen windows.
- **ManagedSettings** → applies the shield.
- **ShieldConfiguration** + **ShieldAction** extensions → custom blocking UI.
- **Hard limit:** shields apply to the **pre-selected set**, not dynamically to "whatever they opened." Real-time content cannot trigger a shield on a new app. (See the investigation doc.)

### 6. Background execution (iOS)
- **`BGProcessingTask`** (idle-only) — nightly model warm-up + insights aggregation. Real-time work stays in the keyboard.
- Set `UIBackgroundModes = processing`; always set `expirationHandler`.

### 7. IPC & shared storage (keyboard ↔ app)
- **App Groups** + shared container (`UserDefaults(suiteName:)`, shared `FileManager`).
- **Keychain Sharing** (App Group in `keychain-access-groups`).
- **`NSXPCConnection`** (iOS 17.4+) if live IPC is needed.

### 8. Notifications
- Local notifications + **Time Sensitive** (`UNNotificationInterruptionLevel.timeSensitive`).
- **Not** Critical Alert (Apple won't grant it for a wellness app).

### 9. Backend / cloud — **minimal, signal-only**
- **Twilio** — SMS/voice to user or accountability partner. Carries **only the derived signal** + pre-written reminder, **never raw text**.
- **Anonymous crash reporting** (e.g. Sentry with PII scrubbing).
- **Opt-in aggregate stats** (counts/scores only).
- **No cloud inference of text — ever.** (Privacy moat; decision #5.)

### 10. Dev / ops
- **Repo:** monorepo — `keyboard-ios/`, `app-flutter/`, `backend/`, `docs/` (Android dirs land in Phase 3).
- **CI:** GitHub Actions — build + test the iOS keyboard target + the Flutter app.
- **Model distribution:** **download-on-first-launch** to documents dir (don't bundle a 300 MB–2 GB model in the IPA).
- **Testing device:** founder's **iPhone 15** (paid Apple Developer account already active).

---

## What changes in Phase 3 (Android)
The stack is designed so Android reuses most of it:
- **Keyboard:** Kotlin + Jetpack Compose, `InputMethodService` (native, mirroring iOS).
- **Fast classifier:** **same LiteRT model file** (GPU delegate → OpenCL/Vulkan).
- **Host app:** **same Flutter codebase**.
- **Deep LLM:** llama.cpp (Vulkan) or LiteRT instead of MLX (MLX is Apple-only). Same model file.
- **Restriction:** **AccessibilityService** + **UsageStatsManager** + **`SYSTEM_ALERT_WINDOW`/`TYPE_APPLICATION_OVERLAY`** foreground service — the real-time overlay pause screen Android can do that iOS can't. `FOREGROUND_SERVICE_SPECIAL_USE` (Android 14+) with honest `<property>`.
- **Background:** WorkManager + `specialUse` FGS.

---

## Quick reference: the three things most likely to bite

1. **Keyboard memory cap (60–70 MB).** Keep the keyboard surface lean. Test memory on the physical iPhone 15, not the simulator.
2. **Q8 can't use Core ML/Neural Engine on iOS.** If you want ANE acceleration for the classifier, use fp16. (For the deep LLM on MLX this doesn't apply — MLX handles its own Metal path.)
3. **Screen Time is user-overridable.** The user can always toggle off "Apps with Screen Time Access." That's by design; Aura can't be a hard lock on a consumer device. The moat is the *content-awareness*, not the lock strength.

---

## Source benchmarks that informed the model/runtime choices
- SmolLM2-360M Q8 on iPhone 15 Pro: **50–80 tok/s** (llama.cpp) — confirms ~400M Q8 is fast enough for a deep tier, but weaker reasoning than Phi-4-mini / LFM2.5.
- LiteRT GPU delegate: cross-platform (Metal on iOS, OpenCL/Vulkan on Android), 1.4× faster than legacy TFLite GPU.
- LFM2.5-8B-A1B: ~30 tok/s on phones, reasoning-first MoE — the Phase-2 upgrade path.
- Full notes: [`research/litert-and-small-llm-benchmarks.md`](../research/litert-and-small-llm-benchmarks.md).
