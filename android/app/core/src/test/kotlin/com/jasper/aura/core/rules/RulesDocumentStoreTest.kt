package com.jasper.aura.core.rules

import com.jasper.aura.core.signal.RuleId
import com.jasper.aura.core.signal.UserAuthoredText
import java.time.Duration
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertIs
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * The store's load / recover / save / erase behaviour, exercised against
 * [InMemoryRulesFileStore] with no filesystem, no `Context` and no device.
 *
 * This is the whole point of the [RulesFileStoring] seam: the only untested line in the Android
 * rules store is `AndroidRulesFileStore`'s `File.renameTo`.
 */
class RulesDocumentStoreTest {

    private val t0: Instant = Instant.parse("2026-07-26T22:30:00Z")

    private fun rule(id: String = "rule-one", name: String = "Late-night replies") = Rule(
        id = RuleId.unsafe(id),
        name = UserAuthoredText(name),
        trigger = Trigger(userDescription = UserAuthoredText("When I'm arguing with my brother")),
        botMessage = UserAuthoredText("Nothing has to be sent right now."),
        createdAt = t0,
        updatedAt = t0,
    )

    // --- the happy path --------------------------------------------------------------------

    @Test
    fun anEmptyStoreIsAFreshInstallNotAnError() {
        val loaded = RulesDocumentStore(InMemoryRulesFileStore()).load()
        assertEquals(RuleLoadOutcome.FreshInstall, loaded.outcome)
        assertTrue(loaded.document.rules.isEmpty())
        assertFalse(loaded.outcome.isProblem)
    }

    @Test
    fun aBlankFileIsAFreshInstallRatherThanCorruption() {
        val loaded = RulesDocumentStore(InMemoryRulesFileStore("   \n ")).load()
        assertEquals(RuleLoadOutcome.FreshInstall, loaded.outcome)
    }

    /**
     * The property the whole workstream exists for: a rule created in the editor is still there
     * after the process dies. A new [RulesDocumentStore] over the same bytes is exactly that —
     * nothing carries over except the file.
     */
    @Test
    fun aSavedRuleSurvivesAFreshStoreOverTheSameBytes() {
        val files = InMemoryRulesFileStore()
        RulesDocumentStore(files).save(RulesDocument(rules = listOf(rule())))

        val reloaded = RulesDocumentStore(files).load()
        assertEquals(RuleLoadOutcome.Loaded(skippedRules = 0), reloaded.outcome)
        assertEquals("Late-night replies", reloaded.document.rules.single().name.raw)
        assertEquals(
            "Nothing has to be sent right now.",
            reloaded.document.rules.single().botMessage.raw,
        )
    }

    @Test
    fun saveAlwaysStampsTheCurrentVersionEvenIfTheCallerSuppliedAnother() {
        val files = InMemoryRulesFileStore()
        RulesDocumentStore(files).save(RulesDocument(version = 999, rules = listOf(rule())))
        assertEquals(
            RulesDocument.CURRENT_VERSION,
            RulesDocumentCodec.versionOf(assertNotNull(files.read())),
        )
    }

    @Test
    fun saveTruncatesToTheRuleCap() {
        val files = InMemoryRulesFileStore()
        val many = (0 until RulesDocument.MAX_RULES + 5).map { rule(id = "rule-$it") }
        RulesDocumentStore(files).save(RulesDocument(rules = many))
        assertEquals(RulesDocument.MAX_RULES, RulesDocumentStore(files).load().document.rules.size)
    }

    @Test
    fun updateIsReadModifyWriteAndReturnsWhatItWrote() {
        val files = InMemoryRulesFileStore()
        val store = RulesDocumentStore(files)

        store.update { it.upserting(rule(id = "rule-one")) }
        val after = store.update { it.upserting(rule(id = "rule-two", name = "Second")) }

        assertEquals(2, after.rules.size)
        assertEquals(listOf("rule-one", "rule-two"), after.rules.map { it.id.raw })
        assertEquals(after, store.load().document, "the returned document is the persisted one")
    }

    @Test
    fun eraseRemovesTheDocumentAndTheQuarantine() {
        val files = InMemoryRulesFileStore()
        val store = RulesDocumentStore(files)
        store.save(RulesDocument(rules = listOf(rule())))
        files.quarantine("old bytes")

        store.erase()

        assertNull(files.read())
        assertFalse(store.hasQuarantinedDocument)
        assertEquals(RuleLoadOutcome.FreshInstall, store.load().outcome)
    }

    @Test
    fun exportIsExactlyThePersistedBytes() {
        val files = InMemoryRulesFileStore()
        val store = RulesDocumentStore(files)
        store.save(RulesDocument(rules = listOf(rule())))
        assertEquals(files.read(), store.exportJson())
    }

    @Test
    fun exportOfAnEmptyStoreIsAValidEmptyDocumentRatherThanNothing() {
        val exported = RulesDocumentStore(InMemoryRulesFileStore()).exportJson()
        assertEquals(RulesDocument.empty, RulesDocumentCodec.decode(exported).document)
    }

    // --- corruption ------------------------------------------------------------------------

    @Test
    fun aCorruptDocumentIsQuarantinedNotDeletedAndTheOutcomeSaysSo() {
        val files = InMemoryRulesFileStore("{ this is not json")
        val store = RulesDocumentStore(files)

        val loaded = store.load()

        val outcome = assertIs<RuleLoadOutcome.RecoveredFromCorruption>(loaded.outcome)
        assertEquals(RulesDecodeException.Reason.NOT_JSON, outcome.reason)
        assertTrue(loaded.outcome.isProblem)
        assertTrue(loaded.document.rules.isEmpty())
        assertEquals("{ this is not json", files.quarantined, "the original bytes must survive")
        assertTrue(store.hasQuarantinedDocument)
    }

    @Test
    fun theUserCanDiscardAQuarantine() {
        val files = InMemoryRulesFileStore("{ nope")
        val store = RulesDocumentStore(files)
        store.load()
        assertTrue(store.hasQuarantinedDocument)

        store.discardQuarantine()

        assertFalse(store.hasQuarantinedDocument)
    }

    /**
     * Partial recovery. One bad rule must not cost the user the other one, and the original bytes
     * are kept anyway so the loss is reversible.
     */
    @Test
    fun aDocumentWithOneBadRuleLoadsTheGoodOnesAndQuarantinesTheOriginal() {
        val json = """
            {
              "version": 1,
              "rules": [
                {"id": "NOT VALID", "name": "x", "createdAtEpochSeconds": 1,
                 "trigger": {"userDescription": "d"}, "shield": {}},
                {"id": "keeper", "name": "Keep me", "createdAtEpochSeconds": 1,
                 "trigger": {"userDescription": "d"}, "shield": {}}
              ]
            }
        """.trimIndent()
        val files = InMemoryRulesFileStore(json)
        val store = RulesDocumentStore(files)

        val loaded = store.load()

        assertEquals(RuleLoadOutcome.Loaded(skippedRules = 1), loaded.outcome)
        assertTrue(loaded.outcome.isProblem, "the user must be told a rule was dropped")
        assertEquals("keeper", loaded.document.rules.single().id.raw)
        assertEquals(json, files.quarantined)
    }

    // --- the downgrade case ------------------------------------------------------------------

    /**
     * A file from a newer build. Reading what we can and saving it back is silent data destruction
     * on downgrade, which happens routinely (a staged rollout rolled back, a user reinstalling an
     * older APK).
     */
    @Test
    fun aFutureVersionIsRefusedAndTheStoreGoesReadOnly() {
        val files = InMemoryRulesFileStore("""{"version": 99, "rules": []}""")
        val store = RulesDocumentStore(files)

        val loaded = store.load()

        assertEquals(
            RuleLoadOutcome.RefusedFutureVersion(RulesDocument.CURRENT_VERSION),
            loaded.outcome,
        )
        assertTrue(store.isReadOnly)
        assertNull(files.quarantined, "a future document is refused, not quarantined — it is not corrupt")

        store.save(RulesDocument(rules = listOf(rule())))
        assertEquals(
            """{"version": 99, "rules": []}""",
            files.read(),
            "a read-only store must not overwrite a newer document",
        )
    }

    @Test
    fun eraseClearsReadOnlySoTheUserCanAlwaysStartOver() {
        val files = InMemoryRulesFileStore("""{"version": 99, "rules": []}""")
        val store = RulesDocumentStore(files)
        store.load()
        assertTrue(store.isReadOnly)

        store.erase()

        assertFalse(store.isReadOnly)
        store.save(RulesDocument(rules = listOf(rule())))
        assertEquals(1, store.load().document.rules.size)
    }

    @Test
    fun anUnreadableFileGoesReadOnlyRatherThanOverwritingIt() {
        val files = object : RulesFileStoring {
            override fun read(): String =
                throw RulesStoreException(RulesStoreException.Reason.UNREADABLE)
            override fun write(text: String) = error("must not be reached")
            override fun quarantine(text: String) = error("must not be reached")
            override fun delete() = Unit
            override fun hasQuarantine(): Boolean = false
            override fun discardQuarantine() = Unit
        }
        val store = RulesDocumentStore(files)

        assertTrue(store.load().outcome.isProblem)
        assertTrue(store.isReadOnly)
        // If this threw, `write` was reached — which would mean an I/O blip destroys the rules.
        store.save(RulesDocument(rules = listOf(rule())))
    }

    /** A failed write must propagate, so the editor can tell the user their rule was not saved. */
    @Test
    fun aFailedWriteIsNotSwallowed() {
        val files = InMemoryRulesFileStore()
        files.writeFailure = RulesStoreException(RulesStoreException.Reason.WRITE_FAILED)
        var thrown: RulesStoreException? = null
        try {
            RulesDocumentStore(files).save(RulesDocument(rules = listOf(rule())))
        } catch (e: RulesStoreException) {
            thrown = e
        }
        assertEquals(RulesStoreException.Reason.WRITE_FAILED, assertNotNull(thrown).reason)
    }

    // --- document mutation ------------------------------------------------------------------

    /**
     * `RuleEvaluator` fires at most one rule per pass and picks the first firing "in rule order,
     * which is the order the user arranged them in". Editing a rule must not move it.
     */
    @Test
    fun upsertingAnExistingRuleKeepsItsPosition() {
        val document = RulesDocument(
            rules = listOf(rule("rule-a"), rule("rule-b"), rule("rule-c")),
        )
        val edited = document.upserting(rule("rule-a", name = "Renamed"))
        assertEquals(listOf("rule-a", "rule-b", "rule-c"), edited.rules.map { it.id.raw })
        assertEquals("Renamed", edited.rules.first().name.raw)
    }

    @Test
    fun removingARuleTakesItsSnoozeAndFiringRecordWithIt() {
        val id = RuleId.unsafe("rule-a")
        val document = RulesDocument(rules = listOf(rule("rule-a")))
            .snoozing(id, t0.plusSeconds(60))
            .recordingFiring(id, t0)

        val after = document.removing(id)

        assertTrue(after.rules.isEmpty())
        assertTrue(after.snoozes.isEmpty())
        assertTrue(after.lastFired.isEmpty(), "a timestamped record about a deleted rule must go too")
    }

    @Test
    fun recordingAFiringReplacesTheEarlierOneRatherThanAccumulating() {
        val id = RuleId.unsafe("rule-a")
        val document = RulesDocument(rules = listOf(rule("rule-a")))
            .recordingFiring(id, t0)
            .recordingFiring(id, t0.plusSeconds(600))

        assertEquals(1, document.lastFired.size)
        assertEquals(t0.plusSeconds(600), document.lastFiredLookup[id])
    }

    @Test
    fun pruningDropsExpiredSnoozesAnElapsedPauseAndStaleFirings() {
        val id = RuleId.unsafe("rule-a")
        val document = RulesDocument(
            rules = listOf(rule("rule-a")),
            snoozes = listOf(SnoozeRecord(id, t0.minusSeconds(1))),
            lastFired = listOf(FiringRecord(id, t0.minus(Duration.ofDays(30)))),
            globalPauseUntil = t0.minusSeconds(1),
        )

        val pruned = document.pruned(t0)

        assertTrue(pruned.snoozes.isEmpty())
        assertTrue(pruned.lastFired.isEmpty())
        assertNull(pruned.globalPauseUntil)
        assertEquals(1, pruned.rules.size, "pruning must never touch the rules themselves")
    }

    @Test
    fun pruningKeepsWhatIsStillLive() {
        val id = RuleId.unsafe("rule-a")
        val document = RulesDocument(
            rules = listOf(rule("rule-a")),
            snoozes = listOf(SnoozeRecord(id, t0.plusSeconds(60))),
            lastFired = listOf(FiringRecord(id, t0.minusSeconds(60))),
            globalPauseUntil = t0.plusSeconds(60),
        )
        assertEquals(document, document.pruned(t0))
    }

    @Test
    fun lookupsAreWhatTheEvaluatorContextNeeds() {
        val id = RuleId.unsafe("rule-a")
        val document = RulesDocument(rules = listOf(rule("rule-a")))
            .snoozing(id, t0.plusSeconds(60))
            .recordingFiring(id, t0)

        assertEquals(mapOf(id to t0.plusSeconds(60)), document.snoozeLookup)
        assertEquals(mapOf(id to t0), document.lastFiredLookup)
        assertSame(document.rules.single(), assertNotNull(document.rule(id)))
        assertEquals(1, document.enabledRules.size)
        assertEquals(0, document.copy(rules = listOf(rule("rule-a").copy(isEnabled = false))).enabledRules.size)
    }
}
