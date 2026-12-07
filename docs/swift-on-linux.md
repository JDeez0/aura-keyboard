# Swift on Linux

Until 2026-07-26 no line of Aura's Swift had ever been seen by a compiler. It can be now.
This document explains how, what is covered, what still needs a Mac, and how to stop the
pure/impure boundary from eroding.

**What this is not:** a way to build the app. The app is an iOS keyboard extension plus a
SwiftUI host — Xcode on macOS builds that, and nothing here changes it. This is a
correctness harness for the two-thirds of the codebase that does not need Apple frameworks.

---

## 1. Install

```sh
scripts/swift_bootstrap.sh     # ~20 min, ~1.3 GB, no root required
. scripts/swift_env.sh         # put swiftc on PATH (source it, don't run it)
swift --version                # Swift version 6.2 (swift-6.2-RELEASE)
```

Then:

```sh
scripts/swift_build.sh         # compiles libraries + tests, non-zero on error
scripts/swift_test.sh          # runs the suite, non-zero on failure
scripts/swift_test.sh --filter AuraClassifierTests
```

### Why the bootstrap script is not just "untar the tarball"

The swift.org tarball is necessary but **not sufficient** on this box. Debian 13 here has
no C toolchain at all — no `gcc`, no `clang`, no `ld`, no libc headers, and no root to
install them. `swiftc` unpacks and reports its version happily, then fails the moment you
ask it to compile anything real:

```
warning: libc not found for 'x86_64-unknown-linux-gnu'; C stdlib may be unavailable
/…/usr/lib/swift/os/generic_unix_base.h:26:10: error: 'sys/param.h' file not found
clang: error: unable to execute command: Executable "ld" doesn't exist!
```

`scripts/swift_bootstrap.sh` fixes this without root, in four steps:

| Step | What | Why |
|---|---|---|
| 1 | Unpack `swift-6.2-RELEASE-ubuntu24.04` into `~/.local/swift` | glibc 2.41 here ≥ 2.39 on Ubuntu 24.04, so the binaries run as-is |
| 2 | `apt-get download` + `dpkg-deb -x` of `libc6-dev`, `linux-libc-dev`, `libgcc-14-dev`, `binutils` into `~/.local/swift/sysroot` | supplies `stdio.h`, `sys/param.h`, `crt1.o`, `libc.so`, `libgcc.a`. `dpkg-deb -x` unpacks to any directory — no root |
| 3 | Symlink the ~2200 runtime `.so`s from `/usr/lib/x86_64-linux-gnu`, plus `lib64`, plus the toolchain's `usr/lib/swift`, **into** the sysroot | `-sdk` makes the driver resolve everything (including `swiftrt.o`) relative to the sysroot, so the sysroot has to be self-contained |
| 4 | `ln -sf $TOOLCHAIN/usr/bin/ld.lld $SYSROOT/bin/ld` | the toolchain ships its own linker. GNU `ld` from binutils also works but needs `LD_LIBRARY_PATH` for `libbfd-2.44-system.so`; `lld` needs nothing |

`swift_env.sh` then exports `SDKROOT=$SYSROOT`, which both swift-driver and clang read as
the sysroot on Linux.

The **static Linux SDK** (`swift sdk install …_static-linux-…artifactbundle.tar.gz`) is
installed too and works for cross-compiling to musl, but it does **not** avoid any of the
above: SwiftPM compiles `Package.swift` itself for the *host* triple, so a working host
toolchain is required regardless of the target.

---

## 2. What compiles here

`swift package describe` is the source of truth; as of the last run:

| Target | Files | What |
|---|---|---|
| `AuraSignalKit` | 3 | the shared keyboard→host wire format |
| `AuraKeyboard` | 7 | ring buffer, mode machine, layout solver, autocorrect, classifier, emitter |
| `AuraHost` | 32 | all of `AuraHost/Core/**` + `OnboardingCopy` + `AuraClock` |
| `AuraKeyboardTests` | 5 | |
| `AuraClassifierTests` | 1 | Python-parity fixtures |
| `AuraHostTests` | 11 | |
| **Total** | **59 / 90 files — 13,938 / 21,311 lines (65%)** | |

Last verified run:

```
$ scripts/swift_build.sh
Build complete! (15.48s)                       # exit 0

$ scripts/swift_test.sh
Executed 319 tests, with 1 test skipped and 5 failures   # exit 1
```

20 suites, 18 green. The three failing tests and the one skip are tracked as issues; none
is caused by Linux — see §7.

Target names are `AuraKeyboard` / `AuraHost` rather than `…Core` because the existing test
files already say `@testable import AuraKeyboard` and `@testable import AuraHost`.

Everything is built in **Swift 5 language mode**. See §5.

---

## 3. What needs a Mac

**Since 2026-08-06, "needs a Mac" no longer means "zero verification here."**
`scripts/swift_parse_check.sh` runs `swiftc -parse` — syntax only, no import
resolution, so it succeeds on a file that `import UIKit` even without UIKit
installed — over every `.swift` file in the repo, this section's table
included. It catches a broken brace or malformed syntax; it does not catch a
type error, a missing API, or anything semantic, and it is not a substitute
for anything below. It is wired into `scripts/check.sh` as `swift parse`.

### 3a. Genuinely Apple-only — will never build on Linux

UIKit / SwiftUI / FamilyControls / ManagedSettings / DeviceActivity / UserNotifications.

| File | Framework |
|---|---|
| `app-host/keyboards/ios/AuraKeyboardController.swift` | UIKit (`UIInputViewController`) |
| `app-host/keyboards/ios/KeyboardView.swift` | UIKit |
| `app-host/keyboards/ios/KeyView.swift` | UIKit |
| `app-host/keyboards/ios/KeyboardTheme.swift` | UIKit |
| `app-host/keyboards/ios/SuggestionBarView.swift` | UIKit |
| `app-host/keyboards/ios/ReflectCard.swift` | UIKit |
| `app-host/keyboards/ios/KeyFeedback.swift` | UIKit |
| `app-host/ios/AuraHost/AuraHostApp.swift` | SwiftUI |
| `app-host/ios/AuraHost/Support/RootView.swift`, `app-host/ios/AuraHost/Support/AppModel.swift` | SwiftUI |
| `app-host/ios/AuraHost/Insights/InsightsView.swift` | SwiftUI |
| `app-host/ios/AuraHost/Onboarding/OnboardingView.swift` | SwiftUI |
| `app-host/ios/AuraHost/Reflection/ReflectionListView.swift`, `ReflectionDetailView.swift` | SwiftUI |
| `app-host/ios/AuraHost/Rules/RuleListView.swift`, `RuleEditorView.swift`, `AppSelectionField.swift` | SwiftUI / FamilyControls |
| `app-host/ios/AuraHost/Settings/SettingsView.swift`, `DiagnosticsView.swift`, `PrivacyInventoryView.swift` | SwiftUI |
| `app-host/ios/AuraHost/Shield/FamilyControlsShieldController.swift`, `FamilyActivitySelectionBridge.swift` | FamilyControls / ManagedSettings |
| `ios/AuraDeviceActivityMonitor/**`, `ios/AuraShieldAction/**`, `ios/AuraShieldConfiguration/**` | DeviceActivity / ManagedSettings(UI) |

Partial exclusions inside otherwise-portable files, each behind a `#if`:

- `app-host/ios/AuraHost/Core/Persistence/FileStore.swift` — `AppGroupFileStore` only (`#if canImport(Darwin)`).
  `FileManager.containerURL(forSecurityApplicationGroupIdentifier:)` has no
  corelibs-foundation equivalent. The protocol and `InMemoryFileStore` do build.
- `app-host/ios/AuraHost/Core/Services/NotificationScheduling.swift` — `UserNotificationScheduler` only
  (`#if canImport(UserNotifications)`). The protocol, model, fake and copy do build.
- Every `Logger` call in `SignalEmitter`, `SignalStore`, `AuraDocumentStore`,
  `InterventionCoordinator` (`#if canImport(OSLog)`).

### 3b. Excluded but **should not be** — these are fixable, not Apple's fault

This was the erosion list: pure logic held out of the build by something other than an
Apple framework. It is now **one entry long**. The four that were on it have been fixed:

| File | Why it was out | What was done |
|---|---|---|
| `app-host/keyboards/ios/SuppressionGates.swift` (727 lines) | used `CrisisLexicon` / `CrisisTextNormalizer`, declared inside the **host app** target — broken in Xcode too, not just here | `CrisisLexicon.swift` moved to `Shared/AuraSafetyKit/`; both targets link it |
| `app-host/keyboards/ios/KeyboardConfig.swift` (310 lines) | `FileManager.containerURL(…)` | App-Group lookup only is behind `#if canImport(Darwin)`; decode + policy logic builds |
| `app-host/ios/AuraHostTests/OnboardingAndBridgeTests.swift` (312 lines, ~30 tests) | called `AgeGate.isAdult`, declared **inside** `app-host/ios/AuraHost/Onboarding/OnboardingView.swift` | `enum AgeGate` moved to `app-host/ios/AuraHost/Core/Models/AgeGate.swift` |
| `app-host/keyboards/ios/KeyboardTests/SignalPrivacyTests.swift` | stale against the `AuraSignalKit` refactor | call sites updated; builds and passes |

Still out, and still worth fixing:

| File | Why it is out | Fix |
|---|---|---|
| `app-host/ios/AuraHost/Support/AppDependencies.swift` | composition root; `live()` names `ShieldControllerFactory` and `UserNotificationScheduler` | split `live()` behind `#if canImport(Darwin)`, or move it to the app target |

---

## 4. Keeping the boundary from eroding

The boundary is only real because a compiler enforces it. Three rules:

1. **`scripts/swift_build.sh` must stay green.** If a change to a pure file makes it need
   UIKit, the build breaks here — that is the boundary working.
2. **Never `import` an Apple-only framework unguarded in a pure file.** Use
   `#if canImport(OSLog)` / `#if canImport(Darwin)` / `#if canImport(UIKit)` around the
   import *and* every use. `AuraClassifier.swift` is the model to copy: Apple-only
   diagnostics sit behind one `#if canImport(os)` and a no-op `auraDiag`.
3. **Put shared types in `Shared/`.** The keyboard extension and the host app are separate
   modules. If both need a type it goes in `Shared/` — not in one target with the other
   reaching across. There are two shared modules and they are deliberately not one:
   `Shared/AuraSignalKit/` declares **only** what crosses the App Group boundary
   (`AuraSignal`, `KeyboardConfig`, `KeyboardHeartbeat`, `AuraWire`, the constrained
   identifier types); `Shared/AuraSafetyKit/` holds the crisis interlock, which crosses no
   boundary but must exist exactly once. Both are inside `keyboard_extension_globs`, so
   the keyboard's no-egress / no-hash / constant-only-logging rules apply to them.

A file header that says "PURE FOUNDATION — no UIKit. Unit-testable on Linux CI" is a claim,
not a fact, until it is in `Package.swift`. Several headers still say "NOT RUN IN THIS REPO
— no Swift toolchain here"; that is now out of date.

---

## 5. Swift 5 vs Swift 6 language mode

Every target sets `.swiftLanguageMode(.v5)`. No `.xcodeproj` exists yet, so nothing in the
repo had declared a language mode; v5 is what the code was evidently written against (it
uses `NSLock` and `@unchecked Sendable`, not actors).

Building in **v6 mode** is a one-line change per target and currently produces real errors:

- `app-host/ios/AuraHost/Core/Shield/ShieldControlling.swift` — 14 errors, `NSLock.lock()` / `.unlock()` called
  from `async` methods of `FakeShieldController` (`@available(*, noasync)`). In v5 these
  are warnings that say *"this is an error in the Swift 6 language mode"*.
- `Core/Persistence/DocumentMigration.swift:58` — `static let chain: [SchemaMigration]` is
  not concurrency-safe; `SchemaMigration.transform` is a non-`Sendable` closure.

Neither is Linux-specific — both will appear in Xcode the day the project adopts Swift 6.
Fixing them is a design decision (actor vs `withLock` vs `nonisolated(unsafe)`), which is
why they are filed rather than patched.

---

## 6. CI

`scripts/swift_build.sh` and `scripts/swift_test.sh` are the entry points and both exit
non-zero on failure. Run them inside the official `swift:6.2` container image, which
already has swift and a C toolchain: `swift_env.sh` detects that case, uses the system
toolchain unchanged, and sets no `SDKROOT`. None of the sysroot construction in
`swift_bootstrap.sh` is needed or run there.

```yaml
# .github/workflows/swift.yml — owned by another workstream, spec only
jobs:
  linux:
    runs-on: ubuntu-latest
    container: swift:6.2
    steps:
      - uses: actions/checkout@v4
      - run: scripts/swift_build.sh
      - run: scripts/swift_test.sh
```

macOS is a separate job and covers only what Linux cannot — see §3a. It cannot exist until
an `.xcodeproj` exists; there is none in the repo today.

---

## 7. Known-failing tests

These are real defects the first compile exposed, not Linux artefacts. All three fail the
same way on macOS.

| Test | Cause |
|---|---|
| `AuraClassifierTests.testCharNGramsIndexByScalarNotByGrapheme` | **The test is wrong, the featurizer is right.** It counts n-grams with `String.hasPrefix("c3:")`, which compares *grapheme clusters*. When an n-gram's first scalar is U+200D (ZWJ) it merges with the preceding `:` into one cluster, so `hasPrefix` returns false and the window is not counted — 4/4/3 instead of 7/6/5. Counting on the raw byte keys gives exactly the 7/6/5 the test expects. Fix: compare on `key.unicodeScalars` or on the `[UInt8]` keys `featurize` already returns. |
| `SafetyTests.testTheCardIsIdenticalForEveryInputInARegion` | 3 distinct cards where 4 regions were expected |
| `SafetyTests.testCardSentencesAreWithinTheLengthBudget` | a 17-word sentence against a 14-word budget |
| `AuraClassifierTests.testFixtureMatchesTheModelOnDisk` *(skipped)* | needs CryptoKit for SHA-256. `swift-crypto` would give Linux parity; until then the model/fixture integrity check runs only on a Mac. |
