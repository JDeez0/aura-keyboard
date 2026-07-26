package com.jasper.aura.core.safety

/**
 * Gate S2 — language. Port of the Swift `LanguageGate`.
 *
 * ## Why this does not score against the trained vocabulary, as the spec says to
 *
 * `docs/design/failure-and-edge-cases.md` §2 step 2 says "score the buffer against the trained
 * vocabulary". Taken literally today that gate would suppress almost all English, because the
 * trained vocabulary is 65 hand-authored seeds of character n-grams — its coverage of ordinary
 * English is far below any threshold that would let a Tagalog sentence through. Implementing
 * the sentence as written would produce a gate that is either always-on or useless, and would
 * look like it worked.
 *
 * So the primary signal is the **English function-word rate**: the fraction of tokens that are
 * closed-class English words. Function words are ~40–50 % of any English sentence and are the
 * standard cheap language discriminator; they are also the part of English that a 65-seed model
 * has no useful coverage of.
 *
 * **The thresholds below are an unvalidated operating point**, carried over unchanged from the
 * Swift port. They were chosen by hand against a handful of examples, not measured against a
 * multilingual corpus. Changing them on Android without changing them on iOS would fork the
 * product's behaviour silently, so they are deliberately identical.
 *
 * ## The Android corroborator
 *
 * iOS passes `UITextInputMode.current?.primaryLanguage`. The Android analogue is the current
 * `InputMethodSubtype`'s language tag —
 * `InputMethodManager.currentInputMethodSubtype?.languageTag` — which the IME reads and passes
 * in. It is a corroborator, decisive **only in the suppressing direction**: a subtype that says
 * "French" suppresses; a subtype that says "English" does not by itself permit.
 *
 * Two Android-specific caveats on that signal, neither of which iOS has:
 *  * `getLanguageTag()` is API 24+ and returns an empty string for subtypes declared with the
 *    older `locale` extra. Treat empty as absent, not as English.
 *  * The subtype describes the *keyboard layout the user selected*, not the language they are
 *    typing. A user on a QWERTY English subtype typing Spanish is common and this signal will
 *    not catch it. The script and function-word checks are what actually do the work.
 *
 * **Nothing about S2 is ever surfaced to the user.** No "Aura can't read this", no greyed state,
 * no badge. A status message about the user's language is its own insult.
 */
class LanguageGate(
    /** Below this many tokens there is not enough evidence to judge. */
    val minimumTokensToJudge: Int = 6,
    /** Minimum fraction of tokens that must be English function words. */
    val minimumFunctionWordRate: Double = 0.25,
    /** Maximum fraction of *letters* that may be outside the Latin scripts. */
    val maximumNonLatinLetterFraction: Double = 0.25,
) {

    fun decide(text: String, inputSubtypeLanguageTag: String? = null): ScoringDecision {
        if (!inputSubtypeLanguageTag.isNullOrBlank() && !isEnglishVariant(inputSubtypeLanguageTag)) {
            return ScoringDecision.Suppress(SuppressionReason.LANGUAGE_OUT_OF_SCOPE)
        }

        if (nonLatinLetterFraction(text) > maximumNonLatinLetterFraction) {
            return ScoringDecision.Suppress(SuppressionReason.SCRIPT_OUT_OF_SCOPE)
        }

        val tokens = CrisisTextNormalizer.tokens(text)
        if (tokens.size < minimumTokensToJudge) {
            return ScoringDecision.Suppress(SuppressionReason.LANGUAGE_OUT_OF_SCOPE)
        }

        val hits = tokens.count { it in englishFunctionWords }
        val rate = hits.toDouble() / tokens.size.toDouble()
        return if (rate >= minimumFunctionWordRate) {
            ScoringDecision.Score
        } else {
            ScoringDecision.Suppress(SuppressionReason.LANGUAGE_OUT_OF_SCOPE)
        }
    }

    /**
     * Fraction of letters outside the Latin blocks. Digits, punctuation, whitespace and emoji
     * are excluded from both numerator and denominator — a message that is mostly emoji is not a
     * foreign language, it is a message that is mostly emoji.
     */
    fun nonLatinLetterFraction(text: String): Double {
        var latin = 0
        var other = 0
        var index = 0
        while (index < text.length) {
            val codePoint = text.codePointAt(index)
            index += Character.charCount(codePoint)
            if (!Character.isLetter(codePoint)) continue
            if (isLatinCodePoint(codePoint)) latin++ else other++
        }
        val total = latin + other
        return if (total == 0) 0.0 else other.toDouble() / total.toDouble()
    }

    companion object {

        val default: LanguageGate = LanguageGate()

        /**
         * Range membership rather than `Character.UnicodeScript`.
         *
         * `Character.UnicodeScript.of()` exists on the JVM but was only added to Android's
         * `java.*` surface at API 24, and its behaviour is tied to the platform's bundled ICU
         * version, which differs by OEM and OS release. A safety gate whose answer depends on
         * which ICU a Samsung device shipped is not a gate. Explicit ranges give the same
         * answer everywhere, and they are the same ranges the Swift port uses.
         *
         * Basic Latin, Latin-1 Supplement, Latin Extended-A/B, IPA Extensions,
         * Latin Extended Additional.
         */
        fun isLatinCodePoint(codePoint: Int): Boolean = when (codePoint) {
            in 0x0041..0x005A, in 0x0061..0x007A -> true // A–Z a–z
            in 0x00C0..0x024F -> true // Latin-1 Supplement … Extended-B
            in 0x0250..0x02AF -> true // IPA Extensions
            in 0x1E00..0x1EFF -> true // Latin Extended Additional
            else -> false
        }

        fun isEnglishVariant(identifier: String): Boolean {
            val lowered = identifier.lowercase(java.util.Locale.ROOT)
            return lowered == "en" || lowered.startsWith("en-") || lowered.startsWith("en_")
        }

        /**
         * Closed-class English. Identical to the Swift list; keep them in sync.
         *
         * Deliberately **excludes** high-frequency English words that are also high-frequency in
         * the languages this gate most needs to reject: `a`, `no`, `me`, `son`, `sin`, `la`,
         * `mi`, `su`, `en`, `un`. Dropping `a` costs real English coverage — it is the second
         * most common word in the language — and it is dropped anyway, because a shared token
         * inflates the score of exactly the text this gate exists to reject.
         */
        val englishFunctionWords: Set<String> = setOf(
            // pronouns
            "i", "you", "he", "she", "it", "we", "they", "him", "her", "them", "us",
            "my", "your", "his", "its", "our", "their", "mine", "yours", "hers",
            "myself", "yourself", "himself", "herself", "itself", "ourselves",
            "themselves", "who", "whom", "whose", "which", "that", "this", "these",
            "those", "anyone", "everyone", "someone", "nobody", "everything",
            "something", "nothing", "anything",
            // auxiliaries and common verbs
            "am", "is", "are", "was", "were", "be", "been", "being",
            "do", "does", "did", "done", "have", "has", "had", "having",
            "will", "would", "shall", "should", "can", "could", "may", "might",
            "must", "get", "got", "know", "think", "want", "need", "say", "said",
            "go", "going", "went", "make", "made", "take", "come", "see", "let",
            // determiners and quantifiers
            "the", "an", "some", "any", "all", "both", "each", "every", "few",
            "many", "much", "more", "most", "other", "another", "such",
            // prepositions and conjunctions
            "of", "to", "in", "for", "on", "with", "at", "by", "from", "about",
            "into", "through", "during", "before", "after", "above", "below",
            "between", "under", "over", "again", "further", "then", "once", "here",
            "there", "when", "where", "why", "how", "and", "but", "or", "because",
            "as", "until", "while", "if", "than", "so", "though", "although",
            "unless", "since", "whether",
            // negation, contractions and high-frequency adverbs
            "not", "don't", "dont", "doesn't", "doesnt", "didn't", "didnt",
            "can't", "cant", "won't", "wont", "isn't", "isnt", "aren't", "arent",
            "i'm", "im", "you're", "youre", "it's", "i've", "ive",
            "i'll", "ill", "just", "only", "even", "still", "always", "never",
            "ever", "very", "really", "too", "also", "now", "yes", "ok", "okay",
        )
    }
}
