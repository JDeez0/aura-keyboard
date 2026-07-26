package com.jasper.aura.intervention

import android.app.Activity
import android.os.Bundle
import android.view.Gravity
import android.view.WindowManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import com.jasper.aura.AuraLog
import com.jasper.aura.R
import com.jasper.aura.core.rules.Rule
import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.rules.AuraRules
import com.jasper.aura.shield.AuraUsageMonitorService
import com.jasper.aura.shield.CriticalAppResolver
import com.jasper.aura.shield.ShieldStateStore
import java.time.Instant

/**
 * The full-screen intervention, launched **by the IME** over whatever app the user is typing in.
 *
 * ⚠️ NOT COMPILED. NOT RUN.
 *
 * This activity is the product's whole reason for existing on Android. `00-v1-scope.md` §B-3
 * records "real-time content → dynamic app-disable" as "Never (consumer)"; that "never" is an iOS
 * fact, and this class is the Android answer to it. See the citation block at the top of
 * `AuraInputMethodService` for the specific background-activity-launch exemption that makes the
 * launch legal.
 *
 * ## What this screen may say, and what it may never say
 *
 * `docs/claims-language.md` and the state AI-therapy statutes both bear on the copy here, and the
 * line is not stylistic:
 *
 *  * **Permitted:** "Take a moment." A prompt about the *action*, making no claim about the
 *    person.
 *  * **Forbidden:** anything that renders an assessment on screen. "It sounds like you're upset",
 *    "This message looks angry", "You seem escalated" are all mental-state assessments displayed
 *    to a user, which is the capability `planning/00-v1-scope.md` §B-1 defers permanently and
 *    which Illinois HB 1806 §20 names directly. The FDA general-wellness exclusion turns on
 *    intended use, and a sentence describing the user's emotional state is a different intended
 *    use from a sentence suggesting a pause.
 *  * **Forbidden:** showing the score, the level, the matched words, or the text. Nothing derived
 *    from what was typed appears on this screen. The Intent carries a rule id and nothing else.
 *
 * ## What is NOT here
 *
 * **No crisis card.** Gate S1 suppresses the entire pipeline on a crisis-vocabulary match, so this
 * activity is never reached in that case — by construction, not by a check. `docs/safety-gates.md`
 * gives three independent reasons the keyboard must not show a resource card, and the card lives
 * in the host app's conversation only. Do not "simplify" this by adding one here.
 */
class InterventionActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        // The user's half-written message is on screen behind this. A Recents thumbnail of this
        // activity would capture it. Threat model T1/T3.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)

        // The contract, enforced at the receiving end as well as the sending one: a validated
        // `[a-z0-9-]` slug, never text. An Intent extra is an IPC payload; anything that fails
        // `RuleId.validating` did not come from this app's own IME and is dropped.
        val rule = resolveRule(intent?.getStringExtra(EXTRA_RULE_ID))

        setContentView(
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                setPadding(48, 48, 48, 48)

                addView(
                    TextView(this@InterventionActivity).apply {
                        text = getString(R.string.intervention_title)
                        textSize = 28f
                        gravity = Gravity.CENTER
                    },
                )

                // THE USER'S OWN MESSAGE. `Rule.botMessage` is "what the user wants Aura to say
                // when this rule fires, verbatim", and it is the "shapes what the bot says" half
                // of §G — the single most important string on this screen.
                //
                // `.raw` is read deliberately. `UserAuthoredText.toString()` returns a length
                // class precisely so that interpolation cannot leak the text by accident; this is
                // the one screen the text is *for*, so the unwrap is explicit and local.
                addView(
                    TextView(this@InterventionActivity).apply {
                        text = (rule?.botMessage?.raw ?: Rule.DEFAULT_BOT_MESSAGE)
                        textSize = 17f
                        gravity = Gravity.CENTER
                        setPadding(0, 32, 0, 32)
                    },
                )

                addView(
                    Button(this@InterventionActivity).apply {
                        text = getString(R.string.intervention_dismiss)
                        // Always available, no delay, no confirmation. AB-1: no secret may gate
                        // Aura's own controls, and that includes "are you sure you want to keep
                        // typing".
                        setOnClickListener { finish() }
                    },
                )

                addView(
                    Button(this@InterventionActivity).apply {
                        text = getString(R.string.intervention_hold)
                        // A rule with no apps picked cannot hold anything. Offering the button
                        // anyway and doing nothing would be the worst of the available options —
                        // `InterventionOutcome.DegradeReason.NO_APPS_SELECTED` exists to say this
                        // out loud, and the editor says it too.
                        isEnabled = rule?.canShield == true
                        setOnClickListener {
                            if (rule != null) applyShield(rule)
                            finish()
                        }
                    },
                )
            },
        )
    }

    /**
     * A rule id from an `Intent` is untrusted input until [RuleId.validating] has seen it.
     *
     * Returns `null` — and the screen falls back to the default copy — rather than finishing, for
     * three cases that are all real: the rule was deleted between firing and this activity
     * starting, the store is unreadable, or the extra is missing. A blank screen or an instant
     * `finish()` would look to the user like Aura crashed.
     */
    private fun resolveRule(raw: String?): Rule? {
        val id = try {
            RuleId.validating(raw ?: return null)
        } catch (e: IllegalArgumentException) {
            AuraLog.w("intervention received an invalid rule id")
            return null
        }
        return AuraRules.store(this).load().document.rule(id)
    }

    /**
     * Apply this rule's shield, with a freshly-resolved exemption set.
     *
     * [CriticalAppResolver.startingShield] is the only supported entry point — it re-resolves the
     * OS-assigned dialer / SMS / emergency roles on every application, because the user can change
     * their default dialer at any time and AB-4's exemption must not be a stale snapshot.
     */
    private fun applyShield(rule: Rule) {
        val now = Instant.now()
        val resolver = CriticalAppResolver(this)
        val after = ShieldStateStore(this).update { current ->
            resolver.startingShield(current, rule.id, rule.shield, now)
        }
        // `starting` is a silent no-op when every selected app turned out to be exempt, when the
        // concurrent-lockout cap is reached, or when the rule already has one running. Starting
        // the monitor for a lockout that was not created would leave a foreground-service
        // notification with nothing behind it.
        if (after.lockouts.any { it.ruleId == rule.id }) {
            AuraUsageMonitorService.start(this)
        } else {
            // TODO — THE DEGRADED PATH IS NOT SURFACED. `InterventionOutcome.DegradeReason` has
            // user-facing copy for every one of these cases and nothing renders it: the user taps
            // "Hold my apps", nothing happens, and they are not told why. Blocker: there is no
            // notification or reflection surface in `:app` yet. Filed as an issue.
            AuraLog.w("shield application was a no-op")
        }
    }

    override fun onBackPressed() {
        // Back dismisses. Unlike the block screen, an intervention is a prompt, not a hold, and a
        // prompt the user cannot dismiss with the system's own gesture is a prompt they will
        // uninstall the app over.
        finish()
    }

    companion object {
        /**
         * A `RuleId` slug — `[a-z0-9-]`, ≤ 64 characters, validated on construction.
         *
         * Deliberately the only extra. An `Intent` is an IPC payload; typed text, its length, and
         * the score must never be in one.
         */
        const val EXTRA_RULE_ID = "com.jasper.aura.extra.RULE_ID"
    }
}
