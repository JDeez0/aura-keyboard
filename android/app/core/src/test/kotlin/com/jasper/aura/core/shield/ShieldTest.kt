package com.jasper.aura.core.shield

import com.jasper.aura.core.signal.RuleId
import java.time.Duration
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class LockoutPolicyTest {

    @Test
    fun theShippedCapMatchesIos() {
        // Deliberately identical to `ShieldConfig.swift`'s `LockoutPolicy.default`. A divergence
        // here would be a platform-specific safety limit, which is not a thing that should exist.
        assertEquals(Duration.ofMinutes(1), LockoutPolicy.default.minimum)
        assertEquals(Duration.ofHours(8), LockoutPolicy.default.maximum)
        assertEquals(Duration.ofHours(24), LockoutPolicy.default.absoluteCeiling)
    }

    /** `docs/audits/threat-model.md` AB-3, enforced on iOS by CI-4c. */
    @Test
    fun nothingCanExceedTwentyFourHours() {
        val absurd = LockoutPolicy(
            minimum = Duration.ofMinutes(1),
            maximum = Duration.ofDays(30),
            absoluteCeiling = Duration.ofHours(24),
        )
        assertEquals(86_400L, LockoutDuration.clamping(Duration.ofDays(30), absurd).seconds)
        assertEquals(86_400L, LockoutDuration.decoding(Long.MAX_VALUE, absurd).seconds)
    }

    @Test
    fun everyConstructorClamps() {
        assertEquals(60L, LockoutDuration.clamping(Duration.ZERO).seconds)
        assertEquals(60L, LockoutDuration.ofMinutes(0).seconds)
        assertEquals(60L, LockoutDuration.decoding(-99).seconds)
        assertEquals(8 * 3600L, LockoutDuration.ofMinutes(10_000).seconds)
    }

    @Test
    fun presetsAreAllInPolicy() {
        val max = LockoutPolicy.default.effectiveMaximum.seconds
        val min = LockoutPolicy.default.minimum.seconds
        for (preset in LockoutDuration.presets()) {
            assertTrue(preset.seconds in min..max, "$preset out of policy")
        }
        // 720 and 1440 minutes both clamp to 8 h, so the list de-duplicates.
        assertEquals(LockoutDuration.presets().size, LockoutDuration.presets().distinct().size)
    }

    @Test
    fun descriptionReads() {
        assertEquals("15 min", LockoutDuration.ofMinutes(15).toString())
        assertEquals("2 hr", LockoutDuration.ofMinutes(120).toString())
        assertEquals("1.5 hr", LockoutDuration.ofMinutes(90).toString())
    }
}

class ShieldStateTest {

    private val t0: Instant = Instant.parse("2026-07-26T22:30:00Z")
    private val ruleA = RuleId.unsafe("rule-a")
    private val ruleB = RuleId.unsafe("rule-b")

    private val criticalApps = CriticalAppPolicy(
        permanentlyExempt = setOf("com.android.dialer", "com.android.settings"),
    )

    private fun config(vararg packages: String, minutes: Long = 15) = ShieldConfig(
        apps = AppSelection(packages.toSet()),
        duration = LockoutDuration.ofMinutes(minutes),
    )

    @Test
    fun startingAShieldBlocksItsPackages() {
        val state = ShieldState.empty.starting(ruleA, config("com.instagram.android"), criticalApps, t0)
        assertTrue(state.isShielded("com.instagram.android", t0))
        assertFalse(state.isShielded("com.whatsapp", t0))
    }

    @Test
    fun aShieldExpiresOnItsOwn() {
        val state = ShieldState.empty.starting(ruleA, config("com.instagram.android", minutes = 15), criticalApps, t0)
        assertTrue(state.isShielded("com.instagram.android", t0.plus(Duration.ofMinutes(14))))
        assertFalse(state.isShielded("com.instagram.android", t0.plus(Duration.ofMinutes(15))))
        assertEquals(0, state.pruned(t0.plus(Duration.ofHours(1))).lockouts.size)
    }

    /** AB-4. The exemption is applied at the value type, so no call site can forget it. */
    @Test
    fun criticalAppsAreNeverShielded() {
        val state = ShieldState.empty.starting(
            ruleA,
            config("com.instagram.android", "com.android.dialer"),
            criticalApps,
            t0,
        )
        assertTrue(state.isShielded("com.instagram.android", t0))
        assertFalse(state.isShielded("com.android.dialer", t0))
    }

    @Test
    fun aSelectionOfOnlyCriticalAppsStartsNothing() {
        val state = ShieldState.empty.starting(ruleA, config("com.android.dialer"), criticalApps, t0)
        assertTrue(state.lockouts.isEmpty())
    }

    @Test
    fun userAddedCriticalAppsAreAlsoExempt() {
        val withBank = criticalApps.adding("com.mybank.app")
        val state = ShieldState.empty.starting(ruleA, config("com.mybank.app"), withBank, t0)
        assertTrue(state.lockouts.isEmpty())
    }

    @Test
    fun aRuleCannotStackOnItself() {
        val first = ShieldState.empty.starting(ruleA, config("com.instagram.android", minutes = 15), criticalApps, t0)
        val second = first.starting(ruleA, config("com.instagram.android", minutes = 480), criticalApps, t0.plusSeconds(60))
        assertEquals(1, second.lockouts.size)
        // The original end time survives: re-firing must not extend a lockout.
        assertEquals(t0.plus(Duration.ofMinutes(15)), second.lockouts.single().endsAt)
    }

    @Test
    fun concurrentLockoutsAreCapped() {
        var state = ShieldState.empty
        repeat(ShieldState.MAX_CONCURRENT_LOCKOUTS + 2) { index ->
            state = state.starting(RuleId.unsafe("rule-$index"), config("com.app$index"), criticalApps, t0)
        }
        assertEquals(ShieldState.MAX_CONCURRENT_LOCKOUTS, state.activeAt(t0).size)
    }

    /**
     * G3 and AB-2. No parameter, no exception, no credential.
     *
     * If this test needs updating because `releasingEverything` grew an argument, the change that
     * required it is the change `docs/safety-gates.md` calls non-negotiable.
     */
    @Test
    fun releasingEverythingReleasesEverything() {
        val state = ShieldState.empty
            .starting(ruleA, config("com.instagram.android"), criticalApps, t0)
            .starting(ruleB, config("com.whatsapp"), criticalApps, t0)
        assertEquals(2, state.activeAt(t0).size)

        val released = state.releasingEverything()
        assertTrue(released.lockouts.isEmpty())
        assertFalse(released.isShielded("com.instagram.android", t0))
        assertFalse(released.isShielded("com.whatsapp", t0))

        // Zero-argument, so there is nothing to pass that could make it partial.
        assertEquals(
            0,
            ShieldState::class.java.getDeclaredMethod("releasingEverything").parameterCount,
        )
    }

    @Test
    fun endingOneRuleLeavesTheOthers() {
        val state = ShieldState.empty
            .starting(ruleA, config("com.instagram.android"), criticalApps, t0)
            .starting(ruleB, config("com.whatsapp"), criticalApps, t0)
            .ending(ruleA, t0)
        assertFalse(state.isShielded("com.instagram.android", t0))
        assertTrue(state.isShielded("com.whatsapp", t0))
    }

    @Test
    fun theBlockScreenGetsTheLongestRunningLockout() {
        val state = ShieldState.empty
            .starting(ruleA, config("com.instagram.android", minutes = 5), criticalApps, t0)
            .starting(ruleB, config("com.instagram.android", minutes = 60), criticalApps, t0)
        assertEquals(ruleB, state.lockoutFor("com.instagram.android", t0)?.ruleId)
        assertNull(state.lockoutFor("com.whatsapp", t0))
    }

    @Test
    fun isShieldedReturnsOnlyABoolean() {
        // The usage monitor may ask exactly this and nothing else. If this signature grows a
        // richer return type, the polling loop gains a way to retain a package name.
        val method = ShieldState::class.java.getDeclaredMethod(
            "isShielded", String::class.java, Instant::class.java,
        )
        assertEquals(java.lang.Boolean.TYPE, method.returnType)
        assertNotNull(method)
    }
}
