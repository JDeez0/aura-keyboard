// :app — the Aura Android application. IME, usage-monitor service, block screen, host UI.
//
// ⚠️ NOTHING IN THIS MODULE HAS EVER BEEN COMPILED.
//
// There is no Android SDK on the development box (BRIEFING.md), so `settings.gradle.kts` excludes
// this module entirely when `ANDROID_HOME` is unset. Every file under `src/` was written by
// reasoning about the API surface from documentation, not by compiling against it. Expect
// compile errors on first build with a real SDK; treat that as normal, not as a signal that the
// design is wrong.
//
// What HAS been verified: everything in `:core`, which holds all the safety-critical logic and
// runs 123 tests on a plain JVM.

plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
}

android {
    namespace = "com.jasper.aura"

    // --- SDK levels, and the deadline attached to them --------------------------------------
    //
    // compileSdk/targetSdk 35 (Android 15) rather than 36 (Android 16), because AGP 8.7.x does
    // not support compiling against 36 — that needs AGP 8.9+. Pinning a consistent, known-good
    // pair matters more than chasing the newest one from a machine that cannot build either.
    //
    // ⚠️ Play's target-API requirement moves to 36 for new apps and updates in **August 2026**,
    // which is next month. Bumping targetSdk to 36 requires bumping AGP first, and each Android
    // release since 14 has tightened background-activity launches (see the IME comments in
    // AuraInputMethodService). The spike matrix in `docs/android/feasibility.md` §6 already calls
    // for Android 17-beta testing; the target bump must be sequenced with it. Filed as an issue.
    compileSdk = 35

    defaultConfig {
        applicationId = "com.jasper.aura"

        // API 26 (Android 8.0). Set by three hard floors, all of them load-bearing:
        //   * `java.time` (`Instant`, `Duration`) without core-library desugaring — :core is built
        //     on it and desugaring java.time is a known source of subtle behaviour differences.
        //   * `WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY` — TYPE_SYSTEM_ALERT and
        //     friends were removed for third-party apps in Oreo, so there is no pre-26 overlay
        //     path worth supporting.
        //   * `EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING` — an S4 suppression condition.
        minSdk = 26
        targetSdk = 35

        versionCode = 1
        versionName = "0.1.0"

        // No test runner declared. There are no instrumented tests yet, and declaring a runner
        // for a suite that does not exist is the kind of green-looking nothing this project has
        // been trying to remove. `EditorInfoConstantsTest` (see AndroidInputType in :core) is the
        // first one that must be written, and it needs a device.
    }

    buildTypes {
        release {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
        debug {
            // Deliberately NOT `applicationIdSuffix`. A debug build with a different applicationId
            // is a second IME the user has to enable separately, and the whole point of a debug
            // build here is to test the IME the user actually enabled.
            isMinifyEnabled = false
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = "17"
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
            // `core/` is a nested Gradle project, not a source directory of this one. AGP will
            // not walk into it (it only looks at declared source dirs), but this is stated so the
            // next person does not have to work it out.
        }
    }

    buildFeatures {
        // `BuildConfig` generation is OFF by default from AGP 8.0. `AuraLog` gates debug logging
        // on `BuildConfig.DEBUG`, so it has to be on — and it is worth knowing that without this
        // line the gate silently fails to compile rather than silently failing open.
        buildConfig = true

        // No Compose. See `docs/android/architecture-sketch.md` §2.1 for the full reasoning; the
        // short version is that Compose inside an `InputMethodService` requires manually attaching
        // ViewTree{Lifecycle,SavedStateRegistry,ViewModelStore}Owner to the input view or it
        // crashes on the first recomposition, and that is a bug class this scaffold cannot test
        // for from a machine with no device. The IME's input view is plain Android Views.
        //
        // The host app's settings UI is the right place for Compose and is where it should be
        // introduced — separately, once the IME is known to work.
        viewBinding = false
    }

    packaging {
        resources {
            excludes += "/META-INF/{AL2.0,LGPL2.1}"
        }
    }

    lint {
        // The manifest asserts several things that only lint can keep true.
        warningsAsErrors = true
        // `ProtectedPermissions` is suppressed inline in the manifest for PACKAGE_USAGE_STATS,
        // which is granted through Settings rather than at install. Nothing else is suppressed.
        abortOnError = true
    }
}

// ---------------------------------------------------------------------------
// The model artifact
// ---------------------------------------------------------------------------
//
// `classifier/models/nb_v0.json` is copied into assets at build time. It is NOT committed a
// second time under `src/main/assets/`, because a second copy of a model is a second model and it
// will be the stale one — the same reasoning that makes `:classifier`'s tests read the Python
// reference artefacts straight out of the repo.
//
// Declared as a task input/output so a retrain invalidates the APK rather than leaving a stale
// asset behind an UP-TO-DATE check.
val auraRepoRoot: String = layout.projectDirectory.dir("../..").asFile.canonicalPath
val generatedAssets = layout.buildDirectory.dir("generated/auraAssets")

val copyClassifierModel by tasks.registering(Copy::class) {
    group = "build"
    description = "Copies the canonical Naive Bayes model into assets. No committed duplicate."
    from("$auraRepoRoot/classifier/models/nb_v0.json")
    into(generatedAssets)
}

val copyLexicon by tasks.registering(Copy::class) {
    group = "build"
    description = "Copies the canonical suggestion-bar lexicon into assets. No committed duplicate."
    from("$auraRepoRoot/app-host/keyboards/ios/lexicon-en.txt")
    into(generatedAssets)
}

android.sourceSets.getByName("main").assets.srcDir(generatedAssets)
tasks.matching { it.name.startsWith("merge") && it.name.endsWith("Assets") }
    .configureEach {
        dependsOn(copyClassifierModel)
        dependsOn(copyLexicon)
    }

dependencies {
    // The safety-critical logic. Everything in here is tested on the JVM.
    implementation(project(":core"))

    // The Naive Bayes port. Guarded so this module still configures if the classifier module is
    // absent; `AuraScorerProvider` then degrades to `NoOpinionScorer`, which produces silence
    // rather than a fake score.
    if (rootProject.findProject(":classifier") != null) {
        implementation(project(":classifier"))
    }

    implementation("androidx.core:core-ktx:1.13.1")
    implementation("org.jetbrains.kotlinx:kotlinx-coroutines-android:1.8.1")

    // ⚠️ NOTHING ELSE. `docs/audits/threat-model.md` T5, for the iOS keyboard target: "Zero
    // third-party dependencies in the keyboard target. Not 'audited dependencies' — zero."
    // The IME lives in this module, so that rule applies to this dependency block.
    //
    // Specifically absent, and each absence is a decision:
    //   * No crash reporter (Crashlytics, Sentry, Bugsnag). Finding H4: "no crash SDK in the
    //     keyboard target, ever." An ART tombstone from an IME can contain the input buffer.
    //   * No analytics of any kind.
    //   * No networking library. There is no INTERNET permission; a networking library in the
    //     dependency graph of an app that reads everything the user types is indefensible even
    //     if unused.
    //   * No JSON library. The classifier module hand-writes its reader for the same reason.
    //   * No Compose, no Material — see `buildFeatures` above.
}
