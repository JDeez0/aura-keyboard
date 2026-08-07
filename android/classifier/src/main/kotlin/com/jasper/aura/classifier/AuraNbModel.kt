package com.jasper.aura.classifier

/**
 * Why loading a model can fail. One class per reason, mirroring
 * `AuraModelLoadError` in `app-host/keyboards/ios/AuraClassifier.swift`.
 *
 * These are thrown, not returned, because on the Android side the caller that matters is
 * an `InputMethodService` that must fall back to a rule-based detector and *record why*.
 * A `String` message is not enough for that — see [AuraNbModel.load].
 *
 * PRIVACY: no subclass may carry user text. Every field below is a class name, a schema
 * field name, or a number.
 */
sealed class AuraModelLoadError(message: String) : Exception(message) {

    class Unreadable(val reason: String) : AuraModelLoadError("unreadable($reason)")

    class MalformedJson(val reason: String) : AuraModelLoadError("malformedJSON($reason)")

    class UnsupportedSchemaVersion(val found: Int, val maxSupported: Int) :
        AuraModelLoadError("unsupportedSchemaVersion(found: $found, maxSupported: $maxSupported)")

    /** The model was trained with a featurizer this build does not implement. */
    class UnsupportedFeatureConfig(val field: String, val expected: String, val found: String) :
        AuraModelLoadError("unsupportedFeatureConfig($field: expected $expected, found $found)")

    /** `scoring.method` names a formula this build does not implement. */
    class UnsupportedScoringMethod(val found: String) :
        AuraModelLoadError("unsupportedScoringMethod($found)")

    /** `scoring.calibration.method` names a map this build does not implement. */
    class UnsupportedCalibrationMethod(val found: String) :
        AuraModelLoadError("unsupportedCalibrationMethod($found)")

    class DuplicateClass(val name: String) : AuraModelLoadError("duplicateClass($name)")

    class MissingLogPrior(val cls: String) : AuraModelLoadError("missingLogPrior($cls)")

    class MissingDefaultLL(val cls: String) : AuraModelLoadError("missingDefaultLL($cls)")

    class EmptyLikelihoods(val cls: String) : AuraModelLoadError("emptyLikelihoods($cls)")

    class NonFiniteParameter(val cls: String) : AuraModelLoadError("nonFiniteParameter($cls)")

    /** `scoring.neutral_class` is not in `classes`, or none of `scoring.risk_classes` is. */
    class ScoringClassesUnresolvable(
        val neutral: String,
        val risk: List<String>,
        val classes: List<String>,
    ) : AuraModelLoadError("scoringClassesUnresolvable(neutral: $neutral, risk: $risk, classes: $classes)")
}

/**
 * A decoded, inference-ready Naive Bayes model — the Kotlin form of the JSON produced by
 * `classifier/src/nb.py`'s `MultinomialNB.to_dict`.
 *
 * Parallel arrays indexed by class position, **in the order `classes` appears in the JSON**.
 * That order is Python's `sorted()` order and is what `InferenceModel` iterates, so
 * preserving it keeps the floating-point accumulation identical. Never re-sort it.
 *
 * The load path validates the featurizer contract and fails loudly rather than scoring
 * noise. This is the whole lesson of KNOWN-1 (`docs/KNOWN-ISSUES.md`): the first Swift port
 * disagreed with the Python featurizer and nothing detected it, because a classifier that
 * is wrong still returns a number.
 */
class AuraNbModel private constructor(
    val classNames: List<String>,
    val logPrior: DoubleArray,
    val defaultLL: DoubleArray,
    val fll: List<Map<String, Double>>,
    val vocabSize: Int,
    /** `feature_config.binary` — presence features rather than raw counts. */
    val binary: Boolean,
    /** `feature_config.closed_vocab` — drop features absent from every class's `fll`. */
    val closedVocab: Boolean,
    /** Union of every class's `fll` keys. Empty unless [closedVocab]. */
    val vocab: Set<String>,
    /** Resolved index of `scoring.neutral_class` in [classNames]. */
    val neutralIndex: Int,
    /** Resolved indices of `scoring.risk_classes`, in the order the JSON lists them. */
    val riskIndices: IntArray,
    /** `scoring.threshold` — the nudge operating point. Read it; do not hardcode one. */
    val threshold: Double,
    /** `scoring.calibration` — Platt-in-logit-space. (1, 0) is identity. */
    val calibrationA: Double,
    val calibrationB: Double,
    /** `scoring.min_matched_features` — evidence floor. Texts producing fewer matched
     *  features than this never nudge, regardless of score. 0 (the default for models that
     *  predate the field) disables the floor. See the classifier false-positive report. */
    val minMatchedFeatures: Int,
) {
    companion object {
        /** Highest `nb.SCHEMA_VERSION` this build understands. v0 files carry no version. */
        const val MAX_SCHEMA_VERSION: Int = 2
        const val SCORING_METHOD: String = "length_normalized_logodds"
        const val CALIBRATION_METHOD: String = "platt_logit"

        /** `nb.NEUTRAL_CLASS` / `nb.RISK_CLASSES` — the defaults an absent `scoring` block implies. */
        const val DEFAULT_NEUTRAL_CLASS: String = "neutral"
        val DEFAULT_RISK_CLASSES: List<String> = listOf("escalating", "high_regret_risk")
        const val DEFAULT_THRESHOLD: Double = 0.60

        @JvmStatic
        fun load(json: String): AuraNbModel =
            // Every shape error inside decode() surfaces as Json.ParseException carrying the
            // JSON path that failed; funnel them all into one load error so a caller only
            // has to handle AuraModelLoadError.
            try {
                decode(json)
            } catch (e: Json.ParseException) {
                throw AuraModelLoadError.MalformedJson(e.message ?: "unknown")
            }

        private fun decode(json: String): AuraNbModel {
            val root = Json.parse(json).asObject("<root>")

            root["schema_version"]?.let {
                val v = it.asInt("schema_version")
                if (v > MAX_SCHEMA_VERSION) {
                    throw AuraModelLoadError.UnsupportedSchemaVersion(v, MAX_SCHEMA_VERSION)
                }
            }

            // --- featurizer contract ------------------------------------------------
            // Defaults mirror nb.InferenceModel:
            //   fc = m.get("feature_config") or feature_config()
            // i.e. an absent block means binary=true, closed_vocab=true.
            val fc = root["feature_config"]?.asObject("feature_config")
            fun requireConfig(field: String, expected: String, found: String?) {
                if (found != null && found != expected) {
                    throw AuraModelLoadError.UnsupportedFeatureConfig(field, expected, found)
                }
            }
            (fc?.get("schema_version"))?.let {
                val v = it.asInt("feature_config.schema_version")
                if (v > AuraFeaturizer.SCHEMA_VERSION) {
                    throw AuraModelLoadError.UnsupportedFeatureConfig(
                        "schema_version", "<= ${AuraFeaturizer.SCHEMA_VERSION}", "$v"
                    )
                }
            }
            requireConfig("token_pattern", AuraFeaturizer.TOKEN_PATTERN,
                fc?.get("token_pattern")?.asString("feature_config.token_pattern"))
            requireConfig("lowercase", "true",
                fc?.get("lowercase")?.asBoolean("feature_config.lowercase")?.toString())
            requireConfig("char_ngrams", AuraFeaturizer.CHAR_NGRAMS.toString(),
                fc?.get("char_ngrams")?.asArray("feature_config.char_ngrams")
                    ?.map { it.asInt("feature_config.char_ngrams[]") }?.toString())
            requireConfig("word_ngrams", AuraFeaturizer.WORD_NGRAMS.toString(),
                fc?.get("word_ngrams")?.asArray("feature_config.word_ngrams")
                    ?.map { it.asInt("feature_config.word_ngrams[]") }?.toString())
            requireConfig("pad_char", AuraFeaturizer.PAD_CHAR,
                fc?.get("pad_char")?.asString("feature_config.pad_char"))

            val binary = fc?.get("binary")?.asBoolean("feature_config.binary") ?: true
            val closedVocab = fc?.get("closed_vocab")?.asBoolean("feature_config.closed_vocab") ?: true

            // --- scoring contract ---------------------------------------------------
            val scoring = root["scoring"]?.asObject("scoring")
            scoring?.get("method")?.asString("scoring.method")?.let {
                if (it != SCORING_METHOD) throw AuraModelLoadError.UnsupportedScoringMethod(it)
            }
            val calibration = scoring?.get("calibration")?.asObject("scoring.calibration")
            calibration?.get("method")?.asString("scoring.calibration.method")?.let {
                if (it != CALIBRATION_METHOD) throw AuraModelLoadError.UnsupportedCalibrationMethod(it)
            }

            // --- classes, priors, likelihoods (file order preserved, never re-sorted) ---
            val classes = root["classes"].asArray("classes").map { it.asString("classes[]") }
            val seen = HashSet<String>()
            for (name in classes) {
                if (!seen.add(name)) throw AuraModelLoadError.DuplicateClass(name)
            }

            val logPriorObj = root["log_prior"].asObject("log_prior")
            val defaultLLObj = root["default_ll"].asObject("default_ll")
            val fllObj = root["fll"].asObject("fll")

            val priors = DoubleArray(classes.size)
            val defaults = DoubleArray(classes.size)
            val tables = ArrayList<Map<String, Double>>(classes.size)
            val vocabUnion = HashSet<String>()

            for ((ci, name) in classes.withIndex()) {
                val p = logPriorObj[name]?.asDouble("log_prior.$name")
                    ?: throw AuraModelLoadError.MissingLogPrior(name)
                val d = defaultLLObj[name]?.asDouble("default_ll.$name")
                    ?: throw AuraModelLoadError.MissingDefaultLL(name)
                val table = fllObj[name]?.asObject("fll.$name")
                if (table == null || table.isEmpty()) throw AuraModelLoadError.EmptyLikelihoods(name)
                if (!p.isFinite() || !d.isFinite()) throw AuraModelLoadError.NonFiniteParameter(name)

                val typed = HashMap<String, Double>(table.size * 2)
                for ((feature, v) in table) {
                    val ll = v.asDouble("fll.$name[]")
                    if (!ll.isFinite()) throw AuraModelLoadError.NonFiniteParameter(name)
                    typed[feature] = ll
                    if (closedVocab) vocabUnion.add(feature)
                }
                priors[ci] = p
                defaults[ci] = d
                tables.add(typed)
            }

            // --- scoring class resolution ------------------------------------------
            val neutralName = scoring?.get("neutral_class")?.asString("scoring.neutral_class")
                ?: DEFAULT_NEUTRAL_CLASS
            val riskNames = scoring?.get("risk_classes")?.asArray("scoring.risk_classes")
                ?.map { it.asString("scoring.risk_classes[]") }
                ?: DEFAULT_RISK_CLASSES
            val nIdx = classes.indexOf(neutralName)
            if (nIdx < 0) {
                throw AuraModelLoadError.ScoringClassesUnresolvable(neutralName, riskNames, classes)
            }
            // `max(per[c] for c in risk_classes if c in per)` — risk classes absent from the
            // model are skipped, but an empty generator would raise in Python. Reject at load.
            val rIdx = riskNames.map { classes.indexOf(it) }.filter { it >= 0 }.toIntArray()
            if (rIdx.isEmpty()) {
                throw AuraModelLoadError.ScoringClassesUnresolvable(neutralName, riskNames, classes)
            }

            return AuraNbModel(
                classNames = classes,
                logPrior = priors,
                defaultLL = defaults,
                fll = tables,
                vocabSize = root["vocab_size"]?.asInt("vocab_size") ?: 0,
                binary = binary,
                closedVocab = closedVocab,
                vocab = vocabUnion,
                neutralIndex = nIdx,
                riskIndices = rIdx,
                threshold = scoring?.get("threshold")?.asDouble("scoring.threshold")
                    ?: DEFAULT_THRESHOLD,
                calibrationA = calibration?.get("a")?.asDouble("scoring.calibration.a") ?: 1.0,
                calibrationB = calibration?.get("b")?.asDouble("scoring.calibration.b") ?: 0.0,
                minMatchedFeatures = scoring?.get("min_matched_features")
                    ?.asInt("scoring.min_matched_features") ?: 0,
            )
        }
    }
}
