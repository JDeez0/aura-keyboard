import org.jetbrains.kotlin.gradle.dsl.JvmTarget

// android/classifier — the Aura Naive Bayes classifier, ported to Kotlin.
//
// DELIBERATELY a `kotlin("jvm")` module and NOT an `com.android.library` one.
//
//   * The Android Gradle Plugin requires a full Android SDK install (~4 GB, licence
//     acceptance, sdkmanager). Nothing in this module needs a single Android API.
//   * Everything here is `kotlin.*` and `java.*`: no `android.util.*`, no `org.json`,
//     no `Context`, no resources. It therefore compiles and *runs its tests* on a plain
//     JVM — which is the only thing available on the Linux dev box.
//   * It stays consumable from the real IME module as a plain `implementation(project(...))`
//     dependency; AGP consumes JVM libraries without ceremony.
//
// This is the direct analogue of Package.swift's pure-Swift targets on the iOS side:
// prove the algorithm and the data contract before the platform SDK is involved.
//
// Zero runtime dependencies. Not an accident — see JsonValue.kt for why the JSON reader
// is hand-written rather than kotlinx-serialization.

plugins {
    // No version here on purpose — see settings.gradle.kts's pluginManagement block. When
    // this module is included by android/settings.gradle.kts the root pins the version, and
    // a second explicit version in a subproject is a build failure, not a tie-break.
    id("org.jetbrains.kotlin.jvm")
    application
}

group = "com.jasper.aura"
version = "0.1.0"

kotlin {
    compilerOptions {
        // Java 17 bytecode: what AGP 8.x targets, and what D8 desugars from. Set as a
        // target rather than via `jvmToolchain(17)` because toolchain auto-provisioning
        // would try to download a second JDK, and this box has exactly one (21) and no
        // toolchain resolver plugin configured.
        jvmTarget = JvmTarget.JVM_17
        allWarningsAsErrors = true
    }
}

java {
    sourceCompatibility = JavaVersion.VERSION_17
    targetCompatibility = JavaVersion.VERSION_17
}

application {
    // `gradle run --args="<repoRoot>"` dumps this port's output for every parity fixture
    // case as JSON on stdout, for diffing against the Python reference. See ParityDump.kt.
    mainClass = "com.jasper.aura.classifier.ParityDumpKt"
}

dependencies {
    testImplementation(kotlin("test"))
    testImplementation(platform("org.junit:junit-bom:5.10.2"))
    testImplementation("org.junit.jupiter:junit-jupiter")
    testRuntimeOnly("org.junit.platform:junit-platform-launcher")
}

// The tests read the Python reference artefacts straight out of the repo rather than from
// a copy under src/test/resources. A copy is a staleness hazard: retraining rewrites
// models/nb_v0.json and parity_cases.json together, and a stale copy would keep passing
// against numbers from a different model. ParityTest additionally asserts the model's
// sha256 against the fixture's `model_sha256`, so a mismatched pair fails loudly.
val auraRepoRoot: String = layout.projectDirectory.dir("../..").asFile.canonicalPath

tasks.withType<Test>().configureEach {
    useJUnitPlatform()
    systemProperty("aura.repo.root", auraRepoRoot)
    // Make the reference artefacts real build inputs so `gradle test` is not UP-TO-DATE
    // after a retrain.
    inputs.file("$auraRepoRoot/classifier/models/nb_v0.json").withPathSensitivity(
        org.gradle.api.tasks.PathSensitivity.NONE
    )
    inputs.file("$auraRepoRoot/classifier/tests/fixtures/parity_cases.json").withPathSensitivity(
        org.gradle.api.tasks.PathSensitivity.NONE
    )
    testLogging {
        events("passed", "skipped", "failed")
        exceptionFormat = org.gradle.api.tasks.testing.logging.TestExceptionFormat.FULL
        showStandardStreams = true
    }
}

tasks.named<JavaExec>("run") {
    systemProperty("aura.repo.root", auraRepoRoot)
}
