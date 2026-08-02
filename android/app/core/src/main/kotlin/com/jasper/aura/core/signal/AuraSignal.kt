package com.jasper.aura.core.signal

import java.time.Instant
import java.time.temporal.ChronoUnit

/**
 * The one shape that crosses a persistence boundary inside the Aura Android app.
 *
 * ## This is deliberately NOT a port of the current `Shared/AuraSignalKit/AuraSignal.swift`
 *
 * The Swift type carries `escalationScore: Double`, `messageLengthSnapshot: Int`, a
 * full-precision `Date`, and an optional `appBundleID`.
 * `docs/audits/privacy-security-audit.md` findings B1, B2, B3 and C1 say all four are wrong,
 * and CI-1c specifies the corrected schema as a build rule:
 *
 * > | `timestamp` | `Date` | must be rounded to 15 min at the *write site* |
 * > | `level` | `SignalLevel` | 3-case enum. **`Double` is forbidden** — B1 |
 * > | `lengthBucket` | `LengthBucket` | 3-case enum. **`Int` is forbidden** — B2 |
 * > | `FAIL if `appBundleID` appears anywhere in the repository's Swift sources` — B3 |
 *
 * The reasoning, `privacy-security-audit.md`: "The product only ever compares the score to a
 * threshold. […] Three levels over sparse transitions carries a few bits per event instead of
 * ~50." A fine-grained psychological-state time series is invertible back toward the words; a
 * coarse one is not.
 *
 * The iOS code has not been fixed yet. Porting it as-is would have shipped a known defect to a
 * second platform, so the Android type is built to the corrected schema and the iOS type is the
 * one that is now out of step. Called out in the report, not silently diverged.
 *
 * ## Why the score is quantised *in the IME*
 *
 * The precise probability stays in the IME's memory and is compared against the rule's
 * threshold there. Only the resulting band is written. `:app` never persists a `Double` derived
 * from typed text.
 *
 * PURE KOTLIN. `java.time` is `java.*`, not `android.*`, and is available on Android from
 * API 26 (this project's minSdk) with no desugaring.
 */

/**
 * The escalation bands.
 *
 * ## Four cases, where the audit says three
 *
 * `privacy-security-audit.md` B1 prescribes a 3-case enum. Three bands cannot express the
 * product's three user-selectable sensitivities: `Sensitivity` has thresholds 0.85 / 0.78 /
 * 0.55, and distinguishing "above the strict threshold" from "above the balanced threshold"
 * from "above the gentle threshold" requires four bands (below all three, and above each).
 *
 * So the quantisation is set to **exactly the product's own decision boundaries and no finer**.
 * That is the strongest form of the audit's own argument: the stored value reveals nothing that
 * the user's own sensitivity setting does not already determine. Two bits per event instead of
 * the audit's ~1.6, against ~50 for a `Double`.
 *
 * **Changing `Sensitivity`'s thresholds means changing these band edges.**
 * `EscalationLevelTest.bandEdgesMatchSensitivityThresholds` fails if they drift apart.
 */
enum class EscalationLevel {
    /** Below every sensitivity threshold. No rule can fire on this. */
    CALM,

    /** At or above the "Watchful" (strict) threshold, below "Balanced". */
    WATCHFUL,

    /** At or above the "Balanced" threshold, below "Gentle". */
    ELEVATED,

    /** At or above the "Gentle" threshold — clearly heated by every setting. */
    HIGH,
    ;

    companion object {
        /**
         * Quantise a calibrated probability. **Call this in the IME, on the value that never
         * leaves memory.** The `Double` argument must not be stored or logged by the caller.
         */
        fun of(probability: Double): EscalationLevel = when {
            !probability.isFinite() -> CALM
            probability >= 0.85 -> HIGH
            probability >= 0.78 -> ELEVATED  // Must match Sensitivity.BALANCED.probabilityThreshold
            probability >= 0.55 -> WATCHFUL
            else -> CALM
        }
    }
}

/**
 * Message length, bucketed.
 *
 * `privacy-security-audit.md` B2: a per-sample character count is fine-grained enough that
 * "keystroke-dynamics literature treats that as a biometric". Three buckets are all the product
 * uses — `Trigger.minimumLength` is a floor, never an exact comparison.
 */
enum class LengthBucket {
    /** Under 60 characters. Below the default trigger floor. */
    SHORT,

    /** 60–199 characters. */
    MEDIUM,

    /** 200 characters or more — the "long, heated message" the starter rule is about. */
    LONG,
    ;

    /** Ordered comparison, so `bucket >= rule.minimumLength` reads naturally. */
    fun atLeast(other: LengthBucket): Boolean = ordinal >= other.ordinal

    companion object {
        fun of(characterCount: Int): LengthBucket = when {
            characterCount >= 200 -> LONG
            characterCount >= 60 -> MEDIUM
            else -> SHORT
        }
    }
}

/**
 * Which classifier produced a signal. A closed enum, not a `String`, so no free text can reach
 * the store through this field.
 */
enum class SignalSource {
    /** The Kotlin Naive Bayes port in `android/classifier`, scoring `models/nb_v0.json`. */
    NB_V0,

    /** A test fixture. Never written by the IME. */
    FIXTURE,
}

/**
 * A derived signal. Numbers and closed enums only.
 *
 * There is no field capable of holding message text, and that is structural rather than a
 * policy someone has to remember: `AuraSignalTest.signalHasNoStringField` reflects over the
 * declared properties and fails if a `String`, `CharSequence`, `ByteArray` or collection type
 * appears. That test is the Android analogue of CI-1c.
 *
 * ⚠️ Notably **absent**: any package name of the app being typed in. Android would happily give
 * the IME `EditorInfo.packageName` — unlike iOS, which almost never exposes the host app to a
 * keyboard. Recording "user wrote something angry in `com.whatsapp` at 22:00" is a
 * relationship-inference dataset. Finding B3 deletes the field on iOS where it is usually
 * `null` anyway; on Android, where it would always be populated, deleting it matters far more.
 * **Do not add it.**
 */
data class AuraSignal(
    /**
     * Rounded down to a 15-minute bucket **at the write site**. [create] is the only
     * constructor that should be used outside tests, and it does the rounding, so a precise
     * typing time cannot be stored by forgetting a call.
     */
    val timestamp: Instant,
    val level: EscalationLevel,
    val lengthBucket: LengthBucket,
    val source: SignalSource,
) {

    /**
     * Stable content fingerprint, used to de-duplicate across overlapping reads of the IME's
     * rolling buffer. Built from the coarse fields only, which is another reason coarse fields
     * are right: with a `Double` score in it, a fingerprint would be a near-unique per-sample
     * identifier.
     */
    val fingerprint: String
        get() = "${timestamp.epochSecond}|$level|$lengthBucket|$source"

    companion object {
        val TIMESTAMP_GRANULARITY: java.time.Duration = java.time.Duration.ofMinutes(15)

        /**
         * The only constructor callers should use. Rounds the timestamp down to the 15-minute
         * bucket containing it.
         */
        fun create(
            at: Instant,
            level: EscalationLevel,
            lengthBucket: LengthBucket,
            source: SignalSource,
        ): AuraSignal = AuraSignal(
            timestamp = roundDown(at),
            level = level,
            lengthBucket = lengthBucket,
            source = source,
        )

        fun roundDown(at: Instant): Instant {
            val seconds = TIMESTAMP_GRANULARITY.seconds
            val epoch = at.truncatedTo(ChronoUnit.SECONDS).epochSecond
            return Instant.ofEpochSecond(Math.floorDiv(epoch, seconds) * seconds)
        }
    }
}

/**
 * The derived context that led to an intervention. What the reflection journal and the insights
 * counts are built from. Numbers and closed enums only, same as [AuraSignal].
 */
data class SignalDigest(
    val peakLevel: EscalationLevel,
    /** How many elevated samples were in the burst. */
    val sampleCount: Int,
    val lengthBucketAtPeak: LengthBucket,
    val source: SignalSource,
    /**
     * Local hour 0–23, for the insights histogram.
     * `privacy-security-audit.md`: "`SignalDigest.hourOfDay: Int` is the right instinct and
     * should be the pattern everywhere."
     */
    val hourOfDay: Int,
) {
    init {
        require(sampleCount >= 0)
        require(hourOfDay in 0..23)
    }
}
