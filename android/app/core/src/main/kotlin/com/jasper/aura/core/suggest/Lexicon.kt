package com.jasper.aura.core.suggest

/**
 * An immutable, sorted word list with frequency ranks.
 *
 * Port of `app-host/keyboards/ios/Autocorrect.swift`'s `Lexicon` — a sorted array + binary
 * search, not a trie, for the same reason the iOS side gives: a trie of 10,000 words costs
 * 5-10x more and buys nothing at this size.
 *
 * Rank 0 = most frequent. Lower is better.
 */
class Lexicon(entries: List<Pair<String, Int>>) {

    val words: List<String>
    val ranks: List<Int>
    private val firstCharacterIndex: Map<Char, IntRange>

    init {
        val sorted = entries
            .map { (word, rank) -> word.lowercase() to rank }
            .sortedBy { it.first }

        val uniqueWords = ArrayList<String>(sorted.size)
        val uniqueRanks = ArrayList<Int>(sorted.size)
        for ((word, rank) in sorted) {
            if (uniqueWords.isEmpty() || uniqueWords.last() != word) {
                uniqueWords.add(word)
                uniqueRanks.add(rank)
            }
        }

        val index = HashMap<Char, IntRange>()
        var cursor = 0
        while (cursor < uniqueWords.size) {
            val first = uniqueWords[cursor].firstOrNull()
            if (first == null) {
                cursor += 1
                continue
            }
            var end = cursor + 1
            while (end < uniqueWords.size && uniqueWords[end].firstOrNull() == first) end += 1
            index[first] = cursor until end
            cursor = end
        }

        words = uniqueWords
        ranks = uniqueRanks
        firstCharacterIndex = index
    }

    val isEmpty: Boolean get() = words.isEmpty()
    val count: Int get() = words.size

    fun contains(word: String): Boolean = rank(word) != null

    fun rank(word: String): Int? {
        val needle = word.lowercase()
        val first = needle.firstOrNull() ?: return null
        val range = firstCharacterIndex[first] ?: return null
        var low = range.first
        var high = range.last + 1
        while (low < high) {
            val mid = (low + high) / 2
            if (words[mid] < needle) low = mid + 1 else high = mid
        }
        if (low >= range.last + 1 || words[low] != needle) return null
        return ranks[low]
    }

    /** All words starting with [prefix], best-ranked first, capped at [limit]. */
    fun completions(prefix: String, limit: Int): List<String> {
        if (limit <= 0) return emptyList()
        val needle = prefix.lowercase()
        val first = needle.firstOrNull() ?: return emptyList()
        val range = firstCharacterIndex[first] ?: return emptyList()

        var low = range.first
        var high = range.last + 1
        while (low < high) {
            val mid = (low + high) / 2
            if (words[mid] < needle) low = mid + 1 else high = mid
        }

        val matches = ArrayList<Pair<String, Int>>()
        var cursor = low
        while (cursor < range.last + 1 && words[cursor].startsWith(needle)) {
            matches.add(words[cursor] to ranks[cursor])
            cursor += 1
            if (matches.size >= 256) break
        }
        return matches.sortedBy { it.second }.take(limit).map { it.first }
    }

    /** Words within [maxDistance] edits of [word], best first. */
    fun neighbours(word: String, maxDistance: Int, limit: Int): List<Triple<String, Int, Int>> {
        if (limit <= 0 || word.isEmpty()) return emptyList()
        val needle = word.lowercase().toCharArray()
        val first = needle.firstOrNull() ?: return emptyList()

        val buckets = LinkedHashSet<Char>()
        buckets.add(first)
        buckets.addAll(QWERTYAdjacency.neighbours(first))
        if (needle.size > 1) buckets.add(needle[1])

        val results = ArrayList<Triple<String, Int, Int>>()
        for (bucket in buckets) {
            val range = firstCharacterIndex[bucket] ?: continue
            for (index in range) {
                val candidate = words[index]
                val delta = candidate.length - needle.size
                if (delta > maxDistance || -delta > maxDistance) continue
                val distance = EditDistance.damerauLevenshtein(candidate.toCharArray(), needle, maxDistance)
                if (distance <= maxDistance) {
                    results.add(Triple(candidate, distance, ranks[index]))
                }
            }
        }

        results.sortWith(compareBy({ it.second }, { it.third }))
        return results.take(limit)
    }
}

/** Damerau-Levenshtein with an early cutoff, matching `EditDistance` on the iOS side. */
object EditDistance {

    /**
     * Returns `cutoff + 1` as soon as it can prove the true distance exceeds [cutoff].
     * Three rolling rows, O(n*m) time, O(m) space.
     */
    fun damerauLevenshtein(lhs: CharArray, rhs: CharArray, cutoff: Int): Int {
        val n = lhs.size
        val m = rhs.size
        if (n == 0) return m
        if (m == 0) return n
        if (kotlin.math.abs(n - m) > cutoff) return cutoff + 1

        val rows = Array(3) { IntArray(m + 1) }
        var beforePrevious = 0
        var previous = 1
        var current = 2
        for (column in 0..m) rows[previous][column] = column

        for (row in 1..n) {
            rows[current][0] = row
            var rowMinimum = row
            for (column in 1..m) {
                val cost = if (lhs[row - 1] == rhs[column - 1]) 0 else 1
                var value = minOf(
                    rows[current][column - 1] + 1,
                    rows[previous][column] + 1,
                    rows[previous][column - 1] + cost,
                )
                if (row > 1 && column > 1 &&
                    lhs[row - 1] == rhs[column - 2] &&
                    lhs[row - 2] == rhs[column - 1]
                ) {
                    value = minOf(value, rows[beforePrevious][column - 2] + 1)
                }
                rows[current][column] = value
                if (value < rowMinimum) rowMinimum = value
            }
            if (rowMinimum > cutoff) return cutoff + 1
            val recycled = beforePrevious
            beforePrevious = previous
            previous = current
            current = recycled
        }
        return rows[previous][m]
    }
}

/** Physical QWERTY neighbours, matching the iOS table. */
object QWERTYAdjacency {

    private val table: Map<Char, String> = mapOf(
        'q' to "wa", 'w' to "qeas", 'e' to "wrsd", 'r' to "etdf", 't' to "ryfg",
        'y' to "tugh", 'u' to "yihj", 'i' to "uojk", 'o' to "ipkl", 'p' to "ol",
        'a' to "qwsz", 's' to "awedxz", 'd' to "serfcx", 'f' to "drtgvc", 'g' to "ftyhbv",
        'h' to "gyujnb", 'j' to "huikmn", 'k' to "jiolm", 'l' to "kop",
        'z' to "asx", 'x' to "zsdc", 'c' to "xdfv", 'v' to "cfgb", 'b' to "vghn",
        'n' to "bhjm", 'm' to "njk",
    )

    fun neighbours(character: Char): List<Char> =
        table[character.lowercaseChar()]?.toList() ?: emptyList()
}

/** Parses the bundled word-list format: `word` or `word<TAB>rank`, `#` comments, blank lines skipped. */
object LexiconLoader {

    fun parse(contents: String): Lexicon {
        val entries = ArrayList<Pair<String, Int>>(16_384)
        var implicitRank = 0
        for (rawLine in contents.lineSequence()) {
            val trimmed = rawLine.trim()
            if (trimmed.isEmpty() || trimmed.startsWith("#")) continue
            val parts = trimmed.split("\t", limit = 2)
            val word = parts[0].lowercase()
            if (word.isEmpty()) continue
            val rank = parts.getOrNull(1)?.trim()?.toIntOrNull() ?: implicitRank
            implicitRank += 1
            entries.add(word to rank)
        }
        return Lexicon(entries)
    }
}
