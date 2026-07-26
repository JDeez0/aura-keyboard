package com.jasper.aura.core.rules

import com.jasper.aura.core.shield.AppSelection
import com.jasper.aura.core.shield.ShieldConfig
import com.jasper.aura.core.signal.AuraSignal
import com.jasper.aura.core.signal.EscalationLevel
import com.jasper.aura.core.signal.LengthBucket
import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.core.signal.SignalSource
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Duration
import java.time.Instant
import java.time.ZoneId
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class RuleEvaluatorTest {

    private val evaluator = RuleEvaluator()
    private val utc = ZoneId.of("UTC")
    private val t0: Instant = Instant.parse("2026-07-26T22:30:00Z")

    private fun rule(
        id: String = "test-rule",
        enabled: Boolean = true,
        sensitivity: Sensitivity = Sensitivity.BALANCED,
        minimumLength: LengthBucket = LengthBucket.MEDIUM,
        sustain: SustainCondition = SustainCondition(1, Duration.ofSeconds(30)),
        cooldown: Duration = Duration.ofMinutes(15),
        activeHours: TimeWindow? = null,
    ) = Rule(
        id = RuleId.unsafe(id),
        name = UserAuthoredText("test"),
        isEnabled = enabled,
        trigger = Trigger(
            userDescription = UserAuthoredText("test"),
            sensitivity = sensitivity,
            minimumLength = minimumLength,
            sustain = sustain,
            cooldown = cooldown,
            activeHours = activeHours,
        ),
        shield = ShieldConfig(apps = AppSelection(setOf("com.example.app"))),
        createdAt = t0,
        updatedAt = t0,
    )

    private fun signal(
        at: Instant = t0,
        level: EscalationLevel = EscalationLevel.HIGH,
        length: LengthBucket = LengthBucket.LONG,
    ) = AuraSignal(at, level, length, SignalSource.FIXTURE)

    private fun context(
        now: Instant = t0,
        recent: List<AuraSignal> = emptyList(),
        lastFired: Map<RuleId, Instant> = emptyMap(),
        active: Set<RuleId> = emptySet(),
        snoozed: Map<RuleId, Instant> = emptyMap(),
        pauseUntil: Instant? = null,
    ) = RuleEvaluationContext(now, utc, recent, lastFired, active, snoozed, pauseUntil)

    private fun firstReason(decisions: List<RuleDecision>) =
        (decisions.single() as RuleDecision.Suppressed).reason

    @Test
    fun emptySignalBatchProducesNoDecisions() {
        assertTrue(evaluator.evaluate(listOf(rule()), emptyList(), context()).isEmpty())
    }

    @Test
    fun aQualifyingSignalFires() {
        val decisions = evaluator.evaluate(listOf(rule()), listOf(signal()), context())
        val firing = decisions.single().firingOrNull
        assertNotNull(firing)
        assertEquals(EscalationLevel.HIGH, firing.digest.peakLevel)
        assertEquals(1, firing.digest.sampleCount)
        assertEquals(22, firing.digest.hourOfDay)
        assertEquals(t0, firing.firedAt)
    }

    // --- Precedence, outermost first ---------------------------------------------------

    @Test
    fun disabledRuleIsTheOutermostReason() {
        val decisions = evaluator.evaluate(
            listOf(rule(enabled = false)),
            listOf(signal()),
            context(pauseUntil = t0.plusSeconds(600)),
        )
        assertEquals(RuleSuppressionReason.RULE_DISABLED, firstReason(decisions))
    }

    @Test
    fun globalPauseBeatsSnooze() {
        val r = rule()
        val decisions = evaluator.evaluate(
            listOf(r),
            listOf(signal()),
            context(pauseUntil = t0.plusSeconds(600), snoozed = mapOf(r.id to t0.plusSeconds(600))),
        )
        assertEquals(RuleSuppressionReason.GLOBALLY_PAUSED, firstReason(decisions))
    }

    @Test
    fun snoozeBeatsAlreadyActive() {
        val r = rule()
        val decisions = evaluator.evaluate(
            listOf(r),
            listOf(signal()),
            context(snoozed = mapOf(r.id to t0.plusSeconds(600)), active = setOf(r.id)),
        )
        assertEquals(RuleSuppressionReason.SNOOZED, firstReason(decisions))
    }

    @Test
    fun aRuleCannotFireOnTopOfItself() {
        val r = rule()
        val decisions = evaluator.evaluate(listOf(r), listOf(signal()), context(active = setOf(r.id)))
        assertEquals(RuleSuppressionReason.ALREADY_ACTIVE, firstReason(decisions))
    }

    @Test
    fun cooldownSuppresses() {
        val r = rule(cooldown = Duration.ofMinutes(15))
        val decisions = evaluator.evaluate(
            listOf(r),
            listOf(signal()),
            context(lastFired = mapOf(r.id to t0.minus(Duration.ofMinutes(5)))),
        )
        assertEquals(RuleSuppressionReason.WITHIN_COOLDOWN, firstReason(decisions))
    }

    @Test
    fun cooldownExpiryIsInclusive() {
        val r = rule(cooldown = Duration.ofMinutes(15))
        val decisions = evaluator.evaluate(
            listOf(r),
            listOf(signal()),
            context(lastFired = mapOf(r.id to t0.minus(Duration.ofMinutes(15)))),
        )
        assertNotNull(decisions.single().firingOrNull)
    }

    @Test
    fun activeHoursAreAnchoredOnTheSignalNotOnNow() {
        // Late-night window 22:00–04:00. The signal is at 22:30; `now` is next midday because
        // the host re-evaluated after the IME was killed. The burst must still count.
        val r = rule(activeHours = TimeWindow.lateNight)
        val decisions = evaluator.evaluate(
            listOf(r),
            listOf(signal(at = t0)),
            context(now = t0.plus(Duration.ofHours(14))),
        )
        assertNotNull(decisions.single().firingOrNull)
    }

    @Test
    fun outsideActiveHoursSuppresses() {
        val r = rule(activeHours = TimeWindow.of(9 * 60, 17 * 60))
        val decisions = evaluator.evaluate(listOf(r), listOf(signal()), context())
        assertEquals(RuleSuppressionReason.OUTSIDE_ACTIVE_HOURS, firstReason(decisions))
    }

    @Test
    fun wrappingWindowHandlesMidnight() {
        val window = TimeWindow.lateNight
        assertTrue(window.contains(Instant.parse("2026-07-26T23:00:00Z"), utc))
        assertTrue(window.contains(Instant.parse("2026-07-26T02:00:00Z"), utc))
        assertTrue(!window.contains(Instant.parse("2026-07-26T12:00:00Z"), utc))
    }

    @Test
    fun emptyWindowMeansAlways() {
        val window = TimeWindow.of(600, 600)
        assertTrue(window.contains(Instant.parse("2026-07-26T03:00:00Z"), utc))
    }

    // --- Evidence gates ----------------------------------------------------------------

    @Test
    fun shortMessagesAreIgnored() {
        val decisions = evaluator.evaluate(
            listOf(rule(minimumLength = LengthBucket.LONG)),
            listOf(signal(length = LengthBucket.MEDIUM)),
            context(),
        )
        assertEquals(RuleSuppressionReason.MESSAGE_TOO_SHORT, firstReason(decisions))
    }

    @Test
    fun belowThresholdSuppresses() {
        val decisions = evaluator.evaluate(
            listOf(rule(sensitivity = Sensitivity.GENTLE)),
            listOf(signal(level = EscalationLevel.ELEVATED)),
            context(),
        )
        assertEquals(RuleSuppressionReason.BELOW_THRESHOLD, firstReason(decisions))
    }

    @Test
    fun sensitivityChangesWhichLevelsQualify() {
        val watchful = signal(level = EscalationLevel.WATCHFUL)
        assertNull(
            evaluator.evaluate(listOf(rule(sensitivity = Sensitivity.BALANCED)), listOf(watchful), context())
                .single().firingOrNull,
        )
        assertNotNull(
            evaluator.evaluate(listOf(rule(sensitivity = Sensitivity.STRICT)), listOf(watchful), context())
                .single().firingOrNull,
        )
    }

    @Test
    fun sustainRequiresEnoughSamplesInsideTheWindow() {
        val r = rule(sustain = SustainCondition(2, Duration.ofSeconds(30)))
        val single = evaluator.evaluate(listOf(r), listOf(signal()), context())
        assertEquals(RuleSuppressionReason.NOT_SUSTAINED, firstReason(single))

        val earlier = signal(at = t0.minusSeconds(10))
        val sustained = evaluator.evaluate(listOf(r), listOf(signal()), context(recent = listOf(earlier)))
        assertNotNull(sustained.single().firingOrNull)
        assertEquals(2, sustained.single().firingOrNull?.digest?.sampleCount)
    }

    @Test
    fun samplesOutsideTheSustainWindowDoNotCount() {
        val r = rule(sustain = SustainCondition(2, Duration.ofSeconds(30)))
        val tooOld = signal(at = t0.minusSeconds(60))
        val decisions = evaluator.evaluate(listOf(r), listOf(signal()), context(recent = listOf(tooOld)))
        assertEquals(RuleSuppressionReason.NOT_SUSTAINED, firstReason(decisions))
    }

    @Test
    fun anAlreadyHandledBurstDoesNotRefire() {
        // The same signal arrives again on a later pass with nothing new. Re-reading the IME's
        // rolling buffer must not re-fire.
        val old = signal(at = t0.minusSeconds(5))
        val decisions = evaluator.evaluate(
            listOf(rule()),
            listOf(old),
            context(recent = listOf(old)),
        )
        // The fingerprint is identical, so `fresh` still contains it: this pass genuinely has new
        // evidence. The interesting case is the one below.
        assertNotNull(decisions.single().firingOrNull)

        val stale = evaluator.evaluate(
            listOf(rule(sustain = SustainCondition(1, Duration.ofSeconds(30)))),
            listOf(signal(at = t0, level = EscalationLevel.CALM)),
            context(recent = listOf(signal(at = t0.minusSeconds(5)))),
        )
        assertEquals(RuleSuppressionReason.NO_FRESH_EVIDENCE, firstReason(stale))
    }

    @Test
    fun aBurstOfSamplesSharingOneFingerprintCountsEveryOccurrence() {
        // Was `duplicateFingerprintsAreCollapsed`, asserting sampleCount == 1 for this exact
        // input. That was RuleEvaluator.evaluate's own bug, not a real invariant: fingerprint is
        // now a 15-minute-rounded timestamp plus two small enums (AuraSignal.fingerprint), so
        // three genuinely separate samples inside one quarter-hour legitimately share one
        // fingerprint -- and a burst like that is exactly what a sustained escalation looks like.
        // The old associateBy-based pool treated the burst as a single sample, so
        // SustainCondition (which every shipping rule uses, minimum 2 samples) could never be
        // satisfied by real traffic. See RuleEvaluator.mergedPool's doc comment for the fix and
        // aRecentSignalRepeatedAsNewIsNotDoubleCounted below for the collapse case that is
        // supposed to happen.
        val s = signal()
        val decisions = evaluator.evaluate(listOf(rule()), listOf(s, s, s), context(recent = listOf(s)))
        assertEquals(3, decisions.single().firingOrNull?.digest?.sampleCount)
    }

    @Test
    fun aRecentSignalRepeatedAsNewIsNotDoubleCounted() {
        // The overlap RuleEvaluator.mergedPool exists to still collapse: a signal already in
        // `recent` (ingested on an earlier pass) that reappears verbatim in `newSignals` (e.g. the
        // host re-ingests before advancing its watermark) must count once, not twice -- unlike a
        // genuine burst, which is two or more DISTINCT samples that happen to round to the same
        // fingerprint.
        val s = signal()
        val decisions = evaluator.evaluate(listOf(rule()), listOf(s), context(recent = listOf(s)))
        assertEquals(1, decisions.single().firingOrNull?.digest?.sampleCount)
    }

    // --- At most one rule per pass -----------------------------------------------------

    @Test
    fun onlyOneRuleActsPerPass() {
        val decisions = evaluator.evaluate(
            listOf(rule(id = "rule-a"), rule(id = "rule-b"), rule(id = "rule-c")),
            listOf(signal()),
            context(),
        )
        assertEquals(1, decisions.count { it is RuleDecision.Fires })
        assertEquals(RuleId.unsafe("rule-a"), decisions.first().firingOrNull?.rule?.id)
        assertEquals(
            listOf(RuleSuppressionReason.SUPERSEDED_BY_ANOTHER_RULE, RuleSuppressionReason.SUPERSEDED_BY_ANOTHER_RULE),
            decisions.drop(1).map { (it as RuleDecision.Suppressed).reason },
        )
    }

    @Test
    fun peakIsTheHighestLevelAndThenTheLatest() {
        val decisions = evaluator.evaluate(
            listOf(rule(sustain = SustainCondition(1, Duration.ofSeconds(30)))),
            listOf(
                signal(at = t0.minusSeconds(20), level = EscalationLevel.ELEVATED, length = LengthBucket.MEDIUM),
                signal(at = t0.minusSeconds(10), level = EscalationLevel.HIGH, length = LengthBucket.LONG),
                signal(at = t0, level = EscalationLevel.ELEVATED, length = LengthBucket.MEDIUM),
            ),
            context(),
        )
        val digest = decisions.single().firingOrNull?.digest
        assertEquals(EscalationLevel.HIGH, digest?.peakLevel)
        assertEquals(LengthBucket.LONG, digest?.lengthBucketAtPeak)
    }
}

class SensitivityBandTest {

    /**
     * The band edges in [EscalationLevel.of] must be exactly the [Sensitivity] thresholds. If
     * someone retunes a sensitivity and forgets the quantiser, every rule silently changes
     * meaning — the enum would keep compiling and the tests above would keep passing.
     */
    @Test
    fun bandEdgesMatchSensitivityThresholds() {
        for (sensitivity in Sensitivity.entries) {
            assertEquals(
                sensitivity.minimumLevel,
                EscalationLevel.of(sensitivity.probabilityThreshold),
                "${sensitivity.name}: a probability exactly at its threshold must quantise to its own band",
            )
            assertTrue(
                EscalationLevel.of(sensitivity.probabilityThreshold - 0.0001).ordinal <
                    sensitivity.minimumLevel.ordinal,
                "${sensitivity.name}: just below the threshold must fall into a lower band",
            )
        }
    }

    @Test
    fun everySensitivityMapsToADistinctBand() {
        assertEquals(
            Sensitivity.entries.size,
            Sensitivity.entries.map { it.minimumLevel }.toSet().size,
        )
    }

    @Test
    fun nonFiniteProbabilityIsCalm() {
        assertEquals(EscalationLevel.CALM, EscalationLevel.of(Double.NaN))
        assertEquals(EscalationLevel.CALM, EscalationLevel.of(0.0))
    }
}
