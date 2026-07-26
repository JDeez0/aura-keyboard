package com.jasper.aura.core.classifier

import com.jasper.aura.core.safety.FieldTraits
import com.jasper.aura.core.safety.ScoringDecision
import com.jasper.aura.core.safety.SuppressionGates
import com.jasper.aura.core.signal.AuraSignal
import com.jasper.aura.core.signal.LengthBucket
import java.time.Instant

/**
 * Gates → classifier → signal, composed so the order cannot be got wrong.
 *
 * `docs/safety-gates.md` states the pipeline as a call-site contract ("immediately after
 * `buffer.snapshot()` and **before** `classifier.score(...)`"). A call-site contract is a thing
 * someone forgets. This type makes it structural: [process] is the only way to reach the scorer
 * from anywhere in the app, and it runs the gates first, unconditionally.
 *
 * The equivalent on the host side is `GuardedReflectionEngine`, which composes the crisis
 * interlock into the engine so the guard cannot be forgotten at a call site. Same idea, same
 * reason: `testNoModelIsInvokedOnAMatch` asserts the engine's call count is zero, not that its
 * answer was discarded.
 *
 * ## What this deliberately does not do
 *
 *  * It does not decide whether to intervene. That is the rule evaluator's job, and it needs a
 *    burst, not a sample.
 *  * It does not report *why* it suppressed to anything but its own return value. The caller may
 *    use [Outcome.Suppressed.telemetrySafeLabel] and nothing finer.
 *  * It does not hold state. The IME owns the ring buffer and the authorship ledger.
 */
class IntentionPipeline(
    private val gates: SuppressionGates = SuppressionGates(),
    private val scorer: EscalationScorer = NoOpinionScorer,
) {

    sealed class Outcome {
        /** A signal to feed the evaluator. */
        data class Signal(val signal: AuraSignal) : Outcome()

        /**
         * Nothing happens and nothing is recorded.
         *
         * Covers both the suppression gates and a scorer that had no opinion. The two are
         * deliberately the same case from the caller's point of view: the caller's only correct
         * response to either is to do nothing.
         */
        data class Suppressed(val telemetrySafeLabel: String) : Outcome()
    }

    /**
     * One sampling pass.
     *
     * @param text the ring-buffer snapshot. Not retained past this call.
     * @param typedCharacterCount [com.jasper.aura.core.safety.AuthorshipLedger.typedCharacterCount].
     * @param field snapshotted at `onStartInput`.
     * @param inputSubtypeLanguageTag `InputMethodManager.currentInputMethodSubtype?.languageTag`.
     * @param now the sample time. Rounded to a 15-minute bucket before it reaches the signal.
     */
    fun process(
        text: String,
        typedCharacterCount: Int,
        field: FieldTraits,
        inputSubtypeLanguageTag: String?,
        now: Instant,
    ): Outcome {
        val decision = gates.evaluate(
            SuppressionGates.Input(
                text = text,
                typedCharacterCount = typedCharacterCount,
                field = field,
                inputSubtypeLanguageTag = inputSubtypeLanguageTag,
            ),
        )

        when (decision) {
            is ScoringDecision.Suppress ->
                return Outcome.Suppressed(decision.reason.telemetrySafeLabel)
            ScoringDecision.Score -> Unit
        }

        // The only place a Double derived from typed text exists. It is a local, it is read once,
        // and it is gone when this function returns. See EscalationScorer.Score.
        val score = scorer.score(text) ?: return Outcome.Suppressed(NO_OPINION_LABEL)

        return Outcome.Signal(
            AuraSignal.create(
                at = now,
                level = score.level,
                lengthBucket = LengthBucket.of(text.length),
                source = scorer.source,
            ),
        )
    }

    companion object {
        /**
         * Indistinguishable from a gate suppression on purpose. A counter that separates "the
         * model declined" from "a gate fired" is a step toward a suppression-reason histogram,
         * and `docs/safety-gates.md` is explicit that such a histogram "is a mental-health event
         * log with extra steps".
         */
        const val NO_OPINION_LABEL: String = "suppressed"
    }
}
