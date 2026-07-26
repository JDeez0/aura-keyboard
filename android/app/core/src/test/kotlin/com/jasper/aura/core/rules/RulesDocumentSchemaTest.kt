package com.jasper.aura.core.rules

import com.jasper.aura.core.shield.AppSelection
import com.jasper.aura.core.shield.ShieldConfig
import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

/**
 * The privacy invariants of the **one** file in Aura that holds user-authored prose.
 *
 * `SignalSchemaTest` asserts the opposite property for `AuraSignal` — that it has no field capable
 * of holding text at all. That approach cannot work here: a rule is text, by design. So the
 * invariant this file asserts is the other half of the same guarantee:
 *
 *  1. **The document's key set is closed.** Adding a field to [RulesDocument] without adding it
 *     here fails a test rather than passing a review. That is what makes
 *     "here is everything we keep" (`pre-flight/03-privacy-posture.md`) a checkable claim.
 *  2. **Nothing derived from typed text can appear in it.** A rule is entirely
 *     configured-in-advance data. There is no field for a message, a buffer, a length, a score, or
 *     the package name of the app being typed in — the last of which Android would hand the IME
 *     for free and `privacy-security-audit.md` B3 deletes on iOS where it is usually null anyway.
 */
class RulesDocumentSchemaTest {

    private val t0: Instant = Instant.parse("2026-07-26T22:30:00Z")

    private val populated = RulesDocument(
        rules = listOf(
            Rule(
                id = RuleId.unsafe("rule-one"),
                name = UserAuthoredText("Late-night replies"),
                trigger = Trigger(
                    userDescription = UserAuthoredText("When I'm arguing with my brother"),
                    keywordCues = listOf(UserAuthoredText("whatever")),
                    activeHours = TimeWindow.lateNight,
                ),
                shield = ShieldConfig(apps = AppSelection(setOf("com.whatsapp"))),
                createdAt = t0,
                updatedAt = t0,
            ),
        ),
        snoozes = listOf(SnoozeRecord(RuleId.unsafe("rule-one"), t0)),
        lastFired = listOf(FiringRecord(RuleId.unsafe("rule-one"), t0)),
        globalPauseUntil = t0,
    )

    // The complete on-disk schema. Anything not on one of these lists must not reach disk.
    private val documentKeys = setOf(
        "version", "rules", "snoozes", "lastFired", "globalPauseUntilEpochSeconds",
    )
    private val ruleKeys = setOf(
        "id", "name", "enabled", "botMessage",
        "createdAtEpochSeconds", "updatedAtEpochSeconds", "trigger", "shield",
    )
    private val triggerKeys = setOf(
        "userDescription", "keywordCues", "sensitivity", "levelOverride", "minimumLength",
        "sustainRequiredSamples", "sustainWindowSeconds", "cooldownSeconds",
        "activeHoursStartMinute", "activeHoursEndMinute",
    )
    private val shieldKeys = setOf(
        "packages", "durationSeconds", "blockMessage", "whenUnavailable",
    )
    private val recordKeys = setOf("ruleId", "untilEpochSeconds", "atEpochSeconds")

    @Test
    fun theEmittedKeySetIsExactlyTheDeclaredOne() {
        val root = RulesDocumentCodec.encodeToMap(populated)
        assertEquals(documentKeys, root.keys)

        @Suppress("UNCHECKED_CAST")
        val rule = (root["rules"] as List<Map<String, Any?>>).single()
        assertEquals(ruleKeys, rule.keys)

        @Suppress("UNCHECKED_CAST")
        val trigger = rule["trigger"] as Map<String, Any?>
        assertEquals(triggerKeys, trigger.keys)

        @Suppress("UNCHECKED_CAST")
        val shield = rule["shield"] as Map<String, Any?>
        assertEquals(shieldKeys, shield.keys)

        for (list in listOf("snoozes", "lastFired")) {
            @Suppress("UNCHECKED_CAST")
            val record = (root[list] as List<Map<String, Any?>>).single()
            assertTrue(
                record.keys.all { it in recordKeys },
                "an unexpected key appeared on a $list record",
            )
        }
    }

    /**
     * The constants the codec writes with and the constants this test asserts on are separate
     * strings on purpose. If they were the same constant, renaming a key would rename the
     * assertion too and the test would keep passing while every existing user's file stopped
     * loading. The whole point is that changing the wire format has to be deliberate.
     */
    @Test
    fun theCodecsOwnKeyConstantsMatchTheDeclaredSchema() {
        assertEquals(RulesDocumentCodec.KEY_VERSION, "version")
        assertEquals(RulesDocumentCodec.KEY_RULES, "rules")
        assertEquals(RulesDocumentCodec.KEY_BOT_MESSAGE, "botMessage")
        assertEquals(RulesDocumentCodec.KEY_PACKAGES, "packages")
        assertEquals(RulesDocumentCodec.KEY_DURATION, "durationSeconds")
        assertEquals(RulesDocumentCodec.KEY_SENSITIVITY, "sensitivity")
    }

    /**
     * B3, restated for this file. Android hands the IME `EditorInfo.packageName` on every field
     * focus; the *shield* legitimately stores package names the user picked, and there must be no
     * other route by which one reaches disk.
     */
    @Test
    fun theOnlyPackageNamesOnDiskAreTheOnesTheUserPickedForTheShield() {
        val encoded = RulesDocumentCodec.encode(populated)
        val shieldOccurrences = Regex("com\\.whatsapp").findAll(encoded).count()
        assertEquals(1, shieldOccurrences, "a package name appeared outside the shield selection")
    }

    /**
     * No field of the document is derived from typed text, so no length, count or score of the
     * user's message can appear on disk. Asserted by name over the schema rather than by value:
     * a field called anything on this list would be one.
     */
    @Test
    fun noSchemaKeyNamesAnythingDerivedFromTypedText() {
        // token → the one key legitimately allowed to contain it, if any.
        val banned = mapOf(
            "score" to null,
            "probability" to null,
            "escalation" to null,
            // `levelOverride` is the user's own advanced setting, chosen in the editor before any
            // typing happens. It is not derived from a message; it is a threshold applied to one.
            "level" to "levelOverride",
            "buffer" to null,
            "typed" to null,
            "characterCount" to null,
            "messageLength" to null,
            "signal" to null,
            "fingerprint" to null,
        )
        val allKeys = documentKeys + ruleKeys + triggerKeys + shieldKeys + recordKeys
        for ((token, allowed) in banned) {
            val offenders = allKeys.filter { it.contains(token, ignoreCase = true) && it != allowed }
            assertTrue(offenders.isEmpty(), "schema key derived from typed text: $offenders")
        }
    }

    /**
     * `UserAuthoredText.toString()` returns a length class, not the text — so `"rule=$name"` in a
     * log line or a crash message is safe by default. Re-asserted here because this file is where
     * that type is densest, and because a codec is exactly the sort of code someone adds a
     * debugging interpolation to.
     */
    @Test
    fun interpolatingAnyProseFieldYieldsARedactedForm() {
        val rule = populated.rules.single()
        for (text in listOf(rule.name, rule.botMessage, rule.trigger.userDescription)) {
            val interpolated = "$text"
            assertFalse(interpolated.contains(text.raw), "interpolation leaked the raw text")
            assertTrue(interpolated.startsWith("<"), "expected a redacted form")
        }
    }

    /**
     * The file must be readable by a human — that is the entire justification for choosing JSON
     * over Room. A reviewer answering "what does Aura keep about me" has to be able to `cat` it.
     */
    @Test
    fun theDocumentIsPrettyPrintedAndSelfDescribing() {
        val encoded = RulesDocumentCodec.encode(populated)
        assertTrue(encoded.startsWith("{\n"), "the document must not be minified")
        assertTrue(encoded.contains("\n  \"rules\": ["), "top-level keys must be indented one level")
        assertTrue(encoded.contains("Late-night replies"), "the user's own words must be legible")
    }
}
