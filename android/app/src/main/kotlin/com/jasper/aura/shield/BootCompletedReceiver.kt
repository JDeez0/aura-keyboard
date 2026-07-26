package com.jasper.aura.shield

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.jasper.aura.AuraLog
import java.time.Instant

/**
 * Resumes an in-flight lockout after a reboot or an app update.
 *
 * ⚠️ NOT COMPILED. NOT RUN.
 *
 * ## Why this is not `directBootAware`
 *
 * `BOOT_COMPLETED` is delivered after the user unlocks on a file-based-encryption device unless
 * the receiver is `directBootAware`, in which case `LOCKED_BOOT_COMPLETED` arrives earlier — but
 * a direct-boot-aware receiver can only read device-encrypted storage, and Aura's shield store
 * lives in credential-encrypted storage on purpose (see [ShieldStateStore]). Moving it to DE so
 * a lockout could resume 20 seconds sooner would put the user's list of shielded apps in storage
 * readable before first unlock. Not a trade worth making.
 *
 * The consequence, stated plainly so nobody treats it as a bug: **a lockout does not resume until
 * the user unlocks the device after a reboot.** A user who wants out of a hold can reboot and
 * have a few seconds. That is consistent with `00-v1-scope.md` §A.4 ("user-overridable by
 * design") and with AB-1 — Aura is not supposed to be unbeatable.
 */
class BootCompletedReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action
        if (action != Intent.ACTION_BOOT_COMPLETED && action != Intent.ACTION_MY_PACKAGE_REPLACED) {
            return
        }

        // Only start the service if there is actually something to hold. Starting a foreground
        // service on every boot regardless would be a persistent notification for no reason,
        // which is a Play-review and user-trust liability and a battery cost with no benefit.
        val state = ShieldStateStore(context).load(Instant.now())
        if (state.lockouts.isEmpty()) return

        AuraLog.d("resuming hold after boot")
        AuraUsageMonitorService.start(context)
    }
}
