# Aura — Target Architecture (buildable v1)

**Goal of this doc:** define a v1 of Aura that delivers the deck's *spirit* (content-aware, in-the-moment self-regulation) while staying inside what the July-2026 platform APIs actually permit. Every constraint below is sourced from the two research sweeps.

This is **architecture**, not system design — the stack, the components, the boundaries. Sequencing lives in `03-build-plan.md`.

---

## 0. The hard constraints we design around (non-negotiable)

From the research, these cannot be engineered around — they shape everything:

> **ID note (2026-07-26):** these platform constraints were previously numbered `C1–C8`, which collided with the classifier tickets `C1–C5` in `07-phase1-tasks.md`. They are now `CON1–CON8`. See `07-phase1-tasks.md` §"ID namespaces".

> **Three of these were corrected on 2026-07-26** after a verification audit
> ([`../docs/audits/claims-verification.md`](../docs/audits/claims-verification.md)). CON1 stated a
> number Apple does not publish; CON2 asserted something Apple's documentation does not say and appears
> to contradict; CON3 named the wrong constraint and the entire v1 re-scope was built on it. Each row
> below records what it used to say.

| # | Constraint | Status | Source |
|---|---|---|---|
| CON1 | iOS keyboard extension is memory-capped and jetsam-killed on breach → no LLM, no Flutter engine in the keyboard process. **The number is unknown.** Evidence spans **40–70 MB**; the tightest well-attested figure is **48 MB**; KeyboardKit's "~60–70 MB" is explicitly hedged *"based on the device and iOS version"*. **Apple publishes no figure.** Plan against **48 MB**, design for **<30 MB resident**, and call `os_proc_available_memory()` at launch to learn the real budget on the device you are on. | ⚠️ **corrected — was "~60–70 MB memory cap" stated as fact** | [Apple — increased-memory-limit](https://developer.apple.com/documentation/bundleresources/entitlements/com.apple.developer.kernel.increased-memory-limit) `[apple]` (2026-07-26) · [KeyboardKit](https://docs.keyboardkit.com/documentation/keyboardkit/developer-memory-management/) `[vendor]` · [RN#31910](https://github.com/facebook/react-native/issues/31910) `[anecdote]`. Full spread: `04-risk-register.md` R6 |
| CON2 | **UNVERIFIED — see below.** Whether `Allow Full Access` is technically required to *read* typed text is an open question, not a settled constraint. What *is* settled: Full Access gates network access and the shared container, and Apple's prompt warns the user it is a keylogger. | 🔴 **unverified — was asserted as fact in both directions** | [App Extension PG — Custom Keyboard](https://developer.apple.com/library/archive/documentation/General/Conceptual/ExtensibilityPG/CustomKeyboard.html) `[apple]` (2026-07-26) |
| CON3 | iOS has **no `SYSTEM_ALERT_WINDOW`** for 3rd-party apps; Screen Time shields are the only way to block apps, and the shieldable set must be **pre-selected by the user** through `FamilyActivityPicker` (opaque tokens, no app enumeration). **Shields themselves ARE applied by imperative runtime writes — the constraint is pre-selection plus process lifecycle (CON4), not scheduling.** | ⚠️ **corrected — was "only on pre-selected apps + schedules, not real-time-content-driven"** | [Apple — ManagedSettingsStore](https://developer.apple.com/documentation/managedsettings/managedsettingsstore) `[apple]` (2026-07-26) · [expo-app-blocker](https://github.com/eylonshm/expo-app-blocker) `[primary]` (2026-07-18). See `04-risk-register.md` R1 |
| CON4 | iOS keyboard can't be launched as a foreground service, and **nothing wakes the host app when a rule fires**: Guideline 4.4.1 — keyboard extensions "must not: Launch other apps besides Settings" — and `BGProcessingTask` is idle-only and cannot be scheduled on demand. This, not CON3, is what makes the shield non-real-time. | ⚠️ **strengthened** | [App Store Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) `[apple]` (updated 2026-06-08) · BGProcessingTask docs. See R29 / KNOWN-5 |
| CON5 | Android IME + `SYSTEM_ALERT_WINDOW` are real capabilities but under **heavy Play scrutiny**; misuse = suspension. `AccessibilityService` is not merely scrutinized — it is **refused outright** as a hard anti-abuse constraint (AB-5a, §2.3), independent of Play policy. | ⚠️ **corrected 2026-07-26 — previously listed `AccessibilityService` as an available-but-risky capability** | Android accessibility guide · `docs/audits/threat-model.md` AB-5a |
| CON6 | Real-time classification can't wait for an LLM. *(The specific tok/s figures the repo used to quote here are unmeasured — see §4. The conclusion is safe by orders of magnitude: any LLM is ≥100× the keyboard's per-event budget.)* | ⚠️ **numbers withdrawn, conclusion stands** | `research/litert-and-small-llm-benchmarks.md` §0 |
| CON7 | **No keystroke persistence.** A mental-health-adjacent keylogger is an existential security risk. | | (derived, §3) |
| CON8 | **No medical claims in v1.** Wellness-only; suicide-detection deferred. | | FDA SaMD risk |
| CON9 | **No keystroke *timing* features, ever.** Message *length* is safe; the interval between two keys is biometric data under the EU AI Act and Washington RCW 19.373. Crossing this line makes Aura an emotion-recognition system at the 7%-of-turnover penalty tier. Full table of safe/forbidden features in `04-risk-register.md` R30. | 🆕 **new 2026-07-26** | EU AI Act Commission Guidelines on Prohibited AI Practices ¶251 `[primary]` · RCW 19.373.010(4)(b) `[primary]` |

### CON2 in full — what is actually known

Apple's *Configuring open access for a custom keyboard* enumerates what a keyboard has **without** open
access: *"Ability to perform all the normal duties expected of a basic keyboard · Access to a common
words lexicon · Access to the text shortcuts list · No access to the file system apart from the
keyboard's own sandbox container, and **read-only access to the containing app's shared containers** ·
No access to microphone and speaker · No ability to participate in iCloud, Game Center, or In-App
Purchase."*

**`UITextDocumentProxy` is not on that restricted list.**

| Reading | Argument | Consequence if true |
|---|---|---|
| **Reads work without Full Access** | The restriction list is enumerative and omits the document proxy. Three independent workstreams reached this reading. | The classifier and the in-keyboard nudge work with Full Access OFF. Full Access is needed only to **write** signals back to the host app. It becomes a **policy consent gate**, not a technical requirement — which changes the onboarding order, the Full Access copy, the offline-keyboard spec, and arguably `00-v1-scope.md` §A-1. |
| **Reads require Full Access** | The same Apple page describes read-only access to shared containers *without* open access, implying writes are what open access unlocks; several third-party keyboards behave as though reads are gated. | CON2 stands as originally written and R11 (Full Access conversion) remains a technical necessity. |

**Neither is verified. Do not assert either.** One hour on a Mac with a device settles it: build the
keyboard, turn Full Access OFF, log `documentContextBeforeInput` and `documentContextAfterInput`
(`pre-flight/spike-1-keyboard-read/`). Record the result here and delete this table.

> **Research pass, 2026-07-27 — the "Reads require Full Access" row rests on a conflation, once you read
> the source precisely.** The "read-only access to the containing app's shared containers" sentence quoted
> above is specifically about the **App Group file-system container** (`UserDefaults(suiteName:)`, shared
> `FileManager` access) — **not** `UITextDocumentProxy`. Citing it as evidence about text reading is a
> misreading; it answers "can the keyboard read the App Group without Full Access" (yes), a different
> question. Stronger evidence now on the "reads work" side, from Apple's current
> [Creating a Custom Keyboard](https://developer.apple.com/documentation/uikit/creating-a-custom-keyboard)
> guide (retrieved 2026-07-27), which is internally consistent only one way: `RequestsOpenAccess` is
> documented as needed *"if your keyboard needs access to network resources, to write to a shared group
> container, or other capabilities"* — reading text is not among the reasons given — while the same guide
> describes `textDocumentProxy` as the mechanism for autocorrect/autocomplete, and autocorrect is
> separately promised to function in the default (no-open-access) mode. If the proxy required Full Access,
> that would be self-contradictory. This pattern is stable across a decade of Apple documentation (the
> 2014-era archived App Extension Programming Guide's restriction table matches today's page almost
> verbatim on this point). No Apple engineer statement (DTS or otherwise) was found asserting this
> outright in either direction after a thorough Developer Forums search — **the evidence is an unbroken
> chain of implication, not a citable confirmation.** One specific miscitation trap to avoid: a real Apple
> "Documentation Engineer" forum reply saying keyboards have "No access to the text input by the user" (thread 50401) is about the **Messages app extension** (`MSMessagesAppViewController`), a completely
> different, non-keyboard extension point — it has been mistaken for a keyboard-extension statement before
> and must not be cited here. **Net effect: the "reads work without Full Access" reading is now
> substantially better-evidenced, but still requires the device test to move from "strongly implied" to
> "verified."**

**The decision that follows either way** is a real one and should be weighed rather than defaulted:
Full Access is the only *consent signal the keyboard process can observe*. Analysing text the user never
consented to analyse — even locally, even ephemerally — is arguably worse for trust than the permission
prompt is for conversion. Tracked as OD-9.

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
                       │
                       │  ⚠️  GAP (CON4 / R29 / KNOWN-5): on iOS **nothing
                       │      consumes this until the user next opens Aura.**
                       │      No supported way exists for a keyboard extension
                       │      to launch or signal its containing app, and
                       │      BGProcessingTask is idle-only. The nudge is
                       │      real-time; the shield is not.
                       │
┌──────────────────────▼────────────────────────────────────────────────┐
│ HOST / CONFIG APP (native: SwiftUI on iOS, Kotlin+Compose on Android) │
│  • holds the DEEP LLM (small, Q4) for reflection/CBT                  │
│  • logs derived SIGNALS (not text) → user's insights                  │
│  • schedules Screen Time shields on PRE-SELECTED apps                 │
│  • fires notifications / SMS / accountability-partner                 │
│  • onboarding, rules, model download, billing                         │
└───────────────────────────────────────────────────────────────────────┘
```

**What's intentionally gone vs the deck:** real-time app-disabling driven by content. **Note the reason changed on 2026-07-26** — it is *not* that Screen Time cannot apply a shield dynamically (it can; CON3). It is that (a) the shieldable set must be pre-selected, so "shield whatever they just opened" is impossible, and (b) **no process is alive to make the call at the moment of detection** (CON4). Deferred on Android for v1 safety. Real-time intervention is delivered **inside the keyboard view itself**, which you fully own on both platforms.

> **This reason is under active test.** If a keyboard extension can hold
> `com.apple.developer.family-controls` and write `ManagedSettingsStore().shield.applications`, (b)
> disappears and the deck's original loop becomes buildable for the pre-selected set. Nothing in Apple's
> documentation forbids it; `DeviceActivityMonitor` and `ShieldAction` extensions do write to the store.
> No public implementation from a keyboard extension was found, and no Apple statement either way.
> **Unverified hypothesis.** One-day device spike; see `04-risk-register.md` R1.

**What's preserved:** content-aware, in-the-moment detection; multi-channel nudges; app restriction (just **scheduled/pre-selected**, not real-time-content-driven); personalization; accountability partner.

---

## 2. Component map

### 2.1 Keyboard surface (native on both platforms)

**iOS — SwiftUI + KeyboardKit**
- `UIInputViewController` subclass; `RequestsOpenAccess = YES`.
- **TWO MODES (App Store requirement, hurdle H1):** the keyboard must be **functional with Full Access OFF** (real keys, bundled autocorrect lexicon, next-keyboard/globe button, static reflection prompt) and **content-aware with Full Access ON**. Detect at runtime via `hasFullAccess`; **never hard-block typing.** A keyboard that does nothing until Full Access is enabled is rejected.
- Reads via `UITextDocumentProxy` (text before/after cursor). Cannot see `secureTextEntry` fields (system swaps keyboard) — accept this.
- UI: the standard key layout + a collapsible **reflect card** region that we control. This card is the real-time intervention surface.
- Memory budget: **design target <30 MB resident**, planning ceiling **48 MB** (CON1 — the number is unknown; do not plan against 60–70 MB). Log `os_proc_available_memory()` at launch. Use **weak/unowned** refs to `UIInputViewController` to avoid leaks (hurdle H4).

**Android — Kotlin + Jetpack Compose, `InputMethodService`**
- `onCreateInputView()` returns a Compose view; reads via `InputConnection`.
- `onStartInput(EditorInfo)` to adapt per field type.
- Can additionally host a **floating overlay** via `SYSTEM_ALERT_WINDOW` + `TYPE_APPLICATION_OVERLAY` (Android-only feature; iOS has no equivalent) for a richer pause screen. Gate behind the FGS below.

**In-keyboard ML — the FAST tier (cross-platform core)**
- A **tiny classifier**, not an LLM (~10–30 MB). **Primary signal = semantic content of what's typed** — the core product insight ("understands the content of what someone is typing"). The task is framed as **escalation / regret-risk in a message**, **not** generic emotion labeling (which is inaccurate and biased — see `06-classifier-design.md`). **Length is a contextual modulator** (the founder's "lengthy messages" problem), not the detection basis; behavioral cues modulate *when* to nudge, not *whether* content is escalating.
- **Event-triggered sampling** (analyze the current message buffer on a timer / length-threshold), not per-keystroke — battery (H5) and accuracy both favor batching.
- Runs in-process via **ONNX Runtime Mobile** or **LiteRT** (both support the constrained extension process; Core AI on iOS 27 is the Apple-native path).
- **Ring buffer of last N characters / last M seconds; process → emit score → discard text.** No persistence in the keyboard (CON7).

### 2.2 Host / config app (native, per platform)

> **Decision made by default, 2026-07-26 (OD-2 / [#36](https://github.com/JDeez0/aura-keyboard/issues/36)).**
> Earlier drafts of this doc specced a Flutter host app on the theory that one codebase could serve
> both platforms' UI. That was never built. What exists is 100% native: `app-host/ios/AuraHost/`
> (75+ Swift files, SwiftUI, hundreds of passing XCTests) on iOS and `android/app/` (Kotlin) on
> Android — no `pubspec.yaml`, no `.dart` file, no Flutter dependency anywhere in the repo. This
> section now describes the thing that actually ships.

**iOS — SwiftUI**, in `app-host/ios/AuraHost/`. Built as `Aura.xcodeproj`, which is *generated* (via
XcodeGen, not hand-written) from `app-host/ios/project.yml` — see `docs/ios-xcodeproj-generation.md`
for how that runs without owning a Mac.

**Android — Kotlin + Jetpack Compose**, in `android/app/`.

**No shared UI codebase between platforms.** That tradeoff was accepted, not hidden: it costs
iOS/Android UI duplication, which is what native always costs, in exchange for (a) the mature
`mlx-swift` binding for the deep-tier LLM instead of the "Phase 0" `lib_mlx` Flutter package, and
(b) platform-idiomatic integration with Screen Time (iOS) and `UsageStatsManager`/overlay (Android)
instead of a bridge layer in front of both. See `05-stack.md` §1 "Why not Flutter" for the fuller
rationale trail.

Responsibilities are the same on both platforms:

- **Onboarding & rule builder** ("if I type X-feeling stuff for Y seconds, do Z").
- **Model manager:** downloads the deep LLM on first launch to documents dir (not bundled — keep IPA/APK small).
- **Deep-tier LLM runner:** native Swift via **`mlx-swift`** on iOS (see `app-host/ios/AuraHost/Core/Reflection/MLXReflectionEngine.swift` and its `LanguageModelRunning` protocol — the integration exists, not yet model-backed), llama.cpp (Vulkan) or LiteRT on Android. Model: **LFM2.5-8B-A1B** (best on-device agent/reasoning MoE, ~30 tok/s phone) or **Phi-4-mini** (MIT, strong reasoning) — Q4_K_M. Used for reflection prompts, CBT-style responses, daily summaries — never in the real-time path.
- **Insights:** aggregates derived *signals* (not text) into trends ("you escalated 3× this week, mostly late at night").
- **Notifications & comms:** triggers local notifications, optional SMS via Twilio, optional accountability-partner ping.
- **Screen Time scheduling (iOS) / app blocking (Android):** see §2.3.

### 2.3 Restriction / blocking layer (platform-specific)

**iOS — Screen Time framework suite**
- `FamilyControls` (entitlement required — apply early, paid dev account) → `FamilyActivityPicker` lets user pre-select apps at onboarding.
- `DeviceActivity` + **`DeviceActivityMonitor` extension** → apply/lift shields on schedules or thresholds.
- `ManagedSettings` → applies the **shield**.
- `ShieldConfiguration` + `ShieldAction` extensions → custom blocking UI.
- **Crucial limitation (CON3), restated correctly 2026-07-26:** shields are applied to the **pre-selected set** — the user picks their danger apps through `FamilyActivityPicker` at onboarding, tokens are opaque, and there is no API to enumerate installed apps, so real-time content can never cause a *newly-opened* app to be shielded. **The application itself is an imperative runtime write** (`store.shield.applications = tokens`), not a scheduled one; `DeviceActivity` is used to *lift* the shield on a timer, not to apply it. The previous wording ("on a schedule or trigger, not dynamically") was wrong and is the reason the delay in CON4 was invisible for so long.
- **The 15-minute floor (KNOWN-6):** `DeviceActivityCenter.startMonitoring` throws `MonitoringError.intervalTooShort` below a threshold widely reported as 15 minutes and documented by Apple nowhere. `LockoutScheduler.swift` implements the community `warningTime` workaround; it is **unproven on hardware**, and if it fails the shipped minimum lockout is 15 minutes.

**Android — UsageStats poll + Overlay (not AccessibilityService)**
- **`AccessibilityService` is refused, not merely avoided.** `docs/audits/threat-model.md` AB-5a is a
  hard anti-abuse constraint: Aura may never declare an `AccessibilityService`. An app that can read
  the content of every window on the device has exactly the capability profile of stalkerware — the
  thing §3/§4 of the threat model exists to rule out — independent of the fact that Google's own
  policy also bars non-accessibility apps from the API and Android 17's Advanced Protection Mode
  revokes existing grants from them (`docs/android/feasibility.md` §1.4).
- A `FOREGROUND_SERVICE_SPECIAL_USE` service polls `UsageStatsManager.queryEvents` (`PACKAGE_USAGE_STATS`) for `ACTIVITY_RESUMED` on a pre-selected package.
- On a match, a `TYPE_APPLICATION_OVERLAY` block screen is drawn over the foregrounded app.
- `FOREGROUND_SERVICE_SPECIAL_USE` (Android 14+) with honest `<property>` justification.
- Recommended for v1 per `docs/android/feasibility.md` §1.5: ~0.5–1.5 s to detect and shield, moderate
  Play-policy risk (both permissions are Settings-granted with a clear justification), and it is the
  route that does not put the app in Google's abuse-signature dataset for accessibility misuse.
- This is the one place **Android can do something iOS cannot**: a genuine overlay pause screen over the triggered app.

### 2.4 Background execution
- **iOS host app:** `BGProcessingTask` (idle-only) for nightly model warm-up + insights aggregation. Real-time work stays in the keyboard.
- **Android host app:** WorkManager for deferrable work; the `FOREGROUND_SERVICE_SPECIAL_USE` service from §2.3 (the `UsageStatsManager` poll + overlay) runs while blocking is active — there is no `AccessibilityService` here or anywhere else in the app (AB-5a). Mind Android 15's `BOOT_COMPLETED` restriction on `dataSync` and Android 17's BAL tightening.

### 2.5 IPC & shared storage
- **iOS:** App Groups + shared container for settings; Keychain Sharing (with App Group in `keychain-access-groups`) for any secrets. `NSXPCConnection` (iOS 17.4+) if live IPC is needed.
- **Android:** shared `SharedPreferences` (or `DataStore`) for keyboard↔app config; secrets via `EncryptedSharedPreferences`/Android Keystore.
- **No cross-language bridge layer.** Earlier drafts specced **Pigeon** (Flutter↔native codegen) and **`flutter_secure_storage`** here, on the assumption of a Flutter host app talking to native keyboard extensions on both platforms. That assumption is gone (§2.2): each platform is single-language end-to-end — Swift keyboard + Swift host on iOS, Kotlin keyboard + Kotlin host on Android — so there is no cross-language boundary left to bridge. iOS secrets go through the Keychain Sharing bullet above; Android secrets go through the platform's own encrypted storage, not a Flutter storage plugin.

### 2.6 Communications (the "context-aware messages")
- Local notifications (free, instant).
- Time Sensitive (iOS) / `CallStyle`-style high-priority channels (Android) — but **not** Critical Alert (Apple won't grant it for a wellness app).
- **SMS / phone call** to the user (their own pre-set number) or accountability partner: via a server-side **Twilio** integration. This is the one justified cloud dependency — and it carries only the *derived* signal ("Jasper is having a hard moment, here's their pre-written reminder"), never raw text.

---

## 3. Data & privacy architecture (this is the moat, not a feature)

The deck says "trustworthy brand." The architecture must *prove* trust:

1. **Raw keystrokes are never persisted.** The keyboard holds a ring buffer in RAM; the classifier emits a derived signal; the buffer is overwritten. This is enforced structurally, not by policy.
2. **Only derived signals leave the keyboard:** a coarse 4-band `level` (`calm`/`watchful`/`elevated`/`high`), a coarse `lengthBucket`, a `source` tag, and a `timestamp` rounded to the nearest 15 minutes — no continuous score and **no `app_bundle_id`** (removed; see `Shared/AuraSignalKit/AuraSignal.swift`). Reconstructing the user's words from these is impossible.
3. **The deep LLM runs on-device.** When the user opens the reflect screen, their current text snippet is processed locally and discarded after the response. Nothing typed is uploaded.
4. **Cloud is minimal and signal-only:** Twilio for SMS, anonymous crash reporting, opt-in aggregate stats. No text ever leaves the device.
5. **Auditable:** open-source the keyboard inference path, or commission a third-party privacy audit. Make "Aura never sees your words" a verifiable claim.
6. **Privacy labels & Full Access copy** reviewed by counsel before submission.

---

## 4. Model choices (concrete, from the on-device LLM research)

> **CORRECTED 2026-07-26.** This section used to carry throughput figures sourced from
> `research/litert-and-small-llm-benchmarks.md` §2. **Those figures are attributed to a page that does
> not contain them** — the cited npm README has zero occurrences of "tok", "iPhone" or "benchmark"
> ([registry.npmjs.org/@runanywhere/llamacpp](https://registry.npmjs.org/@runanywhere/llamacpp),
> retrieved 2026-07-26). Every row in that table is now marked UNMEASURED and must not be re-quoted
> here until a device measures one. This section also used to conclude that **"Core ML is off the
> table"**; that conflated LiteRT's Core ML *delegate* with **native Core ML** and is corrected below.

| Tier | Where | Model | Why |
|---|---|---|---|
| Fast classifier | In keyboard (both platforms) | Distilled/quantized regret-risk classifier (~10–30 MB) via ONNX/LiteRT (Core AI on iOS 27). Currently a **pure-Swift Naive Bayes**, ~1 MB. | Fits memory, sub-ms, real-time |
| Deep LLM | Host app | **Phi-4-mini** (Q4, **2.16 GB** of safetensors before KV cache — [mlx-community/Phi-4-mini-instruct-4bit](https://huggingface.co/mlx-community/Phi-4-mini-instruct-4bit), 2025-03-05, MIT) or **LFM2.5-8B-A1B** (Q4, Liquid licence — read it before adopting) | Phi-4-mini: MIT, strong reasoning. **Note the device problem:** 2.16 GB of weights on the founder's 6 GB iPhone 15 is a materially different proposition from the 8 GB iPhone 15 **Pro** every cited benchmark used. |
| (Optional) Vision | Host app | FastVLM (iOS) or Moondream 0.5B (cross-platform) | Only if a v-later feature (e.g., screenshot reflection) is added — not v1 |

**Quantization:** Q4_K_M GGUF (llama.cpp path). For the classifier, int8.

### Core ML is *not* off the table — the earlier claim conflated two different things

| | LiteRT **Core ML delegate** | **Native Core ML** |
|---|---|---|
| What it is | A TFLite/LiteRT execution delegate that hands ops to Core ML | Apple's own framework and `.mlpackage` format |
| The real limitation | **float-only** — an int8 (Q8) model cannot reach the ANE through it | none of that applies |
| What the repo concluded | "the Core ML / Neural Engine path is off the table; use MLX" | **does not follow** |

Measured on the same model, the comparison actually runs the other way on memory:

| Path | Throughput | Peak RAM |
|---|---|---|
| **Core ML / ANE** | 27.9 tok/s | **241 MB** |
| **MLX** | 61.2 tok/s | **1,279 MB** |

**For Aura's workload — short, infrequent generations after an intervention, in a phone that also has a
keyboard extension and the OS in it — Core ML is arguably the better trade.** 2.2× less throughput on a
40-word explanation is imperceptible; 5.3× less peak RAM is the difference between a model that loads
and one that gets jetsam-killed. This does not settle the choice; it removes the reason the choice was
never considered. Feeds OD-1 and the on-device-LLM decision in `docs/research/on-device-llm-decision.md`.

**Why two tiers (the part that survives):** the split is mandatory. It does not rest on any specific
tok/s figure — an LLM of any size is orders of magnitude outside a per-keystroke frame budget (CON6) and
2.16 GB of weights is ~45× the tightest keyboard memory figure (CON1). Both margins are so large that
withdrawing the benchmark numbers does not weaken the conclusion. Where the withdrawn numbers *were*
load-bearing was the claim that a ~400M model is "fast enough for a deep-tier reflection model" — that
claim currently has **no evidence behind it** and must not be repeated until B1 measures it on a device.

---

## 5. What's explicitly OUT of v1 (and why)

| Deferred item | Reason |
|---|---|
| Real-time content → dynamic app disable | CON3 **pre-selection** (cannot shield a newly-opened app) + CON4 **process lifecycle** (nothing is alive to make the call). *Not* because shields must be scheduled — that was wrong. Under test: R1. Android deferred for safety/policy |
| Any feature that measures **how** the user types | CON9 — inter-key timing is biometric data under the EU AI Act and Washington RCW 19.373. Permanent, not deferred |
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
| Host app | **SwiftUI** (native) | **Kotlin + Jetpack Compose** (native) |
| Deep LLM | `mlx-swift` (native Swift) or **Core AI / MLX** | llama.cpp FFI (Vulkan) or LiteRT |
| App restriction | Screen Time suite (FamilyControls/DeviceActivity/ManagedSettings/Shield) | UsageStatsManager poll + `TYPE_APPLICATION_OVERLAY` + specialUse FGS (no AccessibilityService — refused per AB-5a) |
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
