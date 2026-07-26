package com.jasper.aura.host

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.jasper.aura.AuraLog
import com.jasper.aura.core.rules.Rule
import com.jasper.aura.core.rules.RuleLoadOutcome
import com.jasper.aura.core.rules.RulesDocument
import com.jasper.aura.core.rules.RulesStoreException
import com.jasper.aura.rules.AuraRules
import com.jasper.aura.rules.RuleEditorView
import java.time.Instant

/**
 * The host app. **A scaffold with one real screen in it.**
 *
 * ⚠️ NOT COMPILED. NOT RUN. No Android SDK on this box.
 *
 * What is real now: the rules list and the rule editor. Someone can install the app, tap "New
 * rule", set a trigger, a duration and their own message, save it, kill the process, and
 * `AuraInputMethodService` will load and evaluate against it. That was the P0 blocker on any
 * intervention firing at all.
 *
 * What the real host app still owes, none of which is here:
 *
 *  * Onboarding and the three-step permission choreography. The deep-links below are buttons, not
 *    a flow: nothing checks whether a permission was actually granted, so the user gets no
 *    feedback and Aura has no idea which of its capabilities are available.
 *    `docs/android/feasibility.md` §3.1 rates this worse UX than iOS's and it deserves real design.
 *  * The Tier-0 explanation composer and the G1–G4 crisis interlock surface. `:core` has the
 *    interlock's logic and the static card's copy; nothing renders them.
 *  * The "Is Aura yours?" screen — threat model AB-8, verbatim copy specified there. This is not
 *    optional polish; it is one of the ten constraints separating Aura from stalkerware.
 *  * The insights view, and with it a ≤ 14-day signal retention policy with automatic purge
 *    (AB-9). `RulesDocument.pruned` implements the retention side for firing records; nothing
 *    stores signals yet, so there is nothing else to purge.
 *  * "Export everything Aura has about me" and "delete all my data". `RuleStoring.exportJson` and
 *    `RuleStoring.erase` exist and are tested; no screen calls them.
 *
 * ## Compose belongs here, not in the IME
 *
 * The IME uses plain Views because `InputMethodService` is not a `LifecycleOwner`. An `Activity`
 * is, so the host app has none of that problem and Compose is the right choice for it. It is still
 * not introduced, for the same reason as before: writing UI that cannot be run or previewed is how
 * you get a lot of code that looks finished and is not. Everything below is deliberately the
 * cheapest thing that is genuinely functional.
 *
 * ## No new Activity
 *
 * The editor is a `View` swapped into this Activity rather than a second Activity, because
 * `AndroidManifest.xml` is a different file owner in this pass and an unregistered Activity is an
 * `ActivityNotFoundException`. That is a scoping artefact, not a design position — the editor
 * should be its own Activity (or a Compose destination) once the manifest can be edited.
 */
class MainActivity : Activity() {

    private var editorOpen = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        showRuleList()
    }

    override fun onResume() {
        super.onResume()
        // The permission deep-links leave and come back. Re-reading on resume also means a rule
        // edited elsewhere (there is nowhere else yet, but there will be) shows up.
        if (!editorOpen) showRuleList()
    }

    // Deprecated from API 33 in favour of `OnBackInvokedCallback`, which needs
    // `androidx.activity` — a dependency this module does not have and, for the IME's sake, should
    // not gain lightly (threat model T5). The deprecated override still works on every supported
    // API level; migrating it is a task for whenever the host app gains AndroidX properly.
    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (editorOpen) {
            showRuleList()
        } else {
            super.onBackPressed()
        }
    }

    // ---------------------------------------------------------------------------------------
    // The list
    // ---------------------------------------------------------------------------------------

    private fun showRuleList() {
        editorOpen = false

        val loaded = AuraRules.store(this).load()
        val root = column()

        root.addView(
            TextView(this).apply {
                text = "Aura"
                textSize = 26f
            },
        )

        // The store's health, surfaced rather than swallowed. "Your rules disappeared" with no
        // explanation is worse than an honest banner — this is `DocumentLoadOutcome`'s whole
        // reason for existing on iOS and it ports unchanged.
        problemBanner(loaded.outcome)?.let { root.addView(it) }

        root.addView(sectionHeading("Your rules"))

        if (loaded.document.rules.isEmpty()) {
            root.addView(
                TextView(this).apply {
                    text = "No rules yet. Aura will not do anything at all until you make one."
                },
            )
            root.addView(
                Button(this).apply {
                    text = "Start me off with one"
                    setOnClickListener {
                        // The starter rule, so a new user leaves with something real rather than
                        // a blank editor. It is nudge-only (no apps picked) on purpose.
                        saving { it.upserting(Rule.starter(Instant.now())) }
                    }
                },
            )
        } else {
            for (rule in loaded.document.rules) {
                root.addView(ruleRow(rule))
            }
        }

        root.addView(
            Button(this).apply {
                text = "New rule"
                isEnabled = loaded.document.rules.size < RulesDocument.MAX_RULES
                setOnClickListener { showEditor(existing = null) }
            },
        )

        root.addView(sectionHeading("Permissions"))
        root.addView(
            TextView(this).apply {
                text = "Android grants none of these by dialog. Each one is a trip to Settings."
                textSize = 13f
                alpha = 0.7f
            },
        )

        // TODO — NONE OF THESE REPORT THEIR STATE. `Settings.canDrawOverlays(this)` and an
        // `AppOpsManager` check for PACKAGE_USAGE_STATS would let each button say "granted" or
        // "not granted"; without that the user cannot tell whether they finished the funnel, and
        // neither can Aura. Filed as an issue rather than half-built here.
        root.addView(
            settingsButton("1. Enable the Aura keyboard") {
                Intent(Settings.ACTION_INPUT_METHOD_SETTINGS)
            },
        )
        root.addView(
            settingsButton("2. Allow usage access") {
                Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
            },
        )
        root.addView(
            settingsButton("3. Allow display over other apps") {
                // Needed for BOTH the overlay fallback AND the background-activity-launch
                // exemption the block screen depends on. See AuraUsageMonitorService.
                Intent(
                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                    android.net.Uri.parse("package:$packageName"),
                )
            },
        )

        // AB-2, reachable from the app itself and not only from the shield notification.
        root.addView(
            Button(this).apply {
                text = "End all holds now"
                setOnClickListener {
                    com.jasper.aura.shield.ShieldStateStore(this@MainActivity)
                        .update { it.releasingEverything() }
                }
            },
        )

        setContentView(scroll(root))
    }

    private fun ruleRow(rule: Rule): View = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(0, PADDING / 2, 0, PADDING / 2)

        addView(
            TextView(this@MainActivity).apply {
                // `.raw` deliberately: `UserAuthoredText.toString()` is the redacted form, and a
                // list of rules called "<text:short>" would be a very funny bug.
                text = rule.name.raw
                textSize = 18f
            },
        )
        addView(
            TextView(this@MainActivity).apply {
                text = buildString {
                    append(rule.trigger.sensitivity.title)
                    append(" · ")
                    append(
                        if (rule.canShield) {
                            "holds ${rule.shield.apps.shieldedItemCount} app(s) for " +
                                rule.shield.duration
                        } else {
                            "reminder only — no apps picked"
                        },
                    )
                    if (!rule.isEnabled) append(" · off")
                }
                textSize = 13f
                alpha = 0.7f
            },
        )

        val actions = LinearLayout(this@MainActivity).apply {
            orientation = LinearLayout.HORIZONTAL
        }
        actions.addView(
            Button(this@MainActivity).apply {
                text = "Edit"
                setOnClickListener { showEditor(existing = rule) }
            },
        )
        actions.addView(
            Button(this@MainActivity).apply {
                text = if (rule.isEnabled) "Turn off" else "Turn on"
                setOnClickListener {
                    saving { it.upserting(rule.copy(isEnabled = !rule.isEnabled)) }
                }
            },
        )
        actions.addView(
            Button(this@MainActivity).apply {
                // No confirmation dialog. AB-1: no secret and no ceremony may gate Aura's own
                // controls, and that includes making it hard to remove a rule.
                text = "Delete"
                setOnClickListener { saving { it.removing(rule.id) } }
            },
        )
        addView(actions)
    }

    private fun problemBanner(outcome: RuleLoadOutcome): View? {
        val message = when (outcome) {
            is RuleLoadOutcome.RecoveredFromCorruption ->
                "Aura could not read your rules file and has started fresh. The old file has been " +
                    "kept, not deleted."
            is RuleLoadOutcome.RefusedFutureVersion ->
                "Your rules were written by a newer version of Aura. This version will not touch " +
                    "them, so nothing is lost — update Aura, or delete all data to start over."
            is RuleLoadOutcome.Loaded ->
                if (outcome.skippedRules > 0) {
                    "${outcome.skippedRules} rule(s) could not be read and were skipped. The " +
                        "original file has been kept."
                } else {
                    null
                }
            is RuleLoadOutcome.Migrated ->
                if (outcome.skippedRules > 0) {
                    "${outcome.skippedRules} rule(s) could not be read after an update and were " +
                        "skipped. The original file has been kept."
                } else {
                    null
                }
            RuleLoadOutcome.FreshInstall -> null
        } ?: return null

        return TextView(this).apply {
            text = message
            setPadding(PADDING / 2, PADDING / 2, PADDING / 2, PADDING / 2)
        }
    }

    // ---------------------------------------------------------------------------------------
    // The editor
    // ---------------------------------------------------------------------------------------

    private fun showEditor(existing: Rule?) {
        editorOpen = true
        setContentView(
            RuleEditorView(
                context = this,
                existing = existing,
                onSave = { rule ->
                    saving { it.upserting(rule) }
                },
                onCancel = { showRuleList() },
            ),
        )
    }

    /**
     * Persist, then go back to the list.
     *
     * A failed write is reported rather than swallowed. `AndroidRulesFileStore.write` deliberately
     * does not fall back to a non-atomic overwrite — a torn rules file costs the user every rule
     * they have — so "it did not save, try again" is the honest outcome and the user needs to see
     * it, because otherwise they will close the app believing their rule exists.
     */
    private fun saving(transform: (RulesDocument) -> RulesDocument) {
        try {
            AuraRules.store(this).update(transform)
        } catch (e: RulesStoreException) {
            AuraLog.w("rules save failed")
            setContentView(
                column().apply {
                    gravity = Gravity.CENTER
                    addView(
                        TextView(this@MainActivity).apply {
                            text = "Aura could not save that. Nothing was changed. " +
                                "Check your phone's storage and try again."
                        },
                    )
                    addView(
                        Button(this@MainActivity).apply {
                            text = "Back"
                            setOnClickListener { showRuleList() }
                        },
                    )
                },
            )
            return
        }
        showRuleList()
    }

    // ---------------------------------------------------------------------------------------
    // Widget helpers
    // ---------------------------------------------------------------------------------------

    private fun column() = LinearLayout(this).apply {
        orientation = LinearLayout.VERTICAL
        setPadding(PADDING, PADDING, PADDING, PADDING)
    }

    private fun scroll(child: View) = ScrollView(this).apply { addView(child) }

    private fun sectionHeading(text: String) = TextView(this).apply {
        this.text = text
        textSize = 18f
        setPadding(0, PADDING, 0, PADDING / 4)
    }

    private fun settingsButton(label: String, intent: () -> Intent) = Button(this).apply {
        text = label
        setOnClickListener {
            try {
                startActivity(intent())
            } catch (e: android.content.ActivityNotFoundException) {
                // Some OEM builds and most emulator images are missing one or more of these
                // Settings screens. Crashing the host app because a Settings shortcut is absent is
                // not an acceptable failure for a permission the user can still grant by hand.
                AuraLog.w("settings screen unavailable")
            }
        }
    }

    private companion object {
        /**
         * Raw pixels, not dp. Wrong, and knowingly wrong: converting properly needs
         * `TypedValue.applyDimension` against the display metrics, and this whole screen is due to
         * be replaced by Compose. Noted so nobody copies it into something that ships.
         */
        const val PADDING = 48
    }
}
