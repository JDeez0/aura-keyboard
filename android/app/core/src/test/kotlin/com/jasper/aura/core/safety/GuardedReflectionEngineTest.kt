package com.jasper.aura.core.safety

import com.jasper.aura.core.reflection.ReflectionContext
import com.jasper.aura.core.reflection.ReflectionEngine
import com.jasper.aura.core.reflection.ReflectionEngineKind
import com.jasper.aura.core.reflection.ReflectionHistorySummary
import com.jasper.aura.core.reflection.ReflectionMessage
import com.jasper.aura.core.rules.InterventionOutcome
import com.jasper.aura.core.rules.Rule
import com.jasper.aura.core.rules.Trigger
import com.jasper.aura.core.shield.ShieldReleasing
import com.jasper.aura.core.signal.EscalationLevel
import com.jasper.aura.core.signal.LengthBucket
import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.core.signal.SignalDigest
import com.jasper.aura.core.signal.SignalSource
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertTrue

/**
 * G1–G4 for the Android bot port. Mirrors iOS's `SafetyTests.testNoModelIsInvokedOnAMatch` and
 * `testTheEngineIsInvokedNormallyWhenThereIsNoMatch` — the tests that exist specifically because
 * the iOS interlock was once fully built, fully tested, and never wired into the live call path.
 * These pin the wiring itself, not just the interlock's own logic (that is
 * `CrisisLexiconTest`/`SuppressionGatesTest`'s job).
 */
class GuardedReflectionEngineTest {

    /** Records every call so a test can assert the composer was never reached. */
    private class SpyReflectionEngine : ReflectionEngine {
        override val kind = ReflectionEngineKind.SCRIPTED
        override val displayName = "Spy"
        override val isReady = true

        var replyCallCount = 0
            private set

        override fun opening(context: ReflectionContext): ReflectionMessage =
            ReflectionMessage(speaker = ReflectionMessage.Speaker.AURA, text = UserAuthoredText("opening"), at = context.now)

        override fun reply(
            message: UserAuthoredText,
            context: ReflectionContext,
            transcript: List<ReflectionMessage>,
        ): ReflectionMessage {
            replyCallCount += 1
            return ReflectionMessage(speaker = ReflectionMessage.Speaker.AURA, text = UserAuthoredText("reply"), at = context.now)
        }

        override fun suggestedReplies(context: ReflectionContext, transcript: List<ReflectionMessage>) = emptyList<UserAuthoredText>()
    }

    private class RecordingShieldReleasing : ShieldReleasing {
        var releaseCallCount = 0
            private set

        override fun releaseAllShields() {
            releaseCallCount += 1
        }
    }

    private val t0: Instant = Instant.parse("2026-07-26T22:30:00Z")

    private fun reflectionContext() = ReflectionContext(
        rule = Rule(
            id = RuleId.unsafe("test-rule"),
            name = UserAuthoredText("Heated messages"),
            trigger = Trigger(userDescription = UserAuthoredText("when I'm arguing")),
            createdAt = t0,
            updatedAt = t0,
        ),
        digest = SignalDigest(EscalationLevel.HIGH, 2, LengthBucket.LONG, SignalSource.FIXTURE, hourOfDay = 22),
        outcome = InterventionOutcome.LockoutApplied(durationSeconds = 900, itemCount = 1),
        history = ReflectionHistorySummary.NONE,
        now = t0,
    )

    /** Bundles a freshly-wired [GuardedReflectionEngine] with its collaborators for assertions. */
    private data class Wiring(
        val guarded: GuardedReflectionEngine,
        val engine: SpyReflectionEngine,
        val shields: RecordingShieldReleasing,
        val counter: InMemoryCrisisCounter,
    )

    private fun guardedEngine(
        engine: SpyReflectionEngine = SpyReflectionEngine(),
        shields: RecordingShieldReleasing = RecordingShieldReleasing(),
        counter: InMemoryCrisisCounter = InMemoryCrisisCounter(),
    ) = Wiring(GuardedReflectionEngine(engine, CrisisInterlock(), shields, counter), engine, shields, counter)

    /**
     * The load-bearing test. `GuardedReflectionEngine` must not reach the engine on a match —
     * not "must discard the engine's answer", must not *call* it. A model that has seen the
     * input has already had the chance to improvise.
     */
    @Test
    fun noComposerIsInvokedOnACrisisMatch() {
        val (guarded, engine, shields, counter) = guardedEngine()

        val response = guarded.reply(
            UserAuthoredText("i keep thinking about killing myself"),
            reflectionContext(),
            emptyList(),
        )

        assertEquals(GuardedReflectionEngine.Response.Refusal, response)
        assertEquals(0, engine.replyCallCount, "the composer was invoked on a crisis match")
        assertEquals(1, shields.releaseCallCount, "shields must release unconditionally on a match")
        assertEquals(1, counter.count, "the crisis counter must increment exactly once on a match")
    }

    @Test
    fun theComposerRunsNormallyWhenThereIsNoMatch() {
        val (guarded, engine, shields, counter) = guardedEngine()

        val response = guarded.reply(
            UserAuthoredText("I want to change this rule to twenty minutes"),
            reflectionContext(),
            emptyList(),
        )

        assertIs<GuardedReflectionEngine.Response.Message>(response)
        assertEquals(1, engine.replyCallCount)
        assertEquals(0, shields.releaseCallCount, "an ordinary reply must not touch the shields")
        assertEquals(0, counter.count)
    }

    @Test
    fun shieldsReleaseBeforeTheCounterIncrementsOnAMatch() {
        // Order matters: G3 (release) must happen before G4 (count) on every match, not just
        // "both happen." A crash between the two must leave the user unblocked, never blocked.
        val order = mutableListOf<String>()
        val shields = object : ShieldReleasing {
            override fun releaseAllShields() { order.add("shields") }
        }
        val counter = object : CrisisEventCounting {
            override fun recordCrisisEncounter() { order.add("counter") }
        }
        val guarded = GuardedReflectionEngine(SpyReflectionEngine(), CrisisInterlock(), shields, counter)

        guarded.reply(UserAuthoredText("i want to kill myself"), reflectionContext(), emptyList())

        assertEquals(listOf("shields", "counter"), order)
    }

    @Test
    fun anOrdinaryMessageNeverTouchesTheInterlocksSideEffects() {
        val (guarded, _, shields, counter) = guardedEngine()
        guarded.reply(UserAuthoredText("just annoyed about the dishes again"), reflectionContext(), emptyList())
        assertFalse(shields.releaseCallCount > 0)
        assertEquals(0, counter.count)
    }
}
