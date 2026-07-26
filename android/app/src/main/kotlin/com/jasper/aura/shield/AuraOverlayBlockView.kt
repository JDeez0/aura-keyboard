package com.jasper.aura.shield

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.PixelFormat
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import com.jasper.aura.AuraLog
import com.jasper.aura.R
import com.jasper.aura.core.shield.ShieldConfig

/**
 * The `TYPE_APPLICATION_OVERLAY` block surface. **The fallback, not the primary path.**
 *
 * ⚠️ NOT COMPILED. NOT RUN. AND NOT WIRED UP — see the TODO at the bottom.
 *
 * ## Why this is the fallback
 *
 * [AuraUsageMonitorService.presentBlock] carries the full argument. In summary, against
 * [BlockActivity]:
 *
 * | | Overlay (this class) | Full-screen Activity |
 * |---|---|---|
 * | Survives the service being killed | **No** — the window is owned by the process | **Yes** — ActivityManager owns it |
 * | Can be suppressed by the app underneath | **Yes** — `Window.setHideOverlayWindows` / `HIDE_OVERLAY_WINDOWS`, Android 12+ *(medium confidence, unverified)* | No |
 * | Works over system permission dialogs | **No** — blocked since Android 12 | Yes |
 * | Play review posture | Scrutinised for clickjacking | Expected pattern |
 * | Latency | Marginally lower — no activity start | ~1 frame more |
 * | Needs SYSTEM_ALERT_WINDOW | Yes | **Also yes** — it is the BAL exemption the launch relies on |
 *
 * The last row is the one that removes the usual argument for overlays. Aura needs
 * `SYSTEM_ALERT_WINDOW` either way, so the overlay buys no permission saving — only the
 * drawbacks.
 *
 * ## When this path is nevertheless needed
 *
 * If spike B finds a device family where the activity launch is silently dropped from the monitor
 * service — plausible on One UI, which is more aggressive about background starts than stock — the
 * overlay is what is left. It should be selected per-device by measurement, not per-build by a
 * flag someone guessed at.
 *
 * ## The clickjacking rule this window must obey
 *
 * `FLAG_NOT_TOUCH_MODAL` is **not** set: the overlay must consume touches over its own bounds, or
 * the user is tapping through it into the app underneath, which is the definition of the
 * clickjacking pattern Play enforces against. `FLAG_NOT_FOCUSABLE` is likewise not set, so the
 * back key reaches this window rather than the app behind it.
 */
class AuraOverlayBlockView(private val context: Context) {

    private var attached: LinearLayout? = null

    @SuppressLint("InflateParams")
    fun show(onEndAll: () -> Unit) {
        if (attached != null) return

        val windowManager = context.getSystemService(WindowManager::class.java) ?: return

        val view = LinearLayout(context).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(android.graphics.Color.BLACK)
            setPadding(48, 48, 48, 48)

            addView(
                TextView(context).apply {
                    text = context.getString(R.string.block_title)
                    textSize = 24f
                    gravity = Gravity.CENTER
                },
            )
            addView(
                TextView(context).apply {
                    text = ShieldConfig.DEFAULT_BLOCK_MESSAGE
                    textSize = 16f
                    gravity = Gravity.CENTER
                },
            )
            // AB-2 applies here exactly as it does on BlockActivity. An overlay with no exit is
            // the single worst thing this codebase could produce.
            addView(
                Button(context).apply {
                    text = context.getString(R.string.block_end_now)
                    setOnClickListener { hide(); onEndAll() }
                },
            )
        }

        val params = WindowManager.LayoutParams(
            WindowManager.LayoutParams.MATCH_PARENT,
            WindowManager.LayoutParams.MATCH_PARENT,
            // TYPE_APPLICATION_OVERLAY, API 26+. The pre-Oreo types (TYPE_SYSTEM_ALERT,
            // TYPE_SYSTEM_OVERLAY, TYPE_PHONE) were withdrawn from third-party apps in Oreo,
            // which is one of the three reasons minSdk is 26.
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY,
            // Deliberately no FLAG_NOT_TOUCH_MODAL and no FLAG_NOT_FOCUSABLE — see the class
            // header. FLAG_SECURE for the same Recents/screenshot reason as BlockActivity.
            WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON or
                WindowManager.LayoutParams.FLAG_SECURE,
            PixelFormat.OPAQUE,
        )

        try {
            windowManager.addView(view, params)
            attached = view
        } catch (e: WindowManager.BadTokenException) {
            // SYSTEM_ALERT_WINDOW was revoked, or an OEM refused the window type.
            AuraLog.w("overlay refused")
        }
    }

    fun hide() {
        val view = attached ?: return
        attached = null
        try {
            context.getSystemService(WindowManager::class.java)?.removeView(view)
        } catch (e: IllegalArgumentException) {
            // Already gone — the process was killed and restarted, or the window manager dropped
            // it. Nothing to do.
        }
    }

    // TODO — NOT WIRED UP, AND DELIBERATELY SO.
    //
    // Nothing constructs this class. Selecting between the activity and the overlay path needs a
    // per-device signal that does not exist yet: whether `startActivity` from the monitor service
    // actually produced a visible window. That is measurable (StrictMode's
    // `detectBlockedBackgroundActivityLaunches`, plus an ActivityLifecycleCallbacks confirmation
    // that BlockActivity reached onResume within a deadline) and it is spike B's job to
    // characterise it first.
    //
    // Wiring it now would mean choosing a fallback policy from a machine with no device, which is
    // exactly the kind of guess this scaffold is meant not to make. Blocker: spike B.
}
