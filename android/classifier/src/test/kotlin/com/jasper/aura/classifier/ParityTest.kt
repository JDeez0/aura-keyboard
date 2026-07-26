package com.jasper.aura.classifier

import org.junit.jupiter.api.DynamicTest
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.TestFactory
import kotlin.math.abs
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * The Python ↔ Kotlin contract.
 *
 * `classifier/tests/fixtures/parity_cases.json` is a frozen record of exactly what
 * `nb.InferenceModel` produces for 42 inputs against a specific `models/nb_v0.json`. This
 * port is correct **if and only if** it reproduces every field, within the tolerances the
 * fixture itself declares, loading the same model file. Anything else is a bug in the port
 * (or a stale fixture — `theFixtureMatchesTheModelOnDisk` rules that out first).
 *
 * This is deliberately the same contract the Swift port is held to. Three implementations,
 * one fixture; that is the fix for KNOWN-1.
 */
class ParityTest {

    // ---------------------------------------------------------------- preconditions

    @Test
    fun theFixtureMatchesTheModelOnDisk() {
        val expected = ParityFixture.doc["model_sha256"].asString("model_sha256")
        val actual = ParityFixture.sha256Hex(ParityFixture.modelFile.readBytes())
        assertEquals(
            expected, actual,
            "model_sha256 mismatch: the fixture was generated against a DIFFERENT model. " +
                "Every parity failure below would be meaningless. Regenerate with " +
                "`python3 tools/export_parity_fixtures.py`."
        )
    }

    @Test
    fun theFixtureSchemaIsOneThisBuildImplements() {
        assertEquals(
            AuraNbModel.MAX_SCHEMA_VERSION,
            ParityFixture.doc["model_schema_version"].asInt("model_schema_version"),
            "model schema version drift"
        )
        assertEquals(
            AuraFeaturizer.SCHEMA_VERSION,
            ParityFixture.doc["feature_schema_version"].asInt("feature_schema_version"),
            "featurizer schema version drift"
        )
        assertEquals(42, ParityFixture.cases.size, "fixture case count changed")
    }

    @Test
    fun theModelAgreesWithTheFixtureHeader() {
        val m = ParityFixture.classifier.model
        assertEquals(
            ParityFixture.doc["classes"].asArray("classes").map { it.asString("classes[]") },
            m.classNames
        )
        assertEquals(ParityFixture.doc["threshold"].asDouble("threshold"), m.threshold)
        val scoring = ParityFixture.doc["scoring"].asObject("scoring")
        val cal = scoring["calibration"].asObject("scoring.calibration")
        assertEquals(cal["a"].asDouble("a"), m.calibrationA)
        assertEquals(cal["b"].asDouble("b"), m.calibrationB)
        assertTrue(m.binary, "feature_config.binary")
        assertTrue(m.closedVocab, "feature_config.closed_vocab")
    }

    // ---------------------------------------------------------------- the 42 cases

    @TestFactory
    fun everyFixtureCaseMatchesPython(): List<DynamicTest> =
        ParityFixture.cases.map { case ->
            DynamicTest.dynamicTest(case.name) { checkCase(case) }
        }

    private fun checkCase(case: ParityFixture.Case) {
        val clf = ParityFixture.classifier
        val logTol = ParityFixture.tol("log_scores_abs")
        val probTol = ParityFixture.tol("probs_abs")
        val rawTol = ParityFixture.tol("raw_score_abs")
        val scoreTol = ParityFixture.tol("score_abs")

        // 1. raw featurizer output — EXACT, keys and integer values.
        val raw = AuraFeaturizer.featurize(case.text, clf.model.binary)
        val rawMap = LinkedHashMap<String, Int>()
        for (f in raw) rawMap[f.key] = f.weight
        assertEquals(
            case.featuresSha256, ParityFixture.featureDigest(rawMap),
            "[${case.name}] features_sha256 mismatch — the featurizer diverges. " +
                "n_features expected=${case.nFeatures} actual=${rawMap.size}"
        )
        // The digest is one comparison instead of thousands, but when it fails the digest
        // alone says nothing useful, so compare the maps too and let assertEquals diff them.
        assertEquals(case.features, rawMap, "[${case.name}] raw features")
        assertEquals(case.nFeatures, rawMap.size, "[${case.name}] n_features")

        // 2. closed-vocabulary filtering.
        val kept = clf.features(case.text)
        assertEquals(case.nFeaturesInVocab, kept.size, "[${case.name}] n_features_in_vocab")

        // 3–6. scores.
        val r = clf.classify(case.text)
        for ((cls, want) in case.logScores) {
            val got = r.logScores[r.classes.indexOf(cls)]
            assertClose(want, got, logTol, "[${case.name}] log_scores[$cls]")
        }
        for ((cls, want) in case.probs) {
            val got = r.probabilities[r.classes.indexOf(cls)]
            assertClose(want, got, probTol, "[${case.name}] probs[$cls]")
        }
        assertEquals(case.argmax, r.predictedClass, "[${case.name}] argmax")
        assertClose(case.rawScore, r.rawScore, rawTol, "[${case.name}] raw_score")
        assertClose(case.score, r.score, scoreTol, "[${case.name}] score")
        assertEquals(case.nudge, clf.nudge(case.text), "[${case.name}] nudge")
    }

    /**
     * Prints the worst observed deviation per field across all 42 cases. Not decoration:
     * a port can pass every tolerance while sitting one ulp under the bound, and the only
     * way to know that is to look at the number. Fails if anything is out of tolerance,
     * so it cannot rot into a print statement.
     */
    @Test
    fun deviationSummary() {
        val clf = ParityFixture.classifier
        var maxLog = 0.0; var maxLogWhere = ""
        var maxProb = 0.0; var maxProbWhere = ""
        var maxRaw = 0.0; var maxRawWhere = ""
        var maxScore = 0.0; var maxScoreWhere = ""
        var digestMismatches = 0

        for (case in ParityFixture.cases) {
            val rawMap = LinkedHashMap<String, Int>()
            for (f in AuraFeaturizer.featurize(case.text, clf.model.binary)) rawMap[f.key] = f.weight
            if (ParityFixture.featureDigest(rawMap) != case.featuresSha256) digestMismatches++

            val r = clf.classify(case.text)
            for ((cls, want) in case.logScores) {
                val d = abs(want - r.logScores[r.classes.indexOf(cls)])
                if (d > maxLog) { maxLog = d; maxLogWhere = "${case.name}/$cls" }
            }
            for ((cls, want) in case.probs) {
                val d = abs(want - r.probabilities[r.classes.indexOf(cls)])
                if (d > maxProb) { maxProb = d; maxProbWhere = "${case.name}/$cls" }
            }
            val dr = abs(case.rawScore - r.rawScore)
            if (dr > maxRaw) { maxRaw = dr; maxRawWhere = case.name }
            val ds = abs(case.score - r.score)
            if (ds > maxScore) { maxScore = ds; maxScoreWhere = case.name }
        }

        println("=".repeat(72))
        println("Kotlin <-> Python parity: ${ParityFixture.cases.size} cases")
        println("  model          ${ParityFixture.doc["model_file"].asString("model_file")}")
        println("  model_sha256   ${ParityFixture.doc["model_sha256"].asString("model_sha256")}")
        println("  vocab_size     ${clf.model.vocabSize}")
        println("  features       exact match in ${ParityFixture.cases.size - digestMismatches}" +
            "/${ParityFixture.cases.size} cases (sha256 of the canonical form)")
        println("  max |delta| log_scores  %.3e   (tol %.0e)  worst: %s"
            .format(maxLog, ParityFixture.tol("log_scores_abs"), maxLogWhere.ifEmpty { "-" }))
        println("  max |delta| probs       %.3e   (tol %.0e)  worst: %s"
            .format(maxProb, ParityFixture.tol("probs_abs"), maxProbWhere.ifEmpty { "-" }))
        println("  max |delta| raw_score   %.3e   (tol %.0e)  worst: %s"
            .format(maxRaw, ParityFixture.tol("raw_score_abs"), maxRawWhere.ifEmpty { "-" }))
        println("  max |delta| score       %.3e   (tol %.0e)  worst: %s"
            .format(maxScore, ParityFixture.tol("score_abs"), maxScoreWhere.ifEmpty { "-" }))
        println("=".repeat(72))

        assertEquals(0, digestMismatches, "featurizer digest mismatches")
        assertTrue(maxLog <= ParityFixture.tol("log_scores_abs"), "log_scores out of tolerance")
        assertTrue(maxProb <= ParityFixture.tol("probs_abs"), "probs out of tolerance")
        assertTrue(maxRaw <= ParityFixture.tol("raw_score_abs"), "raw_score out of tolerance")
        assertTrue(maxScore <= ParityFixture.tol("score_abs"), "score out of tolerance")
    }

    /**
     * The adversarial cases the fixture README calls out by name. They are already covered
     * by [everyFixtureCaseMatchesPython]; this asserts they are *present*, so a future
     * regeneration that quietly drops them fails here rather than silently reducing
     * coverage.
     */
    @Test
    fun theAdversarialCasesAreStillInTheFixture() {
        val names = ParityFixture.cases.map { it.name }.toSet()
        val required = listOf(
            "empty", "single_space", "whitespace_only", "punctuation_only",
            "emoji_only", "emoji_mixed", "cjk", "cyrillic", "rtl_arabic",
            "combining_marks", "zero_width", "nbsp", "accented_latin",
            "all_upper", "mixed_case", "apostrophe_word",
            "gibberish_long", "very_long", "very_long_upper",
        )
        val missing = required.filterNot { it in names }
        assertTrue(missing.isEmpty(), "fixture no longer covers: $missing")
    }

    private fun assertClose(expected: Double, actual: Double, tol: Double, what: String) {
        val d = abs(expected - actual)
        assertTrue(
            d <= tol,
            "$what: expected $expected, got $actual, |delta| = $d > tolerance $tol"
        )
    }
}
