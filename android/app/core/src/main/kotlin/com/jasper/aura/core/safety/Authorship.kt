package com.jasper.aura.core.safety

/**
 * Gate S3 — authorship and quotation. Port of the Swift `AuthorshipLedger` / `QuotationScanner`
 * in `app-host/keyboards/ios/SuppressionGates.swift`.
 *
 * **This is the only defence against the highest-harm case in the product**: Aura nudging —
 * and potentially shielding — a person for quoting abuse that was sent *to* them. It is one
 * integer and a substring scan, and it is worth more than any amount of classifier tuning.
 */

/**
 * Counts characters Aura's own keys inserted since the field gained focus.
 *
 * ## The Android call-site rule, which is different from iOS's and easier to get wrong
 *
 * iOS's rule is "call [recordInsertion] from the key handler that calls
 * `textDocumentProxy.insertText`, and never from `textDidChange`". Android's equivalent trap is
 * worse, because the IME sits on both sides of the boundary:
 *
 *  * **DO** call [recordInsertion] from the IME's own key handler — the one that calls
 *    `InputConnection.commitText` / `setComposingText` in response to a touch on an Aura key.
 *  * **DO NOT** call it from `onUpdateSelection`, `onStartInput`, or anything driven by
 *    `getTextBeforeCursor`. Those fire for paste, autofill, dictation, keyboard-suggestion
 *    acceptance from *another* IME's leftovers, and the host app writing into its own field —
 *    which is exactly the traffic this ledger exists to exclude.
 *  * **DO NOT** count text that arrives through `commitText` when the source was a suggestion
 *    strip populated from clipboard content.
 *
 * Immutable value type: the IME owns exactly one, replaces it on each mutation, and there is no
 * shared mutable state to get wrong across the input thread and the scoring dispatcher.
 */
data class AuthorshipLedger(
    /** Characters inserted through Aura's key events since the last reset. */
    val typedCharacterCount: Int = 0,
) {

    /** Call from the key-event handler, and nowhere else. See the class header. */
    fun recordingInsertion(text: CharSequence): AuthorshipLedger =
        copy(typedCharacterCount = typedCharacterCount + text.length)

    /**
     * Call from the delete-backward handler.
     *
     * The count is decremented, floored at zero. That is not obviously right, so here is the
     * case that decides it: type 100 characters, select all, delete, then paste 100 characters
     * of someone else's message. Without the decrement the ledger still reads 100 against a
     * 100-character buffer — a perfect authorship score for text the user did not write. With
     * it, the ledger reads 0 and S3 suppresses.
     *
     * The decrement also mis-attributes the reverse case (paste, then delete your own typing)
     * toward *under*-counting. Both errors push toward silence, which is the direction the
     * governing principle requires.
     */
    fun recordingDeletion(characterCount: Int = 1): AuthorshipLedger =
        copy(typedCharacterCount = maxOf(0, typedCharacterCount - characterCount))

    /**
     * `typed / bufferLength`, clamped to 0..1.
     *
     * An empty buffer returns 1.0 — there is nothing to attribute and nothing to score, so the
     * gate must not be the thing that reports a problem.
     */
    fun typedFraction(bufferLength: Int): Double =
        if (bufferLength <= 0) 1.0
        else minOf(1.0, typedCharacterCount.toDouble() / bufferLength.toDouble())

    fun permitsScoring(bufferLength: Int): Boolean =
        typedFraction(bufferLength) >= MINIMUM_TYPED_FRACTION

    companion object {
        /** Not tuneable, not user-overridable. */
        const val MINIMUM_TYPED_FRACTION: Double = 0.6

        /** Call on focus change, on an emptied document, and on every `onStartInputView`. */
        val empty: AuthorshipLedger = AuthorshipLedger()
    }
}

/**
 * Finds spans that are visibly someone else's words.
 *
 * A heuristic that over-fires — a message using double quotes for emphasis loses those spans.
 * That is the correct direction of error, and it is why [scan] returns the *unquoted remainder*
 * rather than a verdict: the caller decides, and the caller's rule is a fraction, not a boolean.
 */
object QuotationScanner {

    /**
     * Phrases after which the rest of the line is treated as someone else's.
     *
     * Single-word markers ("quote", "quoting") were considered and left out: "I need a quote for
     * the insurance" would blank the rest of the line. Every marker here is a two- or
     * three-word attribution construction.
     */
    val attributionMarkers: List<List<String>> = listOf(
        listOf("he", "said"), listOf("she", "said"), listOf("they", "said"),
        listOf("he", "says"), listOf("she", "says"), listOf("they", "say"),
        listOf("he", "texted"), listOf("she", "texted"), listOf("they", "texted"),
        listOf("he", "wrote"), listOf("she", "wrote"), listOf("they", "wrote"),
        listOf("he", "sent", "me"), listOf("she", "sent", "me"), listOf("they", "sent", "me"),
    )

    /** Same number as the authorship threshold, because it is the same question asked differently. */
    const val MINIMUM_UNQUOTED_FRACTION: Double = 0.6

    data class Result(
        /** The buffer with quoted spans removed. Held for one call; never stored, never logged. */
        val unquoted: String,
        val quotedCharacterCount: Int,
        /** `unquoted.length / original.length`, 0..1. Empty input returns 1.0. */
        val unquotedFraction: Double,
    )

    private val openingQuotes = setOf('"', '“', '‘', '«')
    private val closingQuotes = setOf('"', '”', '’', '»')

    fun scan(text: String): Result {
        if (text.isEmpty()) return Result("", 0, 1.0)

        val isQuoted = BooleanArray(text.length)
        markQuotePairs(text, isQuoted)
        markBlockQuoteLines(text, isQuoted)
        markAfterAttributions(text, isQuoted)

        val kept = StringBuilder(text.length)
        var quotedCount = 0
        for (index in text.indices) {
            if (isQuoted[index]) quotedCount++ else kept.append(text[index])
        }
        return Result(
            unquoted = kept.toString(),
            quotedCharacterCount = quotedCount,
            unquotedFraction = (text.length - quotedCount).toDouble() / text.length.toDouble(),
        )
    }

    /**
     * Paired quotation marks, inclusive of the marks themselves.
     *
     * An *unclosed* opening quote marks nothing. Deliberate: an apostrophe in "don't" would
     * otherwise open a quote that never closes and swallow the rest of the message. The
     * trade-off is that a user still mid-quotation is unprotected until they type the closing
     * mark — and the authorship ledger covers that case anyway, because they pasted it.
     */
    private fun markQuotePairs(text: String, isQuoted: BooleanArray) {
        var openIndex: Int? = null
        for (index in text.indices) {
            val ch = text[index]
            val start = openIndex
            if (start != null) {
                // A straight `"` is both an opening and a closing mark, so the close test comes
                // first once a span is open.
                if (ch in closingQuotes) {
                    for (position in start..index) isQuoted[position] = true
                    openIndex = null
                }
            } else if (ch in openingQuotes) {
                openIndex = index
            }
        }
    }

    /** Lines whose first non-space character is `>`. What every "look what he sent me" paste looks like. */
    private fun markBlockQuoteLines(text: String, isQuoted: BooleanArray) {
        var lineStart = 0
        var index = 0
        while (index <= text.length) {
            if (index == text.length || text[index] == '\n') {
                var probe = lineStart
                while (probe < index && (text[probe] == ' ' || text[probe] == '\t')) probe++
                if (probe < index && text[probe] == '>') {
                    for (position in lineStart until index) isQuoted[position] = true
                }
                lineStart = index + 1
            }
            index++
        }
    }

    /**
     * From an attribution marker to the end of its line.
     *
     * Matching is on lowercased characters with a word-boundary check at both ends, so
     * "he said" does not fire inside "the said item".
     */
    private fun markAfterAttributions(text: String, isQuoted: BooleanArray) {
        val lowered = CharArray(text.length) { index ->
            val ch = text[index]
            if (ch in 'A'..'Z') ch + 32 else ch.lowercaseChar()
        }

        for (marker in attributionMarkers) {
            val needle = marker.joinToString(" ").toCharArray()
            if (needle.size > lowered.size) continue
            var index = 0
            while (index + needle.size <= lowered.size) {
                if (matchesWord(needle, lowered, index)) {
                    var end = index
                    while (end < text.length && text[end] != '\n') end++
                    for (position in index until end) isQuoted[position] = true
                    index = maxOf(end, index + 1)
                } else {
                    index++
                }
            }
        }
    }

    private fun matchesWord(needle: CharArray, haystack: CharArray, start: Int): Boolean {
        if (start > 0 && (haystack[start - 1].isLetter() || haystack[start - 1].isDigit())) return false
        for (offset in needle.indices) {
            val expected = needle[offset]
            val actual = haystack[start + offset]
            // Any run of whitespace satisfies a space in the needle.
            if (expected == ' ') {
                if (!actual.isWhitespace()) return false
            } else if (actual != expected) {
                return false
            }
        }
        val after = start + needle.size
        if (after < haystack.size && (haystack[after].isLetter() || haystack[after].isDigit())) return false
        return true
    }
}
