package com.jasper.aura.core.shield

import com.jasper.aura.core.signal.RuleId
import java.time.Instant

/**
 * What Aura is shielding, and the pure state machine over it.
 *
 * ## The privacy problem Android introduces that iOS does not have
 *
 * On iOS this type holds `OpaqueToken`s. Apple makes app tokens opaque on purpose: an app that
 * can enumerate the user's installed apps is a fingerprinting vector, and Aura genuinely cannot
 * read a bundle identifier out of one.
 *
 * **Android has no equivalent.** There is no `FamilyActivityPicker`, no opaque token, and no way
 * to shield an app without naming it. [AppSelection] therefore holds real package names, in
 * clear, in Aura's own store. That is a strictly worse privacy position than iOS's and it is not
 * optional — it is what `UsageStatsManager`-based blocking requires.
 *
 * Three consequences, all of which the design has to answer rather than absorb:
 *
 *  1. **The shield config is now a list of apps the user has a difficult relationship with.**
 *     "Instagram, Hinge, and my ex's messaging app" is sensitive on its own, before any signal
 *     is attached. It must be excluded from backup for the same reason the signal history is
 *     (`docs/audits/threat-model.md` T6).
 *  2. **`UsageStatsManager` itself is the bigger exposure.** Reading it gives Aura, at
 *     ~500 ms resolution, the complete sequence of every app the user opens — dating apps,
 *     health apps, a specific bank. That is far more than Aura needs and far more than iOS's
 *     Screen Time integration ever sees. The mitigation is in the polling loop, not here:
 *     [ShieldState.isShielded] is the *only* question the monitor may ask of a resumed package,
 *     the answer is a `Boolean`, and no event that is not a shielded package may be retained
 *     for even one loop iteration. See `AuraUsageMonitorService` in `:app`.
 *  3. **Enumerating installed apps needs `QUERY_ALL_PACKAGES` on Android 11+**, which is a Play
 *     "sensitive permission" with a narrow approved-use list that Aura does not fit. The app
 *     picker must therefore be built from `queryIntentActivities` with a launcher-intent filter
 *     (visible by default, no permission) — which returns launchable apps only, and that is the
 *     right scope anyway. **Not verified against Play policy in this pass; filed as an issue.**
 */
data class AppSelection(
    /**
     * Package names the user picked. Real, readable identifiers — see the class header.
     * A `Set` rather than a list: order carries no meaning and duplicates are a bug.
     */
    val packageNames: Set<String> = emptySet(),
) {
    val isEmpty: Boolean get() = packageNames.isEmpty()
    val shieldedItemCount: Int get() = packageNames.size

    /**
     * The selection with every permanently-exempt package removed.
     *
     * The filter happens here, at the value type, rather than at the blocking site, so there is
     * no code path that can shield a critical app by forgetting to filter.
     */
    fun withCriticalAppsRemoved(policy: CriticalAppPolicy): AppSelection =
        AppSelection(packageNames.filterNot(policy::isPermanentlyExempt).toSet())

    companion object {
        val empty: AppSelection = AppSelection()
    }
}

/**
 * Apps that may never be shielded, whatever the configuration says.
 *
 * `docs/audits/threat-model.md` AB-4: "**Critical apps permanently exempt and
 * non-configurable**: Phone, Messages (the system SMS app), Emergency SOS, Maps, Settings, and
 * the user's chosen bank/health apps. The exemption list must not be *removable* by
 * configuration."
 *
 * Note the shape: [permanentlyExempt] is not user-editable and [userAdded] can only *add*.
 * There is no removal API, and adding one would be the change that turns Aura into the thing
 * the threat model refuses to be.
 *
 * ## What this file cannot do, and why it is a `:app` problem
 *
 * A package name is not a role. The system dialer on a Pixel is `com.google.android.dialer`; on
 * a Samsung it is `com.samsung.android.dialer`; on an AOSP build it is `com.android.dialer`.
 * Hard-coding a list would silently fail to protect a user on an OEM nobody tested.
 *
 * The correct resolution is `RoleManager` (`ROLE_DIALER`, `ROLE_SMS`, `ROLE_EMERGENCY`, API 29+)
 * plus an `Intent` resolution for maps and settings, which needs a `Context` and therefore lives
 * in `:app`. This class takes the **already-resolved** set so the exemption logic itself stays
 * pure and testable. `:app` must resolve it at every shield application, not once at install:
 * the user can change their default dialer at any time.
 */
data class CriticalAppPolicy(
    /** Resolved by `:app` from `RoleManager` and intent resolution. Never user-editable. */
    val permanentlyExempt: Set<String>,
    /** The user's own bank / health / work apps. Add-only by design. */
    val userAdded: Set<String> = emptySet(),
) {
    /** Aura itself is always exempt: shielding your own block screen is a lockout with no exit. */
    fun isPermanentlyExempt(packageName: String): Boolean =
        packageName in permanentlyExempt || packageName in userAdded

    fun adding(packageName: String): CriticalAppPolicy =
        copy(userAdded = userAdded + packageName)
}

/** What Aura does when the block screen cannot be presented. A supported product mode, not an error path. */
enum class DegradedBehavior {
    /** Post a high-importance notification and open a reflection. The v1 default. */
    NOTIFY_AND_REFLECT,

    /** Record the reflection entry silently; no notification. */
    REFLECT_ONLY,
}

/** What a rule shields, and for how long. */
data class ShieldConfig(
    val apps: AppSelection = AppSelection.empty,
    val duration: LockoutDuration = LockoutDuration.ofMinutes(15),
    /** Shown on the block screen, in the user's own words. Verbatim; Aura does not rewrite it. */
    val blockMessage: String = DEFAULT_BLOCK_MESSAGE,
    val whenUnavailable: DegradedBehavior = DegradedBehavior.NOTIFY_AND_REFLECT,
) {
    /** A rule can only shield if the user actually picked something. */
    val isActionable: Boolean get() = !apps.isEmpty

    companion object {
        const val DEFAULT_BLOCK_MESSAGE: String =
            "You asked Aura to hold this app for a bit. Take the time — it'll be here after."
    }
}

/** One running lockout. */
data class ActiveLockout(
    val ruleId: RuleId,
    val apps: AppSelection,
    val startedAt: Instant,
    val endsAt: Instant,
    val blockMessage: String,
) {
    fun isActiveAt(now: Instant): Boolean = now < endsAt
}

/**
 * The complete shield state, and every transition over it, as a pure function.
 *
 * The Android blocking layer is a foreground service that will be killed (see ACON6), so its
 * state has to survive the process. Keeping the transitions here — with no `Context`, no clock
 * read and no I/O — means the "what should be blocked right now" question has one answer that is
 * exhaustively unit-tested, and the service is reduced to persistence plus a polling loop.
 *
 * Every method takes `now` rather than reading a clock. That is what makes expiry, the
 * concurrent-lockout cap and the crisis release testable without waiting.
 */
data class ShieldState(
    val lockouts: List<ActiveLockout> = emptyList(),
) {

    /** The single question the usage monitor is allowed to ask. Returns a `Boolean` and nothing else. */
    fun isShielded(packageName: String, now: Instant): Boolean =
        lockouts.any { it.isActiveAt(now) && packageName in it.apps.packageNames }

    /** The lockout responsible, for rendering the block screen. Never used to decide *whether* to block. */
    fun lockoutFor(packageName: String, now: Instant): ActiveLockout? =
        lockouts.filter { it.isActiveAt(now) && packageName in it.apps.packageNames }
            .maxByOrNull { it.endsAt }

    fun activeAt(now: Instant): List<ActiveLockout> = lockouts.filter { it.isActiveAt(now) }

    /** Drop expired entries. Called on every poll so the store never accumulates history. */
    fun pruned(now: Instant): ShieldState = copy(lockouts = activeAt(now))

    /**
     * Start a lockout.
     *
     * Returns the state unchanged when the rule already has one running — a rule cannot fire on
     * top of itself, and extending a running lockout by re-firing is how a 15-minute cool-off
     * becomes an eight-hour one without the user ever choosing that.
     *
     * Also returns unchanged when [MAX_CONCURRENT_LOCKOUTS] are already running, and when every
     * app in the selection turned out to be permanently exempt. Both are silent no-ops here; the
     * caller reports them to the user as a [DegradedBehavior] outcome, because the user needs to
     * know Aura did nothing.
     */
    fun starting(
        ruleId: RuleId,
        config: ShieldConfig,
        criticalApps: CriticalAppPolicy,
        now: Instant,
    ): ShieldState {
        if (activeAt(now).any { it.ruleId == ruleId }) return pruned(now)
        if (activeAt(now).size >= MAX_CONCURRENT_LOCKOUTS) return pruned(now)

        val shieldable = config.apps.withCriticalAppsRemoved(criticalApps)
        if (shieldable.isEmpty) return pruned(now)

        return pruned(now).copy(
            lockouts = activeAt(now) + ActiveLockout(
                ruleId = ruleId,
                apps = shieldable,
                startedAt = now,
                endsAt = now.plus(config.duration.duration),
                blockMessage = config.blockMessage,
            ),
        )
    }

    /** End one lockout early. The user's own "let me back in" for a single rule. */
    fun ending(ruleId: RuleId, now: Instant): ShieldState =
        pruned(now).copy(lockouts = activeAt(now).filterNot { it.ruleId == ruleId })

    /**
     * Release everything, immediately and unconditionally.
     *
     * Two callers, both non-negotiable:
     *
     *  * **G3, the crisis interlock.** `docs/safety-gates.md`: "A distressed user must never be
     *    locked out of their phone by this app." Awaited *before* the crisis card is shown —
     *    "we showed the card and then released the shields" is a race the user loses.
     *  * **AB-2, the user's own escape hatch.** "unconditional 'End all shields now', ≤ 2 taps,
     *    no credential, works offline. A cooling-off delay (≤ 60 s) is permitted; an
     *    authorisation is not."
     *
     * There is no parameter. There is no "except". Adding either is the change that makes Aura
     * a supervision product.
     */
    fun releasingEverything(): ShieldState = ShieldState(emptyList())

    companion object {
        val empty: ShieldState = ShieldState()

        /**
         * How many lockouts may run at once.
         *
         * Not a platform limit — Android has none, unlike iOS's `ManagedSettings` shield cap.
         * It is a product limit: three simultaneous block screens for one bad evening is a
         * worse experience than one, and the rule evaluator already fires at most one rule per
         * pass. This is the backstop for the case where several rules fire across several passes.
         */
        const val MAX_CONCURRENT_LOCKOUTS: Int = 3
    }
}
