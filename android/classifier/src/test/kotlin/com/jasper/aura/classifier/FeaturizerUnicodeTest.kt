package com.jasper.aura.classifier

import org.junit.jupiter.api.Test
import java.util.Locale
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

/**
 * The Kotlin-specific traps.
 *
 * `ParityTest` already proves the port agrees with Python on 42 inputs. These tests exist
 * because agreement on 42 inputs does not tell you *why* it agrees, and the "why" is what a
 * future edit will break. Each test below pins one decision that has a plausible, tempting,
 * wrong alternative — and several of them the parity fixture alone would NOT catch, because
 * the inputs that expose them produce zero in-vocabulary features and therefore the same
 * `raw_score = 0.5` either way.
 *
 * Expected values are taken from running `classifier/src/featurize.py` directly.
 */
class FeaturizerUnicodeTest {

    // ------------------------------------------------------------------ indexing

    /**
     * THE headline Kotlin risk. `"🔥"` is ONE code point but TWO `Char`s, and `.length` is 2.
     *
     * `" 🔥ab "` is 5 code points, so there are exactly 3 char-3-grams. A UTF-16-indexed
     * loop over `s.length` would produce 4, two of which would be split surrogate halves —
     * strings that are not well-formed text and can never match a vocabulary key.
     *
     * The parity fixture's `emoji_only` case does NOT catch this: `🔥🔥🔥` has zero
     * in-vocabulary features, so a broken port still scores exactly 0.5 and passes. This
     * test is the one that catches it.
     */
    @Test
    fun charNGramsAreIndexedByCodePointNotByUtf16Unit() {
        val feats = AuraFeaturizer.featurize("🔥ab", binary = true)
        val c3 = feats.map { it.key }.filter { it.startsWith("c3:") }

        assertEquals(listOf("c3: 🔥a", "c3:🔥ab", "c3:ab "), c3)
        assertEquals(3, c3.size, "a UTF-16-indexed loop would emit 4 windows here")

        // No key may contain an unpaired surrogate. That is the fingerprint of a
        // UTF-16-sliced window and it is otherwise easy to miss by eye.
        for (f in feats) {
            for (i in f.key.indices) {
                val c = f.key[i]
                if (c.isHighSurrogate()) {
                    assertTrue(i + 1 < f.key.length && f.key[i + 1].isLowSurrogate(),
                        "unpaired high surrogate in feature key")
                }
                if (c.isLowSurrogate()) {
                    assertTrue(i > 0 && f.key[i - 1].isHighSurrogate(),
                        "unpaired low surrogate in feature key")
                }
            }
        }
    }

    /**
     * Swift's default `Character` is a grapheme cluster, which merges a base character with
     * its combining marks. Python (and this port) index code points, so `e` + U+0301 is TWO
     * positions and produces a 3-gram that STARTS with the combining mark.
     *
     * `c3:́ga` below is exactly the window a grapheme-cluster implementation cannot
     * produce. Kotlin does not default to graphemes, so this passes for free — the test
     * exists so that "let's use BreakIterator to be safe with emoji" is caught immediately.
     */
    @Test
    fun combiningMarksAreSeparateIndexPositions() {
        val decomposed = "égal"        // e + COMBINING ACUTE
        val c3 = AuraFeaturizer.featurize(decomposed, binary = true)
            .map { it.key }.filter { it.startsWith("c3:") }
        assertEquals(
            listOf("c3: é", "c3:ég", "c3:́ga", "c3:gal", "c3:al "),
            c3
        )
        assertEquals(5, c3.size)
    }

    /**
     * Precomposed `é` (U+00E9) and decomposed `e` + U+0301 must stay DIFFERENT features.
     *
     * This is where Swift needed byte-array keys: Swift `String` hashing uses Unicode
     * canonical equivalence and would have merged these two. Java/Kotlin `String.equals`
     * and `hashCode` compare UTF-16 units literally, so plain `String` keys are already
     * correct — but only as long as nobody inserts a `java.text.Normalizer.normalize(…)`
     * call "to clean up input". This test is that guard.
     */
    @Test
    fun precomposedAndDecomposedFormsAreDifferentFeatures() {
        val precomposed = AuraFeaturizer.featurize("égal", binary = true).map { it.key }.toSet()
        val decomposed = AuraFeaturizer.featurize("égal", binary = true).map { it.key }.toSet()
        assertNotEquals(precomposed, decomposed, "canonical equivalence must NOT be applied")
        assertEquals(10, precomposed.size)
        assertEquals(15, decomposed.size)
    }

    // ------------------------------------------------------------------ case folding

    /**
     * `String.lowercase()` must be locale-INDEPENDENT.
     *
     * Kotlin's no-argument `lowercase()` is `toLowerCase(Locale.ROOT)`. Its predecessor
     * `toLowerCase()` used the JVM default locale, and on a Turkish-locale device
     * `"I".toLowerCase()` is `"ı"` (U+0131, dotless), so every feature containing an `i`
     * would differ and the classifier's output would depend on the phone's language
     * setting. This test forces the default locale to Turkish and asserts nothing moves.
     */
    @Test
    fun lowercasingDoesNotDependOnTheDefaultLocale() {
        val original = Locale.getDefault()
        try {
            Locale.setDefault(Locale.forLanguageTag("tr-TR"))
            // Sanity: prove the hazard is real in this JVM before proving we avoid it.
            @Suppress("DEPRECATION")
            assertEquals("ı", "I".lowercase(Locale.getDefault()),
                "the Turkish hazard should be reproducible here")

            val upper = AuraFeaturizer.featurize("ITALIC", binary = true).map { it.key }
            val lower = AuraFeaturizer.featurize("italic", binary = true).map { it.key }
            assertEquals(lower, upper)
            assertTrue(upper.contains("w:italic"))
            assertFalse(upper.any { it.contains("ı") }, "dotless i leaked in")
        } finally {
            Locale.setDefault(original)
        }
    }

    /**
     * Java and Python agree on the context-sensitive lowercase rules, which is not
     * obvious and is worth pinning.
     *
     * Verified exhaustively offline: `String.toLowerCase(Locale.ROOT)` equals Python
     * `str.lower()` for all 1,112,064 code points, and for the context-sensitive cases
     * below. See docs/android/kotlin-on-linux.md §4.
     */
    @Test
    fun contextSensitiveLowercasingMatchesPython() {
        // Greek final sigma: Σ at the end of a word lowercases to ς, elsewhere to σ.
        assertEquals("οδος", "ΟΔΟΣ".lowercase())
        // NB the trailing letter here is Latin "A": a following letter of ANY script makes
        // the sigma non-final, so U+03A3 -> U+03C3 (sigma), not U+03C2 (final sigma).
        assertEquals("σa", "ΣA".lowercase())
        // U+0130 LATIN CAPITAL LETTER I WITH DOT ABOVE expands to TWO code points.
        assertEquals("i̇", "İ".lowercase())
        // U+1E9E CAPITAL SHARP S folds to a single ß, not to "ss".
        assertEquals("ß", "ẞ".lowercase())
    }

    /**
     * A length-changing lowercase must be measured AFTER folding. `İ` is one code point and
     * lowercases to two, so `" i̇ "` is 4 code points and yields two 3-grams; measuring
     * before folding would predict one.
     */
    @Test
    fun lengthChangingCaseFoldingIsMeasuredAfterFolding() {
        val c3 = AuraFeaturizer.featurize("İ", binary = true)
            .map { it.key }.filter { it.startsWith("c3:") }
        assertEquals(listOf("c3: i̇", "c3:i̇ "), c3)
    }

    // ------------------------------------------------------------------ whitespace

    /**
     * Python's `\s` includes NBSP (U+00A0); `Character.isWhitespace` does not.
     *
     * Using the JDK predicate would leave `a b` as a single unsplit run and every
     * char-gram across it would differ. The fixture's `nbsp` case covers U+00A0 itself;
     * this test additionally pins the *reason*, and covers U+2007 and U+202F which the
     * fixture does not.
     */
    @Test
    fun nonBreakingSpacesAreWhitespaceHereButNotToTheJdk() {
        for (cp in listOf(0x00A0, 0x2007, 0x202F)) {
            assertTrue(AuraFeaturizer.isPythonWhitespace(cp), "U+%04X".format(cp))
            assertFalse(Character.isWhitespace(cp),
                "Character.isWhitespace(U+%04X) — if the JDK ever changes this, the comment " +
                    "in isPythonWhitespace needs updating, but the enumeration stays".format(cp))
        }
        assertEquals(" a b ", AuraFeaturizer.normalize("a b"))
        assertEquals(" a b ", AuraFeaturizer.normalize("  a  \t b  "))
    }

    /**
     * Conversely, `Character.isSpaceChar` excludes the C0 controls U+0009..U+000D and
     * U+001C..U+001F that Python's `\s` includes. Neither JDK predicate is usable; the
     * enumeration in [AuraFeaturizer.isPythonWhitespace] is not laziness.
     */
    @Test
    fun c0ControlsAreWhitespaceHereButNotToIsSpaceChar() {
        for (cp in listOf(0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x1C, 0x1D, 0x1E, 0x1F)) {
            assertTrue(AuraFeaturizer.isPythonWhitespace(cp), "U+%04X".format(cp))
            assertFalse(Character.isSpaceChar(cp), "U+%04X".format(cp))
        }
    }

    @Test
    fun thePythonWhitespaceSetHasExactlyTwentyNineCodePoints() {
        // Guards against a stray edit widening or narrowing the set. The count is a fact
        // about Python 3.13's `str.isspace()`, checked over the whole scalar range.
        var n = 0
        for (cp in 0..0x10FFFF) if (AuraFeaturizer.isPythonWhitespace(cp)) n++
        assertEquals(29, n)
    }

    // ------------------------------------------------------------------ ordering

    /**
     * Kotlin's natural `String` order is by UTF-16 code unit and disagrees with Python's
     * `sorted()`, which is by code point, whenever a supplementary character meets a BMP
     * character in U+E000..U+FFFF.
     *
     * No fixture case triggers this today — verified — but `features_sha256` is *defined*
     * as `sha256` over Python's ordering, so [AuraFeaturizer.CODE_POINT_ORDER] exists and
     * `ParityFixture.featureDigest` uses it. This test demonstrates the divergence so the
     * comparator does not look like superstition.
     */
    @Test
    fun naturalStringOrderDisagreesWithPythonForAstralCharacters() {
        val emoji = "c3:🔥"   // U+1F525, encoded as D83D DD25
        val bmp = "c3:�"           // U+FFFD, a single unit above D800

        // Java: D83D < FFFD  →  emoji first.
        assertTrue(emoji < bmp, "natural order should put the surrogate pair first")
        // Python: 0x1F525 > 0xFFFD  →  emoji last.
        assertTrue(AuraFeaturizer.CODE_POINT_ORDER.compare(emoji, bmp) > 0)
    }

    // ------------------------------------------------------------------ guards

    @Test
    fun inputIsTruncatedByCodePointNotByUtf16Unit() {
        // 3000 fire emoji = 3000 code points but 6000 UTF-16 units. Truncation must cut at
        // 4096 code points (i.e. not at all here) and must never split a pair.
        val text = "🔥".repeat(3000)
        val feats = AuraFeaturizer.featurize(text, binary = true)
        // " " + 3000 emoji + " " = 3002 code points → 3000 distinct-position 3-grams, all
        // identical except the two at the ends, so 3 distinct c3 keys.
        val c3 = feats.map { it.key }.filter { it.startsWith("c3:") }.toSet()
        assertEquals(3, c3.size)

        val over = "🔥".repeat(5000)   // 5000 code points, over the 4096 cap
        val overFeats = AuraFeaturizer.featurize(over, binary = true)
        assertTrue(overFeats.isNotEmpty())
        for (f in overFeats) {
            assertFalse(
                f.key.last().isHighSurrogate(),
                "truncation split a surrogate pair"
            )
        }
    }

    @Test
    fun binaryFeaturesAreAllWeightOne() {
        val feats = AuraFeaturizer.featurize("aaa aaa aaa", binary = true)
        assertTrue(feats.all { it.weight == 1 })
        val counted = AuraFeaturizer.featurize("aaa aaa aaa", binary = false)
        assertTrue(counted.any { it.weight > 1 }, "non-binary mode should count repeats")
        assertEquals(feats.map { it.key }, counted.map { it.key }, "order must not depend on binary")
    }

    @Test
    fun apostrophesStayInsideTokens() {
        val keys = AuraFeaturizer.featurize("i'm done", binary = true).map { it.key }
        assertTrue(keys.contains("w:i'm"), "the token pattern keeps U+0027")
        assertFalse(keys.contains("w:i"))
        assertFalse(keys.contains("w:m"))
        assertTrue(keys.contains("wb:i'm_done"))
    }

    @Test
    fun nonAsciiLettersAreNotWordTokens() {
        // By design, shared with Python and Swift: `[a-z0-9']+` matches no non-ASCII letter.
        // They still contribute char n-grams.
        val keys = AuraFeaturizer.featurize("你好", binary = true).map { it.key }
        assertTrue(keys.none { it.startsWith("w:") || it.startsWith("wb:") })
        assertTrue(keys.any { it.startsWith("c3:") })
    }

    @Test
    fun emissionOrderIsUnigramsThenBigramsThenCharGrams() {
        val keys = AuraFeaturizer.featurize("ab cd", binary = true).map { it.key }
        val kinds = keys.map { it.substringBefore(':') }
        // Order is load-bearing: log-score accumulation is a float sum in this order.
        assertEquals(listOf("w", "w", "wb"), kinds.take(3))
        val firstChar = kinds.indexOfFirst { it.startsWith("c") }
        assertTrue(kinds.drop(firstChar).none { it == "w" || it == "wb" })
        assertEquals(
            listOf("c3", "c4", "c5"),
            kinds.drop(firstChar).distinct(),
            "char n-gram widths must be emitted 3, then 4, then 5"
        )
    }
}
