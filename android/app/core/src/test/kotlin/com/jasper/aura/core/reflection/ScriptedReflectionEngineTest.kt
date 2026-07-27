package com.jasper.aura.core.reflection

import com.jasper.aura.core.rules.InterventionOutcome
import com.jasper.aura.core.rules.Rule
import com.jasper.aura.core.rules.Sensitivity
import com.jasper.aura.core.rules.Trigger
import com.jasper.aura.core.shield.AppSelection
import com.jasper.aura.core.shield.ShieldConfig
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
import kotlin.test.assertTrue

/**
 * Port of the opening-message and intent-classification coverage in iOS's
 * `ScriptedReflectionEngineTests` — same template strings, same keyword lists, same determinism
 * contract: two calls with the same inputs produce the same output.
 */
class ScriptedReflectionEngineTest {

    private val engine = ScriptedReflectionEngine()
    private val t0: Instant = Instant.parse("2026-07-26T22:30:00Z")

    private fun rule(
        name: String = "Long, heated messages",
        trigger: String = "when I'm arguing with my brother",
        sensitivity: Sensitivity = Sensitivity.BALANCED,
        botMessage: String = Rule.DEFAULT_BOT_MESSAGE,
        itemCount: Int = 1,
    ) = Rule(
        id = RuleId.unsafe("test-rule"),
        name = UserAuthoredText(name),
        trigger = Trigger(userDescription = UserAuthoredText(trigger), sensitivity = sensitivity),
        shield = ShieldConfig(apps = AppSelection((1..itemCount).map { "com.example.app$it" }.toSet())),
        botMessage = UserAuthoredText(botMessage),
        createdAt = t0,
        updatedAt = t0,
    )

    private fun digest(
        peakLevel: EscalationLevel = EscalationLevel.HIGH,
        sampleCount: Int = 3,
        lengthBucketAtPeak: LengthBucket = LengthBucket.LONG,
    ) = SignalDigest(peakLevel, sampleCount, lengthBucketAtPeak, SignalSource.FIXTURE, hourOfDay = 22)

    private fun context(
        rule: Rule = rule(),
        digest: SignalDigest = digest(),
        outcome: InterventionOutcome = InterventionOutcome.LockoutApplied(durationSeconds = 900, itemCount = 1),
        history: ReflectionHistorySummary = ReflectionHistorySummary.NONE,
        now: Instant = t0,
    ) = ReflectionContext(rule, digest, outcome, history, now)

    // --- Opening: the lead line ------------------------------------------------------------

    @Test
    fun openingForAFirstEntryNamesTheRuleAndTrigger() {
        val message = engine.opening(context(history = ReflectionHistorySummary(entriesForThisRule = 0)))
        val lead = message.text.raw.substringBefore("\n\n")
        assertEquals(
            "This is “Long, heated messages” — the rule you set up for: when I'm arguing with my brother.",
            lead,
        )
    }

    @Test
    fun openingWithinSixHoursOfTheLastEntrySaysTwiceToday() {
        val history = ReflectionHistorySummary(
            entriesForThisRule = 1,
            lastEntryForThisRuleAt = t0.minusSeconds(60 * 60),
        )
        val lead = engine.opening(context(history = history)).text.raw.substringBefore("\n\n")
        assertEquals(
            "“Long, heated messages” again — that's twice today. Same thing you described: " +
                "when I'm arguing with my brother.",
            lead,
        )
    }

    @Test
    fun openingMoreThanSixHoursAfterTheLastEntryUsesSteppedInWording() {
        val history = ReflectionHistorySummary(
            entriesForThisRule = 1,
            lastEntryForThisRuleAt = t0.minusSeconds(60 * 60 * 7),
        )
        val lead = engine.opening(context(history = history)).text.raw.substringBefore("\n\n")
        assertEquals(
            "“Long, heated messages” stepped in. That's the one you set up for: " +
                "when I'm arguing with my brother.",
            lead,
        )
    }

    // --- Opening: the user's own message is verbatim ---------------------------------------

    @Test
    fun openingCarriesTheRulesBotMessageVerbatim() {
        val message = engine.opening(context(rule = rule(botMessage = "Not right now. Not like this.")))
        val lines = message.text.raw.split("\n\n")
        assertEquals("Not right now. Not like this.", lines[1])
    }

    // --- Opening: the outcome line ----------------------------------------------------------

    @Test
    fun outcomeLineForASingleAppLockout() {
        val outcome = InterventionOutcome.LockoutApplied(durationSeconds = 900, itemCount = 1)
        val line = engine.opening(context(outcome = outcome)).text.raw.split("\n\n")[2]
        assertEquals(
            "So the app you picked are on hold for 15 min. " +
                "You can end it from here whenever you want — Aura won't argue.",
            line,
        )
    }

    @Test
    fun outcomeLineForAMultiAppLockoutUsesPluralAndFormatsTheDuration() {
        val outcome = InterventionOutcome.LockoutApplied(durationSeconds = 3600, itemCount = 3)
        val line = engine.opening(context(outcome = outcome)).text.raw.split("\n\n")[2]
        assertEquals(
            "So the 3 apps you picked are on hold for 1 hr. " +
                "You can end it from here whenever you want — Aura won't argue.",
            line,
        )
    }

    @Test
    fun outcomeLineForANudgeUsesTheDegradeReasonsUserFacingText() {
        val outcome = InterventionOutcome.NudgeOnly(InterventionOutcome.DegradeReason.NO_APPS_SELECTED)
        val line = engine.opening(context(outcome = outcome)).text.raw.split("\n\n")[2]
        assertEquals(InterventionOutcome.DegradeReason.NO_APPS_SELECTED.userFacingText, line)
    }

    @Test
    fun outcomeLineForEndedEarlyRoundsDownToWholeMinutesAndFloorsAtOne() {
        val short = InterventionOutcome.EndedEarly(afterSeconds = 45)
        assertEquals(
            "You ended it after 1 minute. That's yours to decide.",
            engine.opening(context(outcome = short)).text.raw.split("\n\n")[2],
        )

        val longer = InterventionOutcome.EndedEarly(afterSeconds = 125)
        assertEquals(
            "You ended it after 2 minutes. That's yours to decide.",
            engine.opening(context(outcome = longer)).text.raw.split("\n\n")[2],
        )
    }

    // --- Opening: exactly one question -------------------------------------------------------

    @Test
    fun openingQuestionCyclesDeterministicallyByTotalEntries() {
        val q0 = engine.opening(context(history = ReflectionHistorySummary(totalEntries = 0)))
            .text.raw.split("\n\n").last()
        val q5 = engine.opening(context(history = ReflectionHistorySummary(totalEntries = 5)))
            .text.raw.split("\n\n").last()
        assertEquals(q0, q5, "5 questions in the pool — index 0 and index 5 must land on the same one")
        assertEquals("What were you trying to say?", q0)
    }

    @Test
    fun reopeningWithIdenticalContextProducesIdenticalText() {
        // Content is deterministic; `id` is not (and should not be) — each message gets its own
        // identifier, matching iOS's `ReflectionMessage(id: UUID = UUID(), ...)`.
        val ctx = context()
        assertEquals(engine.opening(ctx).text.raw, engine.opening(ctx).text.raw)
    }

    // --- Intent classification ---------------------------------------------------------------

    @Test
    fun classifiesMisfireCues() {
        assertEquals(ScriptedReflectionEngine.Intent.MISFIRE, classify("that was wrong, I wasn't angry"))
        assertEquals(ScriptedReflectionEngine.Intent.MISFIRE, classify("total misfire on this one"))
    }

    @Test
    fun classifiesWantsOutCues() {
        assertEquals(ScriptedReflectionEngine.Intent.WANTS_OUT, classify("can you unlock it"))
        assertEquals(ScriptedReflectionEngine.Intent.WANTS_OUT, classify("I need that app now"))
    }

    @Test
    fun classifiesAsksWhyCues() {
        assertEquals(ScriptedReflectionEngine.Intent.ASKS_WHY, classify("why did this happen"))
        assertEquals(ScriptedReflectionEngine.Intent.ASKS_WHY, classify("how come it fired"))
    }

    @Test
    fun classifiesAgreesCues() {
        assertEquals(ScriptedReflectionEngine.Intent.AGREES, classify("yeah fair, thanks"))
        assertEquals(ScriptedReflectionEngine.Intent.AGREES, classify("you're right"))
    }

    @Test
    fun classifiesVentingByLength() {
        val long = "I have so much to say about this and it is going to take more than a few words"
        assertTrue(long.length >= 60)
        assertEquals(ScriptedReflectionEngine.Intent.VENTING, classify(long))
    }

    @Test
    fun classifiesShortUncuedTextAsUnclear() {
        assertEquals(ScriptedReflectionEngine.Intent.UNCLEAR, classify("ok"))
    }

    @Test
    fun cueMatchingTakesPrecedenceOverLength() {
        // Long, but opens with a misfire cue — the cue must win over the length fallback.
        val longMisfire = "wrong, I really was not angry at all, just tired and worn down honestly"
        assertTrue(longMisfire.length >= 60)
        assertEquals(ScriptedReflectionEngine.Intent.MISFIRE, classify(longMisfire))
    }

    private fun classify(text: String) =
        ScriptedReflectionEngine.Intent.classify(UserAuthoredText(text))

    // --- Replies ------------------------------------------------------------------------------

    @Test
    fun misfireReplyNamesTheRuleAndPointsAtSensitivity() {
        val reply = engine.reply(UserAuthoredText("that was wrong"), context(), emptyList())
        assertEquals(
            "Then it got this one wrong, and that's worth knowing. " +
                "Tap “Aura got this wrong” at the top and it'll be counted. " +
                "If “Long, heated messages” keeps firing when it shouldn't, " +
                "turn its sensitivity down in Rules — you set the bar, not Aura.",
            reply.text.raw,
        )
        assertEquals(ReflectionMessage.Speaker.AURA, reply.speaker)
    }

    @Test
    fun wantsOutReplyDiffersBetweenALockoutAndANudge() {
        val lockoutReply = engine.reply(
            UserAuthoredText("let me in"),
            context(outcome = InterventionOutcome.LockoutApplied(900, 1)),
            emptyList(),
        )
        assertTrue(lockoutReply.text.raw.contains("End lockout now"))

        val nudgeReply = engine.reply(
            UserAuthoredText("let me in"),
            context(outcome = InterventionOutcome.NudgeOnly(InterventionOutcome.DegradeReason.NO_APPS_SELECTED)),
            emptyList(),
        )
        assertEquals(
            "Nothing's locked — Aura only nudged. You're free to carry on whenever you want.",
            nudgeReply.text.raw,
        )
    }

    @Test
    fun whyReplyNamesTheSensitivityBandAndSampleCountButNoRawScore() {
        val reply = engine.reply(
            UserAuthoredText("why did this fire"),
            context(rule = rule(sensitivity = Sensitivity.STRICT), digest = digest(sampleCount = 2)),
            emptyList(),
        )
        assertTrue(reply.text.raw.contains("“Watchful”"))
        assertTrue(reply.text.raw.contains("2 checks in a row"))
        assertTrue(reply.text.raw.contains("above the highest bar (Gentle)"))
        // The load-bearing negative assertion: no digit that looks like a probability score.
        assertFalse(Regex("""0\.\d\d""").containsMatchIn(reply.text.raw))
    }

    @Test
    fun replySelectionIsDeterministicAcrossIdenticalTranscripts() {
        val transcript = listOf(
            ReflectionMessage(speaker = ReflectionMessage.Speaker.USER, text = UserAuthoredText("ok"), at = t0),
        )
        val first = engine.reply(UserAuthoredText("thanks, that helps"), context(), transcript)
        val second = engine.reply(UserAuthoredText("thanks, that helps"), context(), transcript)
        assertEquals(first.text.raw, second.text.raw)
    }

    // --- Suggested replies ---------------------------------------------------------------------

    @Test
    fun suggestedRepliesOfferAnEscapeChipOnlyWhenAShieldIsActive() {
        val shielded = engine.suggestedReplies(
            context(outcome = InterventionOutcome.LockoutApplied(900, 1)),
            emptyList(),
        )
        assertTrue(shielded.any { it.raw == "I need that app now" })

        val nudged = engine.suggestedReplies(
            context(outcome = InterventionOutcome.NudgeOnly(InterventionOutcome.DegradeReason.NO_APPS_SELECTED)),
            emptyList(),
        )
        assertFalse(nudged.any { it.raw == "I need that app now" })
    }

    @Test
    fun suggestedRepliesChangeOnceTheUserHasSpoken() {
        val transcript = listOf(
            ReflectionMessage(speaker = ReflectionMessage.Speaker.USER, text = UserAuthoredText("ok"), at = t0),
        )
        val chips = engine.suggestedReplies(context(), transcript)
        assertEquals(listOf("That helps", "You got this one wrong", "I'm still annoyed"), chips.map { it.raw })
    }
}
