// android/build.gradle.kts — root build for the Aura Android project.
//
// Deliberately thin. It declares no plugins of its own: every plugin is applied by the
// module that needs it, with its default version pinned in `settings.gradle.kts`'s
// `pluginManagement { plugins { ... } }` block. A root `plugins { ... apply false }` block
// would put the Android Gradle Plugin on the classpath of *every* invocation, including on
// machines that have no Android SDK and are only ever going to run `:core:test`.
//
// Module map:
//
//   :core        android/app/core/    pure Kotlin. Suppression gates, rule evaluation,
//                                     lockout policy, shield state machine, the classifier
//                                     port interface. NO `android.*` import. Fully tested
//                                     on Linux with `gradle :core:test`.
//   :classifier  android/classifier/  pure Kotlin. The Naive Bayes port, parity-tested
//                                     against the Python reference. Owned elsewhere.
//   :app         android/app/         the Android application: IME, usage-monitor
//                                     foreground service, block screen, host UI.
//                                     REQUIRES AN ANDROID SDK. Not compiled anywhere yet.
//
// Dependency direction is one-way and enforced by the module graph:
//     :app  ──►  :core  ◄──  (:classifier supplies an implementation of :core's port)
// `:core` depends on nothing. That is the whole point of it.

// A JVM-only "run everything that can actually run here" entry point. `gradle check` at the
// root would also try to check `:app` when an SDK is present, which is slower and needs a
// device for instrumentation tests.
tasks.register("auraVerifyPure") {
    group = "verification"
    description = "Runs every test that needs no Android SDK, no emulator and no device."
    dependsOn(":core:test")
    if (findProject(":classifier") != null) {
        dependsOn(":classifier:test")
    }
}

tasks.register("auraBuildScope") {
    group = "help"
    description = "Prints which modules this build actually configured, and why."

    val sdk = (rootProject.extra.properties["auraAndroidSdkDir"] as? String).orEmpty()
    val modules = subprojects.map { it.path }.sorted()

    doLast {
        logger.lifecycle("Aura Android build scope")
        logger.lifecycle("  configured modules : ${modules.joinToString(", ").ifEmpty { "(none)" }}")
        logger.lifecycle("  android sdk        : ${sdk.ifEmpty { "NOT FOUND" }}")
        if (sdk.isEmpty()) {
            logger.lifecycle(
                "  ==> :app is EXCLUDED. Nothing under android/app/src/ has been compiled. " +
                    "A green build here says nothing about the IME, the foreground service, " +
                    "the manifest or the block screen."
            )
        }
    }
}
