# Aura iOS host app (SwiftUI)

**Status:** source-complete, **never compiled**. Written on Linux with no macOS, no Xcode
and no Swift toolchain. Nothing in this directory has been built or run. Treat every
"works" claim as "reasoned about carefully", and see [§9](#9-what-cannot-be-verified-here)
for the specific list of things that need a Mac, a device, or Apple's approval.

**Why SwiftUI and not Flutter:** `planning/archive/03-build-plan-v2-realistic.md`, Decision 1 — a
Flutter host app is overhead for an iOS-only v1, and the Screen Time and App Group APIs
are all native anyway.

---

## 1. What it does

The six v1 capabilities from `planning/00-v1-scope.md` §A, minus the keyboard itself
(which lives in `app-host/keyboards/ios/`):

| Capability | Where |
|---|---|
| Onboarding: age gate, keyboard install, Full Access, Screen Time, first rule | `AuraHost/Onboarding/` |
| Rule builder: trigger, apps, duration, what the bot says | `AuraHost/Rules/` |
| Screen Time: authorization, picker, shields, expiry scheduling | `AuraHost/Shield/`, `AuraHost/Core/Shield/`, the three extension targets |
| Signal ingestion → rule evaluation → intervention | `AuraHost/Core/Bridge/`, `AuraHost/Core/Rules/`, `AuraHost/Core/Services/` |
| Reflection history + conversation | `AuraHost/Reflection/`, `AuraHost/Core/Reflection/` |
| Minimal counts | `AuraHost/Insights/` |

---

## 2. Architecture

```
                 keyboard extension (app-host/keyboards/ios/)
                              │  AuraSignal — text-free by construction
                              ▼  App Group UserDefaults "aura.recentSignals"
   ┌──────────────────────────────────────────────────────────────────┐
   │  SignalStore ──▶ SignalIngestor ──▶ RuleEvaluating               │
   │       │              (watermark)         │                       │
   │       │                                  ▼                       │
   │       │                        InterventionCoordinator           │
   │       │                          │        │        │             │
   │       │           ShieldControlling  ReflectionEngine  Notifying  │
   │       │                  │                │                │      │
   │       ▼                  ▼                ▼                ▼      │
   │  DocumentStoring ◀── AuraDocument (rules, reflections, prefs)     │
   └──────────────────────────────────────────────────────────────────┘
              │  SharedState (active lockouts, shield copy)
              ▼  App Group file, .completeUntilFirstUserAuthentication
   DeviceActivityMonitor ext · ShieldConfiguration ext · ShieldAction ext
```

Five protocols carry the whole design. Each has a real implementation, a **degraded
production** implementation where the platform may not cooperate, and a fake.

| Protocol | Production | Degraded / fake |
|---|---|---|
| `SignalStore` | `AppGroupSignalStore` | `InMemorySignalStore` |
| `RuleEvaluating` | `RuleEvaluator` | `StubRuleEvaluator` |
| `ShieldControlling` | `FamilyControlsShieldController` | **`NudgeOnlyShieldController`** (ships), `FakeShieldController` |
| `ReflectionEngine` | `ScriptedReflectionEngine` (ships) | `MLXReflectionEngine` (Phase 2 seam), `FakeReflectionEngine` |
| `DocumentStoring` / `FileStoring` | `AuraDocumentStore` / `AppGroupFileStore` | `InMemoryFileStore` |
| `NotificationScheduling` | `UserNotificationScheduler` | `FakeNotificationScheduler` |

`AppDependencies` is the single composition root. `AppDependencies.inMemory()` builds the
whole graph with no App Group, no filesystem, no entitlement and no device — which is why
the test target runs anywhere.

### Layering rule

**`Core/` imports no Apple framework beyond Foundation.** No `FamilyControls`, no
`ManagedSettings`, no `DeviceActivity`, no SwiftUI. The conversion between Aura's
`AppSelection` and Apple's `FamilyActivitySelection` happens in exactly one file,
`app-host/ios/AuraHost/Shield/FamilyActivitySelectionBridge.swift`. Consequences:

- Every rule, duration, exemption and ingestion test runs in the simulator, where Family
  Controls authorization always fails.
- The app compiles and ships before the entitlement is granted.
- Swapping the shielding mechanism (MDM, a future API) touches one file.

---

## 3. The privacy invariant, and how it is enforced

The claim in `pre-flight/03-privacy-posture.md` is that nothing the user types in another
app is ever stored or transmitted. Here is the mechanism, in four layers.

### Layer 1 — the type system

Every field on the **inbound** (keyboard → host) wire is one of:

| Field | Type | Why it cannot carry prose |
|---|---|---|
| `timestamp` | `Date` | numeric |
| `escalationScore` | `Double`, validated finite and 0…1 | numeric |
| `messageLength` | `Int`, validated ≥ 0 | numeric |
| `source` | `SignalSourceTag` | charset `[a-z0-9._-]`, **no whitespace**, ≤ 64 chars |
| `appBundleID` | `BundleIdentifier?` | charset `[A-Za-z0-9.-]`, **no whitespace**, ≤ 155 chars |

There is **no free-form `String` on the inbound boundary**. A sentence is not a
representable value: it cannot be encoded as a `Double`, and the two string types reject
whitespace and cap length.

`UserAuthoredText` is the only text type in the app. It holds text that originated *inside
Aura* — the user typing into Aura's own UI, or Aura's own shipped copy. It travels
host → keyboard and host → disk. **No inbound type has a field of this type**, and no
initializer produces one from an `AuraSignal`.

### Layer 2 — a strict, fail-closed decoder

`AuraSignal.init(from:)` enumerates the JSON keys and rejects the signal if any key falls
outside a six-name allowlist. Rejection is **per signal, not per batch**, so one bad
signal cannot destroy a good one — and it is counted, not swallowed.

The rejection record itself carries no payload: only a *field name*, filtered through the
`SignalSourceTag` charset and truncated to 32 characters. Echoing the offending value into
diagnostics would reintroduce the exact leak.

### Layer 3 — a user-visible tripwire

A `.unexpectedField` rejection means a keyboard build started sending something the host
does not recognise. That surfaces as an alert on next launch and a count in
**Settings → Diagnostics**. The user is told that Aura refused data from its own keyboard.

### Layer 4 — CI

`AuraHostTests/PrivacyInvariantTests.swift` walks the stored properties of every boundary
type by reflection and fails if a non-allowlisted type appears. Adding `let text: String`
to `AuraSignal` breaks the build.

### The honest limits

- This stops accidents and regressions. It does not stop a determined author who edits the
  allowlist. Nothing in a single-module app can.
- The **keyboard** side is not covered by these tests — it is a different target, outside
  this directory. `AuraSignal` there is a separate declaration that happens to match.
  Unifying the two is filed as an issue.
- The reflection journal holds the user's own written notes. That is stored, and the
  in-app inventory says so.

---

## 4. Persistence — why a plain file

Chosen: **one versioned Codable JSON document** in the App Group container, written
atomically, with explicit migration.

| Option | Why not |
|---|---|
| **SwiftData** | The privacy posture requires being able to show a reviewer *everything Aura keeps*. A framework-owned SQLite schema plus `-wal`/`-shm` sidecars, whose residual contents nobody on the team can characterise, is the opposite of that. Also still fiddly in app-group/extension configurations. |
| **Core Data** | Same auditability problem, more ceremony, an object graph this app does not need. |
| **Plain file** ✅ | The answer to "what do you keep about me?" is one file a person can print. Export is one line and returns *the actual persisted bytes* — a test asserts that. Delete is one line. Volume is trivial (a few rules, low hundreds of reflections a year). There is no query workload and no sync. |

What that gives up, and the answer:

- **Partial writes** → whole-document atomic rewrite (`Data.WritingOptions.atomic`). At
  this size, sub-millisecond.
- **Free migration** → `DocumentMigration`, an explicit version-chained transform over the
  raw JSON object, with tests. It **refuses** a file from a newer build (rather than
  truncating it) and **quarantines** a file it cannot decode (rather than deleting it).
- **Lazy loading** → irrelevant at this size; the journal is capped at 2,000 entries.

### Encryption at rest

No custom crypto. iOS Data Protection already encrypts these files; the only real decision
is the protection class, and it is a genuine trade-off:

| File | Class | Why |
|---|---|---|
| `aura-document.json` | `.completeUnlessOpen` | Host-private. Only read with the device unlocked. |
| `aura-shared-state.json`, `aura-keyboard-config.json` | `.completeUntilFirstUserAuthentication` | Read by extensions. A `DeviceActivityMonitor` interval callback or a `ShieldConfiguration` request can arrive with the phone locked in a pocket; `.complete` would make the file unreadable and a shield would fail to lift. |

That second row is chosen deliberately, not left to the OS default. Getting it wrong
produces an intermittent 3am failure, not a crash.

---

## 5. Screen Time, and the two things that will bite you

Both are **real and absent from Apple's documentation**. Sources are cited in the code.

### 5.1 The 15-minute minimum

`DeviceActivitySchedule` rejects short intervals with `MonitoringError.intervalTooShort`.
The threshold is widely reported as 15 minutes; the error case is in the API, the number is
not on any Apple page. That directly contradicts the product: `00-v1-scope.md` §A-4
promises durations "from minutes", and `02-architecture.md`'s addendum endorses the 1–3
minute delayed intervention pattern.

`LockoutScheduler` handles it by padding the schedule and using `warningTime`:

```
desired = 5 min
  intervalStart = now
  intervalEnd   = now + 15 min       (satisfies the minimum)
  warningTime   = 10 min             (so intervalWillEndWarning fires at now + 5 min)
```

`AuraDeviceActivityMonitor` lifts the shield on **both** `intervalWillEndWarning` and
`intervalDidEnd`, and stops monitoring immediately.

### 5.2 DeviceActivity callbacks are not reliable

They fire only while the device is in use; non-repeating schedules frequently miss
`intervalDidEnd`; a `DateComponents` granularity mismatch between start and end silently
prevents `intervalDidStart` entirely. A shield that outlives its window is the worst thing
this product can do to someone, so there are **four** independent paths to lifting one:

1. `intervalWillEndWarning` / `intervalDidEnd` in the monitor extension (fast path);
2. `ShieldControlling.reconcile(now:)` on every host-app foreground;
3. a local notification fired at the expiry instant, whose tap foregrounds the app;
4. `endAll(at:)`, which clears **every slot in the pool** regardless of Aura's own
   bookkeeping — because `ManagedSettings` shields survive force-quit, reboot, and (per
   forum reports) app deletion.

All four converge on the same idempotent operation.

### 5.3 Other constraints encoded in the code

| Constraint | Where |
|---|---|
| ~50 named `ManagedSettingsStore`s per process (WWDC22 110336) | `AppGroup.StoreName.poolSize = 8` |
| ~20 concurrent DeviceActivity activities (undocumented) | same |
| **50 tokens per shield property, fails silently** | `CriticalAppPolicy.shieldTokenLimit`, rejected loudly before it reaches iOS |
| `AuthorizationStatus` gained `.approvedWithDataAccess` (iOS 26.4) | availability switch lists the *negative* cases and defaults to approved, so it compiles on any SDK |
| Tokens can **expire** (`TokenExpiryMessage` / `refresh(_:)`, iOS 26.5) | decode failures are counted and degrade rather than silently under-shield — **the refresh handler itself is not written; see issues** |
| No supported shield → host-app launch before iOS 26.5 | `.openParentalControlsApp` behind `AURA_SHIELD_OPEN_APP`, with a working notification fallback |

### 5.4 Critical-app exemptions — read this before trusting them

`00-v1-scope.md` §A-4 promises Phone, Maps and emergency apps stay available.
`FamilyActivityPicker` returns **opaque tokens**; Aura cannot read a bundle identifier out
of one. A denylist alone is therefore **not enforceable** against a picker selection on
iOS ≤ 26.3.

`CriticalAppPolicy` does four things instead:

1. **Filters every identifier Aura can see.** Real filter, same code path, empty in
   production today — but it becomes a hard filter the moment the iOS 26.4
   `com.apple.developer.family-controls.app-and-website-usage` entitlement is granted and
   `FamilyActivityData` resolves identifiers into `AppSelection.resolvedBundleIDs`.
2. **Refuses category-wide selections** by default. A category is an unbounded set Aura
   cannot inspect.
3. **Refuses selections above the silent 50-token limit**, and warns at 20.
4. **Guarantees an unconditional escape hatch.** `endAllLockouts()` has no confirmation
   gate, no policy check and no failure path, and is reachable from Home, Settings, every
   reflection, and (iOS 26.5+) the shield itself.

**Mechanism 4 is the one that actually protects the user.** 1–3 are real but partial, and
the app's copy says so in plain language rather than implying a guarantee it cannot make.

---

## 5.5 The unresolved one: the host app is not running when the rule fires

This is not a bug in this code, and this code cannot fix it. It is stated here because no
planning document addresses it and it changes what v1 actually delivers.

The keyboard writes an `AuraSignal` to the App Group. **Nothing wakes the host app.** iOS
gives a keyboard extension no way to launch or signal its containing app, and
`BGProcessingTask` is idle-only and unschedulable on demand. So the sequence is:

```
user types something heated
  → keyboard shows the reflect card          ← real-time, the keyboard owns this view
  → keyboard writes a signal                 ← up to ~24 s later, given batched flushing
  → …nothing…
  → user next opens Aura                     ← minutes or hours later
  → host ingests, evaluates, applies shield  ← the lockout starts *now*
```

The **nudge is real-time**. The **shield is not** — it lands whenever the user next opens
Aura, which is exactly when they least need it. `02-architecture.md` §1's diagram shows
"post a derived signal to host app → host schedules Screen Time shields" and skips this
step entirely.

What this codebase does about it: the pipeline is correct and idempotent whenever it
runs, ingestion is watermarked so a delayed pass evaluates the burst as it actually
happened (`RuleEvaluator` anchors the sustain window on the newest *signal*, not on `now`),
and the reflection copy never claims a lockout was immediate.

What it does **not** do is pretend the latency away. Resolving it is a design decision, not
an implementation detail — see the issues list. The most promising option is giving the
**keyboard target** the Family Controls entitlement so it can apply the
`ManagedSettingsStore` shield itself at the moment of detection; `AppGroup.StoreName` is
already a shared, fixed pool precisely so a second process could drive it. That is
unverified and carries App Review risk (a keyboard requesting Screen Time access is an
unusual combination), which is why it is a decision to be taken rather than a change to be
made quietly.

---

## 6. Degrading to nudge-only

`planning/archive/03-build-plan-v2-realistic.md`, Decision 4: v1 ships whether or not the
entitlement arrives. So the degraded path is a **product mode**, not an error path:

- `NudgeOnlyShieldController` is selected at launch by `ShieldControllerFactory` when the
  frameworks, entitlement or authorization are absent (or in the Simulator).
- The intervention pipeline is unchanged: a `ReflectionEntry` is still written, the
  conversation still opens, a Time Sensitive notification still fires. Only the shield is
  missing.
- Every `ShieldUnavailableReason` carries copy that says **what still works** — a test
  enforces that.
- Build with `-D AURA_NO_SCREENTIME` to force this mode and strip the Screen Time code
  paths entirely.

---

## 7. The Xcode project

**`Aura.xcodeproj` exists and is generated, not hand-written** — on Linux, via XcodeGen,
from `app-host/ios/project.yml`. Full account of how, what's verified about it, and what
still absolutely requires a Mac: `docs/ios-xcodeproj-generation.md`. This section is now a
reference to what `project.yml` already does, not a walkthrough — **do not hand-edit
`Aura.xcodeproj/`; edit `project.yml` and run `tools/xcodeproj/generate.sh`.**

### 7.1 Targets

| Target | Type | Bundle ID |
|---|---|---|
| `AuraSignalKit` | Framework | — |
| `AuraSafetyKit` | Framework | — |
| `AuraHost` | App (SwiftUI, iOS 17+) | `com.jasperdeen.aura` |
| `AuraHostTests` | Unit Test Bundle | — |
| `AuraKeyboard` | Custom Keyboard Extension | `com.jasperdeen.aura.keyboard` |
| `AuraDeviceActivityMonitor` | Device Activity Monitor Extension | `com.jasperdeen.aura.deviceactivity` |
| `AuraShieldConfiguration` | Shield Configuration Extension | `com.jasperdeen.aura.shieldconfig` |
| `AuraShieldAction` | Shield Action Extension | `com.jasperdeen.aura.shieldaction` |

### 7.2 Extension target membership (why it's framework targets, not file membership)

An earlier version of this section said to add seven loose files to each Screen Time
extension via Xcode's file-membership UI. **That could never have worked**: 42+ source
files across the tree already say `import AuraSignalKit` or `import AuraSafetyKit`
(`grep -rn "^import Aura" app-host/ Shared/`), and an `import` needs a real module, not
file membership. `project.yml` makes both frameworks real targets instead — which also
means the Xcode graph matches `Package.swift`'s module boundaries exactly, rather than
being a second, silently-divergent description of the same code.

The three Screen Time extensions still can't see `AuraHost`'s own module (they're
separate targets, not framework consumers of it), so the subset of `AuraHost/Core/` they
need is still handled by file membership — that part of the old instructions was right.
`project.yml`'s `ScreenTimeExtension` template lists the current set:

```
AuraHost/Core/Models/ShieldConfig.swift
AuraHost/Core/Bridge/AppGroup.swift
AuraHost/Core/Persistence/FileStore.swift
AuraHost/Core/Persistence/AuraCoders.swift
AuraHost/Core/Shield/Lockout.swift
AuraHost/Core/Shield/SharedState.swift
AuraHost/Core/Shield/LockoutScheduler.swift
```

(`Identifiers.swift`, previously in this list, now lives in `Shared/AuraSignalKit/` and
is pulled in by `import AuraSignalKit` instead — it's a framework, not file membership,
per §7.2 above.)

That set is closed under its own dependencies and deliberately excludes the reflection
journal — an extension has no business being able to read the user's written notes. Least
privilege applied to Aura's own extensions.

### 7.3 Capabilities

**App Groups** — `group.com.jasper.aura`, on all six targets, identical everywhere.

**Family Controls** — on the app and all three Screen Time extensions. Entitlement files
are in `Config/`; point each target's `CODE_SIGN_ENTITLEMENTS` at the matching one.

**Push/Background** — not needed. Notifications are local only.

### 7.4 Info.plist

Extension plists are in `Config/*-Info.plist`. The keyboard's plist (documented in
`app-host/keyboards/ios/README.md`) must set:

```xml
<key>RequestsOpenAccess</key><true/>
```

Without it the keyboard has **no access to the App Group container at all** —
`UserDefaults(suiteName:)` and `containerURL(forSecurityApplicationGroupIdentifier:)`
simply do not work, and no signal ever reaches the host app.

### 7.5 Build settings

- Deployment target **iOS 17.0** (`ContentUnavailableView`, `Section(isExpanded:)`,
  two-parameter `onChange`, `navigationDestination(item:)`, `@Observable`-era APIs).
- **Swift language mode 5**, not 6. The code marks `Sendable` where it is easy and uses
  `@unchecked Sendable` with explicit locking where it is not; it has not been audited
  against Swift 6 strict concurrency, and claiming otherwise would be dishonest.
- Optional flags: `AURA_NO_SCREENTIME` (force nudge-only), `AURA_SHIELD_OPEN_APP` (enable
  `ShieldActionResponse.openParentalControlsApp`, iOS 26.5+ SDK only).

---

## 8. The entitlement — the repo currently gets this wrong

`pre-flight/01-family-controls-entitlement-request.md` says:

> "You cannot develop the shielding feature on your iPhone 15, nor submit to the App
> Store, without it."

**The development half of that is wrong**, and it matters because it makes the entitlement
look like a hard blocker on Phase 1 when it is not:

- **Development: no Apple approval needed.** The Family Controls capability is available
  through the Apple Developer Program. Add it in Xcode, enable it on the App ID, build and
  run on a device.
  <https://developer.apple.com/documentation/xcode/configuring-family-controls>
- **Distribution: approval required, and it covers TestFlight too.**
  <https://developer.apple.com/contact/request/family-controls-distribution>
- **Approval is per App ID, including every extension.** A grant for the container app
  does not cover `com.jasperdeen.aura.deviceactivity` and friends. This is the most commonly
  reported provisioning failure for Screen Time apps — submit four requests, early.
- **Turnaround: no published SLA.** Forum reports over 2025–26 range from days to two
  months with no response. Plan in weeks.
- The entitlement must be present in the **Release** configuration, not only Debug.

So the shielding feature *can* be built and tested on device now. Only TestFlight and the
App Store wait on Apple.

---

## 9. What cannot be verified here

Nothing in this directory has been compiled. Beyond that, these specifically need a Mac,
a device, or Apple's approval:

**Needs a Mac (compilation):**
- That any of it compiles at all. Reasoned about carefully; not proven.
- `ManagedSettingsStore.Name(_:)` and `DeviceActivityName(_:)` — assumed to be the
  non-failable `init(_ rawValue: String)` form. If they are `init(rawValue:)` only, two
  lines in `FamilyControlsShieldController` and one in `AuraDeviceActivityMonitor` change.
- The exact spelling and availability of `ShieldActionResponse.openParentalControlsApp`
  (hence the `AURA_SHIELD_OPEN_APP` flag rather than an `#available` check).
- `ShieldConfiguration.Label` initializer labels.
- Whether `ApplicationToken` archives cleanly through `JSONEncoder` in this exact usage.

**Needs a device:**
- Whether a keyboard extension can *write* to the shared App Group container. A widely
  repeated community claim says keyboards get read-only access; it could not be confirmed
  in Apple documentation. **The entire signal architecture depends on this.** Test it in
  the first hour of device work.
- Whether the `warningTime` trick actually delivers sub-15-minute lockouts.
- Whether `intervalDidEnd` fires at all for Aura's schedules.
- Shield apply/lift latency, and whether `clearAllSettings()` leaves Apple's default
  shield in place (reported).
- Memory footprint of the picker with large token sets (reported crash above 50 MB).

**Needs the entitlement (distribution only):**
- TestFlight and App Store builds. Development on device does not wait on this.

**Needs a human decision:**
- The lockout cap (see issues). Shipped default is 8 hours, hard ceiling 24 hours; the
  scope doc says "days".
- Whether the conversational bot is in v1 (see issues).

---

## 10. Tests

```
AuraHostTests/
  TestFixtures.swift              builders; fixed clock at Sat 2027-01-16 12:30 UTC
  RuleEvaluationTests.swift       every gate and every precedence rule
  LockoutTests.swift              duration capping, the 15-min workaround, slot round-trip
  CriticalAppExemptionTests.swift what is enforced, and exactly where it stops
  SignalIngestionTests.swift      wire format, the tripwire, idempotent ingestion
  PersistenceTests.swift          round trips, migration, corruption, bounded storage
  PrivacyInvariantTests.swift     reflection-based structural enforcement
  InterventionCoordinatorTests.swift  the whole pipeline against fakes
  ReflectionEngineTests.swift     scripted engine, prompt privacy, claims language
  InsightsTests.swift             counts, week boundaries, and a scope guard
  OnboardingAndBridgeTests.swift  age gate, keyboard config, protection classes, R5 copy
```

Run with `xcodebuild test -scheme AuraHost -destination 'platform=iOS Simulator,name=iPhone 15'`.

**These tests have never been executed.** They are written to run on a Mac; do not report
them as passing until they have.

Three of them are worth calling out as more than regression cover:

- `testASignalCarryingATextFieldIsRejected` — the privacy claim, executable.
- `testEndAllClearsEveryLockoutAndUpdatesEveryEntry` — the escape hatch, which is the only
  thing standing between a user and being locked out of their phone by a 62.6%-macro-F1
  classifier.
- `testNoShippedStringUsesRedListLanguage` — sweeps every shipped string in the reflection
  engine, the degrade reasons, the suppression reasons and the onboarding copy against
  `docs/claims-language.md`'s red list. A single clinical word in a template is a
  regulatory problem, not a copy problem.

---

## 11. File map

```
AuraHost/
  AuraHostApp.swift               entry point
  Core/
    Models/       Identifiers (the privacy invariant) · AuraSignal · Trigger · Rule
                  ShieldConfig · CriticalAppPolicy · ReflectionEntry
    Persistence/  AuraDocument · AuraDocumentStore · DocumentMigration · FileStore · AuraCoders
    Bridge/       AppGroup · SignalStore · KeyboardBridge
    Rules/        RuleEvaluating · RuleEvaluator
    Shield/       ShieldControlling · Lockout · LockoutScheduler · SharedState
    Reflection/   ReflectionEngine · ScriptedReflectionEngine · MLXReflectionEngine
    Services/     InterventionCoordinator · InsightsCalculator · NotificationScheduling
  Onboarding/     OnboardingView · OnboardingCopy (R5 copy lives here)
  Rules/          RuleListView · RuleEditorView · AppSelectionField
  Shield/         FamilyControlsShieldController · FamilyActivitySelectionBridge
  Reflection/     ReflectionListView · ReflectionDetailView
  Insights/       InsightsView
  Settings/       SettingsView · DiagnosticsView · PrivacyInventoryView
  Support/        AppModel · AppDependencies · RootView · AuraClock
AuraDeviceActivityMonitor/   lifts shields (both end callbacks)
AuraShieldConfiguration/     the shield screen
AuraShieldAction/            the shield's two buttons
Config/                      entitlements + extension Info.plists
```

---

## 12. Deliberate omissions

- **The 3D line-platform and orb** from `docs/onboarding-screen-visual-design.md`. That
  doc specifies SceneKit/Metal work; the v2 plan (Decision 3) moves it to Phase 4. The
  onboarding *structure* here matches the conversational flow that design implies — one
  question per screen, progressive, mixed choice and free text — so the visual layer drops
  on top without reworking the flow.
- **Keyword-cue matching.** `Trigger.keywordCues` is modelled, persisted and pushed to the
  keyboard in `KeyboardConfig`, and the rule editor labels it "Not active yet". The
  keyboard does not read it. Faking it would be worse.
- **The keyboard heartbeat.** `KeyboardBridge` reads `aura.keyboardHeartbeat` and degrades
  to weaker evidence when absent, saying "can't tell" rather than guessing. The keyboard
  side is not written (different target, outside this directory).
- **Any analytics.** `Preferences.aggregateStatsOptIn` exists, defaults off, and there is
  no endpoint. It is there so Settings can state the default truthfully.
