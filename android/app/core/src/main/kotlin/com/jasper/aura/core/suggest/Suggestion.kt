package com.jasper.aura.core.suggest

data class Suggestion(
    val text: String,
    val kind: Kind,
    /** True for the entry that would be applied automatically on space. */
    val isDefault: Boolean = false,
) {
    enum class Kind {
        /** What the user literally typed. Always offered so autocorrect is escapable. */
        LITERAL,
        /** A completion of the current partial word. */
        COMPLETION,
        /** A spelling correction. */
        CORRECTION,
    }
}

interface SuggestionProviding {
    /** Bar contents for the word currently being typed. [limit] is how many slots the bar has. */
    fun suggestions(partialWord: String, precedingText: String, limit: Int): List<Suggestion>

    /**
     * The replacement to apply when the user presses space, or null to leave what they typed
     * alone. Must be conservative — a wrong autocorrect in a heated message is exactly the
     * failure this product exists to prevent.
     */
    fun autocorrection(word: String): Suggestion?
}
