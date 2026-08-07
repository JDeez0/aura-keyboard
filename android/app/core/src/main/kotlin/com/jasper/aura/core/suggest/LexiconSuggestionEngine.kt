package com.jasper.aura.core.suggest

/**
 * Port of `app-host/keyboards/ios/Autocorrect.swift`'s `LexiconSuggestionEngine`.
 *
 * Pure Kotlin, no `android.*` import — mirrors why the iOS engine is pure Foundation: it must be
 * testable without a device, and the lexicon is the single largest allocation in the keyboard.
 */
class LexiconSuggestionEngine(private val lexicon: Lexicon) {

    /** Words the user typed and kept (by dismissing a correction). In-memory only, bounded. */
    private val sessionWords = LinkedHashSet<String>()

    val lexiconSize: Int get() = lexicon.count

    fun suggestions(partialWord: String, precedingText: String, limit: Int): List<Suggestion> {
        if (limit <= 0 || partialWord.isEmpty()) return emptyList()

        val lowered = partialWord.lowercase()
        val results = ArrayList<Suggestion>()
        val seen = HashSet<String>()

        // Slot 1 is always the literal, so autocorrect is never inescapable.
        results.add(Suggestion(text = partialWord, kind = Suggestion.Kind.LITERAL))
        seen.add(lowered)

        val correction = autocorrection(partialWord)
        if (correction != null && seen.add(correction.text.lowercase())) {
            results.add(
                correction.copy(
                    text = matchCase(partialWord, correction.text),
                    isDefault = results.none { it.isDefault },
                ),
            )
        }

        for (completion in lexicon.completions(lowered, limit)) {
            if (results.size >= limit) break
            if (!seen.add(completion)) continue
            results.add(Suggestion(text = matchCase(partialWord, completion), kind = Suggestion.Kind.COMPLETION))
        }

        return results.take(limit)
    }

    fun autocorrection(word: String): Suggestion? {
        val lowered = word.lowercase()
        if (lowered.length < MINIMUM_LENGTH_FOR_AUTOCORRECT) return null
        if (sessionWords.contains(lowered)) return null
        if (!lowered.all { it.isLetter() }) return null

        val literalRank = lexicon.rank(lowered)
        val maxDistance = if (lowered.length >= 7) 2 else 1
        val candidates = lexicon.neighbours(lowered, maxDistance, limit = 3)
        val best = candidates.firstOrNull { it.first != lowered } ?: return null
        val (bestWord, bestDistance, bestRank) = best

        if (literalRank != null) {
            // The typed word is a real word. Only override it if the candidate is one edit away
            // AND dramatically more common.
            if (bestDistance != 1 || bestRank + RANK_ADVANTAGE_REQUIRED >= literalRank) return null
        }

        return Suggestion(text = bestWord, kind = Suggestion.Kind.CORRECTION, isDefault = true)
    }

    /** Record that the user rejected a correction for this word — stop offering it this session. */
    fun rememberUserChoice(word: String) {
        val lowered = word.lowercase()
        if (lowered.isEmpty()) return
        if (sessionWords.size >= MAX_SESSION_WORDS) {
            sessionWords.remove(sessionWords.first())
        }
        sessionWords.add(lowered)
    }

    /** Drop everything derived from the user's typing. This is user text; it must never persist. */
    fun clearSessionState() {
        sessionWords.clear()
    }

    companion object {
        /** Words shorter than this are never autocorrected — false-positive cost outweighs the benefit. */
        const val MINIMUM_LENGTH_FOR_AUTOCORRECT = 4

        /** A correction must be this much better-ranked than the literal to win. */
        const val RANK_ADVANTAGE_REQUIRED = 200

        private const val MAX_SESSION_WORDS = 64

        /** Mirror the capitalisation of what the user typed onto the suggestion. */
        fun matchCase(typed: String, candidate: String): String {
            val firstTyped = typed.firstOrNull() ?: return candidate
            if (typed.length > 1 && typed.all { !it.isLowerCase() && it.isLetter() }) {
                return candidate.uppercase()
            }
            if (firstTyped.isUpperCase()) {
                return candidate.replaceFirstChar { it.uppercase() }
            }
            return candidate
        }
    }
}
