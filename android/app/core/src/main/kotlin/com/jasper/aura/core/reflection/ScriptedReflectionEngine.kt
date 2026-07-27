package com.jasper.aura.core.reflection

import com.jasper.aura.core.rules.InterventionOutcome
import com.jasper.aura.core.shield.LockoutDuration
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Duration
import kotlin.math.abs

/**
 * The Phase-1 conversation. Templated, deterministic, on-device by definition, and complete — it
 * is not a placeholder waiting for a generative model.
 *
 * Direct port of `app-host/ios/AuraHost/Core/Reflection/ScriptedReflectionEngine.swift`. The
 * template strings and the intent-classification keyword lists are copied verbatim — they are
 * claims-language-reviewed copy (`docs/claims-language.md`), not something to rewrite freely, and
 * this is the same bot on both platforms by design: `docs/android/feasibility.md` §2.2 reaches
 * the same "deterministic composer, not a generative model" conclusion as iOS did, independently
 * and for Android-specific reasons (Gemini Nano is beta, flagship-only, quota-limited,
 * foreground-only). One conversation, ported faithfully, is what keeps that promise true.
 *
 * Design constraints it works under, unchanged from iOS:
 *
 *  * **The user's own words lead.** `rule.botMessage` is emitted verbatim as the first thing Aura
 *    says. Aura's own copy is scaffolding around the user's sentence, never a replacement for it.
 *  * **Claims language.** Every string here is checked against `docs/claims-language.md`. Green
 *    only: notice / pause / breathe / reflect / you set this up. Nothing that diagnoses, names a
 *    condition, implies treatment, or describes a psychological state. Aura describes *typing
 *    behaviour and the user's own configuration*, never the user.
 *  * **Determinism.** Selection is indexed off counts, not randomness, so tests can assert on
 *    exact strings and a user re-opening a reflection sees the same conversation they left.
 *  * **It admits when it is wrong.** The classifier's measured neutral false-positive rate is
 *    28.6% (`classifier/README.md`), so "Aura got this wrong" is a first-class branch.
 *
 * There is no bare call path from a coordinator to this class's [reply]. See
 * `com.jasper.aura.core.safety.GuardedReflectionEngine` — that wrapper, not this class, is what a
 * future coordinator must call.
 */
class ScriptedReflectionEngine : ReflectionEngine {

    override val kind: ReflectionEngineKind = ReflectionEngineKind.SCRIPTED
    override val displayName: String = "Aura (built-in)"
    override val isReady: Boolean = true

    // MARK: Opening

    override fun opening(context: ReflectionContext): ReflectionMessage {
        val parts = listOf(
            openingLead(context),
            context.rule.botMessage.raw,
            outcomeLine(context),
            openingQuestion(context),
        )
        return ReflectionMessage(
            speaker = ReflectionMessage.Speaker.AURA,
            text = UserAuthoredText(parts.joinToString("\n\n")),
            at = context.now,
        )
    }

    private fun openingLead(context: ReflectionContext): String {
        val ruleName = context.rule.name.raw
        val trigger = context.rule.trigger.userDescription.raw
        val lastAt = context.history.lastEntryForThisRuleAt

        return when {
            context.history.entriesForThisRule == 0 ->
                "This is “$ruleName” — the rule you set up for: $trigger."
            lastAt != null && Duration.between(lastAt, context.now) < Duration.ofHours(6) ->
                "“$ruleName” again — that's twice today. Same thing you described: $trigger."
            else ->
                "“$ruleName” stepped in. That's the one you set up for: $trigger."
        }
    }

    private fun outcomeLine(context: ReflectionContext): String = when (val outcome = context.outcome) {
        is InterventionOutcome.LockoutApplied -> {
            val apps = if (outcome.itemCount == 1) "the app you picked" else "the ${outcome.itemCount} apps you picked"
            val duration = LockoutDuration.decoding(outcome.durationSeconds)
            "So $apps are on hold for $duration. " +
                "You can end it from here whenever you want — Aura won't argue."
        }
        is InterventionOutcome.NudgeOnly -> outcome.reason.userFacingText
        is InterventionOutcome.EndedEarly -> {
            val minutes = maxOf(1, (outcome.afterSeconds / 60).toInt())
            "You ended it after $minutes minute${if (minutes == 1) "" else "s"}. That's yours to decide."
        }
    }

    private fun openingQuestion(context: ReflectionContext): String {
        val questions = listOf(
            "What were you trying to say?",
            "What's the thing underneath it?",
            "If you send it in an hour instead, what changes?",
            "Who is this actually for — them, or you?",
            "What would you want to have said, tomorrow?",
        )
        return questions[context.history.totalEntries % questions.size]
    }

    // MARK: Replies

    override fun reply(
        message: UserAuthoredText,
        context: ReflectionContext,
        transcript: List<ReflectionMessage>,
    ): ReflectionMessage {
        val intent = Intent.classify(message)
        val turn = transcript.count { it.speaker == ReflectionMessage.Speaker.USER }

        val text = when (intent) {
            Intent.MISFIRE -> misfireResponse(context)
            Intent.WANTS_OUT -> wantsOutResponse(context)
            Intent.ASKS_WHY -> whyResponse(context)
            Intent.AGREES -> pick(agreementResponses, turn)
            Intent.VENTING -> pick(ventingResponses, turn)
            Intent.UNCLEAR -> pick(openResponses, turn)
        }

        return ReflectionMessage(
            speaker = ReflectionMessage.Speaker.AURA,
            text = UserAuthoredText(text),
            at = context.now,
        )
    }

    private fun misfireResponse(context: ReflectionContext): String =
        "Then it got this one wrong, and that's worth knowing. " +
            "Tap “Aura got this wrong” at the top and it'll be counted. " +
            "If “${context.rule.name.raw}” keeps firing when it shouldn't, " +
            "turn its sensitivity down in Rules — you set the bar, not Aura."

    private fun wantsOutResponse(context: ReflectionContext): String = when (context.outcome) {
        is InterventionOutcome.LockoutApplied ->
            "You can. “End lockout now” is at the top of this screen and it works " +
                "immediately — no delay, no confirmation. You set this up for yourself; " +
                "you're allowed to unset it."
        else -> "Nothing's locked — Aura only nudged. You're free to carry on whenever you want."
    }

    /**
     * The honesty here is load-bearing, which is why the wording is keyed off the band and the
     * setting rather than a number. Port of the iOS comment, verbatim reasoning: a two-decimal
     * score against a model shipped in the bundle is close to invertible
     * (`docs/audits/privacy-security-audit.md` B1). There is no number here to quote, so the
     * answer names the band and the setting instead — which is all this needs.
     */
    private fun whyResponse(context: ReflectionContext): String {
        val setting = context.rule.trigger.sensitivity.title
        val samples = context.digest.sampleCount
        return "Because of the rule you wrote. You set “${context.rule.name.raw}” to “$setting”, " +
            "and what you were typing came in ${context.digest.peakLevel.reflectionDescription} " +
            "on $samples check${if (samples == 1) "" else "s"} in a row. " +
            "Aura doesn't keep what you typed, or how heated it was — only which band it landed in. " +
            "If “$setting” is the wrong bar for you, change it in Rules."
    }

    private val agreementResponses = listOf(
        "Good. Nothing has to happen in the next five minutes.",
        "That's the whole point of the pause — you get to choose from here.",
        "Then it did its job. What do you want to do with the time?",
    )

    private val ventingResponses = listOf(
        "Keep going if it helps. This stays on your phone — nobody sees it, including Aura's makers.",
        "Fair. Say the rest of it here instead of there.",
        "That sounds like it's been building. What's the part you'd actually want them to hear?",
    )

    private val openResponses = listOf(
        "Take your time. What's going on?",
        "Say more, or don't — either is fine.",
        "What would make the next ten minutes easier?",
    )

    private fun pick(options: List<String>, index: Int): String = options[abs(index) % options.size]

    // MARK: Suggested replies

    override fun suggestedReplies(
        context: ReflectionContext,
        transcript: List<ReflectionMessage>,
    ): List<UserAuthoredText> {
        val userTurns = transcript.count { it.speaker == ReflectionMessage.Speaker.USER }
        if (userTurns == 0) {
            val chips = mutableListOf(
                UserAuthoredText("Why did this fire?"),
                UserAuthoredText("You got this one wrong"),
            )
            if (context.outcome.didShield) {
                chips.add(UserAuthoredText("I need that app now"))
            }
            chips.add(UserAuthoredText("Yeah, I needed the pause"))
            return chips
        }
        return listOf(
            UserAuthoredText("That helps"),
            UserAuthoredText("You got this one wrong"),
            UserAuthoredText("I'm still annoyed"),
        )
    }

    // MARK: Intent

    /**
     * A deliberately small keyword classifier over text the user typed **into Aura**. Not the
     * escalation classifier, not applied to anything observed elsewhere.
     */
    enum class Intent {
        AGREES,
        MISFIRE,
        WANTS_OUT,
        ASKS_WHY,
        VENTING,
        UNCLEAR,
        ;

        companion object {
            private val misfireCues = listOf(
                "wrong", "not angry", "wasn't angry", "false", "mistake",
                "misfire", "shouldn't have", "nothing was wrong", "bad call",
            )
            private val outCues = listOf(
                "unlock", "let me in", "end it", "need that app", "open it",
                "turn it off", "undo", "give me access",
            )
            private val whyCues = listOf(
                "why", "how come", "what triggered", "what did i", "explain", "how did you",
            )
            private val agreeCues = listOf(
                "yeah", "yes", "true", "fair", "you're right", "youre right",
                "needed", "thanks", "good call", "helps",
            )

            fun classify(message: UserAuthoredText): Intent {
                val text = message.raw.lowercase()

                if (misfireCues.any(text::contains)) return MISFIRE
                if (outCues.any(text::contains)) return WANTS_OUT
                if (whyCues.any(text::contains)) return ASKS_WHY
                if (agreeCues.any(text::contains)) return AGREES

                // Length is the only remaining signal worth using: a long reply is someone
                // getting it out, a short one is someone not engaging yet.
                return if (text.length >= 60) VENTING else UNCLEAR
            }
        }
    }
}
