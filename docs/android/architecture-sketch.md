# Aura on Android — architecture sketch

**Date:** 2026-07-26
**Status:** Sketch. The Android counterpart to `planning/02-architecture.md`. **Conditional on the three
spikes in [`feasibility.md`](feasibility.md) §6** — in particular, everything marked **[A]** below depends
on spike A (IME-initiated activity launch) passing.
**Not built, not compiled.** No Android SDK or JDK in this environment (`BRIEFING.md`).

Deliberately mirrors `planning/02-architecture.md`'s section numbering so the two can be diffed.

---

## 0. The hard constraints we design around

Android's counterpart to CON1–CON8. Numbered `ACON*` to avoid colliding with the iOS `CON*` set or the
classifier tickets.

| # | Constraint | Source / confidence |
|---|---|---|
| **ACON1** | An `InputMethodService` has **no hard memory cap** comparable to iOS's ~60–70 MB extension limit — but it runs in the app's process, is killed aggressively under memory pressure, and blocks the user's typing if it stalls. Budget as if the cap existed: **keep the IME under ~100 MB and never block the input thread.** | Judgement; **medium**. Verify with `onTrimMemory` telemetry |
| **ACON2** | Reading typed text needs **no second permission gate**. The system shows a one-time warning at IME-enable. **No `hasFullAccess` equivalent; no two-mode keyboard requirement.** | `feasibility.md` §1.1; **high** |
| **ACON3** | **The current IME may start an activity from the background** — a documented BAL exemption. `SYSTEM_ALERT_WINDOW` is a separate exemption on the same list. **This is the inverse of iOS CON3 and it is the reason this document exists.** | <https://developer.android.com/guide/components/activities/background-starts>; **high on the doc, medium on real-device behaviour** |
| **ACON4** | **No first-party app-blocking API.** No Family Controls equivalent. Blocking must be composed from `UsageStatsManager` + a foreground service + an overlay. | `feasibility.md` §1.5; **medium-high** |
| **ACON5** | **AccessibilityService is a policy and platform dead end** — Play prohibits autonomous action for non-`isAccessibilityTool` apps, and Android 17 AAPM revokes it. **Do not use it.** | `feasibility.md` §1.4; **high on policy, medium-high on AAPM** |
| **ACON6** | Background work is `WorkManager` + a `FOREGROUND_SERVICE_SPECIAL_USE` service with an honest `<property>` justification. **OEM battery killers (Samsung, Xiaomi, OPPO) will kill it anyway** unless the user disables optimisation — a real conversion cost. | Well-documented Android reality; **medium** — spike B measures it |
| **ACON7** | **No keystroke persistence.** Identical to iOS CON7. Ring buffer in RAM → derived signal → discard. | derived |
| **ACON8** | **No medical claims.** Identical to iOS CON8, plus Play's own Health & Medical policy and the state AI-therapy statutes in `docs/research/on-device-llm-decision.md` §7. | derived |
| **ACON9** | On-device LLM (Gemini Nano / ML Kit GenAI) is **beta, flagship-only, quota-limited, and foreground-only**. It cannot be the product's backbone. | <https://developers.google.com/ml-kit/genai> (2026-07-21); **high** |

---

## 1. The product loop — **the deck's original loop, restored**

Compare with `planning/02-architecture.md` §1, where "real-time app-disabling driven by content" is
explicitly struck out as impossible.

```
USER TYPES IN ANY APP (WhatsApp / IG DM / SMS / Gmail)
        │
        ▼
┌──────────────────────────────────────────────────────────────┐
│ AURA IME (InputMethodService, Kotlin + Compose)              │
│  • InputConnection.getTextBeforeCursor → RAM ring buffer     │
│  • event-triggered NB classifier (not per-keystroke)         │
│  • threshold crossed →                                       │
│      (a) in-keyboard reflect card  [same as iOS]             │
│      (b) IME startActivity(InterventionActivity)  ◄── [A]    │
│          FULL SCREEN, over the app they were typing in.      │
│          iOS cannot do this in any form.                     │
│      (c) derived signal → DataStore (no text)                │
└───────────────────┬──────────────────────────────────────────┘
                    │ derived signal only: {rule_id, score, ts, category}
                    ▼
┌──────────────────────────────────────────────────────────────┐
│ SHIELD SERVICE (FOREGROUND_SERVICE_SPECIAL_USE)              │
│  • activates the rule's shield set for the rule's duration   │
│  • polls UsageStatsManager.queryEvents (ACTIVITY_RESUMED)    │
│  • shielded package resumed → TYPE_APPLICATION_OVERLAY block │
│  • critical-app allowlist (Phone/Maps/emergency) never       │
│    shielded; crisis interlock releases ALL shields (G3)      │
└───────────────────┬──────────────────────────────────────────┘
                    ▼
┌──────────────────────────────────────────────────────────────┐
│ HOST APP (Kotlin + Compose)                                  │
│  • Tier-0 explanation composer + intent router + crisis      │
│    interlock  ── shared DATA with iOS, per-platform runtime  │
│  • rules builder, onboarding, minimal insights               │
│  • optional Tier-1 rewrite via ML Kit GenAI Prompt API,      │
│    kill-switched, eligible devices only                      │
└──────────────────────────────────────────────────────────────┘
```

**What is preserved from the deck that iOS loses:** the intervention is not confined to the keyboard
rectangle, and the block is content-triggered in real time rather than pre-scheduled.

**What is still not possible:** killing or force-stopping another app. The overlay covers it; the app
keeps running behind. And the user can always dismiss Aura — which `00-v1-scope.md` §A.4 already declares
a design intent ("user-overridable by design"), so this is a fit, not a compromise.

---

## 2. Component map

### 2.1 Keyboard surface — `InputMethodService`, Kotlin + Jetpack Compose

- `onCreateInputView()` returns a `ComposeView`. Beware Compose-in-IME lifecycle: the service is not a
  `LifecycleOwner` by default — attach `ViewTreeLifecycleOwner` / `ViewTreeSavedStateRegistryOwner`
  manually or the view will crash on recomposition. **Known Compose-in-IME gotcha; medium confidence,
  verify early.**
- `onStartInput(EditorInfo, restarting)` → adapt per field type; **hard-skip all analysis** when
  `InputType` has `TYPE_TEXT_VARIATION_PASSWORD` / `VISIBLE_PASSWORD` / `WEB_PASSWORD`.
- Read via `InputConnection.getTextBeforeCursor(n, 0)` on a debounce, **not** per keystroke — battery and
  accuracy both favour batching (same reasoning as iOS).
- **No two-mode requirement** (ACON2). One keyboard. The offline-baseline work in `00-v1-scope.md` §A.0 is
  still good practice but is not a submission blocker.
- **Never block the input thread.** Classification runs on a background dispatcher; a slow keyboard is a
  worse product failure than a missed nudge.
- `onFinishInput()` → clear the ring buffer unconditionally.

### 2.2 Host / config app — Kotlin + Compose

**Not Flutter.** `planning/archive/ios-android-reality.md` §"What Flutter Actually Saves You" concludes the
real saving is 1–2 weeks; and if Android goes first (or alone), a Flutter host app buys nothing and costs a
second toolchain and an FFI boundary for the classifier. Compose for the Android host, SwiftUI for the iOS
host, **share the data not the code** (§4).

Holds: rules builder, onboarding, minimal insights, the Tier-0 bot surface, permission choreography.

### 2.3 Restriction / blocking layer

`ShieldService : Service` with `FOREGROUND_SERVICE_SPECIAL_USE` and an honest `<property>` justification.

- Poll `UsageStatsManager.queryEvents(now-2s, now)` at ~500 ms while any shield is active; idle otherwise.
- On `ACTIVITY_RESUMED` for a shielded package → `WindowManager.addView` a `TYPE_APPLICATION_OVERLAY`
  block screen (requires `SYSTEM_ALERT_WINDOW`, Settings-granted).
- Block screen shows: which rule fired, the user's own message for that rule, the remaining time, and an
  always-present override.
- **Critical-app allowlist** (Phone, Messages-for-emergencies, Maps, user-editable) is never shielded —
  mirrors `00-v1-scope.md` §A.4.
- **Crisis interlock (G3, `docs/research/on-device-llm-decision.md` §7.2) releases every shield
  immediately.** Non-negotiable.
- Explicitly **not** `AccessibilityService` (ACON5). Explicitly **not** `DevicePolicyManager` in v1 (needs
  enrolment) — noted as the future "serious mode" upgrade.
- **Expect to lose this service on aggressive OEMs.** Design for it: the shield state is persisted, the
  service restarts via `WorkManager`, and the block is *best-effort by design* rather than presented to the
  user as a guarantee. Do not make a promise the platform cannot keep.

### 2.4 Background execution

`WorkManager` for periodic hygiene (signal-log rotation, model updates). `FOREGROUND_SERVICE_SPECIAL_USE`
only while a shield is active — never persistently, both for battery and because a permanent foreground
notification is a Play-review and user-trust liability.

### 2.5 IPC & shared storage

The IME and the host app should be **in the same APK and the same process group**, so this is simpler than
iOS's App Groups:

- **Proto DataStore** (not `SharedPreferences`) for rules and derived signals — typed, transactional,
  and it will not silently corrupt under concurrent access from the IME and host.
- The IME writes derived signals; the host reads. **The IME never writes text.** Enforce with a schema
  that has no string field for message content — structural, not policy (mirrors `00-v1-scope.md` §C).
- Immediate IME→ShieldService signalling: a bound `Service` or a `LocalBroadcast`-equivalent within the
  app; not a content provider, not a file watcher.

### 2.6 Communications

Notification channels: one high-importance channel for interventions. **No `CallStyle` notification** —
`planning/archive/ios-android-reality.md` line 57 suggests it as the analogue to iOS Time Sensitive;
using a call-style notification for a wellness nudge is exactly the deceptive-notification pattern Play
enforces against. Use a high-importance standard channel and accept it.

---

## 3. Data & privacy architecture

Identical stance to iOS; the enforcement points differ.

| Rule | Android enforcement |
|---|---|
| No raw text persisted | Ring buffer is a `CharArray` in the IME, cleared in `onFinishInput()`. The DataStore proto schema has **no field capable of holding message text.** |
| No raw text leaves the device | No network permission in the IME's code path at all. **If the IME needs `INTERNET`, the design is wrong.** |
| Derived signals only | `{rule_id, category, score_bucket, timestamp}` — score bucketed, not exact, so the log cannot be replayed into a text reconstruction |
| Crisis events | Counter only, no timestamp, no content (G4) |
| Declared truthfully | Play Data Safety form must say: typed text is *processed* on device, *not collected*, *not shared*. That declaration is only defensible if the two rules above hold in code. `<https://developer.android.com/privacy-and-security/declare-data-use>` |
| Backup | **`android:allowBackup="false"` and `dataExtractionRules` excluding the signal store.** Otherwise a mental-health-adjacent signal log rides into Google Drive backup. Not in any current repo doc — **flagging.** |

---

## 4. Model choices

| Tier | Where | Choice | Why |
|---|---|---|---|
| **Fast classifier** | IME process | The **same Naive Bayes JSON as iOS**, scored by a Kotlin port | No ML runtime needed at all. `planning/02-architecture.md` §2.1's "ONNX Runtime Mobile or LiteRT" is unnecessary weight for a model that is a dictionary lookup and a sum |
| **Explanation / bot — Tier 0** | Host app | **Deterministic composer + 8-way intent router over the shared fragment bank** | See `docs/research/on-device-llm-decision.md`. 100 % device coverage, testable, safe, and **the fragment bank is byte-identical to iOS's** |
| **Bot — Tier 1 (optional)** | Host app | ML Kit GenAI **Prompt API** (Gemini Nano) as a *rewriter only*, kill-switched | Zero app-size cost. But beta, flagship-only, quota-limited, foreground-only (ACON9) — so it can only ever be an enhancement, never the mechanism |
| **Bot — Tier 2** | — | **Not in scope.** If ever needed: LiteRT-LM with a 1–2 B 4-bit model | Same conclusion as iOS: 3–4 B is the wrong size for this task |

**Cross-platform requirement (both platforms, non-negotiable):** one canonical model JSON, one golden-vector
file, and every port — Python, Swift, Kotlin — passing the same vectors in CI. This is the fix for KNOWN-1
(`docs/KNOWN-ISSUES.md`) and the only thing preventing the same divergence happening a second time on
Android. **Outside this agent's file boundary — reported, not implemented.**

---

## 5. What is explicitly OUT of an Android v1

- `AccessibilityService` in any form (ACON5).
- `DevicePolicyManager` / device-owner enrolment (real hard-blocking, heavyweight onboarding — the
  "serious mode" upgrade, post-v1).
- `VpnService` network filtering — already deferred on iOS (`00-v1-scope.md` §B-9); same answer.
- Widgets, tiles, Wear OS.
- Flutter anywhere (§2.2).
- Any bundled LLM (§4).
- Killing/force-stopping apps — not possible without root; the overlay is the mechanism.

---

## 6. Stack summary

| Layer | Android | iOS equivalent |
|---|---|---|
| Keyboard | Kotlin + Compose, `InputMethodService` | Swift + KeyboardKit, `UIInputViewController` |
| Real-time intervention surface | **In-keyboard card + full-screen activity [A]** | In-keyboard card only |
| Fast classifier | Kotlin NB, shared model JSON | Swift NB, shared model JSON |
| Blocking | `UsageStatsManager` + FGS + `TYPE_APPLICATION_OVERLAY` | Family Controls / `ManagedSettings` shields |
| Blocking trigger | **Real-time, content-driven** | Pre-selected apps, scheduled |
| Host app | Kotlin + Compose | SwiftUI |
| Storage | Proto DataStore | App Group + Core Data / files |
| Background | `WorkManager` + `FOREGROUND_SERVICE_SPECIAL_USE` | `BGProcessingTask` |
| Bot | Tier 0 composer (**shared data**) + optional ML Kit GenAI | Tier 0 composer (**shared data**) + optional Foundation Models |
| Permissions | IME enable · `PACKAGE_USAGE_STATS` · `SYSTEM_ALERT_WINDOW` · notifications | Full Access · Screen Time · notifications |
| Distribution gate | Play Data Safety + accessibility/overlay disclosure | App Review + Family Controls entitlement |

---

## 7. The three things that would invalidate this sketch

1. **Spike A fails** — the IME cannot launch an activity on stock Android 17 or on One UI. Then §1's loop
   collapses back to the iOS-shaped loop, Android's advantage largely disappears, and iOS-first is
   straightforwardly correct.
2. **Spike B fails badly** — `UsageStatsManager` polling cannot survive default OEM battery optimisation,
   and the only workaround is a "please disable battery optimisation" onboarding step. That is a severe
   funnel cost and would push blocking out of Android v1 entirely (nudge-only Android, which is a
   legitimate but much smaller product).
3. **Play rejects the IME's data-safety posture** — unlikely given Aura's on-device-only stance is the
   strongest possible answer, but a keyboard reading all typed text is a category that attracts automated
   enforcement, and automated enforcement is not reasonable with nuance.

All three are answerable in one week (`feasibility.md` §6). None are answerable from here.
