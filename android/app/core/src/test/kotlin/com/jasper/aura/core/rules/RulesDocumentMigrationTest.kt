package com.jasper.aura.core.rules

import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertSame
import kotlin.test.assertTrue

/**
 * Migration, tested before there is anything to migrate.
 *
 * `DocumentMigration.swift`'s reasoning, ported: "migration code written after the first user has
 * data is migration code written under pressure." The shipped [RulesDocumentMigration.chain] is
 * empty, so `migrateToCurrent` takes the chain as a parameter — otherwise the only reachable paths
 * would be "no-op" and "throw", and every line that actually moves a user's data forward would be
 * untested until the day it is needed.
 */
class RulesDocumentMigrationTest {

    private val v1 = mapOf<String, Any?>(
        RulesDocumentCodec.KEY_VERSION to 1L,
        RulesDocumentCodec.KEY_RULES to emptyList<Any?>(),
    )

    @Test
    fun theShippedChainIsEmptyBecauseThereIsOneShippedVersion() {
        assertTrue(RulesDocumentMigration.chain.isEmpty())
        assertEquals(1, RulesDocument.CURRENT_VERSION)
    }

    @Test
    fun aDocumentAlreadyAtTheCurrentVersionIsReturnedUntouched() {
        assertSame(v1, RulesDocumentMigration.migrateToCurrent(v1, foundVersion = 1))
    }

    @Test
    fun aDocumentFromANewerBuildIsRefusedRatherThanPartiallyRead() {
        val e = assertFailsWith<RulesDecodeException> {
            RulesDocumentMigration.migrateToCurrent(v1, foundVersion = 2)
        }
        assertEquals(RulesDecodeException.Reason.FUTURE_VERSION, e.reason)
    }

    @Test
    fun aMissingStepIsAHardFailureRatherThanABestEffortRead() {
        val e = assertFailsWith<RulesDecodeException> {
            RulesDocumentMigration.migrateToCurrent(
                v1, foundVersion = 1, steps = emptyList(), target = 3,
            )
        }
        assertEquals(RulesDecodeException.Reason.NO_MIGRATION_PATH, e.reason)
    }

    /** A real two-step walk: 1 → 2 → 3, each step transforming and each bumping the version. */
    @Test
    fun aMultiStepChainRunsEveryStepInOrderAndStampsEachVersion() {
        val seen = mutableListOf<Int>()
        val steps = listOf(
            SchemaMigration(from = 1, to = 2) { root ->
                seen += (root[RulesDocumentCodec.KEY_VERSION] as Long).toInt()
                LinkedHashMap(root).also { it["addedInV2"] = "yes" }
            },
            SchemaMigration(from = 2, to = 3) { root ->
                seen += (root[RulesDocumentCodec.KEY_VERSION] as Long).toInt()
                LinkedHashMap(root).also { it["addedInV3"] = "yes" }
            },
        )

        val result = RulesDocumentMigration.migrateToCurrent(
            v1, foundVersion = 1, steps = steps, target = 3,
        )

        assertEquals(listOf(1, 2), seen, "each step must see the version its `from` claims")
        assertEquals("yes", result["addedInV2"])
        assertEquals("yes", result["addedInV3"])
        assertEquals(3L, result[RulesDocumentCodec.KEY_VERSION])
    }

    @Test
    fun stepsAreSelectedByTheirFromVersionNotTheirPositionInTheList() {
        val steps = listOf(
            SchemaMigration(from = 2, to = 3) { LinkedHashMap(it).also { m -> m["second"] = true } },
            SchemaMigration(from = 1, to = 2) { LinkedHashMap(it).also { m -> m["first"] = true } },
        )
        val result = RulesDocumentMigration.migrateToCurrent(
            v1, foundVersion = 1, steps = steps, target = 3,
        )
        assertEquals(true, result["first"])
        assertEquals(true, result["second"])
    }

    /** The end-to-end shape: a v0 document with no chain must not silently become an empty one. */
    @Test
    fun decodingAnOlderVersionWithNoPathFailsLoudlyRatherThanReturningNothing() {
        val e = assertFailsWith<RulesDecodeException> {
            RulesDocumentCodec.decode("""{"version": 0, "rules": []}""")
        }
        assertEquals(RulesDecodeException.Reason.NO_MIGRATION_PATH, e.reason)
    }
}
