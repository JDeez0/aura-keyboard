package com.jasper.aura.shield

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import com.jasper.aura.R
import com.jasper.aura.core.shield.ShieldConfig
import com.jasper.aura.rules.AuraRules
import java.time.Duration
import java.time.Instant

/**
 * The block screen. Shown over an app the user asked Aura to hold.
 *
 * ⚠️ NOT COMPILED. NOT RUN.
 *
 * See [AuraUsageMonitorService.presentBlock] for why this is an `Activity` and not a
 * `TYPE_APPLICATION_OVERLAY` window, and [AuraOverlayBlockView] for the fallback.
 *
 * ## What this screen must never become
 *
 * `docs/audits/threat-model.md` AB-1 is "*the* line": **no secret may ever gate Aura's own
 * controls.** No PIN, no password, no "are you sure" that requires anything the user might not
 * have. AB-2 requires an unconditional "end all holds" in ≤ 2 taps, no credential, working
 * offline. Both are on this screen, and both are the reason the "let me back in" button has no
 * confirmation dialog and no delay beyond the permitted cooling-off.
 *
 * The reason is not usability. It is that Aura's capability set — total input visibility,
 * emotional inference, app restriction — *is* the stalkerware capability set, and the only thing
 * separating the two is that Aura can always be switched off by the person holding the phone. A
 * lock on this screen would remove that.
 *
 * ## FLAG_SECURE
 *
 * Set, so this screen does not appear in the Recents thumbnail and cannot be screenshotted. A
 * Recents card reading "You asked Aura to hold this" is visible to anyone who picks up the phone
 * — threat model T1 (thief with an unlocked device) and T3 (abusive partner with the passcode).
 * iOS's equivalent is the `sceneWillResignActive` blur; Android's is one flag and there is no
 * excuse for not setting it.
 */
class BlockActivity : Activity() {

    private var countdown: TextView? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        // Keep the screen on while the block is up: a screen that times out mid-block means the
        // user unlocks straight back into the app they were held out of.
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)

        val blockedPackage = intent?.getStringExtra(EXTRA_BLOCKED_PACKAGE)
        val store = ShieldStateStore(this)
        val lockout = blockedPackage?.let { store.load(Instant.now()).lockoutFor(it, Instant.now()) }

        if (lockout == null) {
            // The lockout expired between the monitor deciding to block and this activity
            // starting. Do not show a block screen for a hold that is over.
            finish()
            return
        }

        // THE USER'S OWN MESSAGE, looked up by rule id rather than read from the shield store.
        //
        // `lockout.blockMessage` is empty by design: `ShieldStateCodec` does not persist it,
        // because putting user-authored prose in the file the monitor service reads on every poll
        // was the wrong trade. The message belongs to the rule, and the rule lives in the rules
        // store — so this screen resolves it here, on the one occasion it is actually shown.
        //
        // Falls back to the default copy when the rule has been deleted while its lockout is still
        // running, which is a real sequence: the user can delete a rule from the editor at any
        // time, and AB-2 means the hold must still be endable.
        val ruleMessage = AuraRules.store(this).load().document
            .rule(lockout.ruleId)
            ?.shield?.blockMessage
            ?.takeIf { it.isNotBlank() }

        setContentView(
            buildView(
                remaining = Duration.between(Instant.now(), lockout.endsAt),
                message = ruleMessage ?: ShieldConfig.DEFAULT_BLOCK_MESSAGE,
            ),
        )
    }

    override fun onBackPressed() {
        // Back must not dismiss the block, or the block is a suggestion. It does not trap the
        // user: "let me back in" is on screen, always, one tap away.
        //
        // Deliberately NOT `moveTaskToBack` and NOT a home-button intercept — those cannot be
        // intercepted anyway, and the design accepts that. `00-v1-scope.md` §A.4 says Aura is
        // "user-overridable by design"; the user going home is them overriding it, which is fine.
        // What is not fine is the block silently evaporating on a stray back press.
    }

    private fun buildView(remaining: Duration, message: String): View {
        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setPadding(48, 48, 48, 48)
        }

        root.addView(
            TextView(this).apply {
                text = getString(R.string.block_title)
                textSize = 24f
                gravity = Gravity.CENTER
            },
        )

        root.addView(
            TextView(this).apply {
                // The user's own words, resolved from the rules store in `onCreate`.
                text = message
                textSize = 16f
                gravity = Gravity.CENTER
            },
        )

        countdown = TextView(this).apply {
            text = getString(R.string.block_time_remaining, formatRemaining(remaining))
            gravity = Gravity.CENTER
        }
        root.addView(countdown)

        // AB-2. Always present, no credential, no confirmation.
        root.addView(
            Button(this).apply {
                text = getString(R.string.block_end_now)
                setOnClickListener {
                    // Releases EVERYTHING, not just this app's hold. A per-app release would mean
                    // a user in distress tapping through several screens to get their phone back.
                    ShieldStateStore(this@BlockActivity).update { it.releasingEverything() }
                    finish()
                }
            },
        )

        return root
    }

    /**
     * Whole minutes only.
     *
     * A second-by-second countdown turns a cooling-off period into a stopwatch to stare at, which
     * is the opposite of what this screen is for.
     */
    private fun formatRemaining(remaining: Duration): String {
        val minutes = maxOf(1, remaining.toMinutes())
        if (minutes < 60) return "$minutes min"
        val hours = remaining.toHours()
        return "$hours hr"
    }

    companion object {
        const val EXTRA_BLOCKED_PACKAGE = "com.jasper.aura.extra.BLOCKED_PACKAGE"
    }
}
