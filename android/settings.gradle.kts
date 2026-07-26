// android/settings.gradle.kts — the root of the Aura Android build.
//
// ---------------------------------------------------------------------------
// THE ONE STRUCTURAL DECISION IN THIS FILE
// ---------------------------------------------------------------------------
//
// `:app` is included **only when an Android SDK is actually present**. That is not a
// stylistic choice; it is what makes the rest of this build usable.
//
// The development box this was written on (Debian 13, see BRIEFING.md) has a JDK and
// Gradle but **no Android SDK**. Applying `com.android.application` without one fails at
// configuration time, and a failure at configuration time takes the *whole* build down —
// including `:core`, which contains every line of safety-critical logic in the product and
// which has no Android dependency at all.
//
// Guarding the include means `gradle :core:test` runs the suppression gates, the rule
// evaluator and the lockout clamp on a Linux box with no emulator, no device and no SDK —
// which is exactly the property that made 448 tests possible on the iOS side. On CI or on
// a machine with `ANDROID_HOME` set, `:app` is included and everything builds normally.
//
// The failure mode to watch for: someone runs `gradle assemble` on a box without an SDK,
// sees BUILD SUCCESSFUL, and believes the APK compiled. The `auraBuildScope` task in
// build.gradle.kts prints the module list for exactly that reason. Read it before believing
// a green build.

pluginManagement {
    repositories {
        gradlePluginPortal()
        google()
        mavenCentral()
    }
    // Default versions, resolved only if a module actually applies the plugin. Declaring
    // AGP here instead of in the root `plugins { ... apply false }` block means the ~200 MB
    // AGP artifact is never downloaded on a machine that cannot use it.
    plugins {
        id("org.jetbrains.kotlin.jvm") version "2.0.21"
        id("org.jetbrains.kotlin.android") version "2.0.21"
        id("org.jetbrains.kotlin.plugin.serialization") version "2.0.21"
        id("com.android.application") version "8.7.3"
    }
}

@Suppress("UnstableApiUsage")
dependencyResolutionManagement {
    // PREFER_SETTINGS rather than FAIL_ON_PROJECT_REPOS: AGP injects repositories of its
    // own and FAIL_ON_PROJECT_REPOS turns that into a build error.
    repositoriesMode.set(RepositoriesMode.PREFER_SETTINGS)
    repositories {
        google()
        mavenCentral()
    }
}

rootProject.name = "aura-android"

// ---------------------------------------------------------------------------
// :core — pure Kotlin. No `android.*` import anywhere. `gradle :core:test` runs on Linux.
// ---------------------------------------------------------------------------
//
// Physically at `app/core/` and not `core/` only because of the file-ownership boundary
// the scaffolding agent was given (`android/app/**` plus these two Gradle files). The
// project *name* is `:core`, so nothing downstream encodes the location.
//
// TO MOVE IT TO ITS PROPER HOME LATER: `git mv android/app/core android/core`, then delete
// the `projectDir` line below. Nothing else changes — no import, no dependency declaration,
// no test.
include(":core")
project(":core").projectDir = file("app/core")

// ---------------------------------------------------------------------------
// :classifier — the Kotlin Naive Bayes port. Owned by a different agent.
// ---------------------------------------------------------------------------
//
// Also a `kotlin("jvm")` module, so it is safe to include unconditionally. It carries its
// own `settings.gradle.kts` so it can be built standalone; Gradle ignores a subproject's
// settings file when the project is included from a parent build, so the two coexist.
if (file("classifier/build.gradle.kts").exists()) {
    include(":classifier")
} else {
    logger.lifecycle(
        "aura: android/classifier not present — :app will build without a real classifier. " +
            "Add `include(\":classifier\")` here once it lands."
    )
}

// ---------------------------------------------------------------------------
// :app — the Android application. Needs a real SDK.
// ---------------------------------------------------------------------------
val androidSdkDir: String? = sequenceOf(
    System.getenv("ANDROID_HOME"),
    System.getenv("ANDROID_SDK_ROOT"),
    file("local.properties")
        .takeIf { it.isFile }
        ?.let { java.util.Properties().apply { it.inputStream().use(::load) }.getProperty("sdk.dir") },
).filterNotNull().firstOrNull { it.isNotBlank() && file(it).isDirectory }

if (androidSdkDir != null) {
    include(":app")
} else {
    logger.lifecycle(
        """
        |aura: NO ANDROID SDK FOUND — the :app module is EXCLUDED from this build.
        |      Set ANDROID_HOME (or sdk.dir in android/local.properties) to build the IME,
        |      the usage-monitor service and the block screen. Only :core and :classifier
        |      are being configured, and a successful build here proves NOTHING about the
        |      Android-framework code.
        """.trimMargin()
    )
}

gradle.settingsEvaluated {
    gradle.rootProject {
        extra["auraAndroidSdkDir"] = androidSdkDir ?: ""
    }
}
