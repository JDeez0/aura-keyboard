package com.jasper.aura.core.rules

import com.jasper.aura.core.shield.ShieldConfig
import com.jasper.aura.core.signal.EscalationLevel
import com.jasper.aura.core.signal.LengthBucket
import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Duration
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId

/**
 * The core differentiator (`planning/00-v1-scope.md` §D): the user defines the trigger, the
 * apps, the duration, and what the bot says. A [Rule] is that whole sentence in one value type.
 *
 * Port of `app-host/ios/AuraHost/Core/Models/Rule.swift` and `Trigger.swift`, with one
 * substantive change: the score and length thresholds are expressed against the coarse
 * [EscalationLevel] / [LengthBucket] enums rather than a `Double` and an `Int`, because that is
 * all a signal carries. See `AuraSignal.kt` for why.
 */

/**
 * How eager the user wants Aura to be.
 *
 * Higher sensitivity == lower threshold == more interventions. Defaults sit on the cautious side
 * because `planning/00-v1-scope.md` §A tunes for precision over recall: a missed nudge costs
 * nothing, a false lockout costs trust.
 *
 * ⚠️ **`STRICT` is the MOST eager and LEAST severe setting, not the opposite** — its own
 * `title`/`subtitle` say so ("Watchful — Speaks up early. Expect it to be wrong sometimes.") and
 * mean it. Read it as "strict about *watching*", not "strict about *firing*". This inversion has
 * already caused real confusion once this session (a design question about "brief but severe"
 * rules assumed `STRICT` meant that, when the correct composition is actually `GENTLE` +
 * `LengthBucket.SHORT` + `SustainCondition.immediate`). The constant is NOT renamed to match —
 * `trigger.sensitivity.name` is serialised verbatim into the rules-document JSON
 * (`RuleStoring.kt`'s `KEY_SENSITIVITY`), so an existing saved rule literally has the string
 * `"STRICT"` on disk; renaming the enum would silently reset it to `BALANCED` on next load. If
 * this is ever revisited, it needs a versioned migration, not a rename.
 *
 * [probabilityThreshold] is retained even though nothing compares against it any more: it is the
 * definition the IME's quantiser uses to place [EscalationLevel]'s band edges, and
 * `EscalationLevelTest` asserts the two stay consistent.
 */
enum class Sensitivity(
    val probabilityThreshold: Double,
    val minimumLevel: EscalationLevel,
    val title: String,
    val subtitle: String,
) {
    GENTLE(
        0.85, EscalationLevel.HIGH,
        "Gentle", "Only when it's clearly heated. Fewest interruptions.",
    ),
    BALANCED(
        0.78, EscalationLevel.ELEVATED,
        "Balanced", "Steps in when things are escalating. A good starting point.",
    ),
    /** See the class KDoc: despite the name, this is the most eager and least severe setting. */
    STRICT(
        0.55, EscalationLevel.WATCHFUL,
        "Watchful", "Speaks up early. Expect it to be wrong sometimes.",
    ),
}

/**
 * How many elevated samples, within what window, before the trigger counts as real.
 *
 * The IME samples on a debounce of roughly 3 seconds, so `requiredSamples = 2, window = 30s`
 * means "still elevated a few seconds later" — which filters the single-sample spikes that
 * dominate the classifier's false positives.
 */
data class SustainCondition(
    val requiredSamples: Int,
    val window: Duration,
) {
    init {
        require(requiredSamples >= 1)
        require(!window.isNegative && !window.isZero)
    }

    companion object {
        val immediate = SustainCondition(1, Duration.ofSeconds(15))
        val default = SustainCondition(2, Duration.ofSeconds(30))
        val patient = SustainCondition(4, Duration.ofSeconds(60))

        /** Clamps rather than throws, for values arriving from a store. */
        fun sanitised(requiredSamples: Int, windowSeconds: Long) = SustainCondition(
            requiredSamples = requiredSamples.coerceAtLeast(1),
            window = Duration.ofSeconds(windowSeconds.coerceAtLeast(1)),
        )
    }
}

/**
 * A wrapping window of the day, in minutes past local midnight. `22:00–02:00` is expressed as
 * `startMinute = 1320, endMinute = 120` and handled correctly.
 */
data class TimeWindow(val startMinute: Int, val endMinute: Int) {

    /** Empty window (start == end) means "always", not "never" — the friendlier failure. */
    fun contains(at: Instant, zone: ZoneId): Boolean {
        if (startMinute == endMinute) return true
        val local = LocalTime.ofInstant(at, zone)
        val minute = local.hour * 60 + local.minute
        return if (startMinute < endMinute) {
            minute in startMinute until endMinute
        } else {
            minute >= startMinute || minute < endMinute // wraps midnight
        }
    }

    companion object {
        fun of(startMinute: Int, endMinute: Int) = TimeWindow(
            startMinute = Math.floorMod(startMinute, 1440),
            endMinute = Math.floorMod(endMinute, 1440),
        )

        val lateNight = of(22 * 60, 4 * 60)
    }
}

/** The user's answer to "when should Aura step in?" */
data class Trigger(
    /**
     * The user's own description of the moment they want caught — "when I'm arguing with my
     * brother". A **label**, shown back to them and given to the reflection engine so the bot can
     * explain itself in their language. It is never matched against typed text.
     */
    val userDescription: UserAuthoredText,

    /**
     * Words the user says signal trouble for them.
     *
     * NOT YET CONSUMED, exactly as on iOS: the IME emits a classifier level and ignores cues.
     * Storing them here is the forward half of the contract; the IME half is filed as an issue
     * rather than faked.
     */
    val keywordCues: List<UserAuthoredText> = emptyList(),

    val sensitivity: Sensitivity = Sensitivity.BALANCED,

    /**
     * Advanced escape hatch. When set, wins over [sensitivity].
     *
     * A *level*, not a `Double`. iOS's `thresholdOverride: Double?` cannot be honoured against a
     * quantised signal, and offering a 0.0–1.0 slider over a four-band signal would be a UI that
     * lies about its own resolution.
     */
    val levelOverride: EscalationLevel? = null,

    /** Ignore short bursts. A two-word reply is rarely the thing someone regrets. */
    val minimumLength: LengthBucket = LengthBucket.MEDIUM,

    val sustain: SustainCondition = SustainCondition.default,

    /** Minimum gap between firings of this rule. Stops one bad conversation producing six lockouts. */
    val cooldown: Duration = Duration.ofMinutes(15),

    /** Optional "only during these hours". */
    val activeHours: TimeWindow? = null,
) {
    /** The level the evaluator actually compares against. */
    val effectiveMinimumLevel: EscalationLevel get() = levelOverride ?: sensitivity.minimumLevel
}

data class Rule(
    val id: RuleId,
    /** Short user-facing name — "Late-night replies to Sam". */
    val name: UserAuthoredText,
    val isEnabled: Boolean = true,
    val trigger: Trigger,
    val shield: ShieldConfig = ShieldConfig(),
    /**
     * What the user wants Aura to say when this rule fires. Verbatim; Aura does not rewrite it.
     * This is the "shapes what the bot says" half of §G.
     */
    val botMessage: UserAuthoredText = UserAuthoredText(DEFAULT_BOT_MESSAGE),
    val createdAt: Instant,
    val updatedAt: Instant,
) {
    /** Whether this rule can actually apply a shield, as opposed to nudge-only. */
    val canShield: Boolean get() = shield.isActionable

    companion object {
        const val DEFAULT_BOT_MESSAGE: String =
            "You set this one up for moments like this. Nothing has to be sent right now."

        /**
         * The rule the first-run flow creates, so a new user leaves onboarding with something real.
         *
         * `minimumLength` matches [Trigger]'s own default ([LengthBucket.MEDIUM], "a couple of
         * sentences") rather than [LengthBucket.LONG] (200+ characters). It used to be `LONG`, which
         * silently required a longer message than the rule editor's own UI calls out as
         * `"(recommended)"` — an ordinary heated text (60-150 characters) never reached it, so the
         * one rule a new user has out of the box looked like it "didn't react" to exactly the
         * messages it was named for.
         */
        fun starter(now: Instant): Rule = Rule(
            id = RuleId.generate(),
            name = UserAuthoredText("Heated messages"),
            trigger = Trigger(
                userDescription = UserAuthoredText(
                    "When I'm writing an angry message I'll probably regret",
                ),
                sensitivity = Sensitivity.BALANCED,
                minimumLength = LengthBucket.MEDIUM,
                sustain = SustainCondition.default,
                cooldown = Duration.ofMinutes(15),
            ),
            shield = ShieldConfig(),
            createdAt = now,
            updatedAt = now,
        )
    }
}

/**
 * Recorded outcome of one intervention. What the reflection journal and the insights counts are
 * built from.
 *
 * The `DegradeReason` list is Android's, not iOS's: there is no entitlement, no Screen Time
 * authorization, and no OS-imposed shield count. There are instead three failure modes iOS does
 * not have, all of them consequences of the fact that Android blocking is composed rather than
 * granted.
 */
sealed class InterventionOutcome {

    /** Shield applied for the given length over the given number of packages. */
    data class LockoutApplied(val durationSeconds: Long, val itemCount: Int) : InterventionOutcome()

    /** Blocking unavailable or the rule had no apps picked. Notification + reflection. */
    data class NudgeOnly(val reason: DegradeReason) : InterventionOutcome()

    /** The user ended the lockout early. [afterSeconds] is how long it actually lasted. */
    data class EndedEarly(val afterSeconds: Long) : InterventionOutcome()

    enum class DegradeReason(val userFacingText: String) {
        NO_APPS_SELECTED(
            "This rule has no apps picked yet, so Aura just reminded you.",
        ),

        /** Every app in the selection was on the permanently-exempt list. AB-4. */
        ONLY_CRITICAL_APPS_SELECTED(
            "Everything in this rule is an app Aura won't ever block — your phone, messages or " +
                "maps. Pick something else and Aura can hold it for you.",
        ),

        /** `PACKAGE_USAGE_STATS` not granted in Settings. Android-only. */
        USAGE_ACCESS_NOT_GRANTED(
            "Aura needs usage access to notice when you open an app. Until then it'll just remind you.",
        ),

        /**
         * `SYSTEM_ALERT_WINDOW` not granted. Android-only, and it costs more than it looks:
         * without it Aura loses both the overlay *and* the background-activity-launch exemption
         * the block screen depends on. See `BlockActivity` in `:app`.
         */
        OVERLAY_PERMISSION_NOT_GRANTED(
            "Aura needs permission to show over other apps before it can hold one. It reminded you instead.",
        ),

        /**
         * The monitoring service was killed and did not come back. Android-only and expected on
         * aggressive OEMs — this is the honest name for what `docs/android/feasibility.md` §6
         * spike B is measuring.
         */
        MONITOR_SERVICE_UNAVAILABLE(
            "Your phone stopped Aura running in the background, so it couldn't hold the app. " +
                "It reminded you instead.",
        ),

        CONCURRENT_LOCKOUT_LIMIT_REACHED(
            "Too many holds are already running. Aura reminded you instead.",
        ),

        USER_PREFERENCE(
            "You've set this rule to remind you without holding anything.",
        ),
    }

    val didShield: Boolean get() = this is LockoutApplied
}
