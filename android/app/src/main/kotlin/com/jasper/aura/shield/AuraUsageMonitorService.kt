package com.jasper.aura.shield

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.app.usage.UsageEvents
import android.app.usage.UsageStatsManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.provider.Settings
import com.jasper.aura.AuraLog
import com.jasper.aura.R
import com.jasper.aura.core.shield.ShieldState
import java.time.Instant
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

/**
 * Detects when a shielded app comes to the foreground, and puts the block screen over it.
 *
 * ⚠️ NOT COMPILED. NOT RUN. NOT TESTED.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * WHY THIS IS NOT AN ACCESSIBILITY SERVICE
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * Every naive Android app-blocker tutorial reaches for `AccessibilityService`, because it gets
 * `TYPE_WINDOW_STATE_CHANGED` with ~100 ms latency instead of this class's ~500 ms polling. Aura
 * does not, for two independent reasons, either of which alone would be sufficient:
 *
 * **(a) Play policy.** Google's Accessibility API policy:
 *
 *   > "Any use of the Accessibility API that enables an app to autonomously initiate, plan, and
 *   > execute actions or decisions is strictly prohibited"
 *
 *   — https://support.google.com/googleplay/android-developer/answer/10964491 (accessed
 *   2026-07-26). Apps declaring `isAccessibilityTool="true"` are exempt for their core purpose,
 *   and that flag requires supporting people with disabilities to be the app's **primary
 *   purpose**, made obvious in the store listing. Aura cannot honestly claim that. An app-blocker
 *   autonomously initiating and executing a decision to block an app is, on a plain reading, the
 *   prohibited behaviour.
 *
 * **(b) The platform is closing it.** Android 17's Advanced Protection Mode revokes
 * AccessibilityService from non-accessibility apps and prevents users re-granting it while AAPM
 * is on: "any non-accessibility app that already has the permission will have its privileges
 * automatically revoked when AAPM is active" — named categories include "monitoring apps".
 * (https://thehackernews.com/2026/03/android-17-blocks-non-accessibility.html, 2026-03.)
 *
 * There is a third reason that has nothing to do with policy: an AccessibilityService reads the
 * content of every window on the device. `docs/audits/threat-model.md` exists to keep Aura from
 * being stalkerware, and that capability is the stalkerware capability.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * WHAT `UsageStatsManager` COSTS, AND HOW THIS CLASS PAYS IT DOWN
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * `queryEvents` returns the complete sequence of app launches: every dating app, health app,
 * bank, and messaging app the user opens, with sub-second timestamps. That is *far* more than
 * Aura needs and considerably more than iOS's Screen Time integration ever sees — iOS hands Aura
 * opaque tokens precisely so it cannot enumerate the user's apps.
 *
 * The mitigation is in this loop, and it is the reason [pollOnce] is written the way it is:
 *
 *  * The only question asked of an event is `ShieldState.isShielded(pkg, now)`, which returns a
 *    `Boolean`. `ShieldStateTest.isShieldedReturnsOnlyABoolean` pins that signature.
 *  * No `UsageEvents.Event` and no package name is retained past the iteration that reads it.
 *    There is no list, no cache, no "recent apps" field on this service.
 *  * Nothing derived from a usage event is written to disk, ever. Not a count, not a histogram.
 *  * The query window is two seconds wide, so the loop cannot accidentally become a history
 *    reader.
 *  * The service runs **only while a lockout is active** and stops itself otherwise, so for the
 *    overwhelming majority of the day Aura is not reading usage stats at all.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * THE THING THAT WILL BREAK: OEM BATTERY MANAGEMENT
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * A `FOREGROUND_SERVICE_SPECIAL_USE` service is killed by Samsung, Xiaomi and OPPO power managers
 * under default settings. `docs/android/feasibility.md` §6 spike B measures exactly this and has
 * not been run.
 *
 * The design consequence is that **the block is best-effort and must never be presented to the
 * user as a guarantee**. State is persisted on every change, the boot receiver restarts the
 * service, and `InterventionOutcome.DegradeReason.MONITOR_SERVICE_UNAVAILABLE` exists so the
 * product can say so honestly. Aura does not request `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.
 */
class AuraUsageMonitorService : Service() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    private var pollJob: Job? = null

    private lateinit var store: ShieldStateStore
    private lateinit var usageStats: UsageStatsManager

    override fun onCreate() {
        super.onCreate()
        store = ShieldStateStore(this)
        usageStats = getSystemService(UsageStatsManager::class.java)
        createNotificationChannel()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        // `startForeground` must be called within a few seconds of `startForegroundService` or
        // the system throws ForegroundServiceDidNotStartInTimeException. Do it first, before any
        // work that could fail.
        startForegroundCompat()

        if (intent?.action == ACTION_END_ALL) {
            // AB-2: "unconditional 'End all shields now', ≤ 2 taps, no credential, works offline."
            // Reachable from the foreground notification, which is the fewest taps available.
            store.update { it.releasingEverything() }
        }

        if (store.load(Instant.now()).lockouts.isEmpty()) {
            stopSelfAndForeground()
            return START_NOT_STICKY
        }

        if (pollJob?.isActive != true) {
            pollJob = scope.launch { pollLoop() }
        }

        // START_STICKY: if the OEM kills us, ask the system to bring us back. It often will not,
        // which is what spike B is measuring, but asking costs nothing.
        return START_STICKY
    }

    override fun onDestroy() {
        scope.cancel()
        super.onDestroy()
    }

    // ---------------------------------------------------------------------------------------
    // The loop
    // ---------------------------------------------------------------------------------------

    private suspend fun pollLoop() {
        while (scope.isActive) {
            val now = Instant.now()
            val state = store.load(now)

            if (state.lockouts.isEmpty()) {
                stopSelfAndForeground()
                return
            }

            pollOnce(state, now)
            delay(POLL_INTERVAL_MILLIS)
        }
    }

    /**
     * One poll.
     *
     * ⚠️ Read the retention rules in the class header before changing anything here. The absence
     * of any local variable holding a package name beyond the `if` that tests it is deliberate.
     */
    private fun pollOnce(state: ShieldState, now: Instant) {
        val end = System.currentTimeMillis()
        val begin = end - QUERY_WINDOW_MILLIS

        val events = try {
            usageStats.queryEvents(begin, end)
        } catch (e: SecurityException) {
            // PACKAGE_USAGE_STATS was revoked while running. The user can do this at any time and
            // it is their right to. Stop rather than spin.
            AuraLog.w("usage access revoked")
            stopSelfAndForeground()
            return
        }

        val event = UsageEvents.Event()
        while (events.hasNextEvent()) {
            events.getNextEvent(event)
            if (event.eventType != UsageEvents.Event.ACTIVITY_RESUMED) continue

            val packageName = event.packageName ?: continue

            // Never block Aura's own screens. Without this the block screen blocks itself, which
            // is a lockout with no exit.
            if (packageName == this.packageName) continue

            // The only question. A Boolean in, nothing retained out.
            if (!state.isShielded(packageName, now)) continue

            presentBlock(packageName)
            return
        }
    }

    /**
     * Put the block screen in front of the user.
     *
     * ## Activity, not overlay — and why, given the OEM concerns
     *
     * The task brief asked which of `TYPE_APPLICATION_OVERLAY` and a full-screen `Activity` is
     * more robust. This is an `Activity`, for four reasons:
     *
     *  1. **An overlay dies with the process; an activity does not.** A `WindowManager` view is
     *     owned by this service. When an OEM power manager kills the service — the failure mode
     *     spike B expects — the overlay vanishes instantly and the user is silently back in the
     *     app. An `Activity` is managed by the system's ActivityManager and stays on screen after
     *     its launching service is gone. Given that the service being killed is the *expected*
     *     failure, the surface that survives it is the right one.
     *  2. **Overlays can be suppressed by the app underneath.** Android 12 added
     *     `Window.setHideOverlayWindows(true)` with the `HIDE_OVERLAY_WINDOWS` permission, which
     *     hides `TYPE_APPLICATION_OVERLAY` windows from other apps over the caller's own window.
     *     Banking and payment apps use it. An app that opts out of being covered cannot be
     *     blocked by an overlay — and social apps adopting it would be a silent, un-noticed
     *     regression. *(Medium confidence: the reference page for this API could not be retrieved
     *     during this pass. Verify before relying on the reasoning.)*
     *  3. **Android 12+ already blocks overlays over system permission dialogs**, which is
     *     precisely where a user trying to grant Aura a permission would be.
     *  4. **Play reads overlays as a clickjacking risk**, and an activity is the surface reviewers
     *     expect for "app tells the user it has blocked something".
     *
     * The overlay path is kept as a fallback in [AuraOverlayBlockView] for devices where the
     * activity launch is dropped. Spike B must measure both.
     *
     * ## Why this call is legal at all
     *
     * A background activity launch. The exemption relied on is **not** "we are a foreground
     * service" — that is not on Google's exemption list and has not been since Android 10. It is:
     *
     *   > "The app has the SYSTEM_ALERT_WINDOW permission granted by the user."
     *   — https://developer.android.com/guide/components/activities/background-starts
     *     (accessed 2026-07-26)
     *
     * So Aura needs the overlay permission *even though the primary block surface is an
     * activity*. That is a non-obvious coupling and it is why
     * `DegradeReason.OVERLAY_PERMISSION_NOT_GRANTED` is not an optional-polish case.
     */
    private fun presentBlock(packageName: String) {
        if (!Settings.canDrawOverlays(this)) {
            // No BAL exemption, so `startActivity` would be silently dropped.
            //
            // TODO — NO DEGRADED PATH IMPLEMENTED. The design says: post the high-importance
            // notification described by `DegradeReason.OVERLAY_PERMISSION_NOT_GRANTED` and stop
            // the service. That needs the notification surface, which is a host-app workstream.
            // Blocker: notifications not built.
            AuraLog.w("cannot draw overlays; block not presented")
            return
        }

        val intent = Intent(this, BlockActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
            addFlags(Intent.FLAG_ACTIVITY_NO_ANIMATION)
            // The blocked package is passed so the block screen can name the app. It is a package
            // name, not user text, and it is not persisted by the receiving activity.
            putExtra(BlockActivity.EXTRA_BLOCKED_PACKAGE, packageName)
        }
        try {
            startActivity(intent)
        } catch (e: SecurityException) {
            AuraLog.w("block activity launch refused")
        }
    }

    // ---------------------------------------------------------------------------------------
    // Foreground notification
    // ---------------------------------------------------------------------------------------

    private fun startForegroundCompat() {
        val endAll = PendingIntent.getService(
            this,
            0,
            Intent(this, AuraUsageMonitorService::class.java).setAction(ACTION_END_ALL),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

        val notification: Notification = Notification.Builder(this, CHANNEL_ID)
            .setContentTitle(getString(R.string.shield_notification_title))
            .setSmallIcon(android.R.drawable.ic_lock_idle_lock)
            // AB-2's "≤ 2 taps, no credential": the escape hatch is an action on the very
            // notification the shield puts up. It must never gain a confirmation dialog that
            // asks for anything.
            .addAction(
                Notification.Action.Builder(
                    null,
                    getString(R.string.shield_notification_end_now),
                    endAll,
                ).build(),
            )
            .setOngoing(true)
            // No content text naming which apps are held: a notification is visible on the lock
            // screen, and "Aura is holding Instagram and Hinge" on a lock screen is a disclosure
            // to whoever picks up the phone (threat model T1, T3).
            .build()

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun createNotificationChannel() {
        val channel = NotificationChannel(
            CHANNEL_ID,
            getString(R.string.shield_channel_name),
            // DEFAULT, not HIGH. The shield notification is a persistent status, not an alert.
            //
            // Explicitly NOT a `Notification.CallStyle` notification, which
            // `planning/archive/ios-android-reality.md` suggests as the analogue of iOS Time
            // Sensitive: using a call-style notification for a wellness nudge is the deceptive-
            // notification pattern Play enforces against.
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = getString(R.string.shield_channel_description)
            setShowBadge(false)
            lockscreenVisibility = Notification.VISIBILITY_SECRET
        }
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    private fun stopSelfAndForeground() {
        pollJob?.cancel()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        stopSelf()
    }

    companion object {
        const val ACTION_END_ALL = "com.jasper.aura.action.END_ALL_SHIELDS"

        private const val CHANNEL_ID = "aura.shield"
        private const val NOTIFICATION_ID = 1

        /**
         * 500 ms.
         *
         * `docs/android/feasibility.md` §1.5 estimates ~0.5–1.5 s from app launch to block screen
         * on this approach, and spike B's pass bar is p95 < 1.5 s. Polling faster does not help
         * much (the launch animation dominates) and costs battery on a service that is already
         * the most likely thing on the device to be killed for using it.
         */
        private const val POLL_INTERVAL_MILLIS = 500L

        /** Two seconds, so a missed tick is still covered and no history is ever read. */
        private const val QUERY_WINDOW_MILLIS = 2_000L

        /** Start the monitor. Called when a lockout begins and from the boot receiver. */
        fun start(context: Context) {
            val intent = Intent(context, AuraUsageMonitorService::class.java)
            context.startForegroundService(intent)
        }
    }
}
