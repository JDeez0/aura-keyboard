package com.jasper.aura.core.shield

import kotlin.test.Test
import kotlin.test.assertContains
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * `docs/audits/threat-model.md` AB-4, on the half of the mechanism that can be tested without a
 * device. The other half — that `CriticalAppResolver` asks the platform the right questions —
 * needs a handset; see the header of `com.jasper.aura.shield.CriticalAppResolver`.
 *
 * The tests are written around the asymmetry these are here to protect: a false exemption is an
 * annoyance, a false non-exemption can leave someone unable to call for help. Almost every
 * assertion below is therefore of the form "this package is *still* exempt after <bad thing>".
 */
class CriticalAppCatalogTest {

    private val self = "com.jasper.aura"

    // -----------------------------------------------------------------------------------------
    // The regression this file exists to prevent
    // -----------------------------------------------------------------------------------------

    @Test
    fun theExemptSetIsNeverEmpty() {
        // The state of the world before this file: `CriticalAppPolicy` constructed nowhere, so
        // `permanentlyExempt` was empty and AB-4 exempted nothing in practice.
        assertTrue(CriticalAppCatalog.exemptPackages(emptyMap()).isNotEmpty())
        assertTrue(CriticalAppCatalog.fallbackOnlyPolicy(self).permanentlyExempt.isNotEmpty())
    }

    @Test
    fun everyCategoryContributesEvenWhenNothingResolves() {
        val exempt = CriticalAppCatalog.exemptPackages(emptyMap())
        for (category in CriticalAppCategory.entries) {
            val known = CriticalAppCatalog.fallbackPackages.getValue(category)
            assertTrue(known.isNotEmpty(), "no fallback packages for $category")
            assertTrue(exempt.containsAll(known), "fallbacks for $category not in the exempt set")
        }
    }

    @Test
    fun auraIsExemptFromItsOwnShield() {
        // Shielding your own block screen is a lockout with no exit. CriticalAppPolicy's KDoc
        // already claimed this; nothing was putting the package in the set.
        val policy = CriticalAppCatalog.policy(emptyMap(), selfPackage = self)
        assertTrue(policy.isPermanentlyExempt(self))
    }

    // -----------------------------------------------------------------------------------------
    // Fail-safe direction
    // -----------------------------------------------------------------------------------------

    @Test
    fun aResolvedPackageIsExemptOnTopOfTheFallbacks() {
        // The OEM nobody tested. The whole point of resolving rather than hard-coding.
        val policy = CriticalAppCatalog.policy(
            mapOf(CriticalAppCategory.DIALER to setOf("com.oem.nobody.tested.dialer")),
            selfPackage = self,
        )
        assertTrue(policy.isPermanentlyExempt("com.oem.nobody.tested.dialer"))
        // and the backstop is still there
        assertTrue(policy.isPermanentlyExempt("com.android.dialer"))
        assertTrue(policy.isPermanentlyExempt("com.google.android.dialer"))
    }

    @Test
    fun aFailedCategoryStillLeavesItsFallbacksExempt() {
        val resolved = mapOf(
            CriticalAppCategory.DIALER to setOf("com.oem.dialer"),
            CriticalAppCategory.SMS to emptySet<String>(),
            CriticalAppCategory.MAPS to setOf<String>(),
        )
        val policy = CriticalAppCatalog.policy(resolved, self)
        assertTrue(policy.isPermanentlyExempt("com.google.android.apps.messaging"))
        assertTrue(policy.isPermanentlyExempt("com.google.android.apps.maps"))
        assertTrue(policy.isPermanentlyExempt("com.android.settings"))
    }

    @Test
    fun ambiguousIntentResolutionDoesNotBecomeAnExemption() {
        // `PackageManager.resolveActivity` returns the framework's ResolverActivity when several
        // apps match and no default is set. Recording that as "the maps app" would be a
        // successful-looking non-resolution.
        val resolved = mapOf(CriticalAppCategory.MAPS to setOf("android"))
        assertFalse("android" in CriticalAppCatalog.exemptPackages(resolved))
        assertContains(CriticalAppCatalog.unresolvedCategories(resolved), CriticalAppCategory.MAPS)
    }

    @Test
    fun garbageCandidatesAreDroppedWithoutLosingTheRest() {
        val resolved = mapOf(
            CriticalAppCategory.DIALER to setOf("", "   ", "notapackage", "com.oem.dialer"),
        )
        val exempt = CriticalAppCatalog.exemptPackages(resolved)
        assertTrue("com.oem.dialer" in exempt)
        assertFalse("" in exempt)
        assertFalse("notapackage" in exempt)
    }

    @Test
    fun candidatesAreTrimmed() {
        val exempt = CriticalAppCatalog.exemptPackages(
            mapOf(CriticalAppCategory.SMS to setOf("  com.oem.sms  ")),
        )
        assertTrue("com.oem.sms" in exempt)
    }

    // -----------------------------------------------------------------------------------------
    // The interaction with the exemption logic in ShieldState.kt, which this file does not change
    // -----------------------------------------------------------------------------------------

    @Test
    fun theDialerCannotBeShieldedEvenWhenTheConfigurationNamesIt() {
        val policy = CriticalAppCatalog.policy(
            mapOf(
                CriticalAppCategory.DIALER to setOf("com.samsung.android.dialer"),
                CriticalAppCategory.SMS to setOf("com.samsung.android.messaging"),
            ),
            selfPackage = self,
        )
        val selection = AppSelection(
            setOf(
                "com.instagram.android",
                "com.samsung.android.dialer",
                "com.samsung.android.messaging",
                "com.android.settings",
                self,
            ),
        )
        assertEquals(
            setOf("com.instagram.android"),
            selection.withCriticalAppsRemoved(policy).packageNames,
        )
    }

    @Test
    fun aShieldOverNothingButCriticalAppsStartsNothing() {
        val policy = CriticalAppCatalog.fallbackOnlyPolicy(self)
        val config = ShieldConfig(apps = AppSelection(setOf("com.android.dialer", self)))
        val state = ShieldState.empty.starting(
            com.jasper.aura.core.signal.RuleId.unsafe("rule-a"),
            config,
            policy,
            java.time.Instant.parse("2026-07-26T22:30:00Z"),
        )
        assertTrue(state.lockouts.isEmpty())
    }

    // -----------------------------------------------------------------------------------------
    // userAdded — AB-4's "the user's chosen bank/health apps", add-only
    // -----------------------------------------------------------------------------------------

    @Test
    fun userAdditionsAreExemptAndStillSanitised() {
        val policy = CriticalAppCatalog.policy(
            emptyMap(),
            selfPackage = self,
            userAdded = setOf("com.mybank.app", "", "android"),
        )
        assertTrue(policy.isPermanentlyExempt("com.mybank.app"))
        assertEquals(setOf("com.mybank.app"), policy.userAdded)
    }

    // -----------------------------------------------------------------------------------------
    // Name sanitiser
    // -----------------------------------------------------------------------------------------

    @Test
    fun packageNameCheckIsLenientButNotUseless() {
        assertTrue(CriticalAppCatalog.isUsablePackageName("com.android.dialer"))
        assertTrue(CriticalAppCatalog.isUsablePackageName("com.oem_2.dialer3"))
        assertFalse(CriticalAppCatalog.isUsablePackageName(null))
        assertFalse(CriticalAppCatalog.isUsablePackageName(""))
        assertFalse(CriticalAppCatalog.isUsablePackageName("  "))
        assertFalse(CriticalAppCatalog.isUsablePackageName("android"))
        assertFalse(CriticalAppCatalog.isUsablePackageName("com.android.internal.app.ResolverActivity"))
        assertFalse(CriticalAppCatalog.isUsablePackageName("com/android/dialer"))
    }

    @Test
    fun unresolvedCategoriesReportsOnlyWhatFailed() {
        val resolved = CriticalAppCategory.entries.associateWith { setOf("com.oem.${it.name.lowercase()}") }
        assertTrue(CriticalAppCatalog.unresolvedCategories(resolved).isEmpty())
        assertEquals(
            CriticalAppCategory.entries.toSet(),
            CriticalAppCatalog.unresolvedCategories(emptyMap()),
        )
    }

    // -----------------------------------------------------------------------------------------
    // Table hygiene. Cheap, and it catches a copy-paste into the wrong row.
    // -----------------------------------------------------------------------------------------

    @Test
    fun everyFallbackEntryIsAWellFormedPackageName() {
        for ((category, packages) in CriticalAppCatalog.fallbackPackages) {
            for (name in packages) {
                assertTrue(
                    CriticalAppCatalog.isUsablePackageName(name),
                    "$category has a malformed entry: $name",
                )
            }
        }
    }

    @Test
    fun theFallbackTableCoversEveryCategory() {
        assertEquals(CriticalAppCategory.entries.toSet(), CriticalAppCatalog.fallbackPackages.keys)
    }
}
