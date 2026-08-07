package com.jasper.aura

import android.app.Application
import android.content.Context
import com.jasper.aura.ime.EditorInfoMapper
import com.jasper.aura.shield.CriticalAppResolver

/**
 * ⚠️ NOT COMPILED. NOT RUN.
 *
 * Does two things in [onCreate], both of which exist to make failures loud on a developer's device
 * rather than silent in production, and holds the one process-wide object Aura has.
 */
class AuraApplication : Application() {

    /**
     * The AB-4 critical-app resolver — see [CriticalAppResolver] for what it does and why nothing
     * was doing it before.
     *
     * **What is shared here is the resolver, not its answer.** The resolver holds no state beyond
     * a `Context`; every call to `resolveNow`/`startingShield` re-asks the platform which app is
     * currently the dialer, the SMS app and so on, because the user can change any of those at any
     * time. Caching a [com.jasper.aura.core.shield.CriticalAppPolicy] anywhere — here, in an
     * activity field, in a companion object — reintroduces exactly the bug this class exists to
     * prevent, and it would be an invisible one.
     *
     * `by lazy` rather than construction in [onCreate] so that a process started for the IME does
     * not build one it never uses. Construction is a field assignment; there is no work to defer
     * beyond that, but there is no reason to do it either.
     *
     * ⚠️ **The user-additions provider is still empty**: AB-4's "the user's chosen bank/health
     * apps" needs a settings store, which does not exist. The provider is a lambda so that wiring
     * it later cannot accidentally snapshot the set at process start.
     */
    val criticalApps: CriticalAppResolver by lazy {
        CriticalAppResolver(this, userAdded = { emptySet() })
    }

    override fun onCreate() {
        super.onCreate()

        if (BuildConfig.DEBUG) {
            // 1. Pin the transcribed platform constants.
            //
            // `:core` restates `android.text.InputType`'s values as Kotlin literals so the S4
            // matrix can be tested without an SDK. A transcription error there is SILENT — the
            // password gate would simply stop firing. This is the only check that can catch it
            // until an instrumented test exists. See EditorInfoMapper.
            EditorInfoMapper.assertTranscribedConstantsMatchPlatform()

            // `StrictMode.VmPolicy.Builder.detectBlockedBackgroundActivityLaunches()` does not
            // exist on any Android SDK level (checked against android-35's android.jar) — the
            // platform's default behaviour on a refused background-activity launch is to drop it
            // silently, with no StrictMode hook to observe. Spike A's actual signal is the
            // platform's own logcat line (tag ActivityTaskManager, "Background activity start
            // denied") when the IME attempts the launch — observe that directly with `adb logcat`
            // rather than through in-process instrumentation.
        }
    }

    companion object {
        /**
         * The critical-app resolver, from anywhere with a `Context`.
         *
         * The whole of Aura's dependency injection, and it is a cast on purpose: an activity or a
         * service that needs the resolver gets it from the one place that owns it, rather than
         * constructing its own and being tempted to keep the result.
         *
         * Intended use, at every site that applies a shield:
         *
         * ```kotlin
         * val resolver = AuraApplication.criticalApps(this)
         * val now = Instant.now()
         * store.update { resolver.startingShield(it, ruleId, config, now) }
         * ```
         *
         * ⚠️ **Not wired at the one site that needs it.** `InterventionActivity`'s "hold" button
         * still has a `TODO — NOT WIRED`, because that file belongs to the rules-store change
         * running in parallel and its other blocker (`config`, from the rules store) is that
         * change's to resolve. Filed as an issue. Until it is wired, no shield is ever applied at
         * all, so the AB-4 gap is not currently reachable — but it becomes reachable on the same
         * commit that makes shielding work, which is the wrong order to leave it in.
         */
        fun criticalApps(context: Context): CriticalAppResolver =
            (context.applicationContext as AuraApplication).criticalApps
    }
}
