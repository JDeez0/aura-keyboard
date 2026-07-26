# Aura on Android — architecture

**Date:** 2026-07-26 (revised the same day, against real code)
**Status:** **Scaffolded.** No longer a sketch. `android/` now contains a Gradle project with a
pure-Kotlin core module whose **123 tests compile and pass on this Linux box**, and an Android
application module that **has never been compiled** because there is no Android SDK here.
**Conditional on the three spikes in [`feasibility.md`](feasibility.md) §6** — everything marked
**[A]** depends on spike A (IME-initiated activity launch) passing.

Deliberately mirrors `planning/02-architecture.md`'s section numbering so the two can be diffed.
§8 onward is new and describes what was actually built.

> **What changed in this revision.** The first pass was written before any Android code existed.
> Writing the code contradicted it in five places, each corrected below and marked **REVISED**:
> Compose in the IME (§2.1), the block surface (§2.3), the storage mechanism (§2.5), the derived
> signal's schema (§3), and gate S4's fallback direction (§0, ACON10). Two constraints are new:
> **ACON10** and **AB-5a**.

---

## 0. The hard constraints we design around

Android's counterpart to CON1–CON8. Numbered `ACON*` to avoid colliding with the iOS `CON*` set.

| # | Constraint | Source / confidence |
|---|---|---|
| **ACON1** | An `InputMethodService` has **no hard memory cap** comparable to iOS's ~60–70 MB extension limit — but it runs in the app's process, is killed aggressively under memory pressure, and blocks the user's typing if it stalls. Budget as if the cap existed: **keep the IME under ~100 MB and never block the input thread.** | Judgement; **medium**. Verify with `onTrimMemory` telemetry |
| **ACON2** | Reading typed text needs **no second permission gate**. One-time warning at IME-enable. **No `hasFullAccess` equivalent; no two-mode keyboard requirement.** | `feasibility.md` §1.1; **high** |
| **ACON3** | **The current IME may start an activity from the background** — a documented BAL exemption. **This is the inverse of iOS CON3 and it is the reason this document exists.** | Cited verbatim in §1.1 below; **high on the doc, medium on real-device behaviour** |
| **ACON4** | **No first-party app-blocking API.** No Family Controls equivalent. Blocking must be composed from `UsageStatsManager` + a foreground service + a block surface. | `feasibility.md` §1.5; **medium-high** |
| **ACON5** | **AccessibilityService is a policy and platform dead end.** **Do not use it.** | `feasibility.md` §1.4; **high on policy, medium-high on AAPM** |
| **ACON6** | Background work is a `FOREGROUND_SERVICE_SPECIAL_USE` service with an honest `<property>` justification. **OEM battery killers will kill it** unless the user disables optimisation — a real conversion cost Aura declines to pay. | Well-documented Android reality; **medium** — spike B measures it |
| **ACON7** | **No keystroke persistence.** Identical to iOS CON7. Ring buffer in RAM → derived signal → discard. | derived |
| **ACON8** | **No medical claims.** Identical to iOS CON8, plus Play's Health & Medical policy and the state AI-therapy statutes. | derived |
| **ACON9** | On-device LLM (Gemini Nano / ML Kit GenAI) is **beta, flagship-only, quota-limited, foreground-only**. It cannot be the product's backbone. | <https://developers.google.com/ml-kit/genai> (2026-07-21); **high** |
| **ACON10** **NEW** | **Android does NOT withdraw a third-party IME from password fields.** A third-party keyboard receives `TYPE_TEXT_VARIATION_PASSWORD` input like any other input. iOS's justification for gate S4 failing *open* therefore does not port, and **S4 on Android is an allow-list that fails closed.** | `SuppressionGates.swift:665` states the iOS assumption explicitly; Android has no such behaviour. **High** — this is why the IME-enable dialog warns the user at all |

### AB-5a — the Android analogue of AB-5 (**NEW**)

`docs/audits/threat-model.md` AB-5 says: *"Never request `FamilyControls` authorization for
`.child`… This alone would make Aura a supervision product."* It is the one AB constraint written
in iOS terms, and it has no stated Android counterpart. It needs one, because Android offers
*three* supervision mechanisms where iOS offers one:

> **AB-5a. Aura may never use Device Admin, Device Owner, Profile Owner, work-profile
> provisioning, `BIND_DEVICE_ADMIN`, or `DevicePolicyManager.setPackagesSuspended`; and may never
> declare an `AccessibilityService`.**
>
> `setPackagesSuspended` is the only *real* hard block on Android — an OS-level suspension the
> user cannot trivially defeat — and that is exactly why it is refused. It requires an enrolment
> flow in which some authority provisions the device, which is the "someone else configures your
> Aura" model AB-6 already refuses. An AccessibilityService is refused independently, on ACON5's
> policy grounds *and* because reading the content of every window on the device is the
> stalkerware capability the whole threat model exists to decline.

Enforced structurally: `android/app/src/main/AndroidManifest.xml` declares none of them, and its
header says why. **A lint rule that fails the build on their appearance does not exist yet** —
filed as an issue.

---

## 1. The product loop — **the deck's original loop, restored**

Compare with `planning/02-architecture.md` §1, where "real-time app-disabling driven by content"
is explicitly struck out as impossible.

```
USER TYPES IN ANY APP (WhatsApp / IG DM / SMS / Gmail)
        │
        ▼
┌──────────────────────────────────────────────────────────────┐
│ AuraInputMethodService (Kotlin, plain Views)                 │
│  • Aura's own key events → TextRingBuffer (RAM, 512 chars)   │
│  • 3 s debounce → IntentionPipeline                          │
│      S1 crisis → S4 field → S3 authorship → S2 language      │
│      then, and only then, the classifier                     │
│  • signal (4-band level, 3-bucket length, 15-min timestamp)  │
│  • RuleEvaluator, in-process, in RAM                         │
│  • fires →                                                   │
│      IME startActivity(InterventionActivity)      ◄── [A]    │
│      FULL SCREEN, over the app they were typing in.          │
│      iOS cannot do this in any form.                         │
└───────────────────┬──────────────────────────────────────────┘
                    │ ruleId only. No text, no length, no score.
                    ▼
┌──────────────────────────────────────────────────────────────┐
│ AuraUsageMonitorService (FOREGROUND_SERVICE_SPECIAL_USE)     │
│  • polls UsageStatsManager.queryEvents @500 ms while a hold  │
│    is active; the service does not run otherwise             │
│  • ACTIVITY_RESUMED for a shielded package →                 │
│    startActivity(BlockActivity)                              │
│    ── legal via the SYSTEM_ALERT_WINDOW BAL exemption,       │
│       NOT via being a foreground service. See §1.1.          │
│  • critical apps never shielded; crisis interlock and the    │
│    user's own "end all holds" both release EVERYTHING        │
└───────────────────┬──────────────────────────────────────────┘
                    ▼
┌──────────────────────────────────────────────────────────────┐
│ HOST APP (same APK, same process group)                      │
│  • rules builder, onboarding, permission choreography ×3     │
│  • Tier-0 composer + G1–G4 crisis interlock                  │
└──────────────────────────────────────────────────────────────┘
```

### 1.1 The BAL exemptions, quoted

Google's list of conditions under which an app may start an activity from the background, fetched
2026-07-26 from <https://developer.android.com/guide/components/activities/background-starts>:

1. The app has a visible window, such as an activity in the foreground.
2. **The app is the current Input Method Editor (IME).** ← the intervention
3. The activity is started from a `PendingIntent` that was sent by the system.
4. **The app has the `SYSTEM_ALERT_WINDOW` permission granted by the user.** ← the block screen
5. The app has been granted the `START_ACTIVITIES_FROM_BACKGROUND` permission.
6. The app is bound by a service that has been granted permission to start background activities.
7. The launch is initiated by the device's launcher app.
8. The launch is from a core part of the operating system.

**The finding that changed the design: "the app has a foreground service" is NOT on that list.**
That exemption was removed in Android 10. The first pass of this document implicitly assumed the
shield service could launch its own UI; it cannot. `AuraUsageMonitorService` depends on item 4,
which means **Aura needs `SYSTEM_ALERT_WINDOW` even though the block surface is an Activity rather
than an overlay.** That coupling is non-obvious, it makes the third permission in the onboarding
funnel mandatory rather than optional, and missing it would have produced a blocking feature that
silently did nothing.

**What is still not possible:** killing or force-stopping another app. The block screen covers it;
the app keeps running behind. And the user can always leave — which `00-v1-scope.md` §A.4 already
declares a design intent ("user-overridable by design"), so this is a fit, not a compromise.

---

## 2. Component map

### 2.1 Keyboard surface — `InputMethodService`

**REVISED: plain Android Views, not Jetpack Compose.**

The first pass said "`onCreateInputView()` returns a `ComposeView`" and noted the lifecycle-owner
gotcha as a thing to "verify early". Having looked at it properly, the gotcha is the decision:

- An `InputMethodService` is not a `LifecycleOwner`, `ViewModelStoreOwner` or
  `SavedStateRegistryOwner`. A `ComposeView` returned from `onCreateInputView` crashes on first
  recomposition unless all three are attached to the view tree by hand and torn down correctly
  across `onCreateInputView` / `onFinishInputView` / process death.
- That is a bug class nobody can test for from a machine with no device, and it sits in the
  process the user's typing latency depends on.
- Compose buys nothing here. A keyboard is a grid of buttons with custom touch handling; the
  layout system is not the hard part.

**Compose belongs in the host app**, which is an `Activity` and has none of these problems. It is
not introduced in this scaffold because UI that cannot be run or previewed is how you accumulate
code that looks finished.

The rest of §2.1 stands and is implemented:

- `onStartInput(EditorInfo, restarting)` → snapshot field traits once. **Hard-skip all analysis**
  unless the field is on the prose allow-list (ACON10).
- Read on a debounce, **not** per keystroke. 3 s, matching the iOS sampling timer so
  `SustainCondition` means the same thing on both platforms.
- **No two-mode requirement** (ACON2).
- **Never block the input thread.** Scoring and evaluation run on `Dispatchers.Default`.
- Clear the ring buffer on **all six** of: `onFinishInput`, field change, *trait* change,
  document emptied, `onTrimMemory`, and a 30 s idle TTL. The last three are the ones
  `privacy-security-audit.md` D2 says iOS is currently missing.

**One trap that deserves naming because it is the whole of gate S3.** It is tempting to read the
editor in `onUpdateSelection` via `getTextBeforeCursor` and use that as the buffer. **Do not.**
That callback fires for paste, autofill, dictation, and the host app writing into its own field —
exactly the traffic S3 exists to exclude. The buffer is fed from Aura's own key handler and
nowhere else, and `AuraKeyboardView.Callbacks.onTextInput` is deliberately the single funnel so
that a future suggestion strip cannot bypass it without someone noticing.

### 2.2 Host / config app — Kotlin

**Not Flutter**, for the reasons the first pass gave. Compose, once the IME works.

Holds: rules builder, onboarding, minimal insights, the Tier-0 bot surface, permission
choreography, the AB-8 "Is Aura yours?" screen, and the ≤14-day signal purge (AB-9).

**Almost none of it exists.** `host/MainActivity.kt` is three Settings deep-links and an
"end all holds" button. The rules store in particular blocks four other files.

### 2.3 Restriction / blocking layer

**REVISED: the primary block surface is a full-screen `Activity`, not a
`TYPE_APPLICATION_OVERLAY` window.** The first pass said overlay. The reasoning that changed it,
weighed specifically against ACON6's OEM-battery concern:

| | Overlay | Full-screen Activity |
|---|---|---|
| **Survives the service being killed** | **No.** The window is owned by the service's process and vanishes with it | **Yes.** ActivityManager owns it |
| Can be suppressed by the app underneath | **Yes** — `Window.setHideOverlayWindows` / `HIDE_OVERLAY_WINDOWS`, Android 12+. Banking apps use it *(medium confidence — the reference page could not be retrieved in this pass; verify)* | No |
| Works over system permission dialogs | **No** — blocked since Android 12 | Yes |
| Play review posture | Scrutinised for clickjacking | The expected pattern |
| Needs `SYSTEM_ALERT_WINDOW` | Yes | **Also yes** — it is the BAL exemption (§1.1) |

The first row decides it. The expected failure mode on aggressive OEMs is *the service being
killed*, so the surface that survives that is the right primary. The last row removes the usual
argument for overlays: Aura needs the permission either way, so the overlay buys no permission
saving — only the drawbacks.

`AuraOverlayBlockView` exists as the fallback for devices where the activity launch is dropped,
and is **deliberately not wired up**: choosing a fallback policy needs spike B's measurements, not
a guess from a machine with no device.

The rest stands and is implemented:

- Poll `queryEvents(now-2s, now)` at 500 ms **while a hold is active; the service stops
  otherwise**.
- **Critical-app allowlist** never shielded. Applied at the value type (`AppSelection
  .withCriticalAppsRemoved`), so no call site can forget it.
- **Crisis interlock (G3) and the user's own escape hatch (AB-2) both release every hold**,
  through the same zero-argument `ShieldState.releasingEverything()`.
- Explicitly **not** AccessibilityService, **not** DevicePolicyManager (AB-5a).
- **Expect to lose this service on aggressive OEMs.** State is persisted, the boot receiver
  restarts it, and the block is *best-effort by design*. `DegradeReason.MONITOR_SERVICE_UNAVAILABLE`
  exists so the product can say so.

**Aura does not request `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS.**

### 2.4 Background execution

`FOREGROUND_SERVICE_SPECIAL_USE` only while a hold is active — never persistently. The
`<property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE">` justification is in
`res/values/strings.xml` and Play review reads it.

**REVISED: no `WorkManager`.** The first pass proposed it for "periodic hygiene (signal-log
rotation, model updates)". Neither job exists: the model is a build-time asset with no update
channel (there is no network), and the signal window is in RAM. Adding an androidx dependency to
the module containing the IME, for work that does not exist, is the wrong trade under
`threat-model.md` T5. Revisit if and when the ≤14-day purge needs a scheduler.

### 2.5 IPC & shared storage

**REVISED: a validating text codec on a file, not Proto DataStore.**

The first pass said Proto DataStore, on the grounds that the IME must never write text and that
should be "structural, not policy". The goal is right; the mechanism was chosen before anyone
looked at what the shield state contains.

1. Proto DataStore needs the protobuf Gradle plugin and codegen — a dependency in the module that
   also contains the IME, where the rule is *zero* (T5).
2. **A proto `string` field is still a string.** Proto's type system stops a typo; it does not stop
   someone adding `optional string last_message = 7;`. The guarantee has to come from a
   *validating parser* — and once you have one, the wire format is a detail.
3. The chosen format is auditable by reading it: `v1<TAB>ruleId<TAB>startedAt<TAB>endsAt<TAB>pkg,pkg`.
   `ruleId` is validated as `[a-z0-9-]{1,64}`; every package name is validated as reverse-DNS.
   **There is no field in the grammar that can hold a space.** A line that fails any check is
   dropped, not repaired — a corrupt shield store degrades to "nothing is blocked", never to a
   user locked out by a record nobody can parse.
4. **The user's own block message is not stored here at all.** It belongs to the rule; duplicating
   it into the file the monitor reads on every poll would have put prose on that path.

`ShieldStateCodec` is pure Kotlin in `:core` with 9 tests, including one that fuzzes prose through
the encoder and asserts it cannot survive.

Two further points the first pass got right and which are worth restating:

- **The IME and the host are the same APK.** The rule evaluator therefore runs *in the IME,
  milliseconds after the signal is produced*, and the evaluation window is a list in RAM rather
  than a drained App Group queue. That is what makes a real-time intervention possible, and it is
  also a privacy win: **nothing has to be written to disk for an intervention to happen.**
- Storage is **credential-encrypted** (`Context.getFilesDir`, `directBootAware="false"`), the
  Android analogue of `NSFileProtectionCompleteUntilFirstUserAuthentication`. The cost is that a
  hold does not resume until first unlock after a reboot. That is the correct trade and is
  consistent with §A.4.

### 2.6 Communications

One `IMPORTANCE_DEFAULT` channel with `VISIBILITY_SECRET` for the hold notification. **No
`CallStyle` notification** — using a call-style notification for a wellness nudge is the deceptive
pattern Play enforces against.

The notification names no apps. A lock-screen notification reading "Aura is holding Instagram and
Hinge" is a disclosure to whoever picks up the phone (T1, T3). It carries one action: **End all
holds** — AB-2's "≤2 taps, no credential", from wherever the user is.

---

## 3. Data & privacy architecture

Same stance as iOS. **The enforcement points differ more than the first pass allowed, and in three
places Android is materially worse.**

### 3.1 The invariants, and how each is held

| Invariant | Android enforcement | Verified? |
|---|---|---|
| No raw text persisted | `TextRingBuffer` is a `CharArray` in the IME, cleared at six points. The shield store's grammar has no field that can hold a space | ✅ `ShieldStateCodecTest`, `TextRingBufferTest` |
| No raw text logged | `AuraLog` takes a `String` and every call site passes a literal. `:core` cannot log at all — a Gradle task fails the build on any output channel | ✅ for `:core`; ❌ **no equivalent control on `:app`** |
| Suppression-gate-first | `IntentionPipeline` composes the gates in front of the scorer. There is no path from the IME to the classifier that skips them | ✅ `aSuppressedPassNeverReachesTheClassifier` asserts the scorer's call count is **zero** |
| Crisis interlock stores only a counter | `CrisisEventCounting.recordCrisisEncounter()` takes no arguments and returns `Unit` | ✅ asserted by reflection |
| No raw text leaves the device | **No `INTERNET` permission.** Not "we don't upload" — the binary cannot | ✅ manifest |
| Derived signals only | 4-band level, 3-bucket length, 15-minute timestamp, closed-enum source. **No `String`, no `Double`, no package name** | ✅ asserted by reflection over declared fields |
| Backup | `allowBackup="false"` + `dataExtractionRules` covering **both** cloud backup and device transfer | ❌ needs a device |

### 3.2 **REVISED — the derived signal is coarsened, and iOS is now the one out of step**

The first pass proposed `{rule_id, category, score_bucket, timestamp}`. The audit is more specific
and stricter, and Android is built to it:

`privacy-security-audit.md` B1/B2/B3 and CI-1c require `level` as an enum (`Double` **forbidden**),
`lengthBucket` as an enum (`Int` **forbidden**), the timestamp rounded to 15 minutes at the write
site, and `appBundleID` deleted outright. The reasoning: *"Three levels over sparse transitions
carries a few bits per event instead of ~50."*

**The iOS `AuraSignal` has not been fixed.** It still carries `escalationScore: Double`,
`messageLengthSnapshot: Int`, a full-precision `Date` and an optional `appBundleID`. Porting it
as-is would have shipped a known defect to a second platform, so Android implements the corrected
schema and iOS is now the platform that diverges. **Flagged as a cross-platform issue.**

One deliberate deviation from the audit: **four escalation bands, not three.** Three cannot express
the product's three user-selectable sensitivities (0.85 / 0.70 / 0.55) — distinguishing "above
strict" from "above balanced" from "above gentle" needs four. The band edges are set to *exactly*
the product's own decision boundaries and no finer, which is the strongest form of the audit's own
argument: the stored value reveals nothing the user's sensitivity setting does not already
determine. Two bits per event against ~50 for a `Double`. `SensitivityBandTest` fails if the band
edges and the sensitivity thresholds ever drift apart.

### 3.3 Where Android is **worse** than iOS, and what is done about it

These are the places where "the iOS conclusions are platform-agnostic" is false. Each was checked
rather than assumed.

**(a) `Log` has no redaction. None.** The audit spends pages on `os_log`'s model — strings
redacted, *numbers not* ("your scalars are public… worse than assumed"), `%{private}`'s unverified
storage semantics, `OSLogPrivacy.sensitive` being a misleading alias. On Android there is nothing
to analyse: `android.util.Log` has **no privacy qualifier of any kind** and writes whatever it is
given, verbatim. Release builds do **not** strip log statements without an explicit ProGuard rule.
`adb logcat` over USB and `adb bugreport` both read the buffer wholesale; the device-side barrier
is lower than iOS's `sysdiagnose`.

So the audit's CI-2a conclusion — *"the only sound control is not to log the value"* — is not the
safest of several options on Android, it is the **only** option. Additionally, Kotlin has a leak
shape Swift does not: `require(x) { "buf=$text" }` evaluates its message on failure, into a stack
trace, into an ART tombstone, into Play Console. `:core`'s `assertNoLogging` Gradle task bans both.
**`:app` has no equivalent control yet — filed as an issue.**

**(b) `UsageStatsManager` is a far bigger read than Screen Time.** `queryEvents` returns the
complete sequence of app launches with sub-second timestamps: every dating app, health app, bank
and messenger the user opens. iOS hands Aura *opaque tokens* specifically so it cannot enumerate
the user's apps; Android has no such thing, and blocking is impossible without naming packages.
The mitigation is in the polling loop's shape, not in a policy: the only question asked of an event
is `isShielded(pkg, now): Boolean` (pinned by a signature test); no event or package name is
retained past the iteration reading it; nothing derived from usage is ever written to disk; the
query window is 2 s wide; and the service runs only while a hold is active.

**(c) There is no swap on iOS. There is zram on Android.** The audit's buffer analysis relies on
*"iOS has no swap file, so the buffer cannot reach disk through paging."* Most shipping Android
devices enable **zram**, a compressed in-RAM swap device. Pages holding buffer contents can be
compressed into it. zram is RAM, so it does not survive a power cycle — but it survives the
process, and it is not covered by the iOS analysis. Separately, ART is a *moving, compacting*
collector: overwriting a `CharArray` does not reach a copy the GC relocated. Zeroisation is
therefore a window-narrowing measure, not a guarantee, and the real control is that the window is
short (30 s idle TTL, six clear points). **Unverified on a device — filed as an issue.**

**(d) Android Auto Backup is on by default.** iOS's control is per-file `isExcludedFromBackup`,
which finding F2 criticises for needing re-application on every write. Android's is a manifest
attribute — stronger, and correspondingly easier to lose in one character. Both `<cloud-backup>`
and `<device-transfer>` are excluded; the second is the one people forget, and it is the channel a
partner with the passcode can trigger from a new device (T3).

**(e) Recents thumbnails.** `FLAG_SECURE` is set on the intervention and block screens. iOS's
equivalent is a `sceneWillResignActive` blur; Android's is one flag and there is no excuse.

### 3.4 Play Data Safety

Typed text is *processed* on device, *not collected*, *not shared*. That declaration is defensible
only because the rules above hold in code — and because there is no `INTERNET` permission to make
it a question of intent.
(<https://developer.android.com/privacy-and-security/declare-data-use>)

---

## 4. Model choices

Unchanged from the first pass, and now partly real.

| Tier | Where | Choice | Status |
|---|---|---|---|
| **Fast classifier** | IME process | The **same Naive Bayes JSON as iOS**, scored by `android/classifier`'s Kotlin port | **Built and parity-tested.** Adapted to `:core`'s `EscalationScorer` port by `AuraScorerProvider` |
| **Explanation — Tier 0** | Host app | Deterministic composer + intent router over the shared fragment bank | Not built |
| **Bot — Tier 1 (optional)** | Host app | ML Kit GenAI Prompt API as a *rewriter only*, kill-switched | Not built. ACON9 |
| **Bot — Tier 2** | — | **Not in scope** | — |

**One reconciliation was needed** between `:core`'s port and `:classifier`'s API:
`EscalationDetecting.score()` returns `0.5` for "no evidence", where `:core` requires `null`.
Passing 0.5 through is a latent defect — it is a plausible-looking number that is coincidentally
harmless only because no band edge currently sits below it. `AuraScorerProvider` calls
`classify()` instead and maps a zero feature count to `null` → silence. It re-implements **no**
part of the featurization or the scoring maths; that is what KNOWN-1 was.

The model JSON is copied into assets at build time from `classifier/models/nb_v0.json`. **There is
no committed second copy** — a second copy of a model is a second model, and it will be the stale
one.

---

## 5. What is explicitly OUT of an Android v1

- `AccessibilityService` in any form (ACON5).
- `DevicePolicyManager` / device-owner enrolment (**AB-5a** — now a threat-model constraint, not a
  "revisit later" item).
- `VpnService` network filtering.
- `QUERY_ALL_PACKAGES` — a Play sensitive permission Aura does not qualify for. The app picker uses
  a `<queries>` launcher-intent filter.
- `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
- Any launcher-icon hiding (AB-7).
- Widgets, tiles, Wear OS. Flutter anywhere. Any bundled LLM.
- Killing/force-stopping apps — not possible without root; the block screen is the mechanism.

---

## 6. Stack summary

| Layer | Android | iOS equivalent |
|---|---|---|
| Keyboard | Kotlin, **plain Views**, `InputMethodService` | Swift + KeyboardKit, `UIInputViewController` |
| Real-time intervention surface | **In-keyboard card + full-screen activity [A]** | In-keyboard card only |
| Fast classifier | Kotlin NB, shared model JSON | Swift NB, shared model JSON |
| Blocking | `UsageStatsManager` + FGS + **full-screen Activity** (overlay as fallback) | Family Controls / `ManagedSettings` |
| Blocking trigger | **Real-time, content-driven** | Pre-selected apps, scheduled |
| Host app | Kotlin + Compose (not built) | SwiftUI |
| Storage | **Validating text codec on a CE-storage file** | App Group + Core Data / files |
| Background | `FOREGROUND_SERVICE_SPECIAL_USE`, only while holding | `BGProcessingTask` |
| Permissions | IME enable · `PACKAGE_USAGE_STATS` · `SYSTEM_ALERT_WINDOW` · notifications | Full Access · Screen Time · notifications |
| Distribution gate | Play Data Safety + IME/overlay disclosure | App Review + Family Controls entitlement |

---

## 7. The three things that would invalidate this architecture

1. **Spike A fails** — the IME cannot launch an activity on stock Android 17 or on One UI. §1's
   loop collapses back to the iOS-shaped loop and iOS-first is straightforwardly correct.
2. **Spike B fails badly** — `UsageStatsManager` polling cannot survive default OEM battery
   optimisation and the only workaround is a "disable battery optimisation" onboarding step. That
   would push blocking out of Android v1 entirely (nudge-only Android — legitimate, much smaller).
3. **Play rejects the IME's data-safety posture.** Unlikely given the on-device-only stance, but a
   keyboard reading all typed text attracts automated enforcement, and automated enforcement is
   not reasonable with nuance.

A fourth, added by building it: **ACON10 could cost too much coverage.** S4's allow-list refuses
`TYPE_NULL`, and finding D1 flags `[VERIFY-ON-DEVICE]` — *"many apps set no traits at all; confirm
the real-world hit rate."* If a large share of real messaging fields turn out to set no input type,
Android's S4 suppresses the product's core case. Measurable in an afternoon on a device; not
measurable from here.

---

## 8. What was actually built (2026-07-26)

### 8.1 Module map

```
android/
  settings.gradle.kts   root build. Includes :app ONLY when an Android SDK is present.
  build.gradle.kts      thin. `auraVerifyPure`, `auraBuildScope`.
  app/
    core/               :core   — PURE KOTLIN. No android.* import anywhere. 123 tests, all pass.
    src/main/           :app    — the Android application. NEVER COMPILED.
  classifier/           :classifier — the Kotlin NB port (owned by another agent).
```

`:core` is physically at `app/core/` only because of a file-ownership boundary during scaffolding.
`git mv android/app/core android/core` and delete one line in `settings.gradle.kts` moves it; the
project is already named `:core`, so nothing downstream changes.

`settings.gradle.kts` **excludes `:app` when `ANDROID_HOME` is unset.** Without that, applying AGP
fails at configuration time and takes the whole build down — including `:core`, which is where
every line of safety-critical logic lives. `gradle auraBuildScope` prints which modules were
actually configured, so a green build on a machine with no SDK cannot be mistaken for a green APK.

### 8.2 The pure / impure split

**Pure (`:core`) — compiles and tests here, no SDK, no emulator, no Robolectric:**

| File | What |
|---|---|
| `safety/CrisisLexicon.kt` | 99-term interlock, compiled in. Locale-independent lowercasing (a `tr-TR` device would otherwise stop matching "I want to die") |
| `safety/SuppressionGates.kt` | S1→S4→S3→S2, two-case output, `telemetrySafeLabel` |
| `safety/FieldTraits.kt` | S4's allow-list + `android.text.InputType` constants restated as Kotlin literals |
| `safety/Authorship.kt` | S3: the ledger and the quotation scanner |
| `safety/LanguageGate.kt` | S2: function-word rate, Latin-script ranges |
| `safety/TextRingBuffer.kt` | The only place typed text lives, and its six clear points |
| `safety/CrisisInterlock.kt` | G1–G4 |
| `signal/AuraSignal.kt` | The coarsened schema + quantisers |
| `signal/Identifiers.kt` | `RuleId`, `UserAuthoredText` |
| `rules/Rule.kt`, `rules/RuleEvaluator.kt` | Trigger model and the evaluator |
| `shield/LockoutPolicy.kt` | Clamp-by-construction, 24 h ceiling |
| `shield/ShieldState.kt` | The blocking state machine |
| `shield/ShieldStateCodec.kt` | The validating serialiser |
| `classifier/EscalationScorer.kt`, `IntentionPipeline.kt` | The classifier port and the gates-first composition |

**Impure (`:app`) — reasoned about, never compiled:** `AuraInputMethodService`,
`EditorInfoMapper`, `AuraKeyboardView`, `InterventionActivity`, `AuraUsageMonitorService`,
`BlockActivity`, `AuraOverlayBlockView`, `ShieldStateStore`, `BootCompletedReceiver`,
`AuraScorerProvider`, `MainActivity`, `AuraLog`, `AuraApplication`, the manifest, the resources,
and the ProGuard rules.

### 8.3 The structural guards

Both run in `gradle :core:check` and both pass:

- **`assertNoAndroidImports`** — fails on any `import android.` in `:core`. This is what keeps the
  module testable on Linux, and it is one careless import away from being lost.
- **`assertNoLogging`** — fails on any output channel (`println`, `Log.`, `System.out`,
  `printStackTrace`) or any `require`/`check`/`error` with an interpolated message. The Kotlin port
  of CI-2a and CI-2b.

### 8.4 What a green build here does and does not prove

**Does:** the suppression gate matrix, the S4 input-type mapping across 15 documented variations,
the authorship and quotation logic, the language gate, the ring buffer's clear points, the rule
evaluator's full precedence chain, the lockout clamp, the shield state machine, the shield
codec's corrupt-input behaviour, and the privacy invariants asserted by reflection.

**Does not:** anything about `InputMethodService` lifecycle, whether the BAL exemption holds on a
real device, whether `UsageStatsManager` polling survives an OEM battery manager, whether the
transcribed `InputType` constants match the platform, whether the manifest is valid, whether the
foreground service type is accepted, or whether any of it compiles.

---

## 9. The gaps that are gaps, not decisions

Every one has a marked `TODO` at its site with the specific blocker.

| Gap | Blocker |
|---|---|
| **The rules store does not exist.** Four files are blocked on it: the IME cannot evaluate (no rules), the intervention cannot show the user's own message, the block screen cannot either, and shields cannot be applied | Host-app workstream |
| **`AuraKeyboardView` is three buttons.** No layout, no shift, no suggestions | 3–4 weeks; needs a device |
| **`CriticalAppPolicy` is never populated.** AB-4 needs `RoleManager` resolution (`ROLE_DIALER`, `ROLE_SMS`, `ROLE_EMERGENCY`) at every shield application. Hard-coding package names would silently fail to protect users on untested OEMs | Not written; needs a device to verify |
| **No instrumented test asserts the transcribed `InputType` constants.** A typo there silently disables the password gate | No device. `AuraApplication` checks it in debug builds as a stopgap |
| **`AuraOverlayBlockView` is not wired up** | Spike B must characterise where the activity launch is dropped |
| **No degraded path when `SYSTEM_ALERT_WINDOW` is missing** | Notification surface not built |
| **No in-keyboard fallback when the BAL launch is refused** | The reflect-card view does not exist |
| **`:app` has no logging control** | Needs a lint rule or Gradle scan |
| **`targetSdk` is 35; Play requires 36 from August 2026** | Needs AGP 8.9+, and should be sequenced with spike A's Android 17 testing |

---

## 10. Cross-platform items this work surfaced

Outside the Android boundary; reported, not fixed.

1. **The iOS `AuraSignal` still carries a `Double` score, an `Int` length, a precise `Date` and
   `appBundleID`.** Android implements the corrected CI-1c schema. The two platforms now disagree
   about what a signal is.
2. **The crisis term list exists in three places** — `classifier/data/crisis_terms.txt` (authored),
   `Shared/AuraSafetyKit/CrisisLexicon.swift`, and now `core/safety/CrisisLexicon.kt`. Each has a
   drift test against the authored file, so they cannot silently diverge, but three copies of a
   safety list is two copies too many. The fix is a generator.
3. **iOS's S4 is a deny-list with a fail-open default.** Finding D1 said to change it and nothing
   did. Android's is an allow-list. The gap D1 names — no case for name, address, DOB, username,
   card number, so all of them score — is still open on iOS.
