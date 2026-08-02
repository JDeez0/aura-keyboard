package com.jasper.aura.classifier

/**
 * Port of `classifier/src/featurize.py`.
 *
 * The authority is the Python, and only the Python:
 *
 *     classifier/src/featurize.py — featurize() / normalize() / feature_config()
 *     classifier/src/nb.py        — class InferenceModel
 *
 * The contract is frozen in `classifier/tests/fixtures/parity_cases.json` (42 cases) and
 * `ParityTest` asserts every field of it. `app-host/keyboards/ios/AuraClassifier.swift` is
 * the third implementation of the same thing; read its header before changing anything
 * here, because most of the traps are already documented there.
 *
 * ---------------------------------------------------------------------------
 * THE INDEXING QUESTION — the one thing a Kotlin port is most likely to get wrong
 * ---------------------------------------------------------------------------
 * Three languages, three default notions of "the i-th character of a string":
 *
 *   | language | `s[i]` / iteration yields | char-gram over "🔥ab" |
 *   |---|---|---|
 *   | Python 3 | a **Unicode code point**   | correct by construction |
 *   | Swift    | a **grapheme cluster** (`Character`) | wrong for ZWJ/combining sequences |
 *   | Kotlin   | a **UTF-16 code unit** (`Char`) | wrong for every astral character |
 *
 * Kotlin's failure mode is the nastiest of the three because it is silent and common:
 * `"🔥"[0]` is the high surrogate `U+D83D`, and `"🔥".length` is 2. A char-3-gram loop
 * written the obvious way (`for (i in 0..s.length - 3) s.substring(i, i + 3)`) would emit
 * windows that start or end in the middle of a surrogate pair. Those substrings are not
 * even well-formed text, they would never match a vocabulary key, and — because the
 * `emoji_only` fixture has zero in-vocabulary features either way — the parity harness
 * would still report `raw_score == 0.5` and pass. The bug would only surface on real user
 * input containing an emoji next to real words.
 *
 * The fix is not "be careful with substring": it is to stop using UTF-16 indices at all.
 * [featurize] converts to an `IntArray` of code points once ([codePointArray]) and does
 * every window, every truncation and every length test in code-point space, exactly as
 * Python does. UTF-16 indices survive only inside [charOffsets], purely as a way to slice
 * the backing `String` in O(1).
 *
 * ---------------------------------------------------------------------------
 * WHY FEATURE KEYS ARE PLAIN `String` HERE, THOUGH SWIFT NEEDED `[UInt8]`
 * ---------------------------------------------------------------------------
 * The Swift port keys features by their UTF-8 bytes because Swift `String` equality and
 * hashing use Unicode **canonical equivalence**: `"é"` and `"é"` are the same
 * `Dictionary` key in Swift but two different keys in a Python `dict`, so `String` keys
 * would have silently merged counts Python keeps apart.
 *
 * Java/Kotlin `String` does **not** do this. `String.equals` and `String.hashCode` compare
 * the UTF-16 code unit sequence literally, with no normalization of any kind, and the
 * code-unit sequence is in bijection with the code-point sequence Python compares. So
 * Kotlin `String` is already the right key type and the byte-array workaround is not
 * needed. `FeaturizerUnicodeTest.combiningMarksAreNotFolded` pins this so nobody
 * "helpfully" adds a `Normalizer.normalize` call later.
 *
 * The residual Kotlin-only hazard is **ordering**, not equality: `String.compareTo`
 * compares UTF-16 units, so it sorts astral characters *before* `U+E000..U+FFFF`, whereas
 * Python's `sorted()` sorts by code point and puts them after. That affects nothing in
 * scoring (sums are order-defined by insertion, not by sort) but it does affect the
 * `features_sha256` canonicalization, which is defined as Python's `sorted(feats)`. See
 * [CODE_POINT_ORDER].
 */
object AuraFeaturizer {

    /** `featurize.TOKEN_PATTERN`. Validated against the model's `feature_config`. */
    const val TOKEN_PATTERN: String = "[a-z0-9']+"

    /** `featurize.CHAR_NGRAMS`. */
    val CHAR_NGRAMS: List<Int> = listOf(3, 4, 5)

    /** `featurize.WORD_NGRAMS`. Informational — the emission below implements 1 and 2. */
    val WORD_NGRAMS: List<Int> = listOf(1, 2)

    /** `featurize.feature_config()["pad_char"]`. */
    const val PAD_CHAR: String = " "

    /**
     * `featurize.FEATURE_SCHEMA_VERSION`. A model trained with a newer featurizer than this
     * build implements is rejected at load, not scored.
     *
     * v3 adds `s:` structural features (punctuation runs, elongation) — see
     * [structuralFeatures] and `classifier/src/featurize.py`'s "Typo/noise robustness"
     * section for why. A v2 model (no structural features in its trained weights) still
     * loads and scores correctly under a v3-capable build: [structuralFeatures] just emits
     * keys that are not in that model's vocabulary and closed-vocab scoring drops them, same
     * as any other OOV feature. The direction that must be rejected is the other one — a v3
     * model's `s:` weights are meaningless noise to a build that never emits `s:` keys at
     * scoring time — which is exactly what the `> MAX_SCHEMA_VERSION` check in
     * `AuraNbModel.load` guards against.
     */
    const val SCHEMA_VERSION: Int = 3

    /**
     * Hard ceiling on input size, **in code points**, mirroring
     * `AuraFeaturizer.maxInputScalars` in the Swift port. Longer input is truncated to its
     * first [MAX_INPUT_CODE_POINTS] code points before featurization.
     *
     * An IME process is memory-capped and is killed, not throttled, when it exceeds the
     * cap. Featurization is O(n) in code points with a ~3x constant, so a hostile
     * multi-megabyte paste would otherwise allocate tens of millions of feature keys inside
     * that process. 4096 is 8x the iOS ring buffer capacity (512), so it never fires on the
     * production path and does not affect parity — the longest fixture case is ~600 chars.
     *
     * Truncation is by code point, not by grapheme cluster, so it is deterministic and
     * matches the Swift port exactly.
     */
    const val MAX_INPUT_CODE_POINTS: Int = 4096

    /** One feature and its weight. `weight` is 1 under `feature_config.binary`. */
    data class Feature(val key: String, val weight: Int)

    /**
     * Python's `sorted()` order for strings: ascending by **code point**.
     *
     * `String.compareTo` (and therefore `sortedBy`, `TreeMap`, `sorted()`) compares UTF-16
     * code units, which disagrees with Python whenever a supplementary character
     * (`>= U+10000`, encoded as surrogates `U+D800..U+DFFF`) is compared against a BMP
     * character in `U+E000..U+FFFF`. Java puts the emoji first; Python puts it last.
     *
     * As of the current fixture this changes nothing — none of the 42 cases produces a
     * feature set containing both an astral character and a `U+E000..U+FFFF` one — but it
     * is latent, and `features_sha256` is defined in terms of Python's ordering. Use this
     * comparator anywhere a canonical order over feature keys is required.
     */
    val CODE_POINT_ORDER: Comparator<String> = Comparator { a, b ->
        val x = a.codePointArray()
        val y = b.codePointArray()
        var i = 0
        while (i < x.size && i < y.size) {
            if (x[i] != y[i]) return@Comparator x[i].compareTo(y[i])
            i++
        }
        x.size.compareTo(y.size)
    }

    /**
     * Python `re`'s `\s` for `str` patterns — exactly 29 code points.
     *
     * Verified exhaustively over the whole scalar range (0..0x10FFFF minus surrogates) to
     * be identical to `str.isspace()`, so this single predicate covers both the
     * `re.sub(r"\s+", " ", …)` and the `.strip()` inside `featurize.normalize`. It is also
     * identical to the set the Swift port enumerates.
     *
     * This is NOT `Char.isWhitespace()`. `Character.isWhitespace` **excludes** U+00A0,
     * U+2007 and U+202F (the non-breaking spaces) and would therefore leave a NBSP
     * uncollapsed — the `nbsp` fixture case exists to catch precisely that.
     * `Character.isSpaceChar` is wrong in the other direction: it excludes U+0009–U+000D
     * and U+001C–U+001F. Neither JDK predicate is usable; enumerate.
     */
    fun isPythonWhitespace(cp: Int): Boolean = when (cp) {
        0x09, 0x0A, 0x0B, 0x0C, 0x0D,
        0x1C, 0x1D, 0x1E, 0x1F,
        0x20, 0x85, 0xA0,
        0x1680,
        0x2028, 0x2029, 0x202F, 0x205F,
        0x3000 -> true
        else -> cp in 0x2000..0x200A
    }

    /**
     * `[a-z0-9']` — ASCII only, applied to the ALREADY-LOWERCASED text, so no case folding
     * happens inside the character class.
     *
     * The apostrophe U+0027 is KEPT inside the token: Python's `[a-z0-9']+` matches "i'm"
     * as one token. Splitting on punctuation (which is what the first Swift attempt did)
     * yields ["i", "m"] and silently changes both the unigrams and every bigram around
     * them. Non-ASCII letters are not tokens in any of the three implementations — by
     * design; they still appear in the char n-grams.
     */
    fun isWordCodePoint(cp: Int): Boolean =
        (cp in 0x61..0x7A) || (cp in 0x30..0x39) || cp == 0x27

    /**
     * Ordered feature multiset — `(key, weight)` in Python `dict` insertion order.
     *
     * Returning a `List` and not a `Map` is deliberate, for the same reason the Swift port
     * returns an array: `InferenceModel.log_scores` accumulates `s += ll * w` in insertion
     * order, and floating-point addition is not associative. Reproducing the order makes
     * the accumulated sum bit-identical rather than merely close. (A `LinkedHashMap` would
     * also preserve it — the `List` additionally makes it impossible for a caller to
     * re-key it into a `HashMap` by accident.)
     *
     * Emission order, unchanged from Python: word unigrams in first-occurrence order, then
     * word bigrams, then char 3-, 4- and 5-grams left to right.
     *
     * @param binary `feature_config.binary`. When true every weight is 1 (presence),
     *   matching `featurize(text, binary=True)`.
     */
    fun featurize(text: String, binary: Boolean): List<Feature> {
        // LinkedHashMap == Python dict: insertion-ordered, and iteration order is stable
        // across runs. A HashMap here would make the score non-reproducible.
        val counts = LinkedHashMap<String, Int>()
        fun bump(key: String) {
            counts[key] = (counts[key] ?: 0) + 1
        }

        // featurize.py lowercases in tokenize_words() and again in normalize(); one call is
        // equivalent. Kotlin's `String.lowercase()` (no argument) is
        // `toLowerCase(Locale.ROOT)` — locale-INDEPENDENT, so the Turkish dotless-i does
        // not appear here. The deprecated `toLowerCase()` used the default locale and would
        // have made the classifier's output depend on the phone's language setting.
        //
        // Verified against Python `str.lower()` over all 1,112,064 code points and over the
        // context-sensitive cases (Greek final sigma, U+0130 -> "i" + U+0307, U+1E9E):
        // zero divergences. See FeaturizerUnicodeTest and docs/android/kotlin-on-linux.md §4.
        val lowered = text.lowercase()

        // From here on, code points only — never Char, never String.length. See the class
        // doc. `cps` is Python's view of the string.
        var cps = lowered.codePointArray()
        if (cps.size > MAX_INPUT_CODE_POINTS) {
            cps = cps.copyOf(MAX_INPUT_CODE_POINTS)
        }

        // ---- word unigrams + bigrams: _TOKEN_RE.findall(text.lower()) ----
        // Hand-rolled rather than java.util.regex: `[a-z0-9']+` under a JDK Pattern is a
        // per-call compiled-automaton walk over a CharSequence, and this runs on every
        // keystroke sample inside an IME. The scan below is also exactly the semantics of
        // Python's findall (longest non-overlapping runs, left to right) with no regex
        // dialect differences to reason about.
        val words = ArrayList<String>()
        val current = StringBuilder()
        for (cp in cps) {
            if (isWordCodePoint(cp)) {
                current.append(Char(cp))   // 1 ASCII char by construction
            } else if (current.isNotEmpty()) {
                words.add(current.toString())
                current.setLength(0)
            }
        }
        if (current.isNotEmpty()) words.add(current.toString())

        for (w in words) bump("w:$w")
        for (i in 0 until words.size - 1) bump("wb:${words[i]}_${words[i + 1]}")

        // ---- char n-grams over normalize(text) = " " + collapse_ws(lower).strip() + " " ----
        // `_WS_RE.sub(" ", s)` collapses every whitespace RUN to one U+0020; `.strip()`
        // then removes the at-most-one leading and trailing space that leaves.
        val collapsed = ArrayList<Int>(cps.size + 2)
        var inWhitespaceRun = false
        for (cp in cps) {
            if (isPythonWhitespace(cp)) {
                if (!inWhitespaceRun) {
                    collapsed.add(0x20)
                    inWhitespaceRun = true
                }
            } else {
                collapsed.add(cp)
                inWhitespaceRun = false
            }
        }
        var lo = 0
        var hi = collapsed.size
        while (lo < hi && collapsed[lo] == 0x20) lo++
        while (hi > lo && collapsed[hi - 1] == 0x20) hi--

        val padded = IntArray(hi - lo + 2)
        padded[0] = 0x20
        for (i in lo until hi) padded[i - lo + 1] = collapsed[i]
        padded[padded.size - 1] = 0x20

        // Materialize once, plus the UTF-16 offset of every code-point boundary, so each
        // window is an O(1) substring and is byte-exact. This is the ONLY place UTF-16
        // indices appear, and they are always taken from `offsets`, never computed.
        val sb = StringBuilder(padded.size + 8)
        val offsets = IntArray(padded.size + 1)
        for (i in padded.indices) {
            offsets[i] = sb.length
            sb.appendCodePoint(padded[i])
        }
        offsets[padded.size] = sb.length
        val s = sb.toString()

        val n0 = padded.size
        for (n in CHAR_NGRAMS) {
            if (n0 < n) continue
            val prefix = "c$n:"
            for (i in 0..(n0 - n)) {
                bump(prefix + s.substring(offsets[i], offsets[i + n]))
            }
        }

        // Structural features read the ORIGINAL `text`, not `lowered`/`cps` — see
        // structuralFeatures' doc for why (matches Python's call site exactly).
        for (k in structuralFeatures(text)) bump(k)

        val out = ArrayList<Feature>(counts.size)
        for ((k, v) in counts) out.add(Feature(k, if (binary) 1 else v))
        return out
    }

    /**
     * Port of `featurize.structural_features` — punctuation runs, letter elongation, mixed
     * `!?` punctuation. Deliberately NOT ported: the caps-ratio/"shouting" feature Python's
     * first draft had. It read letter case, which conflicts with this file's own case-folding
     * discipline (`text.lowercase()` above) and was pulled from the Python side for the same
     * reason before it ever shipped — see `featurize.py`'s "Typo/noise robustness" section.
     *
     * Operates on the ORIGINAL `text` parameter, not the lowercased/truncated `cps` computed
     * inside [featurize] — matching Python's `structural_features(text)` call site, which
     * receives the untouched argument. None of these features depend on case, and none of
     * the fixture cases are long enough for [MAX_INPUT_CODE_POINTS] truncation to matter, but
     * matching the untruncated/uncased input exactly is what keeps this comparable to Python
     * rather than merely close.
     *
     * STRICTLY EVIDENCE-BASED, same as Python: no feature fires for "nothing notable", and
     * there is deliberately no length feature. An always-on feature of any kind would
     * reintroduce, through this side door, the exact defect `InferenceModel`'s closed-vocab
     * scoring exists to prevent — a score that drifts with input length or presence alone
     * rather than with actual matched content. See `nb.py`'s `test_out_of_vocabulary_text_
     * does_not_drift_with_length`).
     */
    fun structuralFeatures(text: String): List<String> {
        val feats = ArrayList<String>()
        val cps = text.codePointArray()

        fun bucket(n: Int): String = when {
            n < 2 -> "1"
            n < 3 -> "2"
            else -> "3plus"
        }

        var exclMax = 0
        var questMax = 0
        var run = 0
        var runCp = -1
        for (cp in cps) {
            if (cp == '!'.code || cp == '?'.code) {
                if (cp == runCp) {
                    run++
                } else {
                    run = 1
                    runCp = cp
                }
                if (cp == '!'.code) exclMax = maxOf(exclMax, run)
                if (cp == '?'.code) questMax = maxOf(questMax, run)
            } else {
                run = 0
                runCp = -1
            }
        }
        if (exclMax >= 1) feats.add("s:excl_run_${bucket(exclMax)}")
        if (questMax >= 1) feats.add("s:quest_run_${bucket(questMax)}")

        // Mixed "!?"/"?!" punctuation: both characters present, and at least two of
        // {'!','?'} occur with only whitespace (Python \s) between them somewhere.
        var mixedAdjacent = false
        var i = 0
        while (i < cps.size) {
            if (cps[i] == '!'.code || cps[i] == '?'.code) {
                var j = i + 1
                while (j < cps.size && isPythonWhitespace(cps[j])) j++
                if (j < cps.size && (cps[j] == '!'.code || cps[j] == '?'.code)) {
                    mixedAdjacent = true
                    break
                }
            }
            i++
        }
        val hasExcl = cps.any { it == '!'.code }
        val hasQuest = cps.any { it == '?'.code }
        if (mixedAdjacent && hasExcl && hasQuest) feats.add("s:mixed_punct")

        // Elongation: an ASCII letter repeated 3+ times in a row, matching Python's
        // `re.compile(r"([a-zA-Z])\1{2,}")` EXACTLY — including that it is case-SENSITIVE.
        // A regex backreference requires the literal same character, not a case-folded
        // equivalent: "SoOoO" does not match Python's pattern (alternating case = different
        // characters to a backreference) even though "sooo" and "SOOO" both do (uniform case
        // within the run). Verified directly against Python: `structural_features("SoOoO")`
        // returns no `s:elongated` feature. Folding case here would silently diverge.
        var letterRun = 0
        var letterRunCp = -1
        var elongated = false
        for (cp in cps) {
            val isLetter = (cp in 0x41..0x5A) || (cp in 0x61..0x7A)
            if (isLetter && cp == letterRunCp) {
                letterRun++
            } else if (isLetter) {
                letterRun = 1
                letterRunCp = cp
            } else {
                letterRun = 0
                letterRunCp = -1
            }
            if (letterRun >= 3) { elongated = true; break }
        }
        if (elongated) feats.add("s:elongated")

        return feats
    }

    /**
     * `featurize.normalize` — exposed for tests and diagnostics. Scoring does not call it;
     * [featurize] inlines the same steps in code-point space to avoid building the string
     * twice.
     */
    fun normalize(text: String): String {
        val cps = text.lowercase().codePointArray()
        val collapsed = StringBuilder()
        var inRun = false
        for (cp in cps) {
            if (isPythonWhitespace(cp)) {
                if (!inRun) { collapsed.append(' '); inRun = true }
            } else {
                collapsed.appendCodePoint(cp); inRun = false
            }
        }
        return PAD_CHAR + collapsed.toString().trim(' ') + PAD_CHAR
    }
}

/**
 * The string's code points, as Python iterates it.
 *
 * `String.codePoints()` yields the surrogate value itself for an **unpaired** surrogate,
 * which is also what Python's `str` holds when `json.loads` decodes a lone `\ud800`
 * escape. So the two agree on malformed input as well as well-formed input.
 */
internal fun String.codePointArray(): IntArray = this.codePoints().toArray()
