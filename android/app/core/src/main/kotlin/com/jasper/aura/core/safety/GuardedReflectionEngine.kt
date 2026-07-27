package com.jasper.aura.core.safety

import com.jasper.aura.core.reflection.ReflectionContext
import com.jasper.aura.core.reflection.ReflectionEngine
import com.jasper.aura.core.reflection.ReflectionMessage
import com.jasper.aura.core.shield.ShieldReleasing
import com.jasper.aura.core.signal.UserAuthoredText

/**
 * Wraps a [ReflectionEngine] so G1–G4 cannot be forgotten at a call site.
 *
 * ## Why this exists as its own file, wired from the moment [ScriptedReflectionEngine] exists
 *
 * The iOS crisis interlock (`CrisisInterlock.swift`) was built and fully unit-tested a long time
 * before anyone noticed `InterventionCoordinator.continueConversation` called the raw
 * `ScriptedReflectionEngine` directly — the interlock existed, was correct, and simply was not on
 * the live path. That was found and fixed today (see that file's `GuardedReflectionEngine`,
 * composed into the coordinator in the same commit as the fix). Two fully-built, fully-tested
 * pieces sat next to each other unconnected for however long it took someone to read the call
 * site closely enough to notice.
 *
 * This file is Android's answer to that history, not a repeat of it: it ships in the same commit
 * as `com.jasper.aura.core.reflection.ScriptedReflectionEngine`, so there is no window in which a
 * bare Android reflection engine exists without a guard sitting in front of it. Any future
 * coordinator (Android's not-yet-built analogue of `InterventionCoordinator`) must call
 * [GuardedReflectionEngine.reply], never `ReflectionEngine.reply` directly. There is deliberately
 * no other public entry point into a [ReflectionEngine]'s `reply` from outside this module that a
 * future author could reach for instead.
 *
 * `opening(context)` is not wrapped — same as iOS. It carries no user-typed text (Aura speaks
 * first), so callers use the [ReflectionEngine] directly for that one call.
 *
 * ## Order of operations — mirrors `docs/safety-gates.md` exactly
 *
 * ```
 * user types a reply in the bot surface
 *         │
 *         ▼
 *   G1 CrisisInterlock.evaluate  ──match──►  G3 release ALL shields   (first, unconditional)
 *         │ no match                         └► G4 increment counter  (a count, nothing else)
 *         ▼                                  └► return Refusal — no composer call
 *   the composer runs (engine.reply)
 * ```
 */
class GuardedReflectionEngine(
    private val engine: ReflectionEngine,
    private val interlock: CrisisInterlock,
    private val shields: ShieldReleasing,
    private val counter: CrisisEventCounting,
) {

    /**
     * Mirrors iOS's `GuardedReflectionEngine.Response`. A refusal is not a message from Aura —
     * it is the conversation ending — so it is kept out of [ReflectionMessage] rather than
     * shoehorned in as one, which would put the crisis card in a transcript a coordinator might
     * persist.
     */
    sealed class Response {
        data class Message(val message: ReflectionMessage) : Response()
        data object Refusal : Response()
    }

    /** The one path a user reply may take toward the composer. */
    fun reply(
        message: UserAuthoredText,
        context: ReflectionContext,
        transcript: List<ReflectionMessage>,
    ): Response {
        if (interlock.evaluate(message.raw) is CrisisInterlockOutcome.Refuse) {
            // G3 — first, unconditional. A distressed user must never be held out of their own
            // phone by this app; "show the card, then release the shields" is a race the user
            // loses, so this runs before anything else on this branch.
            shields.releaseAllShields()
            // G4 — a count, and nothing else. Not the text, not the term, not a timestamp.
            counter.recordCrisisEncounter()
            // No model/composer call happens on this branch. That is the entire point.
            return Response.Refusal
        }
        return Response.Message(engine.reply(message, context, transcript))
    }
}
