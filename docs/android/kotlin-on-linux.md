# Kotlin on Linux

Companion to `docs/swift-on-linux.md`, for the Android side. Until 2026-07-26 there was no
Android code in this repo and no JVM on the box. There is now a JDK, a Gradle, and one
module — `android/classifier/` — that compiles and whose tests **run and pass here**.

**What this is not:** a way to build the Android app. The app is an `InputMethodService`
plus a foreground service plus Compose UI; the Android Gradle Plugin and a ~4 GB SDK build
that, and nothing here changes it. This is a correctness harness for the part of the
Android codebase that needs no Android API at all — the classifier.

The single most important sentence in this document: **`android/classifier` has never
touched the Android SDK, so a green build here says nothing whatsoever about behaviour
inside a real `InputMethodService`.** See §6.

---

## 1. Install

```sh
scripts/android_bootstrap.sh     # ~500 MB, ~2 min, no root required
. scripts/android_env.sh         # put java + gradle on PATH (source it, don't run it)
java -version                    # openjdk 21.0.12 … Temurin-21.0.12+8
gradle --version                 # Gradle 8.14.3
```

Then:

```sh
cd android/classifier
gradle build                     # compile + test, non-zero on failure
gradle test                      # tests only
gradle test --tests '*ParityTest*'
gradle -q run > /tmp/kotlin_parity.json   # dump this port's output for all 42 fixture cases
```

### Why the bootstrap is boring, and Swift's was not

`scripts/swift_bootstrap.sh` needs 90 lines and a hand-assembled sysroot because this box
(Debian 13 trixie) has no C toolchain at all and Swift cannot link without one. **The JVM
has no such problem.** A Temurin tarball is a self-contained, relocatable tree of
statically-sufficient binaries, and Gradle is a JVM application. Unpack-and-go genuinely
works. There is no sysroot, no linker substitution, no `SDKROOT`.

| Step | What | Size |
|---|---|---|
| 1 | Temurin JDK 21.0.12+8 (x64 linux, hotspot) into `~/.local/jdk` | 346 MB |
| 2 | Gradle 8.14.3 binary distribution into `~/.local/gradle` | 146 MB |
| 3 | `GRADLE_USER_HOME=~/.local/gradle/home` — the plugin + dependency cache | 668 MB after first build |

Both downloads are sha256-verified against the publisher's checksum
(`…sha256.txt` from the Adoptium release, `…-bin.zip.sha256` from services.gradle.org).
The script is idempotent: it detects an unpacked JDK/Gradle and skips straight to the
verification step, which compiles and *runs* a Java program rather than just printing
`--version`.

Network is needed once, for the Kotlin Gradle Plugin and JUnit from Maven Central and the
Gradle Plugin Portal. After that `gradle --offline` works.

---

## 2. What compiles here

`android/classifier/` — a **`kotlin("jvm")` module, not `com.android.library`**. That
choice is the entire point: AGP cannot even *configure* without an Android SDK, and this
module needs no Android API, so requiring one would make it untestable on the only machine
that can currently test anything.

| Source set | Files | Lines | What |
|---|---|---|---|
| `src/main` | 5 | 1,189 | featurizer, model loader, scorer, a dependency-free JSON reader, a parity-dump CLI |
| `src/test` | 5 | 749 | the parity harness plus the Kotlin-specific traps |
| build files | 2 | 131 | |

**Zero runtime dependencies.** Not "audited dependencies" — zero, matching
`docs/audits/threat-model.md` T5's position for the iOS keyboard target. That is why
`Json.kt` is hand-written rather than kotlinx-serialization: Android ships `org.json` but a
desktop JVM does not, so using it would have made the module untestable here, and an IME
process under a hard memory cap should not link a reflective serializer to read one file it
ships with itself.

Last verified run (2026-07-26):

```
$ cd android/classifier && gradle clean build
BUILD SUCCESSFUL in 23s
8 actionable tasks: 8 executed

  FeaturizerUnicodeTest   tests= 15  failures=0  errors=0  skipped=0
  JsonTest                tests=  9  failures=0  errors=0  skipped=0
  ParityTest              tests= 47  failures=0  errors=0  skipped=0
  PythonSumTest           tests=  3  failures=0  errors=0  skipped=0
  TOTAL                   tests= 74  failures=0  errors=0  skipped=0
```

`allWarningsAsErrors = true`, `jvmTarget = 17` (what AGP 8.x targets and D8 desugars from).
The toolchain is not set via `jvmToolchain(17)` because auto-provisioning would try to
download a second JDK and this box has exactly one.

---

## 3. Parity with the Python reference

`classifier/tests/fixtures/parity_cases.json` is the contract — 42 inputs, frozen against a
specific `classifier/models/nb_v0.json`, covering empty/whitespace-only/punctuation-only, emoji, CJK,
Cyrillic, RTL Arabic, combining marks, zero-width joiners, NBSP, a URL, gibberish, and two
~600-character messages. It is the same fixture the Swift port is held to. Three
implementations, one fixture; that is the fix for KNOWN-1.

`gradle test` prints:

```
========================================================================
Kotlin <-> Python parity: 42 cases
  model          models/nb_v0.json
  model_sha256   47c628290f7d9dfc1a9063f956e604d95ec10ba1b2e1eb26f71a2060116e4fdd
  vocab_size     15901
  features       exact match in 42/42 cases (sha256 of the canonical form)
  max |delta| log_scores  0.000e+00   (tol 1e-06)  worst: -
  max |delta| probs       0.000e+00   (tol 1e-09)  worst: -
  max |delta| raw_score   0.000e+00   (tol 1e-09)  worst: -
  max |delta| score       0.000e+00   (tol 1e-09)  worst: -
========================================================================
```

Every delta is **exactly zero** — bit-identical, not merely within tolerance. Getting the
last two of those zeros required finding a real hazard; see §4.5.

`ParityTest` checks the model's sha256 against the fixture's `model_sha256` **first**, so a
retrain that regenerates one file but not the other fails loudly instead of comparing
against numbers from a different model. The Swift suite has to *skip* that check on Linux
because it needs CryptoKit; `java.security.MessageDigest` is in the JDK and on Android, so
here it always runs.

### The independent cross-check

`ParityTest` is the port asserting things about itself. The stronger form is a differ that
neither side wrote:

```sh
cd android/classifier && gradle -q run > /tmp/kotlin_parity.json
# then diff /tmp/kotlin_parity.json against a live nb.InferenceModel run
```

`gradle run` (`ParityDump.kt`) emits this port's output for all 42 cases as JSON. Diffed
against a **live** `nb.InferenceModel` — recomputed from `nb.py`, not read out of the
fixture, so the two sides share only the input texts and the model file:

```
Independent differ: `gradle run` JSON dump  vs  live nb.InferenceModel
  python                 3.13.5
  cases compared         42
  argmax/nudge/n_in_vocab mismatches   0
  log_scores  max|delta| 0.000e+00  tol 1e-06  non-bit-identical values: 0
  probs       max|delta| 0.000e+00  tol 1e-09  non-bit-identical values: 0
  raw_score   max|delta| 0.000e+00  tol 1e-09  non-bit-identical values: 0
  score       max|delta| 0.000e+00  tol 1e-09  non-bit-identical values: 0
RESULT: PASS - bit-identical on every field of every case
```

The differ itself is not yet checked in — `tools/parity/check_parity.py` is the right home
for it and belongs to another workstream. Filed as an issue.

---

## 4. The Kotlin traps, resolved

`ParityTest` proves the port *agrees*; it does not explain *why*, and the "why" is what the
next edit will break. `FeaturizerUnicodeTest` pins each decision below. Several of these the
parity fixture alone would **not** catch, because the inputs that expose them produce zero
in-vocabulary features and therefore score exactly 0.5 either way.

### 4.1 String indexing — three languages, three answers

This is the headline risk and the reason it deserved its own investigation rather than an
assumption that Swift had already solved it.

| language | default iteration unit | `"🔥ab"` is … |
|---|---|---|
| Python 3 | **Unicode code point** | 3 positions — the reference |
| Swift | **grapheme cluster** (`Character`) | 3, but merges combining sequences and ZWJ runs |
| Kotlin / Java | **UTF-16 code unit** (`Char`) | **4** — `"🔥".length == 2` |

Kotlin's failure mode is the nastiest of the three because it is silent and the wrong code
is the obvious code. `for (i in 0..s.length - 3) s.substring(i, i + 3)` emits windows that
start or end in the middle of a surrogate pair. Those substrings are not well-formed text,
can never match a vocabulary key, and — since the `emoji_only` fixture case has no
in-vocabulary features either way — a broken port still returns `raw_score == 0.5` and
**passes the parity suite**. The bug surfaces only on real input with an emoji next to real
words.

Resolution: stop using UTF-16 indices. `AuraFeaturizer.featurize` converts to an `IntArray`
of code points once (`String.codePoints()`) and does every window, every truncation and
every length test in code-point space, exactly as Python does. UTF-16 offsets survive only
in a precomputed `offsets` array used to slice the backing `String` in O(1); they are never
computed at a call site. `charNGramsAreIndexedByCodePointNotByUtf16Unit` additionally
asserts that no feature key contains an unpaired surrogate — the fingerprint of the bug.

Note that `String.codePoints()` yields the surrogate value itself for an unpaired
surrogate, which is also what Python's `str` holds when `json.loads` decodes a lone
`\ud800`. The two agree on malformed input as well.

### 4.2 Feature keys are plain `String` — the Swift workaround is not needed

The Swift port keys features by their UTF-8 bytes (`typealias AuraFeatureKey = [UInt8]`)
because Swift `String` equality and hashing use Unicode **canonical equivalence**: `"é"`
precomposed and `"é"` decomposed are the same `Dictionary` key in Swift but two different
keys in a Python `dict`.

**Java/Kotlin `String` does not do this.** `String.equals` and `String.hashCode` compare the
UTF-16 code unit sequence literally, with no normalization, and that sequence is in
bijection with the code-point sequence Python compares. So `String` is already the correct
key type here, and the byte-array workaround would be cargo cult.

The residual hazard is that someone later adds `java.text.Normalizer.normalize(…)` "to clean
up input", which would silently merge features Python keeps apart.
`precomposedAndDecomposedFormsAreDifferentFeatures` is the guard: 10 features vs 15 for the
two spellings of `égal`.

### 4.3 Ordering — where UTF-16 *does* still bite

`String.compareTo` (and therefore `sorted()`, `sortedBy`, `TreeMap`) compares UTF-16 code
units, so it sorts supplementary characters (`>= U+10000`, encoded as surrogates
`U+D800..U+DFFF`) **before** BMP characters in `U+E000..U+FFFF`. Python's `sorted()` is by
code point and puts them after.

This does not affect scoring — log-score accumulation is ordered by insertion, not by sort —
but `features_sha256` is *defined* as `sha256` over `"\n".join(f"{k}\t{v}" for k in
sorted(feats))`, i.e. Python's order. `AuraFeaturizer.CODE_POINT_ORDER` exists for that, and
`ParityFixture.featureDigest` uses it.

Checked: **none of the current 42 cases triggers the divergence** (verified by re-sorting
every case's feature set both ways). It is latent, not active. It is implemented correctly
anyway because the canonicalization is specified in terms of Python's order, and a future
fixture case with a private-use or CJK-compatibility character next to an emoji would
activate it.

### 4.4 Case folding — locale, and full Unicode mapping

Kotlin's no-argument `String.lowercase()` is `toLowerCase(Locale.ROOT)`, i.e.
locale-independent. Its predecessor `String.toLowerCase()` used the **JVM default locale**,
and on a Turkish-locale device `"I".toLowerCase()` is `"ı"` (U+0131, dotless) — so every
feature containing an `i` would change and the classifier's output would depend on the
phone's language setting. `lowercasingDoesNotDependOnTheDefaultLocale` sets the default
locale to `tr-TR`, asserts the hazard is reproducible in that JVM, and then asserts the
featurizer does not move.

Does `toLowerCase(Locale.ROOT)` equal Python's `str.lower()`? Checked, rather than assumed:

* **Per code point:** compared over all 1,112,064 code points (0..0x10FFFF minus
  surrogates). **Zero divergences.**
* **Context-sensitive:** Java implements the SpecialCasing conditional rules and so does
  CPython. Greek final sigma (`ΟΔΟΣ` → `οδος`, `ΣA` → `σa`), `İ` (U+0130) → `i` + U+0307
  (a **length-changing** fold, so lengths must be measured *after* folding), `ẞ` (U+1E9E)
  → `ß` not `ss`. Zero divergences over 30 multi-character probes.

### 4.5 `sum()` is not a loop — the one real bug this port caught

**Since CPython 3.12 (gh-100425), the built-in `sum()` applies Neumaier (improved
Kahan–Babuška) compensated summation to float inputs.** `nb._softmax` computes its
denominator as `z = sum(e.values())`.

A port that writes the obvious `for (v in e) z += v` therefore gets a *different* `z`.
Measured on this repo's model, fixture case `two_chars` (the text `"ok"`):

```
naive accumulation   z = 1.2370900908296718
Python sum()         z = 1.237090090829672      (== math.fsum here)
probs[escalating]      naive 0.8083485652442144
                      Python 0.8083485652442142      delta 2.22e-16
```

2.22e-16 is one ulp and sits comfortably inside the fixture's 1e-9 tolerance for `probs`, so
**no pass/fail check can see it**. It stays invisible until someone tightens a tolerance or
compares serialized output byte-for-byte.

`auraPythonSum` reproduces the compensation (three extra flops per class) and takes the
`probs` delta from 2.22e-16 to exactly 0. It is used **only** for the softmax denominator:
`InferenceModel.log_scores` and `raw_score` accumulate with an explicit `s += …` loop, which
is naive on both sides, so those must not use it.

`Shared/AuraClassifierKit/AuraClassifier.swift:767-768` has the naive form and therefore has
the same one-ulp deviation. Filed as an issue — it is inside tolerance and harmless today,
but it is a real, findable difference between the Swift port and the Python reference and
somebody should decide deliberately whether to close it.

### 4.6 Whitespace — neither JDK predicate is usable

Python `re`'s `\s` for `str` patterns is exactly 29 code points, and is identical to
`str.isspace()` (verified exhaustively over the whole scalar range, so one predicate covers
both the `re.sub(r"\s+", " ", …)` and the `.strip()` inside `featurize.normalize`). It is
also identical to the set the Swift port enumerates.

* `Character.isWhitespace` **excludes** U+00A0, U+2007, U+202F (the non-breaking spaces).
  Using it would leave `a b` as one unsplit run and change every char-gram across it.
  The `nbsp` fixture case exists for exactly this.
* `Character.isSpaceChar` **excludes** U+0009–U+000D and U+001C–U+001F.

So `AuraFeaturizer.isPythonWhitespace` enumerates. `thePythonWhitespaceSetHasExactlyTwentyNineCodePoints`
guards the count.

### 4.7 `Char.isDigit()` in the JSON number parser

`Character.isDigit` is Unicode-aware and accepts e.g. U+0660 ARABIC-INDIC DIGIT ZERO. JSON
does not. The parser uses `in '0'..'9'`. Small, but the kind of thing that produces a
`NumberFormatException` from somewhere unrelated three months later.

---

## 5. Where this module meets the Android app

`android/classifier` is a subproject-ready `kotlin("jvm")` module. The root project owned by
the Android app workstream (`android/settings.gradle.kts`, `android/build.gradle.kts`)
includes it with:

```kotlin
// android/settings.gradle.kts
include(":classifier")          // projectDir defaults to android/classifier
```

Three things make that work, all verified by actually running it against a simulated root:

1. **`android/classifier/settings.gradle.kts` is ignored** when the module is built as a
   subproject — Gradle reads only the settings file of the build it was invoked on. It
   exists so `cd android/classifier && gradle test` works standalone, and it is not in the
   way otherwise.
2. **`build.gradle.kts` names no plugin version.** It says
   `id("org.jetbrains.kotlin.jvm")`; the version is pinned in `pluginManagement.plugins`,
   in whichever settings file is in charge. Two subprojects applying the same plugin with
   different explicit versions is a build failure, not a tie-break — `android/app/core`
   already uses the version-less form, so the two compose.
3. **No `repositories { }` block in `build.gradle.kts`,** so the root may use
   `RepositoriesMode.FAIL_ON_PROJECT_REPOS`. Verified under both `PREFER_SETTINGS` and
   `FAIL_ON_PROJECT_REPOS`. The root's `dependencyResolutionManagement` must supply
   `mavenCentral()`.

### The API surface `:app` and `:core` consume

```kotlin
AuraClassifier.fromJson(json: String): AuraClassifier      // throws AuraModelLoadError
AuraClassifier.fromFile(file: File): AuraClassifier
AuraClassifier.classify(text: String): ClassificationResult
AuraClassifier.score(text: String): Double                 // calibrated, (0,1)
AuraClassifier.rawScore(text: String): Double              // uncalibrated
AuraClassifier.nudge(text: String, threshold: Double? = null): Boolean
AuraClassifier.model.threshold: Double                     // read it; do not hardcode 0.8
interface EscalationDetecting { score / ruleId / isFallback / nudgeThreshold }
```

There is deliberately **no** `load(context: Context, @RawRes id: Int)`. This module has no
Android dependency and gets none; the IME module reads the bytes out of `assets/` and calls
`fromJson`. `AuraModelLoadError` is a sealed hierarchy carrying *why* — class names, schema
field names and numbers only, never user text — so an IME that falls back to a rule-based
detector can record the reason.

`android/app/core/.../EscalationScorer.kt` declares the port `:core` wants and carries a
`TODO — RECONCILE` against this module. The adapter is the thing that changes; the two
should be reconciled against the API above.

---

## 6. What still needs an Android SDK, Android Studio, or a device

**Everything that makes Aura a product.** `android/classifier` proves the arithmetic and
the data contract are portable. It proves nothing else, and the distinction matters because
the Android thesis in `docs/android/feasibility.md` — that an IME is exempt from
background-activity-launch restrictions and can therefore put a full-screen intervention
over the app the user is typing in — is entirely about behaviour this module cannot
exercise.

Not covered here, at all:

| Needs | Why |
|---|---|
| Android SDK (`com.android.application` / `com.android.library`) | AGP cannot configure without it |
| A real `InputMethodService` | lifecycle, `onStartInputView`, `EditorInfo`, IME visibility, the input connection |
| A device or emulator | `SYSTEM_ALERT_WINDOW` overlay, `TYPE_APPLICATION_OVERLAY`, background-activity-launch behaviour, `PACKAGE_USAGE_STATS` |
| A device | IME process memory cap and jetsam behaviour — `MAX_INPUT_CODE_POINTS` is sized from the iOS ring buffer, not measured on Android |
| A device | model load latency and per-keystroke scoring cost with a 15,901-feature vocabulary |
| Android Studio | Compose previews, the manifest, `method.xml`, the IME settings screen |

The model JSON is also not packaged anywhere yet — the tests read
`classifier/models/nb_v0.json` out of the repo via the `aura.repo.root` system property.
Shipping it means putting it in the IME module's `assets/`, and nothing has done that.

---

## 7. CI

```yaml
# .github/workflows/android.yml — owned by another workstream, spec only
jobs:
  jvm:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-java@v4
        with: { distribution: temurin, java-version: '21' }
      - uses: gradle/actions/setup-gradle@v4
      - run: cd android/classifier && gradle build
```

`scripts/android_env.sh` detects that case — a box that already has `java` and `gradle` on
`PATH` with `JAVA_HOME` set is used unchanged, and none of the `~/.local` bootstrap applies.

A job that builds the APK is a separate matter: it needs
`android-actions/setup-android` and cannot exist until `android/app/` has a manifest and an
AGP configuration.

---

## 8. Keeping the boundary from eroding

Same three rules as `docs/swift-on-linux.md` §4, restated for Kotlin:

1. **`cd android/classifier && gradle build` must stay green.** If a change makes this
   module need an Android API, the build breaks here — that is the boundary working.
2. **Never `import android.*` in this module.** Not even for a constant. `:core` enforces
   this with a Gradle task (`assertNoAndroidImports`); this module has no such task because
   it has no Android dependency to guard, but the rule is the same and adding the task is
   cheap if it ever looks necessary.
3. **The parity fixture is the contract, not the comments.** Any edit to feature strings,
   feature weights, accumulation order or the score formula must keep
   `everyFixtureCaseMatchesPython` green and `deviationSummary` at 0.000e+00. If a retrain
   changes `model_sha256`, `theFixtureMatchesTheModelOnDisk` fails first and says so.
