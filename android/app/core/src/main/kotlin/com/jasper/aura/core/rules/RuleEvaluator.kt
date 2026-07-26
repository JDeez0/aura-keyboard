package com.jasper.aura.core.rules

import com.jasper.aura.core.signal.AuraSignal
import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.core.signal.SignalDigest
import java.time.Instant
import java.time.ZoneId

/**
 * Rule evaluation is a pure function of (rules, new signals, context). No clock reads, no I/O,
 * no singletons — so every branch is reachable from a unit test on a Linux box with no device,
 * no emulator and no SDK.
 *
 * Port of `app-host/ios/AuraHost/Core/Rules/RuleEvaluating.swift` and `RuleEvaluator.swift`. The
 * design is unchanged; the threshold comparisons are against [com.jasper.aura.core.signal.EscalationLevel]
 * and [com.jasper.aura.core.signal.LengthBucket] rather than a `Double` and an `Int`.
 *
 * ## Where this runs on Android, which is not where it runs on iOS
 *
 * On iOS the evaluator lives in the host app: the keyboard extension writes signals to an App
 * Group and the host ingests them when it is next foregrounded, so interventions are inherently
 * delayed.
 *
 * On Android the IME and the host are the same APK and can be the same process, so the evaluator
 * runs **inside the IME, on the sampling dispatcher, milliseconds after the signal is produced**.
 * That is what makes the real-time intervention in `docs/android/feasibility.md` §1.2 possible at
 * all. It also means:
 *
 *  * `context.recentSignals` is an in-memory window, not a drained queue. Nothing needs to be
 *    persisted for evaluation to work, which is a privacy win: signals are written to the store
 *    for the *insights* feature, and if that feature were cut, the store could be cut with it.
 *  * The "delayed ingestion" case the anchor logic exists for is now rare rather than normal. The
 *    logic is kept anyway — the host app still re-evaluates on foreground for the case where the
 *    IME was killed mid-burst.
 *  * The evaluator must not block. It is called from a coroutine on `Dispatchers.Default`, never
 *    from the IME's input thread; a slow keyboard is a worse product failure than a missed nudge.
 */

/** Everything evaluation needs to know that is not a rule or a signal. */
data class RuleEvaluationContext(
    val now: Instant,
    val zone: ZoneId = ZoneId.systemDefault(),

    /**
     * Previously-ingested signals still inside the longest sustain window. Combined with the new
     * batch to decide whether elevation is *sustained*, which is what separates a real escalation
     * from a single noisy sample.
     */
    val recentSignals: List<AuraSignal> = emptyList(),

    /** When each rule last fired, for cooldown. */
    val lastFired: Map<RuleId, Instant> = emptyMap(),

    /** Rules whose lockout is still running. A rule cannot fire on top of itself. */
    val activeRuleIds: Set<RuleId> = emptySet(),

    /** Per-rule snooze, set from the notification or the reflection screen. */
    val snoozedUntil: Map<RuleId, Instant> = emptyMap(),

    /** App-wide pause ("give me an hour off"). */
    val globalPauseUntil: Instant? = null,
)

/**
 * Why a rule did not fire. Ordered by the precedence the evaluator applies, which is deliberate:
 * the user-facing explanation should name the *outermost* reason ("Aura is paused") rather than
 * an inner detail ("score too low").
 *
 * Distinct from [com.jasper.aura.core.safety.SuppressionReason], which is about *typed text* and
 * is safety-critical. This one is about *rules* and is ordinary product logic. They are
 * deliberately not merged: a value that mixes "the field was a password" with "the rule was
 * switched off" would make the crisis-adjacent reasons harder to keep out of logs.
 */
enum class RuleSuppressionReason(val userFacingText: String) {
    RULE_DISABLED("This rule is turned off."),
    GLOBALLY_PAUSED("Aura is paused right now."),
    SNOOZED("You snoozed this one."),
    ALREADY_ACTIVE("This rule is already running."),
    WITHIN_COOLDOWN("This rule fired recently and is cooling down."),
    OUTSIDE_ACTIVE_HOURS("Outside the hours you set for this rule."),
    MESSAGE_TOO_SHORT("The message was shorter than this rule's minimum."),
    BELOW_THRESHOLD("Nothing crossed this rule's threshold."),
    NOT_SUSTAINED("It spiked, but didn't stay elevated."),

    /** Every qualifying sample had already been evaluated on a previous pass. */
    NO_FRESH_EVIDENCE("Nothing new since the last check."),

    /**
     * Another rule fired on the same burst. Aura acts on at most one rule per pass — three
     * simultaneous lockouts and three notifications for one angry message is a worse product
     * than one.
     */
    SUPERSEDED_BY_ANOTHER_RULE("Another rule handled this one."),
}

data class RuleFiring(
    val rule: Rule,
    val digest: SignalDigest,
    val firedAt: Instant,
)

sealed class RuleDecision {
    data class Fires(val firing: RuleFiring) : RuleDecision()
    data class Suppressed(val ruleId: RuleId, val reason: RuleSuppressionReason) : RuleDecision()

    val firingOrNull: RuleFiring? get() = (this as? Fires)?.firing
}

interface RuleEvaluating {
    fun evaluate(
        rules: List<Rule>,
        newSignals: List<AuraSignal>,
        context: RuleEvaluationContext,
    ): List<RuleDecision>
}

class RuleEvaluator : RuleEvaluating {

    /**
     * Precedence, outermost first. Each gate returns immediately, so the reported reason is
     * always the one a user would name themselves.
     *
     *   1. rule disabled
     *   2. app-wide pause
     *   3. per-rule snooze
     *   4. lockout already running for this rule
     *   5. cooldown
     *   6. outside the rule's active hours
     *   7. evidence gates: length → threshold → sustain → freshness
     *
     * The evidence gates run last because they are the only ones that depend on the signals, and
     * reporting "below threshold" when the rule is simply switched off would be misleading in the
     * reflection history.
     */
    override fun evaluate(
        rules: List<Rule>,
        newSignals: List<AuraSignal>,
        context: RuleEvaluationContext,
    ): List<RuleDecision> {
        if (newSignals.isEmpty()) return emptyList()

        val freshFingerprints = newSignals.mapTo(HashSet()) { it.fingerprint }
        val pool = mergedPool(recent = context.recentSignals, new = newSignals)

        // Anchor the sustain window on the newest *new* signal rather than on `now`, so a delayed
        // pass (the IME was killed and the host re-evaluates ten minutes later) evaluates the
        // burst as it actually happened.
        val anchor = newSignals.maxOf { it.timestamp }

        val decisions = rules.map { rule ->
            decide(rule, pool, anchor, freshFingerprints, context)
        }

        // At most one rule acts per pass. The winner is the first firing in rule order, which is
        // the order the user arranged them in — a deliberate choice over "highest peak wins",
        // because the user's own priority is more legible to them than the classifier's.
        var alreadyFired = false
        return decisions.map { decision ->
            when {
                decision !is RuleDecision.Fires -> decision
                alreadyFired -> RuleDecision.Suppressed(
                    ruleId = decision.firing.rule.id,
                    reason = RuleSuppressionReason.SUPERSEDED_BY_ANOTHER_RULE,
                )
                else -> {
                    alreadyFired = true
                    decision
                }
            }
        }
    }

    private fun decide(
        rule: Rule,
        pool: List<AuraSignal>,
        anchor: Instant,
        fresh: Set<String>,
        context: RuleEvaluationContext,
    ): RuleDecision {
        fun suppress(reason: RuleSuppressionReason) = RuleDecision.Suppressed(rule.id, reason)

        if (!rule.isEnabled) return suppress(RuleSuppressionReason.RULE_DISABLED)

        context.globalPauseUntil?.let { until ->
            if (context.now < until) return suppress(RuleSuppressionReason.GLOBALLY_PAUSED)
        }
        context.snoozedUntil[rule.id]?.let { until ->
            if (context.now < until) return suppress(RuleSuppressionReason.SNOOZED)
        }
        if (rule.id in context.activeRuleIds) return suppress(RuleSuppressionReason.ALREADY_ACTIVE)

        context.lastFired[rule.id]?.let { last ->
            if (java.time.Duration.between(last, context.now) < rule.trigger.cooldown) {
                return suppress(RuleSuppressionReason.WITHIN_COOLDOWN)
            }
        }

        rule.trigger.activeHours?.let { hours ->
            if (!hours.contains(anchor, context.zone)) {
                return suppress(RuleSuppressionReason.OUTSIDE_ACTIVE_HOURS)
            }
        }

        // --- Evidence ---

        val windowStart = anchor.minus(rule.trigger.sustain.window)
        val candidates = pool.filter { it.timestamp > windowStart && it.timestamp <= anchor }
        if (candidates.isEmpty()) return suppress(RuleSuppressionReason.BELOW_THRESHOLD)

        val longEnough = candidates.filter { it.lengthBucket.atLeast(rule.trigger.minimumLength) }
        if (longEnough.isEmpty()) return suppress(RuleSuppressionReason.MESSAGE_TOO_SHORT)

        val minimum = rule.trigger.effectiveMinimumLevel
        val qualifying = longEnough.filter { it.level.ordinal >= minimum.ordinal }
        if (qualifying.isEmpty()) return suppress(RuleSuppressionReason.BELOW_THRESHOLD)

        if (qualifying.size < rule.trigger.sustain.requiredSamples) {
            return suppress(RuleSuppressionReason.NOT_SUSTAINED)
        }

        // At least one qualifying sample must come from this pass, otherwise a re-read of the
        // IME's rolling buffer would re-fire an already-handled burst.
        if (qualifying.none { it.fingerprint in fresh }) {
            return suppress(RuleSuppressionReason.NO_FRESH_EVIDENCE)
        }

        val peak = qualifying.maxWith(
            compareBy<AuraSignal> { it.level.ordinal }.thenBy { it.timestamp },
        )

        return RuleDecision.Fires(
            RuleFiring(
                rule = rule,
                digest = SignalDigest(
                    peakLevel = peak.level,
                    sampleCount = qualifying.size,
                    lengthBucketAtPeak = peak.lengthBucket,
                    source = peak.source,
                    hourOfDay = java.time.LocalTime.ofInstant(peak.timestamp, context.zone).hour,
                ),
                firedAt = context.now,
            ),
        )
    }

    internal companion object {

        /**
         * Merge `recent` and `new` by [AuraSignal.fingerprint] — but as a *multiset* union, not a
         * set union.
         *
         * Under the pre-quantisation signal shape a fingerprint was a 64-bit score plus a
         * millisecond timestamp, so a collision was vanishingly rare and `associateBy` — which
         * keeps exactly one signal per key — was harmless. `AuraSignal.fingerprint` is now
         * `"$epochSecond|$level|$lengthBucket|$source"`: an epoch second rounded to a 15-minute
         * bucket plus two small enums. A burst of identical `HIGH`/`LONG` samples inside one
         * quarter-hour — which is exactly what a sustained escalation looks like — now shares one
         * fingerprint, and a plain set union would collapse that burst to a single sample. Every
         * shipping [SustainCondition] requires at least 2 qualifying samples, so a collapsed burst
         * means the rule can never fire, silently, for exactly the input it exists to catch.
         *
         * The fix: track how many times each fingerprint occurs on each side, keep the *larger*
         * of the two counts per fingerprint (removing the recent/new overlap exactly as
         * `associateBy` did, since a signal ingested twice — once as "recent", once as "new" on
         * the pass that first saw it — must not be double-counted), and re-expand to that count.
         * A burst of N identical samples stays N; the recent/new overlap still collapses to 1.
         *
         * Ported from `app-host/ios/AuraHost/Core/Rules/RuleEvaluator.swift`'s `mergedPool` after
         * the same defect was found and fixed there first — this file's fixtures went through the
         * raw constructor rather than `AuraSignal.quantise(...)`, so their timestamps were never
         * rounded and the collision never showed up in `RuleEvaluatorTest`.
         */
        internal fun mergedPool(recent: List<AuraSignal>, new: List<AuraSignal>): List<AuraSignal> {
            fun multiplicities(signals: List<AuraSignal>): Map<String, Pair<AuraSignal, Int>> {
                val tally = LinkedHashMap<String, Pair<AuraSignal, Int>>()
                for (signal in signals) {
                    val (existingSignal, existingCount) = tally[signal.fingerprint] ?: (signal to 0)
                    tally[signal.fingerprint] = existingSignal to (existingCount + 1)
                }
                return tally
            }

            val merged = LinkedHashMap<String, Pair<AuraSignal, Int>>(multiplicities(recent))
            for ((fingerprint, entry) in multiplicities(new)) {
                val (signal, count) = entry
                val existingCount = merged[fingerprint]?.second ?: 0
                merged[fingerprint] = signal to maxOf(existingCount, count)
            }

            return merged.values
                .flatMap { (signal, count) -> List(count) { signal } }
                .sortedBy { it.timestamp }
        }
    }
}

/**
 * Deterministic test double: returns whatever it was told to return, and records what it was
 * asked. Lets the intervention coordinator in `:app` be tested independently of evaluation logic
 * — which matters because the coordinator is the piece that cannot be tested here at all.
 */
class StubRuleEvaluator(var stubbedDecisions: List<RuleDecision> = emptyList()) : RuleEvaluating {

    val receivedSignals: MutableList<List<AuraSignal>> = mutableListOf()
    val receivedContexts: MutableList<RuleEvaluationContext> = mutableListOf()

    override fun evaluate(
        rules: List<Rule>,
        newSignals: List<AuraSignal>,
        context: RuleEvaluationContext,
    ): List<RuleDecision> {
        receivedSignals.add(newSignals)
        receivedContexts.add(context)
        return stubbedDecisions
    }
}
