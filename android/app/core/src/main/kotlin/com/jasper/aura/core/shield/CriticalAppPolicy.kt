package com.jasper.aura.core.shield

/**
 * The pure half of AB-4's critical-app exemption: what the categories are, what the known package
 * names are, and how a set of resolved packages becomes a [CriticalAppPolicy].
 *
 * The [CriticalAppPolicy] type itself, and the exemption check over it, live in `ShieldState.kt`
 * and are unchanged by this file. This file is what *populates* it. Until it existed, the policy
 * was constructed nowhere in production code, so `permanentlyExempt` was empty and AB-4 exempted
 * nothing — see `docs/audits/threat-model.md` AB-4 and the header on [CriticalAppPolicy].
 *
 * ## Why anything at all is in `:core`
 *
 * The resolution itself needs a `Context`, a `PackageManager` and a `TelecomManager`, so it lives
 * in `:app` (`com.jasper.aura.shield.CriticalAppResolver`) and cannot be compiled or run on this
 * box. Everything that does *not* need `android.*` — the category list, the known-package tables,
 * the sanitiser, the union — is here instead, where it compiles and is unit-tested. The `:app`
 * class is then reduced to "ask the platform five questions and hand the answers to
 * [CriticalAppCatalog.policy]", which is the largest share of this logic that can be made
 * verifiable without a device.
 *
 * ## The fail-safe direction, stated once and relied on everywhere below
 *
 * The two ways this can be wrong are not symmetric:
 *
 *  * A **false exemption** — an app is protected from shielding that did not need to be — costs
 *    the user the ability to shield one app. An annoyance.
 *  * A **false non-exemption** — the dialer, the SMS app or Maps gets shielded — can leave
 *    someone unable to call for help, unable to text for help, or unable to navigate away. That
 *    is the scenario AB-4 exists for.
 *
 * So every ambiguous case in this file resolves towards *more* exempt packages, never fewer:
 * unknown OEM, failed lookup, ambiguous intent resolution, malformed candidate — all of them add
 * rather than subtract. [fallbackPackages] is unioned in **unconditionally**, not only when
 * resolution fails, for the same reason.
 */
enum class CriticalAppCategory {
    /** The app that places calls. `RoleManager.ROLE_DIALER`'s subject. */
    DIALER,

    /** The default SMS/RCS app. `RoleManager.ROLE_SMS`'s subject. */
    SMS,

    /** Emergency SOS / emergency information. `RoleManager.ROLE_EMERGENCY`'s subject. */
    EMERGENCY,

    /** Whatever handles map and navigation intents. No role exists; intent resolution only. */
    MAPS,

    /** The system Settings app — the user's route to turning Aura off. */
    SETTINGS,
}

/**
 * Known package names, the sanitiser, and the union that produces a [CriticalAppPolicy].
 *
 * Deliberately an `object` with no state: there is nothing here to cache, and a cache is exactly
 * the bug this whole mechanism has to avoid (the user can change their default dialer at any
 * time — see [policy]).
 */
object CriticalAppCatalog {

    /**
     * Package names that are *always* exempt, whatever resolution returns.
     *
     * ## This is a backstop, not the mechanism
     *
     * The mechanism is `CriticalAppResolver` in `:app`, which asks the platform which app actually
     * holds each role right now. A hard-coded list cannot be the mechanism, for the reason stated
     * on [CriticalAppPolicy]: the system dialer is `com.google.android.dialer` on a Pixel,
     * `com.samsung.android.dialer` on a Samsung and `com.android.dialer` on AOSP, and it changes
     * the moment the user picks a different default.
     *
     * It is unioned in **unconditionally rather than only on resolution failure**, which is the
     * one design decision in this file worth arguing about:
     *
     *  * *Cost of including it always:* a user cannot shield Google Messages even when Signal is
     *    their default SMS app, because Google Messages is on this list. One app they cannot pick.
     *  * *Cost of including it only on failure:* the failure has to be *detected*. A resolver that
     *    returns a wrong-but-plausible package (an OEM stub, a disabled component, a
     *    `ResolverActivity` proxy) looks like success, and the backstop never engages. That is the
     *    silent failure AB-4 cannot have.
     *
     * The asymmetry in the file header decides it. A package name on this list that is not
     * installed costs nothing at all — it simply never appears in a shield selection.
     *
     * ⚠️ **Not verified on hardware.** Every entry below was written from documentation and
     * recall, not read off a device. Entries that are wrong are harmless (they match nothing);
     * OEMs that are *missing* are covered by the resolver, not by this list. Treat additions as
     * cheap and removals as requiring evidence.
     */
    val fallbackPackages: Map<CriticalAppCategory, Set<String>> = mapOf(
        CriticalAppCategory.DIALER to setOf(
            "com.android.dialer",           // AOSP
            "com.google.android.dialer",    // Pixel / Google Phone
            "com.samsung.android.dialer",   // Samsung One UI
            "com.samsung.android.contacts", // Samsung: the dialer activity moved here on newer One UI
            "com.android.contacts",         // AOSP/MIUI/ColorOS ship the dialer inside Contacts
            "com.miui.contacts",            // Xiaomi variant
            "com.oneplus.dialer",           // OxygenOS before the Google Phone switch
            "com.coloros.contacts",         // OPPO / realme ColorOS
            "com.vivo.contacts",            // vivo Funtouch / OriginOS
            "com.huawei.contacts",          // EMUI / HarmonyOS
            "com.transsion.contacts",       // Tecno / Infinix / itel
        ),
        CriticalAppCategory.SMS to setOf(
            "com.android.messaging",              // AOSP Messaging
            "com.android.mms",                    // older AOSP
            "com.google.android.apps.messaging",  // Google Messages
            "com.samsung.android.messaging",      // Samsung Messages
            "com.miui.smsextra",                  // Xiaomi
            "com.coloros.mms",                    // OPPO / realme
            "com.huawei.message",                 // EMUI
        ),
        CriticalAppCategory.EMERGENCY to setOf(
            "com.android.emergency",                 // AOSP "Emergency information"
            "com.google.android.apps.safetyhub",     // Pixel Personal Safety / Emergency SOS
            "com.samsung.android.emergencylauncher", // Samsung emergency mode
        ),
        CriticalAppCategory.MAPS to setOf(
            "com.google.android.apps.maps",
            "com.waze",
        ),
        CriticalAppCategory.SETTINGS to setOf(
            // Universal across AOSP, Pixel, One UI, MIUI, ColorOS. The one entry in this table
            // that is genuinely safe to rely on.
            "com.android.settings",
        ),
    )

    /**
     * Strings that a platform lookup can hand back that are not a real app package.
     *
     * `android` is the framework package, which owns `com.android.internal.app.ResolverActivity` —
     * what `PackageManager.resolveActivity` returns when several apps can handle an intent and the
     * user has not picked a default. Treating it as "the maps app" would mean recording a
     * successful resolution when nothing was resolved.
     *
     * Filtering these is safe in the fail-safe sense: the framework package has no launcher
     * activity, so it can never be in a shield selection, so exempting it would protect nothing.
     */
    val nonPackageSentinels: Set<String> = setOf(
        "android",
        "com.android.internal.app.ResolverActivity",
    )

    /**
     * Whether a string looks like a package name Aura can meaningfully exempt.
     *
     * **Deliberately lenient.** Rejecting a candidate removes an exemption, which is the unsafe
     * direction, so this rejects only things that cannot possibly be a shieldable app: blank,
     * a sentinel, or no dot at all. It does not validate segment-by-segment against the Java
     * identifier rules, because a stricter check buys nothing and can only lose exemptions.
     */
    fun isUsablePackageName(candidate: String?): Boolean {
        val trimmed = candidate?.trim().orEmpty()
        if (trimmed.isEmpty()) return false
        if (trimmed in nonPackageSentinels) return false
        if (!trimmed.contains('.')) return false
        return trimmed.all { it.isLetterOrDigit() || it == '.' || it == '_' }
    }

    /** Drop nulls, blanks and sentinels; trim the rest. Order is not meaningful. */
    fun sanitize(candidates: Collection<String?>): Set<String> =
        candidates.mapNotNull { it?.trim() }.filter(::isUsablePackageName).toSet()

    /**
     * Categories for which the platform gave back nothing usable.
     *
     * Diagnostics only — it does **not** change the exempt set, because [fallbackPackages] is
     * unioned in either way. It exists so `:app` can report "resolution is degraded" without
     * logging a single package name (`AuraLog`'s rule: constants, never values), and so a device
     * test can assert that a real handset resolves all five.
     */
    fun unresolvedCategories(resolved: Map<CriticalAppCategory, Set<String>>): Set<CriticalAppCategory> =
        CriticalAppCategory.entries.filter { sanitize(resolved[it].orEmpty()).isEmpty() }.toSet()

    /**
     * The complete permanently-exempt set: everything resolved, plus every fallback, plus Aura.
     *
     * [selfPackage] is Aura's own package. `CriticalAppPolicy.isPermanentlyExempt`'s KDoc already
     * says "Aura itself is always exempt: shielding your own block screen is a lockout with no
     * exit" — nothing was actually putting it in the set, which this does.
     */
    fun exemptPackages(
        resolved: Map<CriticalAppCategory, Set<String>>,
        selfPackage: String? = null,
    ): Set<String> {
        val out = LinkedHashSet<String>()
        for (category in CriticalAppCategory.entries) {
            out += sanitize(resolved[category].orEmpty())
            out += fallbackPackages[category].orEmpty()
        }
        if (isUsablePackageName(selfPackage)) out += selfPackage!!.trim()
        return out
    }

    /**
     * Build the policy handed to `ShieldState.starting`.
     *
     * **Call this on every shield application.** Not at install, not in `Application.onCreate`,
     * not once per session. The user can change their default dialer or messaging app from
     * Settings at any moment, including while a lockout is being started; a policy resolved
     * earlier and held is a stale answer to a safety question. There is no cache here and no
     * memoisation in `:app`'s resolver, on purpose.
     *
     * @param resolved what the platform said, per category. Missing or empty entries are fine.
     * @param selfPackage Aura's own package name.
     * @param userAdded the user's own bank / health / work additions. Add-only, per AB-4.
     */
    fun policy(
        resolved: Map<CriticalAppCategory, Set<String>>,
        selfPackage: String? = null,
        userAdded: Set<String> = emptySet(),
    ): CriticalAppPolicy = CriticalAppPolicy(
        permanentlyExempt = exemptPackages(resolved, selfPackage),
        userAdded = sanitize(userAdded),
    )

    /**
     * The policy to use when resolution could not be attempted at all — no `Context`, a thrown
     * `SecurityException`, a platform service that came back null.
     *
     * Every fallback, and nothing resolved. This is worse than a real resolution and it is still
     * far better than [CriticalAppPolicy] with an empty set, which is what the code did before
     * this file existed.
     */
    fun fallbackOnlyPolicy(
        selfPackage: String? = null,
        userAdded: Set<String> = emptySet(),
    ): CriticalAppPolicy = policy(emptyMap(), selfPackage, userAdded)
}
