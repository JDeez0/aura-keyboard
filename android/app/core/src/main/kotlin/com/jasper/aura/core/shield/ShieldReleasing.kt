package com.jasper.aura.core.shield

/**
 * The live, side-effecting half of "release every shield now."
 *
 * [ShieldState.releasingEverything] is the pure transform — it says what the state becomes, not
 * how that reaches the process actually enforcing a lockout. On Android that process is
 * `AuraUsageMonitorService` in `:app`, polling `UsageStatsManager` against a persisted
 * [ShieldState]; on iOS it is `ManagedSettings`. Neither can be reached from `:core`, which by
 * design (`build.gradle.kts`'s `assertNoAndroidImports` guard) has no `Context`, no service
 * binding, and no store. This interface is the seam: `:core` depends on it, `:app` implements it
 * against the real service and store.
 *
 * Two callers, both non-negotiable, both documented on [ShieldState.releasingEverything]:
 *
 *  * **G3, the crisis interlock** — `com.jasper.aura.core.safety.GuardedReflectionEngine`.
 *    "A distressed user must never be locked out of their phone by this app," awaited *before*
 *    the crisis card is returned. "We showed the card and then released the shields" is a race
 *    the user loses.
 *  * **AB-2, the user's own escape hatch** — the unconditional "end all shields now" control,
 *    wherever it is wired in `:app`.
 *
 * There is no parameter and there must never be one, for the same reason
 * [ShieldState.releasingEverything] has none: "There is no parameter. There is no 'except.'
 * Adding either is the change that makes Aura a supervision product."
 */
interface ShieldReleasing {
    /** Unconditional. No confirmation, no policy check, no failure mode by contract. */
    fun releaseAllShields()
}
