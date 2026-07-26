// Standalone build definition for the classifier module.
//
// This exists so `cd android/classifier && gradle test` works on its own, with no Android
// SDK and no root project. It is the Kotlin analogue of Package.swift's pure-Swift
// targets: prove the algorithm and the data contract are portable before the platform SDK
// is anywhere in the picture.
//
// COMPOSITE / SUBPROJECT USE
// Gradle reads only the settings file of the build it was invoked on. When
// `android/settings.gradle.kts` (owned by the Android app workstream) does
//
//     include(":classifier")
//
// this file is simply ignored and `android/classifier` becomes the `:classifier`
// subproject. Nothing here needs to change for that to work — verified, see
// docs/android/kotlin-on-linux.md §5.

pluginManagement {
    repositories {
        gradlePluginPortal()
        mavenCentral()
    }
    // The Kotlin plugin VERSION is pinned here, not in build.gradle.kts, so that
    // build.gradle.kts can say `id("org.jetbrains.kotlin.jvm")` with no version at all.
    //
    // That is what makes the module composable. In a multi-project build two subprojects
    // that apply the same plugin with *different* explicit versions fail the build, and a
    // subproject that names a version at all constrains the root. `android/app/core`
    // already uses the version-less form; matching it means the root's own
    // `pluginManagement` decides the version for both modules and neither can conflict
    // with the other. Standalone, this block supplies it.
    plugins {
        kotlin("jvm") version "2.0.21"
    }
}

rootProject.name = "aura-classifier"

dependencyResolutionManagement {
    repositories {
        mavenCentral()
    }
}
