package com.jasper.aura.rules

import android.content.Context
import com.jasper.aura.core.rules.RuleEvaluationContext
import com.jasper.aura.core.rules.RuleStoring
import com.jasper.aura.core.rules.RulesDocument
import com.jasper.aura.core.rules.RulesDocumentStore
import com.jasper.aura.core.signal.AuraSignal
import com.jasper.aura.core.signal.RuleId
import java.time.Instant

/**
 * The one rules store the app uses, and the one place [RuleEvaluationContext] is assembled.
 *
 * ⚠️ NOT COMPILED. NOT RUN. (No Android SDK on this box — see `AndroidRulesFileStore`'s header.)
 * The logic it delegates to is tested; this is a lazy singleton and a struct-filler.
 *
 * ## Why a singleton is safe here, having checked rather than assumed
 *
 * A process-wide cache of a file-backed store is a staleness bug the moment two processes exist.
 * `AndroidManifest.xml` declares no `android:process` on any component — not on the IME, not on
 * the monitor service, not on the block screen, not on the host activity — so the IME, the editor
 * and the intervention are all the same JVM. Checked, not assumed, because the failure mode (the
 * IME evaluating against rules the user edited ten minutes ago) is silent.
 *
 * `RulesDocumentStore` itself holds no cached document, so even if that ever stopped being true,
 * the worst case is two stores contending on a rename rather than two stores disagreeing about
 * what the rules are.
 */
object AuraRules {

    @Volatile
    private var instance: RuleStoring? = null

    /**
     * ## Main-thread reads, and why they are tolerated here but not in the IME
     *
     * `MainActivity`, `InterventionActivity` and `BlockActivity` all call [load] on the main
     * thread. That is a disk read on the UI thread and it would trip
     * `StrictMode.ThreadPolicy.detectDiskReads` if one were installed (`AuraApplication` currently
     * installs a `VmPolicy` only, with `penaltyLog`).
     *
     * It is accepted for those three because the document is a few kilobytes, the alternative is
     * an asynchronous load that leaves a full-screen intervention blank for a frame, and a blank
     * intervention is a worse failure than a sub-millisecond read.
     *
     * It is **not** accepted in `AuraInputMethodService`, which does the same read inside
     * `withContext(Dispatchers.IO)`. The difference is that the IME's caller is the user's typing
     * latency: a filesystem hiccup there is felt on every keystroke, and a keyboard that stutters
     * is a worse product failure than a missed nudge.
     */
    fun store(context: Context): RuleStoring =
        instance ?: synchronized(this) {
            instance ?: RulesDocumentStore(AndroidRulesFileStore(context)).also { instance = it }
        }

    /**
     * Everything the evaluator needs that is not a rule or a signal.
     *
     * Assembled here rather than in `AuraInputMethodService` so the IME's edit stays four lines,
     * and so the two places that evaluate (the IME on the sampling pass, and — when it exists —
     * the host app on foreground) cannot drift apart in what they pass.
     *
     * `activeRuleIds` comes from the *shield* store, not from this one. A rule with a running
     * lockout must not fire again on top of itself, and the authority on "is a lockout running" is
     * the file the monitor service polls, not a rules-store field that would have to be kept in
     * step with it.
     */
    fun evaluationContext(
        document: RulesDocument,
        activeRuleIds: Set<RuleId>,
        recentSignals: List<AuraSignal>,
        now: Instant,
    ): RuleEvaluationContext = RuleEvaluationContext(
        now = now,
        recentSignals = recentSignals,
        lastFired = document.lastFiredLookup,
        activeRuleIds = activeRuleIds,
        snoozedUntil = document.snoozeLookup,
        globalPauseUntil = document.globalPauseUntil,
    )
}
