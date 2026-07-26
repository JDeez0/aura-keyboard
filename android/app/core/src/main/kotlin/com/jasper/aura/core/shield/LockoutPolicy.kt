package com.jasper.aura.core.shield

import java.time.Duration

/**
 * The policy that bounds every lockout in the app. Direct port of `LockoutPolicy` /
 * `LockoutDuration` in `app-host/ios/AuraHost/Core/Models/ShieldConfig.swift`.
 *
 * **No Android-specific divergence. The numbers are identical to iOS on purpose**: 1 minute
 * floor, 8 hour shipped cap, 24 hour absolute ceiling. `docs/audits/threat-model.md` AB-3 makes
 * the ceiling a threat-model constraint rather than a product setting —
 *
 * > "shield duration hard cap **24 hours** regardless of configuration"
 *
 * — and CI-4c enforces it as a build rule ("FAIL if a shield-duration constant exceeds 86_400
 * seconds"). A constraint that exists because an abusive partner could otherwise lock someone
 * out of their phone for a week is not a platform-dependent number, so there was no reason to
 * revisit it here and there would need to be a very good one to change it on one platform only.
 *
 * Android does make the cap *easier* to hold than iOS does, for an uncomfortable reason: the
 * block screen is best-effort (the user can always leave), so a long lockout degrades to an
 * annoyance rather than a lockout. That is an argument for keeping the cap, not for raising it —
 * a cap that only matters when the mechanism works is exactly the cap you must not relax.
 *
 * Held as data (not constants) so a test can construct an absurd policy and prove the clamp
 * still holds, and so the ceiling is visible in one place during a privacy/safety review.
 */
data class LockoutPolicy(
    /** Below this, a lockout is pointless and the scheduler's granularity cannot honour it. */
    val minimum: Duration,
    /** The shipped "sane cap" from `planning/00-v1-scope.md` §A-4. */
    val maximum: Duration,
    /** A hard ceiling no configuration, migration, or corrupt store can exceed. AB-3. */
    val absoluteCeiling: Duration,
) {
    /** The cap actually applied: the smaller of the configured cap and the hard ceiling. */
    val effectiveMaximum: Duration get() = minOf(maximum, absoluteCeiling)

    companion object {
        /**
         * Shipped default. 1 minute floor, 8 hour cap, 24 hour absolute ceiling.
         *
         * The scope doc says "minutes to days". 8 hours is the shipped cap and 24 hours the
         * ceiling because a self-imposed multi-day lockout of a user's own apps, applied by an
         * automated emotional-state heuristic with a measured 28.6 % neutral false-positive rate
         * (`classifier/README.md`), is a safety problem, not a feature. Raising this is a founder
         * decision, not an engineering one. Nothing else in this module encodes a duration bound.
         */
        val default: LockoutPolicy = LockoutPolicy(
            minimum = Duration.ofMinutes(1),
            maximum = Duration.ofHours(8),
            absoluteCeiling = Duration.ofHours(24),
        )
    }
}

/**
 * A lockout length that is *always* within policy. There is no way to construct an out-of-range
 * value: every factory clamps and the stored property is a `val`. Duration capping is therefore
 * not a check someone can forget to call.
 *
 * The constructor is private for exactly that reason — `LockoutDuration(Duration.ofDays(30))`
 * must not compile.
 */
class LockoutDuration private constructor(val duration: Duration) : Comparable<LockoutDuration> {

    val seconds: Long get() = duration.seconds
    val minutes: Long get() = Math.round(duration.toMillis() / 60_000.0)

    override fun compareTo(other: LockoutDuration): Int = duration.compareTo(other.duration)
    override fun equals(other: Any?): Boolean = other is LockoutDuration && other.duration == duration
    override fun hashCode(): Int = duration.hashCode()

    override fun toString(): String {
        if (duration < Duration.ofHours(1)) return "$minutes min"
        val wholeHours = duration.toHours()
        return if (duration == Duration.ofHours(wholeHours)) {
            "$wholeHours hr"
        } else {
            String.format(java.util.Locale.ROOT, "%.1f hr", duration.toMillis() / 3_600_000.0)
        }
    }

    companion object {
        fun clamping(duration: Duration, policy: LockoutPolicy = LockoutPolicy.default): LockoutDuration {
            val floored = maxOf(duration, policy.minimum)
            return LockoutDuration(minOf(floored, policy.effectiveMaximum))
        }

        fun ofMinutes(minutes: Long, policy: LockoutPolicy = LockoutPolicy.default): LockoutDuration =
            clamping(Duration.ofMinutes(minutes), policy)

        /**
         * Decoding clamps too — a hand-edited store, a restored backup, or a migration cannot
         * smuggle in a three-week lockout.
         *
         * A negative or absurd value from a corrupt store clamps to [LockoutPolicy.minimum]
         * rather than throwing: the shield layer failing closed here would mean "no lockout",
         * and a user who asked for one should get the shortest legal one, not none.
         */
        fun decoding(seconds: Long, policy: LockoutPolicy = LockoutPolicy.default): LockoutDuration =
            clamping(Duration.ofSeconds(seconds.coerceAtLeast(0)), policy)

        /** The choices the rule editor offers. All already clamped by construction. */
        fun presets(policy: LockoutPolicy = LockoutPolicy.default): List<LockoutDuration> =
            listOf(1L, 3, 5, 15, 30, 60, 120, 240, 480, 720, 1440)
                .map { ofMinutes(it, policy) }
                .distinct()
    }
}
