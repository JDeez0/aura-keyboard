package com.jasper.aura.classifier

import java.io.File
import kotlin.math.exp
import kotlin.math.ln

// MARK: - Scalar math (ports of nb.py's module-level helpers)

/**
 * `nb._sigmoid` — branch on the sign so neither `exp` call can overflow.
 * The branching is not cosmetic: it is what makes this bit-identical to Python.
 * `1/(1+exp(-x))` for large negative x and `e/(1+e)` for large positive x both lose the
 * answer; each branch is only ever evaluated where it is exact.
 */
fun auraSigmoid(x: Double): Double {
    if (x >= 0.0) return 1.0 / (1.0 + exp(-x))
    val e = exp(x)
    return e / (1.0 + e)
}

/** `nb._logit` — clamped to (eps, 1-eps) so the log can never see 0 or 1. */
fun auraLogit(p: Double, eps: Double = 1e-12): Double {
    val q = minOf(maxOf(p, eps), 1.0 - eps)
    return ln(q / (1.0 - q))
}

/**
 * `nb._apply_platt`. The `a == 1 && b == 0` short-circuit is reproduced because it makes
 * identity calibration exactly a no-op rather than a round-trip through logit/sigmoid,
 * which is not the identity in floating point.
 */
fun auraApplyPlatt(raw: Double, a: Double, b: Double): Double {
    if (a == 1.0 && b == 0.0) return raw
    return auraSigmoid(a * auraLogit(raw) + b)
}

/**
 * Python's built-in `sum()` over floats — **which is not a naive accumulation loop.**
 *
 * Since CPython 3.12 (gh-100425) `sum()` applies Neumaier (improved Kahan–Babuška)
 * compensated summation to float inputs. `nb._softmax` computes its denominator as
 * `z = sum(e.values())`, so a port that writes the obvious `for (v in e) z += v` gets a
 * *different* `z` — by one ulp — and therefore probabilities that differ in the last bit.
 *
 * Measured on this repo's model, fixture case `two_chars` ("ok"):
 *
 *     naive      z = 1.2370900908296718
 *     sum()      z = 1.237090090829672
 *     probs[escalating]  naive 0.8083485652442144  vs Python 0.8083485652442142
 *
 * That is 2.22e-16, comfortably inside the fixture's 1e-9 tolerance for `probs`, so it is
 * invisible to a pass/fail check — and it stays invisible right up until someone tightens
 * the tolerance or compares serialized output byte-for-byte. Reproducing the compensation
 * costs three extra flops per class and makes the port bit-identical instead of merely
 * within tolerance. `deviationSummary` in ParityTest prints the number that proves it.
 *
 * NOTE: this applies **only** where Python uses `sum()`. `InferenceModel.log_scores` and
 * `raw_score` accumulate with an explicit `s += …` loop, which is naive on both sides, so
 * those must NOT use this function. See the call sites.
 */
fun auraPythonSum(values: DoubleArray): Double {
    var s = 0.0
    var c = 0.0
    for (x in values) {
        val t = s + x
        c += if (kotlin.math.abs(s) >= kotlin.math.abs(x)) (s - t) + x else (x - t) + s
        s = t
    }
    return s + c
}

// MARK: - Result

/**
 * Full inference output. [logScores] and [probabilities] are parallel to [classes].
 * Field-for-field the same shape as `ClassificationResult` in the Swift port and as
 * `InferenceModel.explain`'s dict in Python.
 */
data class ClassificationResult(
    val classes: List<String>,
    val logScores: DoubleArray,
    val probabilities: DoubleArray,
    /** argmax over [probabilities]; ties go to the lexicographically smallest class name. */
    val predictedClass: String,
    /**
     * Max posterior probability. NB posteriors saturate badly on long text — 92.2% of v0
     * test predictions exceeded 0.999. Prefer [score] for any decision.
     */
    val confidence: Double,
    /** Uncalibrated nudge score in (0, 1). Exactly 0.5 means "no in-vocabulary evidence". */
    val rawScore: Double,
    /** Calibrated nudge score in (0, 1) — the number the keyboard thresholds against. */
    val score: Double,
    /** Number of features retained after the closed-vocabulary filter. */
    val featureCount: Int,
) {
    fun probability(of: String): Double {
        val i = classes.indexOf(of)
        return if (i < 0) 0.0 else probabilities[i]
    }

    // DoubleArray members mean the generated equals/hashCode would compare by identity.
    // Spell them out rather than leave a data class with surprising equality.
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ClassificationResult) return false
        return classes == other.classes &&
            logScores.contentEquals(other.logScores) &&
            probabilities.contentEquals(other.probabilities) &&
            predictedClass == other.predictedClass &&
            confidence == other.confidence &&
            rawScore == other.rawScore &&
            score == other.score &&
            featureCount == other.featureCount
    }

    override fun hashCode(): Int {
        var h = classes.hashCode()
        h = 31 * h + logScores.contentHashCode()
        h = 31 * h + probabilities.contentHashCode()
        h = 31 * h + predictedClass.hashCode()
        h = 31 * h + confidence.hashCode()
        h = 31 * h + rawScore.hashCode()
        h = 31 * h + score.hashCode()
        h = 31 * h + featureCount
        return h
    }
}

// MARK: - Detector protocol

/**
 * Implemented by both the real classifier and any fallback, so the IME and its tests can
 * tell which one is running rather than inferring it from a type check.
 */
interface EscalationDetecting {
    /** Nudge score. For [AuraClassifier] this is in (0, 1) with 0.5 = no evidence. */
    fun score(text: String): Double

    /** Goes straight into the signal's `ruleID`. Never let stub output look like model output. */
    val ruleId: String

    /** True when this detector is NOT the trained model. */
    val isFallback: Boolean

    /** The operating point the host should compare [score] against. */
    val nudgeThreshold: Double
}

// MARK: - Classifier

/**
 * Port of `nb.InferenceModel`. The four steps are reproduced in the same order and with the
 * same arithmetic as the Python, and asserted against `parity_cases.json` by `ParityTest`.
 *
 * Thread-safety: immutable after construction and holds no mutable state, so a single
 * instance is safe to share across the IME's input thread and any background sampler.
 */
class AuraClassifier(val model: AuraNbModel) : EscalationDetecting {

    override val ruleId: String get() = "nb-v0"
    override val isFallback: Boolean get() = false
    override val nudgeThreshold: Double get() = model.threshold

    // MARK: Step 1 — features

    /**
     * `InferenceModel.features`: featurize, then (closed vocab) drop anything absent from
     * every class's `fll`. Order is preserved throughout, exactly as Python's dict
     * comprehension preserves it.
     */
    fun features(text: String): List<AuraFeaturizer.Feature> {
        val feats = AuraFeaturizer.featurize(text, model.binary)
        if (!model.closedVocab) return feats
        return feats.filter { it.key in model.vocab }
    }

    // MARK: Steps 2–4 — log-scores, posterior, nudge score

    fun classify(text: String): ClassificationResult = classify(features(text))

    fun classify(feats: List<AuraFeaturizer.Feature>): ClassificationResult {
        val n = model.classNames.size

        // --- log_scores: log_prior[c] + Σ (fll[c][f] ?: default_ll[c]) * w[f] ---
        val logScores = DoubleArray(n)
        for (ci in 0 until n) {
            var s = model.logPrior[ci]
            val table = model.fll[ci]
            val dflt = model.defaultLL[ci]
            for (f in feats) {                       // Python dict insertion order
                s += (table[f.key] ?: dflt) * f.weight
            }
            logScores[ci] = s
        }

        // --- probs: _softmax, subtracting the max first, iterated in class order ---
        var maxLog = logScores[0]
        for (i in 1 until n) if (logScores[i] > maxLog) maxLog = logScores[i]
        val expv = DoubleArray(n) { exp(logScores[it] - maxLog) }
        // `z = sum(e.values())` — Python's sum(), i.e. Neumaier-compensated. NOT `z += v`.
        // See auraPythonSum. Iteration order is class order, matching the dict's.
        val z = auraPythonSum(expv)
        val probs = DoubleArray(n) { expv[it] / z }

        // --- predict: max(sorted(p), key=p.get) — scan class names ASCENDING and keep the
        //     FIRST strict maximum, so ties resolve to the lexicographically smallest name.
        //     The `empty` fixture case produces a genuine three-way tie and pins this.
        //
        //     Sorting by AuraFeaturizer.CODE_POINT_ORDER rather than natural String order:
        //     Python's sorted() is by code point and Java's is by UTF-16 code unit. Class
        //     names are ASCII today so the two agree, but this is the tie-break rule and it
        //     costs nothing to make it the same rule Python states.
        val ascending = model.classNames.indices.sortedWith { a, b ->
            AuraFeaturizer.CODE_POINT_ORDER.compare(model.classNames[a], model.classNames[b])
        }
        var best = ascending[0]
        for (i in ascending.drop(1)) if (probs[i] > probs[best]) best = i

        // --- raw_score: length-normalized log-odds. Priors are DELIBERATELY EXCLUDED:
        //     the score answers "does this text look risky", not "is risky text common".
        //     n == 0 (no in-vocabulary features at all) ⇒ exactly 0.5, the no-evidence
        //     point, with no division. ---
        var totalWeight = 0
        for (f in feats) totalWeight += f.weight

        val rawScoreValue: Double
        if (totalWeight == 0) {
            rawScoreValue = 0.5
        } else {
            val per = DoubleArray(n)
            for (ci in 0 until n) {
                var s = 0.0
                val table = model.fll[ci]
                val dflt = model.defaultLL[ci]
                for (f in feats) {
                    s += (table[f.key] ?: dflt) * f.weight
                }
                per[ci] = s / totalWeight
            }
            var risk = per[model.riskIndices[0]]
            for (i in 1 until model.riskIndices.size) {
                val v = per[model.riskIndices[i]]
                if (v > risk) risk = v
            }
            rawScoreValue = auraSigmoid(risk - per[model.neutralIndex])
        }

        // --- score: Platt map in logit space, fitted out-of-fold on the Python side.
        //     Strictly monotone, so it changes the NUMBER, not the ranking. ---
        val scoreValue = auraApplyPlatt(rawScoreValue, model.calibrationA, model.calibrationB)

        return ClassificationResult(
            classes = model.classNames,
            logScores = logScores,
            probabilities = probs,
            predictedClass = model.classNames[best],
            confidence = probs[best],
            rawScore = rawScoreValue,
            score = scoreValue,
            featureCount = feats.size,
        )
    }

    // MARK: EscalationDetecting

    override fun score(text: String): Double = classify(text).score

    /** `InferenceModel.raw_score` — uncalibrated, for diagnostics and for re-fitting Platt. */
    fun rawScore(text: String): Double = classify(text).rawScore

    /**
     * `InferenceModel.nudge`.
     *
     * Applies the evidence floor first: if fewer than [AuraNbModel.minMatchedFeatures] matched
     * features are present, returns `false` regardless of score. This mirrors `nb.py`'s
     * `InferenceModel.nudge` and stops short/prefix texts from producing unreliable high
     * scores on very few features — the dominant cause of mid-typing false positives.
     */
    fun nudge(text: String, threshold: Double? = null): Boolean {
        // Evidence floor: short texts with few matched features cannot be scored reliably.
        if (model.minMatchedFeatures > 0) {
            val nMatched = features(text).sumOf { it.weight }
            if (nMatched < model.minMatchedFeatures) return false
        }
        return score(text) >= (threshold ?: model.threshold)
    }

    companion object {
        /**
         * Load from a JSON string.
         *
         * Deliberately NOT `fun load(context: Context, @RawRes id: Int)`: this module has no
         * Android dependency and gets none. The IME module supplies the bytes (from
         * `assets/`) and calls this. See docs/android/kotlin-on-linux.md §5.
         */
        @JvmStatic
        fun fromJson(json: String): AuraClassifier = AuraClassifier(AuraNbModel.load(json))

        /** Convenience for tests and the CLI dump. Not used on the device path. */
        @JvmStatic
        fun fromFile(file: File): AuraClassifier {
            val text = try {
                file.readText(Charsets.UTF_8)
            } catch (e: java.io.IOException) {
                throw AuraModelLoadError.Unreadable(e.javaClass.simpleName)
            }
            return fromJson(text)
        }
    }
}
