package com.jasper.aura.classifier

import java.io.File
import java.security.MessageDigest

/**
 * Loads the Python reference artefacts — the model and the 42-case parity fixture — once
 * per test JVM.
 *
 * These are read straight out of the repository, not from a copy under
 * `src/test/resources`. A copy would be a staleness hazard: `python3 src/train.py` rewrites
 * `classifier/models/nb_v0.json` and `python3 tools/export_parity_fixtures.py` rewrites the
 * fixture *together*, and a stale copy of either would keep passing against numbers from a
 * different model. `ParityTest.theFixtureMatchesTheModelOnDisk` closes that by checking the
 * model's sha256 against the fixture's `model_sha256` — the same check the Swift suite has
 * to SKIP on Linux, because it needs CryptoKit. `java.security.MessageDigest` is in the JDK
 * *and* on Android, so on this side the check always runs.
 *
 * The repo root arrives as the `aura.repo.root` system property, set by build.gradle.kts.
 */
internal object ParityFixture {

    val repoRoot: File by lazy {
        val p = System.getProperty("aura.repo.root")
            ?: error("aura.repo.root is not set — run through Gradle, not a bare JUnit launcher")
        File(p).also {
            check(it.isDirectory) { "aura.repo.root does not exist: $p" }
        }
    }

    val modelFile: File by lazy { File(repoRoot, "classifier/models/nb_v0.json") }
    val fixtureFile: File by lazy { File(repoRoot, "classifier/tests/fixtures/parity_cases.json") }

    val doc: Map<String, Any?> by lazy {
        check(fixtureFile.isFile) { "missing fixture: $fixtureFile" }
        Json.parse(fixtureFile.readText(Charsets.UTF_8)).asObject("<fixture>")
    }

    val classifier: AuraClassifier by lazy {
        check(modelFile.isFile) { "missing model: $modelFile" }
        AuraClassifier.fromFile(modelFile)
    }

    val cases: List<Case> by lazy {
        doc["cases"].asArray("cases").map { Case(it.asObject("cases[]")) }
    }

    val tolerances: Map<String, Any?> by lazy { doc["tolerances"].asObject("tolerances") }

    fun tol(key: String): Double = tolerances[key].asDouble("tolerances.$key")

    class Case(private val m: Map<String, Any?>) {
        val name: String get() = m["name"].asString("case.name")
        val text: String get() = m["text"].asString("case.text")
        val features: Map<String, Int>
            get() = m["features"].asObject("case.features")
                .mapValues { (_, v) -> v.asInt("case.features[]") }
        val featuresSha256: String get() = m["features_sha256"].asString("case.features_sha256")
        val nFeatures: Int get() = m["n_features"].asInt("case.n_features")
        val nFeaturesInVocab: Int get() = m["n_features_in_vocab"].asInt("case.n_features_in_vocab")
        val logScores: Map<String, Double>
            get() = m["log_scores"].asObject("case.log_scores")
                .mapValues { (_, v) -> v.asDouble("case.log_scores[]") }
        val probs: Map<String, Double>
            get() = m["probs"].asObject("case.probs")
                .mapValues { (_, v) -> v.asDouble("case.probs[]") }
        val argmax: String get() = m["argmax"].asString("case.argmax")
        val rawScore: Double get() = m["raw_score"].asDouble("case.raw_score")
        val score: Double get() = m["score"].asDouble("case.score")
        val nudge: Boolean get() = m["nudge"].asBoolean("case.nudge")
    }

    fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes)
            .joinToString("") { "%02x".format(it) }

    /**
     * `tools/export_parity_fixtures.py:feature_digest` —
     * `sha256("\n".join(f"{k}\t{feats[k]}" for k in sorted(feats)).encode("utf-8"))`.
     *
     * `sorted(feats)` is Python's, i.e. **by code point**. Using Kotlin's natural `String`
     * ordering here would be a UTF-16 code-unit sort, which differs from Python's whenever a
     * supplementary character is compared against `U+E000..U+FFFF`. That does not currently
     * bite on these 42 cases, but the canonicalization is defined in terms of Python's
     * order, so use Python's order.
     */
    fun featureDigest(feats: Map<String, Int>): String {
        val canon = feats.keys.sortedWith(AuraFeaturizer.CODE_POINT_ORDER)
            .joinToString("\n") { "$it\t${feats[it]}" }
        return sha256Hex(canon.toByteArray(Charsets.UTF_8))
    }
}
