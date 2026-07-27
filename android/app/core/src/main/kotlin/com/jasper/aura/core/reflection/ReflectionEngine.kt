package com.jasper.aura.core.reflection

import com.jasper.aura.core.rules.InterventionOutcome
import com.jasper.aura.core.rules.Rule
import com.jasper.aura.core.signal.SignalDigest
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Instant

/**
 * The conversation surface. Port of `ReflectionEngine.swift` / `ReflectionContext` in
 * `app-host/ios/AuraHost/Core/Reflection/ReflectionEngine.swift`.
 *
 * ## Why there is only one [ReflectionEngineKind]
 *
 * iOS defines this protocol with two implementations in mind — `ScriptedReflectionEngine`,
 * which ships, and `MLXReflectionEngine`, which is complete except for the model runtime. That
 * shape exists because of a founder decision the repo has not made yet (see the header of the
 * iOS file). Android does not inherit that ambiguity: `docs/android/feasibility.md` §2.2
 * independently rules out an on-device generative model for v1 for Android-specific reasons —
 * Gemini Nano / AICore is beta, flagship-device-only, quota-limited and foreground-only, so it
 * cannot be the product's backbone. There is no second Android engine to leave room for, so this
 * enum has one case rather than two. Add a case only alongside an actual second engine.
 *
 * ## Synchronous, unlike the iOS protocol
 *
 * The iOS methods are `async` so one signature can cover both the deterministic composer and a
 * model that has to await inference. Since Android has exactly one engine and it is the
 * deterministic composer — no I/O, no inference, nothing to await — this interface is plain
 * Kotlin. `:core` also carries zero runtime dependencies by design (see `build.gradle.kts`), so
 * staying off coroutines here avoids taking on `kotlinx-coroutines` for a call path that never
 * suspends. Revisit if a future engine actually needs to suspend.
 *
 * ## Privacy contract, unchanged from iOS
 *
 * The inputs are, exhaustively: derived numbers ([SignalDigest]), the user's own rule text, the
 * user's own typed replies inside Aura, and counts from their history. [ReflectionContext] has no
 * field that could hold text observed from another app, because no such value exists anywhere in
 * this module.
 */
enum class ReflectionEngineKind {
    SCRIPTED,
}

/**
 * Counts only. Port of `ReflectionHistorySummary`. `planning/00-v1-scope.md` §B-6 keeps insights
 * minimal in v1, and an engine that reasons over the user's history should reason over the same
 * minimal surface the user can see.
 */
data class ReflectionHistorySummary(
    val totalEntries: Int = 0,
    val entriesThisWeek: Int = 0,
    val entriesForThisRule: Int = 0,
    val lastEntryForThisRuleAt: Instant? = null,
    val misfireCount: Int = 0,
) {
    companion object {
        val NONE: ReflectionHistorySummary = ReflectionHistorySummary()
    }
}

/** Port of `ReflectionContext`. */
data class ReflectionContext(
    val rule: Rule,
    val digest: SignalDigest,
    val outcome: InterventionOutcome,
    val history: ReflectionHistorySummary,
    val now: Instant,
)

/**
 * Port of the `ReflectionEngine` protocol.
 *
 * There is no coordinator in this module that calls [reply] directly on a raw
 * [ReflectionEngine] — see `com.jasper.aura.core.safety.GuardedReflectionEngine`, which is the
 * only sanctioned path from a user's typed reply toward this interface. Do not add a second one.
 */
interface ReflectionEngine {
    val kind: ReflectionEngineKind
    val displayName: String

    /** Whether this engine can actually run right now. */
    val isReady: Boolean

    /** Aura's first message when the reflection opens. Carries no user-typed reply, so it is
     * exempt from the crisis interlock — Aura speaks first here, the user has not. */
    fun opening(context: ReflectionContext): ReflectionMessage

    /** Aura's response to something the user typed in Aura. Callers must reach this only
     * through `GuardedReflectionEngine.reply`, never directly. */
    fun reply(
        message: UserAuthoredText,
        context: ReflectionContext,
        transcript: List<ReflectionMessage>,
    ): ReflectionMessage

    /** Tappable suggestions, so the user never has to type to engage. */
    fun suggestedReplies(
        context: ReflectionContext,
        transcript: List<ReflectionMessage>,
    ): List<UserAuthoredText>
}
