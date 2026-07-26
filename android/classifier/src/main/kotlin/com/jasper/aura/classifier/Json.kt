package com.jasper.aura.classifier

/**
 * A minimal, dependency-free JSON reader.
 *
 * WHY THIS EXISTS rather than `kotlinx-serialization` or Moshi or Gson:
 *
 *  * This module has **zero runtime dependencies**, and that is the point of it. It is the
 *    Kotlin analogue of the Python side being stdlib-only and the Swift side being
 *    Foundation-only. The model file is a fixed, self-produced schema, not arbitrary
 *    third-party JSON; the trust boundary is a file the app ships with itself.
 *  * It runs unchanged inside an `InputMethodService`. Android *does* ship `org.json`, but
 *    `org.json` is not on a desktop JVM, so using it would make this module untestable on
 *    the only machine that can currently test it — which is exactly the trap the iOS side
 *    fell into (see docs/swift-on-linux.md: "a claim, not a fact, until it is in
 *    Package.swift").
 *  * An IME lives under a hard memory cap. Not linking a reflective serializer into that
 *    process is worth more than the ~200 lines below.
 *
 * Scope: enough of RFC 8259 to read `models/nb_v0.json` and
 * `classifier/tests/fixtures/parity_cases.json`. Duplicate object keys take the last
 * value (`json.loads` does the same). Numbers become [Long] when the token has no `.`,
 * `e` or `E`, and [Double] otherwise.
 *
 * Surrogates: `🔥` is decoded by appending the two `Char`s, which is already the
 * UTF-16 representation Kotlin uses — so an escaped astral character and a literal one
 * produce the identical `String`. See JsonTest.
 */
internal object Json {

    class ParseException(message: String) : Exception(message)

    fun parse(text: String): Any? {
        val p = Parser(text)
        p.skipWhitespace()
        val v = p.readValue()
        p.skipWhitespace()
        if (!p.atEnd()) p.fail("trailing content")
        return v
    }

    private class Parser(private val s: String) {
        private var i = 0

        fun atEnd() = i >= s.length

        fun fail(what: String): Nothing =
            throw ParseException("$what at offset $i")

        fun skipWhitespace() {
            // JSON insignificant whitespace is exactly these four. Deliberately NOT
            // Character.isWhitespace, which is a much larger and different set.
            while (i < s.length) {
                when (s[i]) {
                    ' ', '\t', '\n', '\r' -> i++
                    else -> return
                }
            }
        }

        fun readValue(): Any? {
            if (atEnd()) fail("unexpected end of input")
            return when (s[i]) {
                '{' -> readObject()
                '[' -> readArray()
                '"' -> readString()
                't' -> readLiteral("true", true)
                'f' -> readLiteral("false", false)
                'n' -> readLiteral("null", null)
                else -> readNumber()
            }
        }

        private fun readLiteral(word: String, value: Any?): Any? {
            if (!s.startsWith(word, i)) fail("invalid literal")
            i += word.length
            return value
        }

        private fun readObject(): LinkedHashMap<String, Any?> {
            expect('{')
            val out = LinkedHashMap<String, Any?>()
            skipWhitespace()
            if (peek() == '}') { i++; return out }
            while (true) {
                skipWhitespace()
                if (peek() != '"') fail("expected object key")
                val k = readString()
                skipWhitespace()
                expect(':')
                skipWhitespace()
                out[k] = readValue()
                skipWhitespace()
                when (peek()) {
                    ',' -> i++
                    '}' -> { i++; return out }
                    else -> fail("expected ',' or '}'")
                }
            }
        }

        private fun readArray(): ArrayList<Any?> {
            expect('[')
            val out = ArrayList<Any?>()
            skipWhitespace()
            if (peek() == ']') { i++; return out }
            while (true) {
                skipWhitespace()
                out.add(readValue())
                skipWhitespace()
                when (peek()) {
                    ',' -> i++
                    ']' -> { i++; return out }
                    else -> fail("expected ',' or ']'")
                }
            }
        }

        private fun readString(): String {
            expect('"')
            val sb = StringBuilder()
            while (true) {
                if (atEnd()) fail("unterminated string")
                when (val c = s[i++]) {
                    '"' -> return sb.toString()
                    '\\' -> {
                        if (atEnd()) fail("unterminated escape")
                        when (val e = s[i++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            // Kotlin has no '\f' escape (it has \t \b \n \r \' \" \\ \$).
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (i + 4 > s.length) fail("truncated \\u escape")
                                val hex = s.substring(i, i + 4)
                                val code = hex.toIntOrNull(16) ?: fail("bad \\u escape")
                                i += 4
                                // Append the raw UTF-16 unit. A surrogate PAIR arrives as
                                // two consecutive escapes and reassembles for free,
                                // because Kotlin String is UTF-16 already. A LONE
                                // surrogate is preserved as-is, matching Python's `json`,
                                // which also yields a lone surrogate in that case.
                                sb.append(code.toChar())
                            }
                            else -> fail("unknown escape '\\$e'")
                        }
                    }
                    else -> sb.append(c)
                }
            }
        }

        private fun readNumber(): Any {
            // `in '0'..'9'`, NOT Char.isDigit(): Character.isDigit is Unicode-aware and
            // accepts e.g. Arabic-Indic digits, which JSON does not permit and
            // String.toLong would then reject anyway.
            val start = i
            if (peek() == '-') i++
            while (i < s.length && s[i] in '0'..'9') i++
            var isFloat = false
            if (i < s.length && s[i] == '.') {
                isFloat = true; i++
                while (i < s.length && s[i] in '0'..'9') i++
            }
            if (i < s.length && (s[i] == 'e' || s[i] == 'E')) {
                isFloat = true; i++
                if (i < s.length && (s[i] == '+' || s[i] == '-')) i++
                while (i < s.length && s[i] in '0'..'9') i++
            }
            if (i == start) fail("expected a value")
            val token = s.substring(start, i)
            return if (isFloat) {
                token.toDoubleOrNull() ?: fail("bad number '$token'")
            } else {
                token.toLongOrNull() ?: token.toDoubleOrNull() ?: fail("bad number '$token'")
            }
        }

        private fun peek(): Char = if (atEnd()) fail("unexpected end of input") else s[i]

        private fun expect(c: Char) {
            if (atEnd() || s[i] != c) fail("expected '$c'")
            i++
        }
    }
}

// --- typed accessors: every one of these reports the JSON path it failed on ---------

internal fun Any?.asObject(path: String): Map<String, Any?> =
    (this as? Map<*, *>)?.entries?.associate { (k, v) -> k as String to v }
        ?: throw Json.ParseException("$path: expected an object, found ${describeJson(this)}")

internal fun Any?.asArray(path: String): List<Any?> =
    (this as? List<*>) ?: throw Json.ParseException(
        "$path: expected an array, found ${describeJson(this)}"
    )

internal fun Any?.asString(path: String): String =
    (this as? String) ?: throw Json.ParseException(
        "$path: expected a string, found ${describeJson(this)}"
    )

internal fun Any?.asDouble(path: String): Double = when (this) {
    is Double -> this
    is Long -> this.toDouble()
    else -> throw Json.ParseException("$path: expected a number, found ${describeJson(this)}")
}

internal fun Any?.asInt(path: String): Int = when (this) {
    is Long -> this.toInt()
    is Double -> {
        if (this != Math.floor(this) || this.isInfinite()) {
            throw Json.ParseException("$path: expected an integer, found $this")
        }
        this.toInt()
    }
    else -> throw Json.ParseException("$path: expected an integer, found ${describeJson(this)}")
}

internal fun Any?.asBoolean(path: String): Boolean =
    (this as? Boolean) ?: throw Json.ParseException(
        "$path: expected a boolean, found ${describeJson(this)}"
    )

/**
 * Type name only — never the value. This module must be safe to call on user text
 * (parity fixtures contain message-shaped strings), so no diagnostic here may echo
 * content. Mirrors the closed-enum diagnostic sink in AuraClassifier.swift.
 */
private fun describeJson(v: Any?): String = when (v) {
    null -> "null"
    is Map<*, *> -> "an object"
    is List<*> -> "an array"
    is String -> "a string"
    is Boolean -> "a boolean"
    is Long, is Double -> "a number"
    else -> v.javaClass.simpleName
}
