package com.jasper.aura.shield

import android.app.role.RoleManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.provider.Telephony
import android.telecom.TelecomManager
import com.jasper.aura.AuraLog
import com.jasper.aura.core.shield.CriticalAppCatalog
import com.jasper.aura.core.shield.CriticalAppCategory
import com.jasper.aura.core.shield.CriticalAppPolicy
import com.jasper.aura.core.shield.ShieldConfig
import com.jasper.aura.core.shield.ShieldState
import com.jasper.aura.core.signal.RuleId
import java.time.Instant

/**
 * Asks the platform which apps are currently the dialer, the SMS app, emergency, maps and
 * settings, and turns the answers into a [CriticalAppPolicy].
 *
 * ⚠️ NOT COMPILED. NOT RUN. There is no Android SDK on the development box (BRIEFING.md). Every
 * API below was chosen by reasoning about documented behaviour, not by compiling against it. The
 * confidence table in "The API surface" section says, per call, how sure that reasoning is.
 * The parts that could be made verifiable without a device were moved to [CriticalAppCatalog] in
 * `:core` and have 15 passing tests.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * WHY THIS CLASS EXISTS
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * `docs/audits/threat-model.md` AB-4 requires Phone, Messages, Emergency SOS, Maps and Settings to
 * be permanently exempt from shielding and non-removable by configuration. [CriticalAppPolicy]
 * implements the exemption correctly and is tested. **Nothing populated it.** It was constructed
 * in no production code path, so `permanentlyExempt` was the empty set and AB-4 exempted nothing.
 *
 * On iOS that gap would be partly academic — app selection there is opaque `ApplicationToken`s and
 * Aura cannot name the dialer even if it wants to. On Android app selection is real package names
 * in Aura's own store, so a shield genuinely could lock the dialer. This is the difference between
 * a documented requirement and an enforced one.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * THE API SURFACE, AND WHERE THE OBVIOUS ANSWER DOES NOT WORK
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * **`RoleManager.getRoleHolders(roleName)` is not callable by this app.** It is the API the
 * architecture notes and `CriticalAppPolicy`'s own KDoc name, and on inspection it is annotated
 * `@SystemApi` and `@RequiresPermission(MANAGE_ROLE_HOLDERS)`. `MANAGE_ROLE_HOLDERS` is
 * signature-level; a Play-distributed app cannot hold it and the method is not in the public SDK.
 * The rest of `RoleManager`'s public surface does not substitute: `isRoleHeld` answers only about
 * the *calling* app, and `createRequestRoleIntent` starts a grant flow rather than reading one.
 *
 * ⚠️ **Confidence: high, not certain.** This is recall of the AOSP annotations, not something
 * compiled here. If a future SDK does expose a public role-holder read, it is strictly better than
 * everything below and should replace it. Until someone checks against a real `android.jar`,
 * assume it is unavailable — assuming the opposite and being wrong means a compile error, which is
 * loud; assuming it works and shipping a silent `SecurityException` catch is not.
 *
 * So each category is resolved by the best *public* mechanism, and the mechanisms are **unioned,
 * not tried in order**:
 *
 * | Category  | Mechanism                                                     | Confidence |
 * |-----------|---------------------------------------------------------------|------------|
 * | Dialer    | `TelecomManager.getDefaultDialerPackage()` (API 23)            | high on existence; medium that it stays permission-free on current API levels |
 * | Dialer    | `queryIntentActivities(ACTION_DIAL)`                          | high |
 * | SMS       | `Telephony.Sms.getDefaultSmsPackage(context)` (API 19)         | high |
 * | SMS       | `queryIntentActivities(ACTION_SENDTO, "smsto:")`              | high |
 * | Emergency | candidate action strings + the dialer set                     | **low** — see [EMERGENCY_ACTIONS] |
 * | Maps      | `queryIntentActivities(ACTION_VIEW, "geo:0,0")`               | high |
 * | Settings  | `queryIntentActivities(Settings.ACTION_SETTINGS)`             | high |
 *
 * Unioning rather than falling through is the fail-safe choice: a mechanism that returns nothing
 * costs nothing, and a mechanism that returns a *different* package from another one is a case
 * where both should be exempt anyway.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * FAIL-SAFE DIRECTION
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 *  * **False exemption** (an app is protected that need not be): the user cannot shield one app.
 *  * **False non-exemption** (the dialer gets shielded): someone cannot call for help.
 *
 * Every branch in this file resolves towards the first. Concretely: nothing here throws, nothing
 * here returns an empty policy, every lookup is wrapped, a failed lookup contributes the whole
 * static fallback row for its category ([CriticalAppCatalog.fallbackPackages], which is unioned in
 * unconditionally anyway), and ambiguous intent resolution contributes *every* matching package
 * rather than picking one. `resolveActivity` is not used anywhere — it collapses an ambiguous
 * match to `ResolverActivity` and discards the candidates, which is the wrong direction.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * WHY THERE IS NO CACHE
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * The user can change their default dialer or messaging app from Settings at any moment, and the
 * only signal Aura would get is none. A policy resolved at install, at `Application.onCreate`, or
 * once per session is a stale answer to "may this app be locked", and the stale answer is wrong in
 * the unsafe direction the moment someone switches from Google Messages to Signal.
 *
 * This class therefore holds **no state but a `Context`**. [resolveNow] does the full lookup every
 * call, and [startingShield] is the intended entry point precisely because it makes skipping
 * re-resolution impossible: there is no overload that accepts a pre-built [CriticalAppPolicy].
 * The cost is a handful of `PackageManager` queries on a path that is already about to launch an
 * activity — tens of milliseconds against a screen transition, once per shield application. Do not
 * "optimise" this by memoising the result.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * ⚠️ MANIFEST DEPENDENCY — NOT MADE, OUTSIDE THIS CHANGE'S FILE OWNERSHIP
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * Android 11+ filters `queryIntentActivities` by package visibility. `AndroidManifest.xml`
 * currently declares one `<queries>` element, the MAIN/LAUNCHER one for the app picker. Visibility
 * is granted per *package*, so every app with a launcher icon — which is the dialer, the SMS app,
 * Maps and Settings on essentially every device — is already visible, and the queries below should
 * work as written.
 *
 * "Should" is doing real work in that sentence, and the failure mode is silent under-resolution.
 * The manifest should declare the intents explicitly rather than rely on the launcher query
 * covering them; that is a one-block change filed as an issue rather than made here, because the
 * manifest is owned by a parallel change. The block:
 *
 * ```xml
 * <queries>
 *     <intent><action android:name="android.intent.action.DIAL" /></intent>
 *     <intent>
 *         <action android:name="android.intent.action.SENDTO" />
 *         <data android:scheme="smsto" />
 *     </intent>
 *     <intent>
 *         <action android:name="android.intent.action.VIEW" />
 *         <data android:scheme="geo" />
 *     </intent>
 *     <intent><action android:name="android.settings.SETTINGS" /></intent>
 * </queries>
 * ```
 *
 * `QUERY_ALL_PACKAGES` is not an option and is not a shortcut worth revisiting — the manifest's
 * absence note 4 explains why.
 *
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 * LOGGING
 * ═══════════════════════════════════════════════════════════════════════════════════════════
 *
 * **No resolved package name is ever logged**, at any level, in any build. logcat has no
 * redaction (see [AuraLog]), and "the app this user has set as their messaging app" is exactly the
 * kind of value the logging rule exists to keep out of a bug report. The only things logged are
 * constants recording that a lookup failed.
 */
class CriticalAppResolver(
    context: Context,
    /**
     * The user's own bank / health / work additions — AB-4's "and the user's chosen bank/health
     * apps". Read fresh on every resolution for the same reason the roles are.
     *
     * ⚠️ **Currently always empty.** The settings store that would supply these does not exist.
     * Passing a provider rather than a `Set` is what stops the eventual wiring from being a stale
     * snapshot taken at construction.
     */
    private val userAdded: () -> Set<String> = { emptySet() },
) {

    private val appContext: Context = context.applicationContext

    // ---------------------------------------------------------------------------------------
    // The entry point callers should use
    // ---------------------------------------------------------------------------------------

    /**
     * Start a lockout with a freshly-resolved exemption set.
     *
     * **This is the only supported way to call [ShieldState.starting].** There is deliberately no
     * variant that takes a [CriticalAppPolicy], because such a variant is the one a future caller
     * would hold across a session and quietly turn into a stale policy.
     *
     * Intended use, from `InterventionActivity` and anywhere else that applies a shield:
     *
     * ```kotlin
     * val now = Instant.now()
     * store.update { resolver.startingShield(it, ruleId, config, now) }
     * ```
     */
    fun startingShield(
        current: ShieldState,
        ruleId: RuleId,
        config: ShieldConfig,
        now: Instant,
    ): ShieldState = current.starting(ruleId, config, resolveNow(), now)

    /**
     * Resolve the exemption set from scratch. Never cached, never memoised, never throws.
     *
     * Public because the app picker needs it too — an app that cannot be shielded should not be
     * offered as a choice — and because a device test needs to be able to inspect the result.
     */
    fun resolveNow(): CriticalAppPolicy {
        val resolved = resolveCategories()

        val unresolved = CriticalAppCatalog.unresolvedCategories(resolved)
        if (unresolved.isNotEmpty()) {
            // A constant. Which category failed is not logged, and neither is what did resolve —
            // the count would be a weak fingerprint and the names would be a strong one. The set
            // is returned from `unresolvedCategories` for an on-device test to assert against.
            AuraLog.w("critical-app resolution incomplete; falling back to the known-package table")
        }

        return CriticalAppCatalog.policy(
            resolved = resolved,
            selfPackage = appContext.packageName,
            userAdded = readUserAdded(),
        )
    }

    /**
     * What the platform said, per category, before the fallback table is unioned in.
     *
     * Exposed for the instrumented test that has to exist: on a real handset all five categories
     * must resolve, and `CriticalAppCatalog.unresolvedCategories` over this map must be empty
     * (allowing for [rolesUnavailableOnThisDevice] — a Wi-Fi-only tablet has no dialer role).
     */
    fun resolveCategories(): Map<CriticalAppCategory, Set<String>> {
        val dialer = resolveDialer()
        return mapOf(
            CriticalAppCategory.DIALER to dialer,
            CriticalAppCategory.SMS to resolveSms(),
            // The dialer is unioned into EMERGENCY on purpose: on every device an emergency call
            // is placed through the dialer, so an exempt dialer is most of what "Emergency SOS
            // stays reachable" actually means. The dedicated emergency app is an addition to
            // that, not a replacement for it.
            CriticalAppCategory.EMERGENCY to (resolveEmergency() + dialer),
            CriticalAppCategory.MAPS to resolveMaps(),
            CriticalAppCategory.SETTINGS to resolveSettings(),
        )
    }

    /**
     * Roles the platform reports as not applicable to this device, so that an unresolved category
     * can be told apart from a broken one.
     *
     * `RoleManager.isRoleAvailable` is public from API 29 and is the only part of `RoleManager`
     * this app can use — see the class header for why `getRoleHolders` is not.
     *
     * ⚠️ Confidence: medium-high on the method name and signature
     * (`public boolean isRoleAvailable(@NonNull String roleName)`); high on `ROLE_DIALER`,
     * `ROLE_SMS` and `ROLE_EMERGENCY` existing as public constants from API 29.
     *
     * Diagnostics only. Nothing about the exempt set depends on this.
     */
    fun rolesUnavailableOnThisDevice(): Set<CriticalAppCategory> {
        // Written as a flat early return and three straight-line calls rather than a loop over a
        // list of roles, because `lint { warningsAsErrors = true }` is on and lint's NewApi check
        // tracks an early-return version guard reliably but can lose it inside a lambda. Boring
        // beats clever in a file that cannot be compiled here.
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return emptySet()
        val unavailable = LinkedHashSet<CriticalAppCategory>()
        try {
            val roles = appContext.getSystemService(RoleManager::class.java) ?: return emptySet()
            if (!roles.isRoleAvailable(RoleManager.ROLE_DIALER)) {
                unavailable += CriticalAppCategory.DIALER
            }
            if (!roles.isRoleAvailable(RoleManager.ROLE_SMS)) {
                unavailable += CriticalAppCategory.SMS
            }
            if (!roles.isRoleAvailable(RoleManager.ROLE_EMERGENCY)) {
                unavailable += CriticalAppCategory.EMERGENCY
            }
        } catch (t: Throwable) {
            // Diagnostics must not be able to break resolution. "I could not tell" reads the same
            // as "all roles available", which keeps the caller treating an unresolved category as
            // a problem rather than as expected — the cautious reading.
            return emptySet()
        }
        return unavailable
    }

    // ---------------------------------------------------------------------------------------
    // Per-category resolution
    // ---------------------------------------------------------------------------------------

    /**
     * `TelecomManager.getDefaultDialerPackage()` plus everything that handles `ACTION_DIAL`.
     *
     * ⚠️ Confidence on `getDefaultDialerPackage`: it is a public method on `android.telecom
     * .TelecomManager` from API 23 returning the package name of the current default dialer, or
     * null. I am **not fully certain** whether current API levels gate it behind a permission
     * (there is a `getDefaultDialerPackage(UserHandle)` `@SystemApi` overload that definitely is
     * gated, and the two are easy to conflate). It is wrapped, so a `SecurityException` costs the
     * intent-resolution answer and the fallback table, not the exemption.
     *
     * `getSystemService(TelecomManager::class.java)` returns null on a device with no telephony
     * feature, which is a supported outcome and not an error.
     */
    private fun resolveDialer(): Set<String> {
        val fromTelecom = safely("default dialer") {
            appContext.getSystemService(TelecomManager::class.java)?.defaultDialerPackage
        }
        return CriticalAppCatalog.sanitize(
            listOf(fromTelecom) +
                packagesHandling(Intent(Intent.ACTION_DIAL)) +
                packagesHandling(Intent(Intent.ACTION_DIAL, Uri.parse("tel:"))),
        )
    }

    /**
     * `Telephony.Sms.getDefaultSmsPackage(context)` plus everything that handles `smsto:`.
     *
     * ⚠️ Confidence: high. `android.provider.Telephony.Sms.getDefaultSmsPackage(Context)` is a
     * public static method from API 19 that returns the default SMS app's package name or null,
     * and it is the documented way to ask this question. It is the single most load-bearing call
     * in this file — "Messages" is the AB-4 entry a coercive shield would most want to take away.
     */
    private fun resolveSms(): Set<String> {
        val fromProvider = safely("default sms") { Telephony.Sms.getDefaultSmsPackage(appContext) }
        return CriticalAppCatalog.sanitize(
            listOf(fromProvider) +
                packagesHandling(Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:"))),
        )
    }

    /**
     * Emergency SOS / emergency information.
     *
     * ⚠️ **This is the weakest resolution in the file and it is stated as such rather than
     * dressed up.** There is no public API that reads `ROLE_EMERGENCY`'s holder, and unlike the
     * dialer and SMS cases there is no `TelecomManager`/`Telephony` equivalent to fall back on.
     * What is left is intent resolution against action strings whose public status I cannot verify
     * here — see [EMERGENCY_ACTIONS].
     *
     * Why that is nonetheless acceptable: emergency *calling* goes through the dialer, which
     * [resolveCategories] unions into this category and which resolves properly. What this method
     * adds is the separate emergency-information app (AOSP's `com.android.emergency`, Pixel's
     * Personal Safety), which is also in the fallback table. So the exemption holds even if every
     * action string below is wrong; a wrong string returns an empty list and costs nothing.
     */
    private fun resolveEmergency(): Set<String> =
        CriticalAppCatalog.sanitize(EMERGENCY_ACTIONS.flatMap { packagesHandling(Intent(it)) })

    /**
     * Everything that handles a `geo:` URI.
     *
     * ⚠️ Confidence: high. `Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0"))` is the documented
     * map intent and `geo:` is not a scheme browsers claim, so the result is navigation apps.
     *
     * Every handler is exempted, not just the default. There is no map "role" and therefore no
     * single right answer, and the AB-4 rationale — the user must be able to navigate away from
     * where they are — is served by whichever map app they open, not by whichever one is default.
     */
    private fun resolveMaps(): Set<String> =
        CriticalAppCatalog.sanitize(
            packagesHandling(Intent(Intent.ACTION_VIEW, Uri.parse("geo:0,0"))),
        )

    /**
     * The system Settings app.
     *
     * ⚠️ Confidence: high. `Settings.ACTION_SETTINGS` ("android.settings.SETTINGS") is public from
     * API 1.
     *
     * **Intent resolution rather than the well-known package name, with the package name kept as
     * a backstop**, and the reasoning is the opposite of the dialer's. `com.android.settings` is
     * genuinely near-universal — AOSP, Pixel, One UI, MIUI and ColorOS all use it — which is what
     * makes it a good backstop. It is a bad *primary*, because the one thing it cannot survive is
     * the case that matters: an OEM that renamed it. Intent resolution also has no ambiguity
     * problem here, because `ACTION_SETTINGS` is not a user-choosable default with a chooser
     * behind it; on a normal device exactly one app answers it.
     *
     * Settings is on the list for a specific reason worth not losing: it is the user's route to
     * uninstalling Aura, changing their default dialer, and reaching accessibility and emergency
     * settings. A shield over Settings is a shield over the exit, which is the AB-1/AB-2 line.
     */
    private fun resolveSettings(): Set<String> =
        CriticalAppCatalog.sanitize(packagesHandling(Intent(Settings.ACTION_SETTINGS)))

    // ---------------------------------------------------------------------------------------
    // Plumbing
    // ---------------------------------------------------------------------------------------

    /**
     * Every package with an activity that can handle [intent]. Empty on any failure.
     *
     * `queryIntentActivities` and not `resolveActivity`: `resolveActivity` returns
     * `ResolverActivity` (package `android`) when several apps match and no default is set, which
     * throws away the candidates. Keeping all of them is the fail-safe direction — see the class
     * header.
     *
     * `MATCH_DEFAULT_ONLY` restricts results to activities declaring `CATEGORY_DEFAULT`, which is
     * what makes "can be started with this intent" true rather than "declares a matching filter".
     *
     * ⚠️ The `(Intent, Int)` overload is deprecated at API 33 in favour of the
     * `PackageManager.ResolveInfoFlags` one. The Int overload still works and covers minSdk 26
     * without a version branch; a version branch here would be two code paths through a
     * safety-critical lookup for no behavioural difference.
     */
    @Suppress("DEPRECATION")
    private fun packagesHandling(intent: Intent): List<String> =
        safely("intent resolution") {
            appContext.packageManager
                .queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
                .mapNotNull { it.activityInfo?.packageName }
        }.orEmpty()

    private fun readUserAdded(): Set<String> = safely("user exemptions") { userAdded() }.orEmpty()

    /**
     * Run a lookup, swallow anything it throws, return null.
     *
     * Catching `Throwable` is normally a smell. Here it is the requirement: this class sits on the
     * path that decides whether the dialer may be locked, and **an exception escaping it would
     * propagate to a caller that has no better answer than "shield everything the config named"**
     * — which is the exact false-non-exemption outcome AB-4 forbids. A swallowed exception costs
     * one resolution mechanism out of several plus the fallback table; a propagated one costs the
     * exemption.
     *
     * [label] is a compile-time constant used only to make the call sites readable. It is **not**
     * logged — see the class header on logging — and the single warning emitted per resolution is
     * a constant that names no category.
     */
    private fun <T> safely(@Suppress("UNUSED_PARAMETER") label: String, block: () -> T): T? =
        try {
            block()
        } catch (t: Throwable) {
            null
        }

    private companion object {
        /**
         * Candidate actions for the emergency app.
         *
         * ⚠️ **Every string here is unverified.** They are written as string literals rather than
         * SDK constants because I could not confirm from this machine that the corresponding
         * public constants exist, and referencing a constant that does not exist is a compile
         * error while a wrong string is a silent no-match. Given that, the literal is the honest
         * form: it says "this is a guess" at the point of use.
         *
         * A wrong entry resolves nothing and costs nothing. The exemption does not depend on any
         * of them — see [resolveEmergency]. **First job for whoever has an SDK: check these
         * against `android.jar` and replace the ones that are real with their constants.**
         */
        val EMERGENCY_ACTIONS: List<String> = listOf(
            // Believed to be the emergency-assistance action; I could not confirm whether the
            // public constant is `TelephonyManager.ACTION_EMERGENCY_ASSISTANCE` or whether it is
            // hidden.
            "android.telephony.action.EMERGENCY_ASSISTANCE",
            // AOSP's Emergency information screen, reached from Settings → Safety & emergency.
            "android.settings.EMERGENCY_INFO",
            // Older AOSP name for the same screen.
            "android.intent.action.EMERGENCY_ASSISTANCE",
        )
    }
}
