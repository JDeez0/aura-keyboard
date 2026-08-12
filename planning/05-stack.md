# Aura — Finalized Tech Stack

**Status:** Locked 2026-07-24. Reflects all six founder decisions. iOS-first v1; Android in Phase 3.

> **CORRECTIONS 2026-07-26** (from [`../docs/audits/claims-verification.md`](../docs/audits/claims-verification.md)):
> the "~60–70 MB" memory cap is **not an Apple figure** and the repo was quoting the optimistic end of an
> unsourced 40–70 MB spread; the Flutter-in-keyboard citation (issue #59753) was **an unrelated linker
> bug** and has been replaced; the benchmark table in §"Source benchmarks" was attributed to a page that
> **does not contain those numbers** and is withdrawn; and the "Core ML is off the table" line conflated
> LiteRT's Core ML *delegate* with **native Core ML**. Each is marked inline below with what it used to
> say. The **stack decisions are unchanged** — every one of them survives on independent grounds.
**Context docs:** [`02-architecture.md`](02-architecture.md) (architecture), [`research/ios-rescope-investigation.md`](../research/ios-rescope-investigation.md) (iOS constraints), [`research/litert-and-small-llm-benchmarks.md`](../research/litert-and-small-llm-benchmarks.md) (runtime/benchmark notes).

> **One-line summary:** Native iOS keyboard (Swift + KeyboardKit) running a tiny on-device classifier → native SwiftUI host app (Kotlin + Jetpack Compose on Android) running a Q4 small LLM via **MLX** (the conversational bot that explains its interventions) → Screen Time for user-customizable app shielding (minutes → capped days) → signal-only cloud (Twilio). **Raw text never leaves the device.**

---

## The two tiers (why the stack splits here)

| | Fast tier (real-time, in keyboard) | Deep tier (reflection, in host app) |
|---|---|---|
| **Where it runs** | Keyboard extension process | Host app (foreground or BG task) |
| **Hard constraint** | iOS keyboard is memory-capped and jetsam-killed on breach. **Apple publishes no figure.** Plan against **48 MB**; design for **<30 MB** | Host app has the full memory budget |
| **Model** | Tiny classifier (~10–30 MB) | Phi-4-mini Q4 (→ LFM2.5-8B-A1B Phase 2) |
| **Latency budget** | <1 ms per event | ~1 s for a short reflection is fine |
| **Runtime** | LiteRT (GPU/Metal) or Core AI (iOS 27) | **MLX / `mlx_lm`** |

This split is **mandatory**, not optional — a 360M+ model blows the keyboard memory cap by an order of magnitude, and no LLM of any size can serve a per-event typing path. *(The specific tok/s figures this line used to quote are withdrawn — see §"Source benchmarks". The margins here are so large that withdrawing them does not weaken the conclusion.)*

---

## Layer-by-layer stack (v1 = iOS)

### 1. Keyboard surface — **NATIVE Swift**
- **Language:** Swift
- **UI:** SwiftUI
- **Library:** ~~[**KeyboardKit**](https://keyboardkit.com)~~ **CORRECTED 2026-08-11 → NONE
  (hand-rolled).** This lock was wrong twice over: (1) the implementation never adopted
  KeyboardKit — the shipping keyboard is Aura's own `KeyboardView`/`KeyView`/layout/gestures
  (hard-won through KNOWN-12, hit-arbitration, chrome); (2) KeyboardKit is **closed-source,
  not "MIT/open-source core"** (VERIFIED: its LICENSE is a Closed Source License; Pro is
  paid: $600/yr min → $6,000/yr for emoji → business tier once app >$1M rev). Per the
  build-vs-buy eval (`docs/research/stack-build-vs-buy.md`) and the founder's
  open-source-first directive, **keep the hand-rolled keyboard; do not adopt KeyboardKit.**
  Its autocomplete Pro tier is separately rejected in `autocorrect-build-vs-buy.md` (its
  affordable license validates over the network → requires Full Access, fatal to Aura's
  privacy promise).
- **Config:** `RequestsOpenAccess = YES`.
- **Memory budget:** design target **<30 MB resident**; planning ceiling **48 MB**. **There is no Apple-documented cap** — evidence spans 40–70 MB, KeyboardKit's "~60–70 MB" is self-hedged, and 48 MB is the tightest well-attested figure ([facebook/react-native#31910](https://github.com/facebook/react-native/issues/31910) `[anecdote]`). The documented way to ask is **`os_proc_available_memory()`** at runtime ([Apple](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit) `[apple]`, retrieved 2026-07-26) — call it at launch and log it. Test on a physical device; the simulator enforces nothing. *(Was: "keep total footprint <50 MB to stay safely under the ~60–70 MB Jetsam cap" — a hedge that had become a hard constraint through repetition.)*
- **This is why the native decision above was made — the record, not a live tradeoff:** the keyboard was always going to be native Swift (Flutter cannot run there at all — see `02-architecture.md` §2.1). The open question earlier drafts of this repo carried was whether the *host app* should be Flutter, on the theory that one codebase could serve both platforms' UI. That question is closed: the host app that actually exists (`app-host/ios/AuraHost/`, `android/app/`) is native SwiftUI/Kotlin end to end, no Flutter dependency anywhere in the repo (OD-2 / [#36](https://github.com/JDeez0/aura-keyboard/issues/36); see `02-architecture.md` §2.2). The reasoning that closed it: Flutter's own documentation states it *"doesn't fully support running app extensions in debug mode on physical devices … because a physical device might run out of memory"* and that it is *"advisable to only modify an app extension's UI if the app extension supports at least 100MB of memory"* ([Flutter docs — iOS app extensions](https://docs.flutter.dev/platform-integration/ios/app-extensions), Flutter 3.44.7, updated 2026-06-08) `[primary]`. **100 MB is roughly double the tightest keyboard figure**, and losing debug-on-device in the one target that can only be validated on a device is disqualifying on its own. *(This bullet previously cited [Flutter issue #59753](https://github.com/flutter/flutter/issues/59753). That issue is a 2020-06-18 `ld: framework not found Flutter` linker misconfiguration, closed in under a day, mentioning neither memory nor crashes. The citation was wrong; the decision was right. See `04-risk-register.md` R17.)*

### 2. Fast classifier tier (in-keyboard, real-time)
- **Model:** a **content classifier** (3-class: neutral / escalating / high-regret-risk), ~10–30 MB. The task is **regret-risk from semantic content**, not generic emotion labeling. Architectures that fit the keyboard budget: **FastText** or **char-CNN** (INT8). See `06-classifier-design.md` for why transformers don't fit the keyboard process and why content — not typing-speed — is the signal.
- **Runtime:** **LiteRT** with the **GPU delegate (Metal)** — genuinely cross-platform so the same model file runs on Android later.
  - *Q8 caveat:* int8 models run on the GPU delegate but **cannot reach the ANE through LiteRT's Core ML *delegate***, which is float-only. For a tiny classifier this is irrelevant; if you want ANE acceleration through LiteRT, use fp16. **This is a property of the delegate, not of Core ML** — native Core ML is a different framework and is not excluded (see §"Source benchmarks").
  - *iOS 27+:* consider **Core AI** as the Apple-native alternative runtime.
- **Data handling:** in-RAM **ring buffer**; process → emit derived signal → **discard text**. No persistence, ever (privacy moat, risk R4).

### 3. Host / config app — **NATIVE, per platform**
> Earlier drafts of this section specced Flutter, on the theory that one codebase could serve both
> platforms' UI. That was never built — see §1 "Why not Flutter" above and `02-architecture.md` §2.2
> (OD-2 / [#36](https://github.com/JDeez0/aura-keyboard/issues/36)).

- **iOS:** SwiftUI, in `app-host/ios/AuraHost/` (75+ Swift files, hundreds of passing XCTests). Built as
  `Aura.xcodeproj`, generated via XcodeGen from `app-host/ios/project.yml`.
- **Android:** Kotlin + Jetpack Compose, in `android/app/`.
- **No shared UI codebase between platforms** — each is single-language end to end.
- **Secure storage:** iOS uses the platform Keychain directly, with **Keychain Sharing + App Group** in
  both targets' entitlements so the keyboard can read config (`accessibility: first_unlock`). Android
  uses `EncryptedSharedPreferences`/Android Keystore. Neither needs a cross-language storage plugin —
  see §7 below.

### 4. Deep LLM tier (in host app) — **MLX**
- **Runtime:** **MLX**, via **`mlx-swift`** — Apple-native, Swift bindings, Metal/ANE-accelerated, one-line model loading. Chosen for smoothest development on iOS + iPhone 15 testing.
- **Integration seam:** native Swift, no bridge of any kind. `app-host/ios/AuraHost/Core/Reflection/MLXReflectionEngine.swift` defines `protocol LanguageModelRunning` — the real integration seam that exists today, not yet wired to a loaded model. There is no Dart, no isolate, no FFI, and no Flutter package in this path; the earlier plan (`lib_mlx`, a v0.1.1/"Phase 0" Flutter package) is moot because there is no Flutter host to bind it into.
- **Build gotcha:** SwiftPM can't compile Metal shaders → the final MLX build must go through **Xcode** (not `swift build`).
- **Model (v1):** **Phi-4-mini** (3.8B, **MIT license**) at **Q4** — **2.16 GB of safetensors before KV cache** ([mlx-community/Phi-4-mini-instruct-4bit](https://huggingface.co/mlx-community/Phi-4-mini-instruct-4bit), 2025-03-05) `[primary]`. *(The repo has also stated 2 GB, 2.4 GB and 2.7 GB in three other places; 2.16 GB is the measured figure.)* Strong reasoning/reflection, no licence review needed. **Sizing caveat:** the founder's device is a base iPhone 15 with 6 GB of RAM, not the 8 GB iPhone 15 Pro every cited benchmark used.
- **Model (Phase 2 swap-in):** **LFM2.5-8B-A1B** — best on-device agent (~30 tok/s, reasoning-first MoE). Swap once you can benchmark on the iPhone 15 and after reviewing Liquid's license. Swapping is a model-file + prompt-template change, not an architecture change.
- **Format:** GGUF Q4_K_M (or MLX's native `.mlmodel` / safetensors if staying on the MLX path).
- **Runner pattern:** the model is loaded once behind `LanguageModelRunning` and kept resident for the process lifetime — no per-call reload. Android's equivalent runner is llama.cpp (Vulkan) or LiteRT, native Kotlin.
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
- **Android:** shared `SharedPreferences`/`DataStore` for keyboard↔app config.
- **No cross-language bridge layer** (no Pigeon, no `flutter_secure_storage`): each platform is
  single-language end to end, so there is no cross-language boundary to bridge. See §3.

### 8. Notifications
- Local notifications + **Time Sensitive** (`UNNotificationInterruptionLevel.timeSensitive`).
- **Not** Critical Alert (Apple won't grant it for a wellness app).

### 9. Backend / cloud — **minimal, signal-only**
- **Twilio** — SMS/voice to user or accountability partner. Carries **only the derived signal** + pre-written reminder, **never raw text**.
- **Anonymous crash reporting** (e.g. Sentry with PII scrubbing).
- **Opt-in aggregate stats** (counts/scores only).
- **No cloud inference of text — ever.** (Privacy moat; decision #5.)

### 10. Dev / ops
- **Repo:** monorepo — `app-host/ios/`, `android/`, `classifier/`, `docs/` (Android dirs land fully in Phase 3).
- **CI:** GitHub Actions — `.github/workflows/ios-build.yml` generates `Aura.xcodeproj` via XcodeGen and builds/tests the native **iOS host app** (scheme `AuraHost`, in `app-host/`), plus `swift.yml`/`parity.yml`/`python.yml` for the classifier and its Swift port. There is no Flutter build target.
- **Model distribution:** **download-on-first-launch** to documents dir (don't bundle a 300 MB–2 GB model in the IPA).
- **Testing device:** founder's **iPhone 15** (paid Apple Developer account already active).

---

## What changes in Phase 3 (Android)
The stack is designed so Android reuses most of it:
- **Keyboard:** Kotlin + Jetpack Compose, `InputMethodService` (native, mirroring iOS).
- **Fast classifier:** **same LiteRT model file** (GPU delegate → OpenCL/Vulkan).
- **Host app:** native **Kotlin + Jetpack Compose** (no shared codebase with iOS — see OD-2 / [#36](https://github.com/JDeez0/aura-keyboard/issues/36)).
- **Deep LLM:** llama.cpp (Vulkan) or LiteRT instead of MLX (MLX is Apple-only). Same model file.
- **Restriction:** **not AccessibilityService** — `docs/audits/threat-model.md` AB-5a refuses it outright as a hard anti-abuse constraint (same capability profile as stalkerware), independent of Google's own policy restrictions and Android 17 Advanced Protection Mode's revocation of existing grants (`docs/android/feasibility.md` §1.4). Instead: a `FOREGROUND_SERVICE_SPECIAL_USE` service polls **`UsageStatsManager.queryEvents`** (`PACKAGE_USAGE_STATS`) for `ACTIVITY_RESUMED` on a pre-selected package, then draws a **`TYPE_APPLICATION_OVERLAY`** block screen — the real-time overlay pause screen Android can do that iOS can't. `FOREGROUND_SERVICE_SPECIAL_USE` (Android 14+) with honest `<property>`. See `02-architecture.md` §2.3 and `docs/android/feasibility.md` §1.5.
- **Background:** WorkManager + `specialUse` FGS.

---

## Quick reference: the three things most likely to bite

1. **Keyboard memory cap — unknown, plan against 48 MB.** Keep the keyboard surface lean, design for <30 MB resident, call `os_proc_available_memory()` at launch, and measure on the physical device rather than the simulator.
2. **Q8 can't reach the ANE through LiteRT's *Core ML delegate*.** That delegate is float-only, so use fp16 if you want ANE acceleration for the classifier through LiteRT. **This says nothing about native Core ML**, which is a separate framework with a separate format — see §"Source benchmarks".
3. **Screen Time is user-overridable.** The user can always toggle off "Apps with Screen Time Access." That's by design; Aura can't be a hard lock on a consumer device. The moat is the *content-awareness*, not the lock strength.

---

## Source benchmarks that informed the model/runtime choices — **WITHDRAWN 2026-07-26**

This section used to read:

> - SmolLM2-360M Q8 on iPhone 15 Pro: **50–80 tok/s** (llama.cpp) — confirms ~400M Q8 is fast enough for a deep tier, but weaker reasoning than Phi-4-mini / LFM2.5.
> - LiteRT GPU delegate: cross-platform (Metal on iOS, OpenCL/Vulkan on Android), 1.4× faster than legacy TFLite GPU.
> - LFM2.5-8B-A1B: ~30 tok/s on phones, reasoning-first MoE — the Phase-2 upgrade path.

**The first line is not supported by its source.** It was attributed to
`classic.yarnpkg.com/en/package/@runanywhere/llamacpp`. That package's README, pulled directly from the
npm registry on 2026-07-26 ([registry.npmjs.org/@runanywhere/llamacpp](https://registry.npmjs.org/@runanywhere/llamacpp),
package modified 2026-07-14), contains **zero occurrences of "tok", "iPhone" or "benchmark"** and none
of the digits 50/80/15/25. `SmolLM2 360M Q8_0` appears once, as a placeholder model id in a usage
snippet whose download URL is literally `https://example.invalid/model.gguf`. **The conclusion that the
deep tier is "fast enough" therefore has no evidence behind it.** The 1.4× LiteRT figure is a
first-party vendor announcement not retrieved within audit budget; the LFM2.5 figure traces to Liquid
AI's own launch blog `[vendor]`.

**Treat every throughput number in this repo as UNMEASURED until B1 runs on a device.** Note also that
every published benchmark the repo cites is for an **iPhone 15 Pro** (A17 Pro, 8 GB); the founder's
device is a base **iPhone 15** (A16, 6 GB), and Apple Intelligence — hence Foundation Models — is
restricted to "iPhone 15 Pro models, and iPhone 16 models or later"
([Apple Support 121115](https://support.apple.com/en-us/121115), retrieved 2026-07-26) `[apple]`.

### The one comparison that *is* measured, and it changes the runtime question

| Path (same model) | Throughput | Peak RAM |
|---|---|---|
| **Core ML / ANE** | 27.9 tok/s | **241 MB** |
| **MLX** | 61.2 tok/s | **1,279 MB** |

§4 above picks MLX partly because "the Core ML / Neural Engine path is off the table." **That
conflated LiteRT's Core ML *delegate* (float-only, so int8 can't reach the ANE) with native Core ML
(a different framework, different format, no such constraint).** For Aura's actual deep-tier workload —
a short explanation generated occasionally after an intervention — 2.2× less throughput is imperceptible
and **5.3× less peak RAM** is the difference between loading and being jetsam-killed. This does not
overturn the MLX choice; it means the choice was never actually made. Feeds OD-1 and
`docs/research/on-device-llm-decision.md`.

- Full notes and the correction header: [`research/litert-and-small-llm-benchmarks.md`](../research/litert-and-small-llm-benchmarks.md).
