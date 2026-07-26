package com.jasper.aura.core.rules

import com.jasper.aura.core.shield.AppSelection
import com.jasper.aura.core.shield.DegradedBehavior
import com.jasper.aura.core.shield.LockoutDuration
import com.jasper.aura.core.shield.ShieldConfig
import com.jasper.aura.core.signal.EscalationLevel
import com.jasper.aura.core.signal.LengthBucket
import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Duration
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The on-disk schema, asserted.
 *
 * Every clamp in [RulesDocumentCodec]'s header table has a test here. The reason for that
 * thoroughness is not tidiness: this codec is the only thing standing between a hand-edited,
 * restored or migrated file and `ShieldState.starting`, and `docs/audits/threat-model.md` AB-3
 * makes the 24-hour lockout ceiling a threat-model constraint rather than a product setting.
 */
class RulesDocumentCodecTest {

    private val t0: Instant = Instant.parse("2026-07-26T22:30:00Z")

    private fun rule(
        id: String = "rule-one",
        name: String = "Late-night replies",
        botMessage: String = "You set this up. Nothing has to be sent right now.",
        shield: ShieldConfig = ShieldConfig(
            apps = AppSelection(setOf("com.whatsapp", "com.instagram.android")),
            duration = LockoutDuration.ofMinutes(30),
            blockMessage = "Give it until morning.",
            whenUnavailable = DegradedBehavior.REFLECT_ONLY,
        ),
    ) = Rule(
        id = RuleId.unsafe(id),
        name = UserAuthoredText(name),
        isEnabled = true,
        trigger = Trigger(
            userDescription = UserAuthoredText("When I'm arguing with my brother"),
            keywordCues = listOf(UserAuthoredText("whatever"), UserAuthoredText("fine")),
            sensitivity = Sensitivity.STRICT,
            levelOverride = EscalationLevel.HIGH,
            minimumLength = LengthBucket.LONG,
            sustain = SustainCondition(3, Duration.ofSeconds(45)),
            cooldown = Duration.ofMinutes(20),
            activeHours = TimeWindow.of(22 * 60, 4 * 60),
        ),
        shield = shield,
        botMessage = UserAuthoredText(botMessage),
        createdAt = t0,
        updatedAt = t0.plusSeconds(60),
    )

    private fun document(vararg rules: Rule) = RulesDocument(
        rules = rules.toList(),
        snoozes = rules.map { SnoozeRecord(it.id, t0.plusSeconds(3600)) },
        lastFired = rules.map { FiringRecord(it.id, t0) },
        globalPauseUntil = t0.plusSeconds(1800),
    )

    // --- round trip ------------------------------------------------------------------------

    @Test
    fun roundTripsEveryFieldOfAFullyPopulatedRule() {
        val original = document(rule())
        val decoded = RulesDocumentCodec.decode(RulesDocumentCodec.encode(original))

        assertEquals(0, decoded.skippedRules)
        assertEquals(RulesDocument.CURRENT_VERSION, decoded.foundVersion)
        assertEquals(original, decoded.document)
    }

    @Test
    fun roundTripsAnEmptyDocument() {
        val decoded = RulesDocumentCodec.decode(RulesDocumentCodec.encode(RulesDocument.empty))
        assertEquals(RulesDocument.empty, decoded.document)
    }

    @Test
    fun roundTripsTheStarterRule() {
        val original = RulesDocument(rules = listOf(Rule.starter(t0)))
        val decoded = RulesDocumentCodec.decode(RulesDocumentCodec.encode(original))
        assertEquals(original, decoded.document)
    }

    /**
     * The prose fields are the reason this codec exists. A quote, a newline or an emoji in a rule
     * name is not an edge case — "he said "fine"" is exactly what someone writes here.
     */
    @Test
    fun roundTripsProseContainingQuotesNewlinesTabsAndAstralCharacters() {
        val awkward = "He said \"fine\".\n\tThen nothing. 🔥\\ ⏎"
        val original = RulesDocument(rules = listOf(rule(name = awkward, botMessage = awkward)))
        val decoded = RulesDocumentCodec.decode(RulesDocumentCodec.encode(original))
        assertEquals(awkward, decoded.document.rules.single().name.raw)
        assertEquals(awkward, decoded.document.rules.single().botMessage.raw)
    }

    @Test
    fun roundTripsAControlCharacterThroughItsEscape() {
        val withControl = "a\u0007b"
        val encoded = RulesDocumentCodec.encode(
            RulesDocument(rules = listOf(rule(name = withControl))),
        )
        assertTrue(encoded.contains("\\u0007"), "control characters must be escaped, not emitted raw")
        assertEquals(
            withControl,
            RulesDocumentCodec.decode(encoded).document.rules.single().name.raw,
        )
    }

    /** A save that changed nothing must produce identical bytes, or diffs are meaningless. */
    @Test
    fun encodingIsByteStableAcrossRuns() {
        val original = document(rule())
        assertEquals(RulesDocumentCodec.encode(original), RulesDocumentCodec.encode(original))
    }

    @Test
    fun packageNamesAreSortedSoTheFileDoesNotChurn() {
        val a = RulesDocumentCodec.encode(
            RulesDocument(rules = listOf(rule(shield = ShieldConfig(AppSelection(setOf("b.b", "a.a")))))),
        )
        val b = RulesDocumentCodec.encode(
            RulesDocument(rules = listOf(rule(shield = ShieldConfig(AppSelection(setOf("a.a", "b.b")))))),
        )
        assertEquals(a, b)
    }

    @Test
    fun versionOfReadsTheVersionWithoutDecodingTheRest() {
        assertEquals(
            RulesDocument.CURRENT_VERSION,
            RulesDocumentCodec.versionOf(RulesDocumentCodec.encode(document(rule()))),
        )
        // Deliberately undecodable everywhere except the version field.
        assertEquals(7, RulesDocumentCodec.versionOf("""{"version": 7, "rules": "not an array"}"""))
    }

    // --- clamping --------------------------------------------------------------------------

    /**
     * AB-3. A file claiming a one-week lockout must not produce one. `LockoutDuration.decoding`
     * does the clamping; this asserts the codec actually routes through it.
     */
    @Test
    fun aWeekLongLockoutInTheFileClampsToPolicy() {
        val decoded = decodeRuleJson(shieldOverrides = """"durationSeconds": 604800""")
        assertEquals(
            LockoutDuration.ofMinutes(480).seconds,
            decoded.shield.duration.seconds,
            "8 h shipped cap must survive a hand-edited file",
        )
        assertTrue(decoded.shield.duration.seconds <= 86_400)
    }

    @Test
    fun aNegativeLockoutClampsUpToTheFloorRatherThanDisablingTheShield() {
        val decoded = decodeRuleJson(shieldOverrides = """"durationSeconds": -99""")
        assertEquals(60L, decoded.shield.duration.seconds)
    }

    @Test
    fun proseLongerThanTheCapIsTruncatedOnRead() {
        val huge = "x".repeat(UserAuthoredText.MAX_LENGTH * 3)
        val decoded = decodeRuleJson(
            ruleOverrides = """"name": "$huge", "botMessage": "$huge"""",
            shieldOverrides = """"blockMessage": "$huge"""",
        )
        assertEquals(UserAuthoredText.MAX_LENGTH, decoded.name.raw.length)
        assertEquals(UserAuthoredText.MAX_LENGTH, decoded.botMessage.raw.length)
        // `ShieldConfig.blockMessage` is a bare String on Android where iOS types it
        // UserAuthoredText. The cap is applied at the codec so the divergence costs nothing here.
        assertEquals(UserAuthoredText.MAX_LENGTH, decoded.shield.blockMessage.length)
    }

    @Test
    fun invalidPackageNamesAreDroppedAndValidOnesKept() {
        val decoded = decodeRuleJson(
            shieldOverrides = """"packages": ["com.whatsapp", "no dots", "", "9bad.start", "ok.app"]""",
        )
        assertEquals(setOf("com.whatsapp", "ok.app"), decoded.shield.apps.packageNames)
    }

    @Test
    fun absurdSustainValuesAreSanitisedRatherThanThrowing() {
        val decoded = decodeRuleJson(
            triggerOverrides = """"sustainRequiredSamples": -4, "sustainWindowSeconds": 0""",
        )
        assertEquals(1, decoded.trigger.sustain.requiredSamples)
        assertEquals(Duration.ofSeconds(1), decoded.trigger.sustain.window)
    }

    @Test
    fun aNegativeCooldownBecomesZeroRatherThanANegativeDuration() {
        val decoded = decodeRuleJson(triggerOverrides = """"cooldownSeconds": -600""")
        assertEquals(Duration.ZERO, decoded.trigger.cooldown)
    }

    @Test
    fun activeHoursOutsideTheDayWrapRatherThanBeingRejected() {
        val decoded = decodeRuleJson(
            triggerOverrides = """"activeHoursStartMinute": 1500, "activeHoursEndMinute": -60""",
        )
        val hours = assertNotNull(decoded.trigger.activeHours)
        assertEquals(60, hours.startMinute)
        assertEquals(1380, hours.endMinute)
    }

    @Test
    fun activeHoursNeedBothEndsOrTheyAreAbsent() {
        assertNull(decodeRuleJson(triggerOverrides = """"activeHoursStartMinute": 60""").trigger.activeHours)
    }

    /** An unknown enum name is recoverable; the fallback must be the *stricter* value. */
    @Test
    fun unknownEnumNamesFallBackToTheShippedDefault() {
        val decoded = decodeRuleJson(
            triggerOverrides = """"sensitivity": "PARANOID", "minimumLength": "ENORMOUS"""",
            shieldOverrides = """"whenUnavailable": "SHOUT"""",
        )
        assertEquals(Sensitivity.BALANCED, decoded.trigger.sensitivity)
        assertEquals(LengthBucket.MEDIUM, decoded.trigger.minimumLength)
        assertEquals(DegradedBehavior.NOTIFY_AND_REFLECT, decoded.shield.whenUnavailable)
        // BALANCED is stricter than STRICT (higher minimum level), so the fallback can only ever
        // reduce interventions. A fallback that widened them would be the wrong default.
        assertTrue(
            Sensitivity.BALANCED.minimumLevel.ordinal >= Sensitivity.STRICT.minimumLevel.ordinal,
        )
    }

    @Test
    fun anUnknownLevelOverrideBecomesNoOverrideRatherThanAWrongOne() {
        assertNull(decodeRuleJson(triggerOverrides = """"levelOverride": "NUCLEAR"""").trigger.levelOverride)
    }

    // --- partial recovery ------------------------------------------------------------------

    @Test
    fun aRuleWithAnInvalidIdIsSkippedAndTheOthersSurvive() {
        val json = """
            {
              "version": 1,
              "rules": [
                ${minimalRuleJson(id = "Not A Valid Id")},
                ${minimalRuleJson(id = "good-rule")}
              ]
            }
        """.trimIndent()
        val decoded = RulesDocumentCodec.decode(json)
        assertEquals(1, decoded.skippedRules)
        assertEquals("good-rule", decoded.document.rules.single().id.raw)
    }

    @Test
    fun aRuleMissingARequiredObjectIsSkippedRatherThanFailingTheWholeDocument() {
        val json = """
            {
              "version": 1,
              "rules": [
                {"id": "broken", "name": "x", "createdAtEpochSeconds": 1},
                ${minimalRuleJson(id = "good-rule")}
              ]
            }
        """.trimIndent()
        val decoded = RulesDocumentCodec.decode(json)
        assertEquals(1, decoded.skippedRules)
        assertEquals(1, decoded.document.rules.size)
    }

    @Test
    fun snoozesAndFiringRecordsNamingADeletedRuleAreDropped() {
        val json = """
            {
              "version": 1,
              "rules": [${minimalRuleJson(id = "good-rule")}],
              "snoozes": [
                {"ruleId": "good-rule", "untilEpochSeconds": 100},
                {"ruleId": "ghost-rule", "untilEpochSeconds": 100}
              ],
              "lastFired": [
                {"ruleId": "ghost-rule", "atEpochSeconds": 50}
              ]
            }
        """.trimIndent()
        val decoded = RulesDocumentCodec.decode(json).document
        assertEquals(1, decoded.snoozes.size)
        assertEquals("good-rule", decoded.snoozes.single().ruleId.raw)
        assertTrue(decoded.lastFired.isEmpty(), "a firing record for a deleted rule is unreachable data")
    }

    @Test
    fun moreRulesThanTheCapAreTruncatedOnRead() {
        val many = (0 until RulesDocument.MAX_RULES + 10).joinToString(",") {
            minimalRuleJson(id = "rule-$it")
        }
        val decoded = RulesDocumentCodec.decode("""{"version": 1, "rules": [$many]}""")
        assertEquals(RulesDocument.MAX_RULES, decoded.document.rules.size)
    }

    // --- hard failures ---------------------------------------------------------------------

    @Test
    fun nonJsonInputFailsWithNotJsonAndNothingElse() {
        val e = assertFailsWith<RulesDecodeException> { RulesDocumentCodec.decode("not json at all") }
        assertEquals(RulesDecodeException.Reason.NOT_JSON, e.reason)
    }

    @Test
    fun aJsonArrayAtTheRootIsNotADocument() {
        val e = assertFailsWith<RulesDecodeException> { RulesDocumentCodec.decode("[1, 2, 3]") }
        assertEquals(RulesDecodeException.Reason.NOT_AN_OBJECT, e.reason)
    }

    @Test
    fun aDocumentWithNoVersionIsRefused() {
        val e = assertFailsWith<RulesDecodeException> { RulesDocumentCodec.decode("""{"rules": []}""") }
        assertEquals(RulesDecodeException.Reason.MISSING_VERSION, e.reason)
    }

    @Test
    fun anOversizeDocumentIsRefusedBeforeItIsParsed() {
        val e = assertFailsWith<RulesDecodeException> {
            RulesDocumentCodec.decode("x".repeat(RulesDocumentCodec.MAX_DOCUMENT_CHARS + 1))
        }
        assertEquals(RulesDecodeException.Reason.OVERSIZE, e.reason)
    }

    /**
     * The schema has no `Double` in it and the parser cannot produce one. That is the structural
     * form of `privacy-security-audit.md` B1: a store that cannot represent a fractional number
     * cannot be the route by which an escalation score is persisted.
     */
    @Test
    fun aFractionalNumberAnywhereIsRejectedRatherThanRounded() {
        val e = assertFailsWith<RulesDecodeException> {
            RulesDocumentCodec.decode("""{"version": 1, "rules": [], "globalPauseUntilEpochSeconds": 0.87}""")
        }
        assertEquals(RulesDecodeException.Reason.NOT_JSON, e.reason)
    }

    @Test
    fun deeplyNestedInputIsRefusedRatherThanBlowingTheStack() {
        val deep = "[".repeat(200) + "]".repeat(200)
        val e = assertFailsWith<RulesDecodeException> {
            RulesDocumentCodec.decode("""{"version": 1, "rules": $deep}""")
        }
        assertEquals(RulesDecodeException.Reason.NOT_JSON, e.reason)
    }

    /**
     * CI-2b's Kotlin analogue. An exception message from this codec reaches a stack trace, an ART
     * tombstone and then Play Console; the document it is parsing contains the user's own
     * sentences about their own relationships.
     */
    @Test
    fun noDecodeFailureEchoesAnyPartOfTheDocument() {
        val secret = "my brother Daniel"
        val candidates = listOf(
            """{"version": 1, "rules": [{"id": "x y", "name": "$secret"}]} trailing""",
            """{"version": 1, "rules": "$secret"}""",
            """{"version": "$secret"}""",
            """{"version": 1, "rules": [], "globalPauseUntilEpochSeconds": "$secret"}""",
            """$secret""",
        )
        for (candidate in candidates) {
            val message = try {
                RulesDocumentCodec.decode(candidate)
                continue
            } catch (e: RulesDecodeException) {
                (e.message.orEmpty() + e.reason.name)
            }
            assertFalse(
                message.contains(secret) || message.contains("Daniel"),
                "a decode failure message echoed document content",
            )
        }
    }

    // --- helpers ---------------------------------------------------------------------------

    private fun minimalRuleJson(id: String): String = """
        {
          "id": "$id",
          "name": "n",
          "enabled": true,
          "botMessage": "b",
          "createdAtEpochSeconds": 1000,
          "updatedAtEpochSeconds": 1000,
          "trigger": {"userDescription": "d"},
          "shield": {}
        }
    """.trimIndent()

    /** Decodes a single rule with the given raw JSON fragments spliced into each object. */
    private fun decodeRuleJson(
        ruleOverrides: String = "",
        triggerOverrides: String = "",
        shieldOverrides: String = "",
    ): Rule {
        val json = """
            {
              "version": 1,
              "rules": [{
                "id": "rule-one",
                "name": "n",
                "enabled": true,
                "botMessage": "b",
                "createdAtEpochSeconds": 1000,
                "updatedAtEpochSeconds": 1000
                ${if (ruleOverrides.isEmpty()) "" else ", $ruleOverrides"},
                "trigger": {"userDescription": "d"${
            if (triggerOverrides.isEmpty()) "" else ", $triggerOverrides"
        }},
                "shield": {${shieldOverrides}}
              }]
            }
        """.trimIndent()
        val decoded = RulesDocumentCodec.decode(json)
        assertEquals(0, decoded.skippedRules, "fixture rule failed to decode")
        return decoded.document.rules.single()
    }
}
