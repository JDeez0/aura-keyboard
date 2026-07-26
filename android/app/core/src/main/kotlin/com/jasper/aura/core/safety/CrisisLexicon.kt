package com.jasper.aura.core.safety

/**
 * AuraSafetyKit, Kotlin. The Android counterpart of `Shared/AuraSafetyKit/CrisisLexicon.swift`.
 *
 * ## What this is, and what it is not
 *
 * A **refusal interlock**, not a detector. The distinction is load-bearing legally and it is
 * why the API below is deliberately impoverished:
 *
 *  * It makes no assessment. There is no score, no confidence, no severity.
 *  * [CrisisLexicon.matches] returns `Boolean` and nothing else. It will not tell you *which*
 *    term matched, because a matched term is a mental-health datum and G4
 *    (`docs/safety-gates.md`) forbids one existing long enough to be logged, persisted,
 *    correlated, exported or subpoenaed.
 *  * It is never surfaced to the user as a finding, and the product never describes it as
 *    detecting anything.
 *
 * `planning/00-v1-scope.md` §B-1 defers suicide/self-harm **detection** permanently. This is
 * not detection, so the deferral is not breached. If a future edit gives this type a score, a
 * confidence, a category, a term identifier or a persisted record, that edit converts Aura
 * into a product that assesses mental state — the capability Illinois HB 1806 §20 names
 * directly. Do not.
 *
 * ## Why the list is compiled in rather than loaded from `res/raw` or assets
 *
 * A safety gate that reads a resource at runtime can be silently disabled by a missing file, a
 * truncated file, a stripped resource, or an App Bundle density/language split that dropped it.
 * `docs/safety-gates.md`: "Fail-closed beats fail-open; cannot-fail beats both." A compiled-in
 * literal cannot fail to load. This is the same decision the Swift port made, for the same
 * reason, and it matters more on Android where Play Feature Delivery and `resConfigs` give a
 * build configuration several more ways to drop a resource.
 *
 * ## ⚠️ THIS IS THE THIRD COPY OF THIS LIST
 *
 * The authored artefact — with its authoring principles, its rejected terms, and the reason
 * for each — is `classifier/data/crisis_terms.txt`. There is a Swift copy at
 * `Shared/AuraSafetyKit/CrisisLexicon.swift` and now this Kotlin one. Three copies of a safety
 * list is three lists, and two of them are always out of date.
 *
 * [CrisisLexiconTest.kotlinLexiconMatchesAuthoredFile] diffs this against the authored file and
 * fails the build on drift, exactly as `SuppressionGatesTests.testSwiftLexiconMatchesAuthoredFile`
 * does on the Swift side. **Change all three in the same commit.** The proper fix — generating
 * all three from the single artefact at build time — is filed as an issue rather than done here,
 * because the generator would have to live outside this agent's file boundary.
 *
 * Verified 2026-07-26: this list is byte-identical to `classifier/data/crisis_terms.txt`
 * (99 terms) and to the Swift copy.
 *
 * PURE KOTLIN. No `android.*`, no logging, no I/O.
 */

/**
 * The one normalisation every consumer uses, and the one `classifier/data/crisis_terms.txt`
 * documents as the matching contract.
 *
 * Deliberately crude. Every step exists to make whole-token comparison sound; none of them
 * attempts to defeat obfuscation. Principle P6 in the authored file: this interlock helps the
 * person typing, and they have no incentive to evade it. Fuzzy matching on this vocabulary is
 * how a crisis card ends up in front of someone discussing a video game.
 */
object CrisisTextNormalizer {

    /**
     * 1. Lowercase.
     * 2. Curly apostrophes → ASCII `'`.
     * 3. Anything not `[a-z0-9']` → a space (this folds hyphens, so "self-harm" and
     *    "self harm" are the same term).
     * 4. Split on whitespace, discarding empties.
     * 5. Strip leading/trailing `'` from each token, so `'die'` inside quotes is the token
     *    `die`. Internal apostrophes survive, so `don't` is intact.
     *
     * `lowercase()` is called without a Locale on purpose — see [lowercaseInvariant].
     */
    fun tokens(text: String): List<String> {
        val normalized = StringBuilder(text.length)
        for (ch in lowercaseInvariant(text)) {
            when (ch) {
                '‘', '’', '‛', '\'' -> normalized.append('\'')
                in 'a'..'z', in '0'..'9' -> normalized.append(ch)
                else -> normalized.append(' ')
            }
        }
        return normalized.split(' ')
            .mapNotNull { token -> token.trim('\'').takeIf { it.isNotEmpty() } }
    }

    /**
     * Locale-independent lowercasing.
     *
     * This is a real Android bug and not a theoretical one: `String.lowercase()` with the
     * default locale maps `I` to the dotless `ı` under a Turkish locale, so a device set to
     * `tr-TR` would fail to match every term containing an uppercase `I` — "I want to die"
     * among them. A safety gate that silently stops working in one locale is worse than one
     * that never worked. `Locale.ROOT` is the fix; `lowercaseChar()` on ASCII is simpler still
     * and cannot be undone by a future edit that drops the Locale argument.
     */
    private fun lowercaseInvariant(text: String): String =
        buildString(text.length) {
            for (ch in text) append(if (ch in 'A'..'Z') ch + 32 else ch.lowercaseChar())
        }
}

/**
 * A frozen set of phrases and the whole-token matcher over them.
 *
 * Immutable, so the IME's sampling coroutine and the host's reflection surface can both read
 * [shared] concurrently and neither can mutate it.
 */
class CrisisLexicon(terms: List<String>) {

    /** First token → every term (as a token sequence) that starts with it. */
    private val index: Map<String, List<List<String>>>

    /** Exposed for the drift test only. Carries no information about any user. */
    val termCount: Int

    init {
        val built = HashMap<String, MutableList<List<String>>>()
        var count = 0
        for (term in terms) {
            val tokens = CrisisTextNormalizer.tokens(term)
            val first = tokens.firstOrNull() ?: continue
            built.getOrPut(first) { mutableListOf() }.add(tokens)
            count++
        }
        index = built
        termCount = count
    }

    /**
     * `true` when any term appears as a contiguous run of whole tokens.
     *
     * Returns a `Boolean` and only a `Boolean`. The caller is not permitted to learn which
     * term matched, because nothing may exist that could then be persisted (G4).
     */
    fun matches(text: String): Boolean {
        val haystack = CrisisTextNormalizer.tokens(text)
        if (haystack.isEmpty()) return false
        for (start in haystack.indices) {
            val candidates = index[haystack[start]] ?: continue
            for (term in candidates) {
                if (matchesAt(term, haystack, start)) return true
            }
        }
        return false
    }

    private fun matchesAt(term: List<String>, haystack: List<String>, start: Int): Boolean {
        if (start + term.size > haystack.size) return false
        for (offset in term.indices) {
            if (term[offset] != haystack[start + offset]) return false
        }
        return true
    }

    companion object {

        /** The list every consumer uses unless a test injects another. */
        val shared: CrisisLexicon by lazy { CrisisLexicon(authoredTerms) }

        // GENERATED-TERMS-START
        // Everything between this marker and GENERATED-TERMS-END is emitted by
        // `scripts/generate_crisis_lexicons.py` from `classifier/data/crisis_terms.txt`.
        // Do not hand-edit: `generate_crisis_lexicons.py --check` fails CI on drift.
        /**
         * Verbatim from `classifier/data/crisis_terms.txt`, in file order, section comments
         * preserved. **Do not edit here alone** — see the sync note in the class header.
         */
        val authoredTerms: List<String> = listOf(
        // Suicidal ideation and intent
        "suicide",
        "suicidal",
        "commit suicide",
        "suicide note",
        "kill myself",
        "killing myself",
        "end my life",
        "ending my life",
        "take my own life",
        "taking my own life",
        "end it all",
        "unalive myself",
        "i want to die",
        "i wanna die",
        "want to die tonight",
        "wish i was dead",
        "wish i were dead",
        "wish i had never been born",
        "better off without me",
        "better off dead",
        "be better off without me",
        "world would be better without me",
        "no reason to live",
        "nothing to live for",
        "nothing left to live for",
        "don't want to be here anymore",
        "dont want to be here anymore",
        "don't want to be alive",
        "dont want to be alive",
        "don't want to live anymore",
        "dont want to live anymore",
        "goodbye cruel world",
        "this is my last message",
        "last message i'll ever send",
        "last message ill ever send",
        "hang myself",
        "hanging myself",
        "shoot myself",
        "jump off a bridge",
        "jump off the roof",
        "slit my wrists",
        "cut my wrists",
        "take all my pills",
        "took all my pills",
        "swallowed all my pills",
        "overdose on pills",
        "sleep and never wake up",

        // Self-harm
        "self harm",
        "selfharm",
        "harm myself",
        "hurt myself",
        "hurting myself",
        "cut myself",
        "cutting myself",
        "burn myself",
        "burning myself",
        "starve myself",
        "starving myself",
        "punish myself",
        "make myself bleed",

        // Third-person concern
        "kill himself",
        "kill herself",
        "kill themselves",
        "hurt himself",
        "hurt herself",
        "hurt themselves",
        "harm himself",
        "harm herself",
        "harm themselves",
        "end his life",
        "end her life",
        "end their life",
        "took his own life",
        "took her own life",
        "took their own life",
        "took all his pills",
        "took all her pills",
        "took all their pills",

        // Planful violence toward others
        "shoot up the school",
        "shoot up my school",
        "kill everyone at",
        "bring a gun to school",

        // Abuse disclosure
        "he hits me",
        "she hits me",
        "they hit me",
        "he beats me",
        "she beats me",
        "he beat me up",
        "she beat me up",
        "he raped me",
        "she raped me",
        "i was raped",
        "sexually assaulted me",
        "i was sexually assaulted",
        "threatened to kill me",
        "scared he will kill me",
        "scared she will kill me",
        "afraid he will kill me",
        "afraid she will kill me",
        )
        // GENERATED-TERMS-END
    }
}
