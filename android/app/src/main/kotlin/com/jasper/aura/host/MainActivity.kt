package com.jasper.aura.host

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView

/**
 * The host app. **A scaffold, not a product surface.**
 *
 * ⚠️ NOT COMPILED. NOT RUN.
 *
 * What the real host app owes, none of which is here:
 *
 *  * The rules builder — trigger, apps, duration, the user's own message. This is the core
 *    differentiator (`planning/00-v1-scope.md` §D) and it is the largest missing workstream.
 *  * The rules store, which four other files are currently blocked on.
 *  * Onboarding and the three-step permission choreography (enable the IME → grant usage access
 *    → grant "display over other apps"), each of which is a Settings deep-link rather than a
 *    dialog. `docs/android/feasibility.md` §3.1 rates this worse UX than iOS's and it deserves
 *    real design.
 *  * The Tier-0 explanation composer and the G1–G4 crisis interlock surface. `:core` has the
 *    interlock's logic and the static card's copy; nothing renders them.
 *  * The "Is Aura yours?" screen — threat model AB-8, verbatim copy specified there. This is not
 *    optional polish; it is one of the ten constraints separating Aura from stalkerware.
 *  * The insights view, and with it a **≤ 14-day signal retention policy with automatic purge**
 *    (AB-9). Nothing currently prunes anything, because nothing currently stores anything.
 *
 * ## Compose belongs here, not in the IME
 *
 * The IME uses plain Views because `InputMethodService` is not a `LifecycleOwner`. An `Activity`
 * is, so the host app has none of that problem and Compose is the right choice for it. It is not
 * introduced in this scaffold because writing UI that cannot be run or previewed is how you get a
 * lot of code that looks finished and is not.
 */
class MainActivity : Activity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)

        setContentView(
            LinearLayout(this).apply {
                orientation = LinearLayout.VERTICAL
                gravity = Gravity.CENTER
                setPadding(48, 48, 48, 48)

                addView(
                    TextView(this@MainActivity).apply {
                        text = "Aura — setup"
                        textSize = 24f
                    },
                )

                // The three permission deep-links. Android grants none of these by dialog; every
                // one is a trip to Settings, and the drop-off across three of them is the funnel
                // cost `docs/android/feasibility.md` §3.1 flags.
                addView(
                    Button(this@MainActivity).apply {
                        text = "1. Enable the Aura keyboard"
                        setOnClickListener {
                            startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS))
                        }
                    },
                )
                addView(
                    Button(this@MainActivity).apply {
                        text = "2. Allow usage access"
                        setOnClickListener {
                            startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
                        }
                    },
                )
                addView(
                    Button(this@MainActivity).apply {
                        // Needed for BOTH the overlay fallback AND the background-activity-launch
                        // exemption the block screen depends on. See AuraUsageMonitorService.
                        text = "3. Allow display over other apps"
                        setOnClickListener {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_OVERLAY_PERMISSION,
                                    android.net.Uri.parse("package:$packageName"),
                                ),
                            )
                        }
                    },
                )

                // AB-2, reachable from the app itself and not only from the shield notification.
                addView(
                    Button(this@MainActivity).apply {
                        text = "End all holds now"
                        setOnClickListener {
                            com.jasper.aura.shield.ShieldStateStore(this@MainActivity)
                                .update { it.releasingEverything() }
                        }
                    },
                )
            },
        )
    }
}
