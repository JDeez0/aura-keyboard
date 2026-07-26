package com.jasper.aura.core.classifier

import com.jasper.aura.core.signal.EscalationLevel
import com.jasper.aura.core.signal.SignalSource

/**
 * The port `:core` exposes for scoring, and the entire contract between Aura's decision logic
 * and whatever classifier is behind it.
 *
 * ## Why the interface lives here and not in `android/classifier`
 *
 * Dependency direction. `:core` depends on nothing; `:classifier` supplies an adapter that
 * satisfies this interface; `:app` wires them together. If `:core` depended on `:classifier`,
 * every test of the suppression gates and the rule evaluator would drag the model JSON, the
 * tokenizer and the parity fixtures behind it.
 *
 * ## Status: written against the documented model schema, NOT against the real Kotlin port
 *
 * `android/classifier/` is being written in parallel by another agent and at the time this file
 * was authored contained only its Gradle files and a JSON reader. This interface is therefore
 * designed against `classifier/models/nb_v0.json`'s own `feature_config` and `scoring` blocks,
 * read directly:
 *
 * ```
 * classes        : ["escalating", "high_regret_risk", "neutral"]
 * feature_config : { binary: true, lowercase: true, closed_vocab: true,
 *                    char_ngrams: [3,4,5], word_ngrams: [1,2],
 *                    token_pattern: "[a-z0-9']+", pad_char: " ", schema_version: 2 }
 * scoring        : method "length_normalized_logodds", neutral_class "neutral",
 *                  risk_classes ["escalating","high_regret_risk"],
 *                  calibration { method: "platt_logit", a: 9.6444747, b: -1.0320964 },
 *                  threshold 0.8
 * note           : "raw = sigmoid(mean_per_feature_ll[best risk class]
 *                   - mean_per_feature_ll[neutral]); priors excluded;
 *                   0 in-vocab features => raw 0.5. score = sigmoid(a*logit(raw)+b)."
 * ```
 *
 * **TODO — RECONCILE.** The moment `android/classifier` exports a public API, the adapter in
 * `:app` (`AuraClassifierAdapter`) must be checked against it and this comment updated with what
 * was actually found. If the two disagree, the adapter is what changes; this interface is the
 * shape the product needs and the classifier is the thing being adapted. Blocker: the other
 * agent's module.
 *
 * The specific failure to avoid is `docs/KNOWN-ISSUES.md` KNOWN-1 — the Swift port that "does not
 * match the Python model schema or featurization" and shipped anyway. The control is the golden
 * vectors: `:classifier`'s own parity test against the Python reference. `:core` does not
 * re-test the arithmetic and must not pretend to.
 */
interface EscalationScorer {

    /** Which model this is, for [com.jasper.aura.core.signal.AuraSignal.source]. */
    val source: SignalSource

    /**
     * Score one buffer snapshot.
     *
     * **Contract, and every clause of it is load-bearing:**
     *
     *  1. **Never call this without a passing [com.jasper.aura.core.safety.ScoringDecision.Score]
     *     from the suppression gates.** The gates run above the classifier, before any scoring.
     *     `IntentionPipeline` is the only supported call path and exists so that "remember to
     *     call the gates" is not a thing anyone has to remember.
     *  2. **The implementation must not retain [text]**, must not log it, must not hash it (a
     *     hash of user text is user text), and must not write it anywhere. It is valid for the
     *     duration of the call and no longer.
     *  3. **The implementation must not block.** It is called on a background dispatcher, but a
     *     multi-second score still means a keyboard that feels broken.
     *  4. Returning `null` means "no opinion" — zero in-vocabulary features, an unloadable model,
     *     any internal failure. A `null` produces silence, never a default score. Fail-closed.
     */
    fun score(text: String): Score?

    /**
     * A scored buffer.
     *
     * ⚠️ [probability] is the only place in the Android codebase where a `Double` derived from
     * typed text exists. It must stay inside the IME process, in a local, for as long as it takes
     * to call [EscalationLevel.of] on it. `docs/audits/privacy-security-audit.md` B1: a
     * fine-grained psychological-state time series is invertible back toward the words; a
     * four-band one is not.
     *
     * Do not add this type to any persisted structure, do not put it in a data class that gets
     * serialized, and do not put it in a log line. There is deliberately no `toString()` that
     * prints it.
     */
    class Score(
        /** Platt-calibrated probability, 0.0..1.0. Transient. See the warning above. */
        val probability: Double,
    ) {
        init {
            require(probability.isFinite())
            require(probability in 0.0..1.0)
        }

        val level: EscalationLevel get() = EscalationLevel.of(probability)

        /** Prints the band, never the number. See the warning above. */
        override fun toString(): String = "Score(${level.name})"
    }
}

/**
 * A scorer that always declines to have an opinion.
 *
 * The IME's default until a real model is wired in, and the fallback whenever the model fails to
 * load. Silence is the correct behaviour for an un-modelled build; a scorer that returned 0.5
 * would produce a product that looks like it works.
 */
object NoOpinionScorer : EscalationScorer {
    override val source: SignalSource = SignalSource.FIXTURE
    override fun score(text: String): EscalationScorer.Score? = null
}
