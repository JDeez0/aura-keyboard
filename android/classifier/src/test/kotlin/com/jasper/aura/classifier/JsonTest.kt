package com.jasper.aura.classifier

import org.junit.jupiter.api.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNull
import kotlin.test.assertTrue

/**
 * The JSON reader is hand-written (see Json.kt for why), so it gets its own tests rather
 * than riding on the parity suite. The escape handling in particular is load-bearing:
 * `python3 -m json.tool` writes `\uXXXX` escapes for non-ASCII by default, so a bug here
 * would corrupt exactly the emoji/RTL/combining-mark inputs the parity fixture uses to
 * catch featurizer bugs — and would look like a featurizer bug.
 */
class JsonTest {

    @Test
    fun readsTheShapesTheModelFileUses() {
        val v = Json.parse(
            """{"a": [1, -2, 3.5, 1e3, -1.5E-2], "b": {"c": true, "d": false, "e": null}}"""
        ).asObject("root")
        val a = v["a"].asArray("a")
        assertEquals(1L, a[0])
        assertEquals(-2L, a[1])
        assertEquals(3.5, a[2])
        assertEquals(1000.0, a[3])
        assertEquals(-0.015, a[4])
        val b = v["b"].asObject("b")
        assertEquals(true, b["c"])
        assertEquals(false, b["d"])
        assertNull(b["e"])
    }

    @Test
    fun objectsPreserveInsertionOrder() {
        // Not cosmetic: `classes` order and `fll` iteration order feed a float accumulation.
        val v = Json.parse("""{"z": 1, "a": 2, "m": 3}""").asObject("root")
        assertEquals(listOf("z", "a", "m"), v.keys.toList())
    }

    @Test
    fun decodesEveryEscapeForm() {
        val v = Json.parse(""" "a\"b\\c\/d\be\ff\ng\rh\ti" """).asString("s")
        assertEquals("a\"b\\c/d\be\u000Cf\ng\rh\ti", v)
    }

    /**
     * An escaped surrogate PAIR and a literal astral character must decode to the identical
     * `String`. They do, for free, because Kotlin `String` is UTF-16 and the two `\u`
     * escapes are already the two code units — but "for free" is a property worth a test,
     * because a parser that decoded each `\u` to a code point and then re-encoded would
     * produce two replacement characters instead.
     */
    @Test
    fun escapedSurrogatePairsRebuildAstralCharacters() {
        val escaped = Json.parse(""" "\ud83d\udd25" """).asString("s")
        assertEquals("🔥", escaped)
        assertEquals(1, escaped.codePointCount(0, escaped.length))
        assertEquals(0x1F525, escaped.codePointAt(0))
        assertEquals(Json.parse(""" "🔥" """).asString("s"), escaped)
    }

    @Test
    fun preservesALoneSurrogateInsteadOfSubstituting() {
        // Python's json module also yields a lone surrogate here. Substituting U+FFFD would
        // make the two implementations disagree on malformed input.
        val v = Json.parse(""" "\ud800" """).asString("s")
        assertEquals(1, v.length)
        assertEquals('\uD800', v[0])
    }

    @Test
    fun rejectsNonAsciiDigitsInNumbers() {
        // `Char.isDigit()` would accept U+0660 ARABIC-INDIC DIGIT ZERO. JSON does not.
        assertFailsWith<Json.ParseException> { Json.parse("""{"a": ٠}""") }
    }

    @Test
    fun rejectsTrailingContentAndTruncatedInput() {
        assertFailsWith<Json.ParseException> { Json.parse("""{"a": 1} {"b": 2}""") }
        assertFailsWith<Json.ParseException> { Json.parse("""{"a": """) }
        assertFailsWith<Json.ParseException> { Json.parse("""{"a": 1,}""") }
        assertFailsWith<Json.ParseException> { Json.parse(""" "abc """) }
    }

    @Test
    fun typedAccessorsNameThePathAndNeverEchoTheValue() {
        val e = assertFailsWith<Json.ParseException> {
            Json.parse("""{"scoring": "not-an-object"}""")
                .asObject("root")["scoring"].asObject("scoring")
        }
        val msg = e.message ?: ""
        assertTrue(msg.contains("scoring"), "message should name the path: $msg")
        assertTrue(msg.contains("a string"), "message should name the type: $msg")
        assertTrue(!msg.contains("not-an-object"), "message must not echo the value: $msg")
    }

    /**
     * The real model file, end to end. 700 KB, 15,901 features x 3 classes — this is also the only place the
     * parser's performance is exercised on a realistic input.
     */
    @Test
    fun parsesTheShippedModel() {
        val m = ParityFixture.classifier.model
        assertEquals(listOf("escalating", "high_regret_risk", "neutral"), m.classNames)
        assertTrue(m.vocabSize > 0)
        assertEquals(m.vocabSize, m.vocab.size, "vocab_size should equal the derived union size")
        assertTrue(m.fll.all { it.isNotEmpty() })
        assertTrue(m.logPrior.all { it.isFinite() })
    }
}
