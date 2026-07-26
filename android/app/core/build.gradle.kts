import org.jetbrains.kotlin.gradle.dsl.JvmTarget

// :core — every line of Aura's safety-critical and decision-making logic, with no Android
// dependency of any kind.
//
// WHY THIS MODULE EXISTS
// ---------------------------------------------------------------------------
// The iOS side split the keyboard extension into a UIKit-free core and a thin UIKit shell,
// and that split is the only reason its test suite runs at all on a machine with no Mac.
// This is the same split, for the same reason, against a harsher constraint: there is no
// Android SDK on this box, so anything that touches `android.*` cannot be compiled here,
// let alone run.
//
// The rule is mechanical and enforced by the `assertNoAndroidImports` task below:
//   **no `import android.` anywhere under src/.**
//
// That includes the places where it is tempting. `EditorInfo.inputType` is an `Int` and
// `android.text.InputType`'s constants are compile-time `int` literals, so the entire S4
// field-type mapping — the gate whose failure mode is scoring a password — is expressed
// here over plain Ints and is unit-tested without a device. See `AndroidInputType.kt` for
// how the constant values are pinned.
//
// `kotlin("jvm")`, not `com.android.library`, for the same reason `android/classifier` is:
// AGP needs a ~4 GB SDK install to configure at all.

plugins {
    id("org.jetbrains.kotlin.jvm")
}

group = "com.jasper.aura"
version = "0.1.0"

kotlin {
    compilerOptions {
        // Java 17 bytecode: what AGP 8.x targets and what D8 desugars from. Matches
        // android/classifier/build.gradle.kts. Set as a target rather than via
        // `jvmToolchain(17)` because toolchain auto-provisioning would try to download a
        // second JDK and this box has exactly one.
        jvmTarget = JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

dependencies {
    // Zero runtime dependencies, deliberately. `docs/audits/threat-model.md` T5 is stated
    // for the iOS keyboard target as "Zero third-party dependencies. Not 'audited
    // dependencies' — zero." The IME is the same trust position, and :core is linked into
    // the IME's process.
    testImplementation(kotlin("test"))
}

tasks.withType<Test>().configureEach {
    useJUnitPlatform()
    testLogging {
        events("passed", "skipped", "failed")
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
    }
}

// ---------------------------------------------------------------------------
// The two structural guards. Both are cheap; both catch a class of mistake that is
// otherwise invisible until it is expensive.
// ---------------------------------------------------------------------------

// GUARD 1 — purity. This module must stay compilable and testable without an Android SDK.
val assertNoAndroidImports by tasks.registering {
    group = "verification"
    description = "Fails if any :core source imports android.* — that would make :core untestable on Linux."

    val sources = fileTree("src") { include("**/*.kt") }
    inputs.files(sources)
    outputs.upToDateWhen { false }

    doLast {
        val offenders = sources.files
            .flatMap { file ->
                file.readLines().withIndex()
                    .filter { (_, line) -> line.trimStart().startsWith("import android.") }
                    .map { (index, line) -> "${file.path}:${index + 1}: ${line.trim()}" }
            }
        if (offenders.isNotEmpty()) {
            throw GradleException(
                "Aura :core must not import android.*. Move the offending code to :app.\n" +
                    offenders.joinToString("\n")
            )
        }
    }
}

// GUARD 2 — the logging discipline from `docs/audits/privacy-security-audit.md` CI-2, ported.
//
// Android has NO analogue of os_log's `%{private}` redaction: `android.util.Log` writes
// whatever you hand it, verbatim, into logcat. The iOS audit's conclusion — "the only sound
// control is not to log the value" — is therefore not merely the better option on Android,
// it is the only option. This module is the one that holds typed text in memory, so it may
// not produce *any* output channel at all.
//
// Kotlin adds a leak shape Swift does not have: `require(x) { "buf=$text" }`. The message
// lambda is evaluated on failure and lands in the stack trace, which lands in an ART
// tombstone, which lands in Play Console's crash reports. CI-2b bans the Swift equivalent
// (`assert` with an interpolated message); this bans the Kotlin one.
val assertNoLogging by tasks.registering {
    group = "verification"
    description = "Fails if :core writes to any output channel, or throws with an interpolated message."

    val sources = fileTree("src/main") { include("**/*.kt") }
    inputs.files(sources)
    outputs.upToDateWhen { false }

    // `println(`, `print(`, `System.out`, `System.err`, `Log.`, `Timber.`, `printStackTrace`
    val outputChannels = Regex("""\b(println|print|System\.(out|err)|Log\.[a-z]|Timber\.|printStackTrace)\s*[(.]""")
    // require/check/error/assert with a string-template message: `{ "... $x ..." }` or `("... $x ...")`
    val interpolatedThrow = Regex("""\b(require|requireNotNull|check|checkNotNull|error|assert)\s*[({][^\n]*\$""")

    doLast {
        val offenders = sources.files.flatMap { file ->
            file.readLines().withIndex().mapNotNull { (index, line) ->
                val trimmed = line.trimStart()
                // Skip comment lines. This scanner is line-based, so a KDoc block that *describes*
                // the banned pattern — and this codebase has several, deliberately — would
                // otherwise trip it. The cost is that a banned call hidden after a `/* */` on the
                // same line as real code is missed; that is worth accepting for a guard whose
                // whole value is that people read its output rather than learning to disable it.
                if (trimmed.startsWith("//") || trimmed.startsWith("*") || trimmed.startsWith("/*")) {
                    return@mapNotNull null
                }
                val code = line.substringBefore("//")
                when {
                    outputChannels.containsMatchIn(code) ->
                        "${file.path}:${index + 1}: output channel — ${line.trim()}"
                    interpolatedThrow.containsMatchIn(code) ->
                        "${file.path}:${index + 1}: interpolated throw message (lands in a crash report) — ${line.trim()}"
                    else -> null
                }
            }
        }
        if (offenders.isNotEmpty()) {
            throw GradleException(
                "Aura :core may not log or throw with interpolated values. logcat has no " +
                    "redaction; see docs/audits/privacy-security-audit.md CI-2a/CI-2b.\n" +
                    offenders.joinToString("\n")
            )
        }
    }
}

tasks.named("check") {
    dependsOn(assertNoAndroidImports, assertNoLogging)
}
